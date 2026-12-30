-- Survival profile (PROFILES.survival). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CalHook, CritMul, KnowsSpell, Mix, ratingPer, DB = ns.ARMOR_W, ns.CalHook, ns.CritMul, ns.KnowsSpell, ns.Mix, ns.ratingPer, ns.DB

-- Survival Hunter. Forever made Survival a melee spec (Predator's Edge, Strider Kick, Expose
-- Prey, Lacerating Strikes) that still owns every Hunter shot, so its damage comes from two
-- weapons and two attack powers at once:
--   your shots      scale with ranged AP (2 per Agility) and the ranged weapon;
--   your melee      scales with melee AP (1 per Agility, 1 per Strength) and the main hand
--                   (off-hand white swings too when you dual wield);
--   pet, hawks      scale with your ranged AP (pet: 10% of the higher AP; hawks: 80% of RAP);
--   fire traps      scale with 13% of the higher of the two attack powers.
-- How much of your damage is melee is the one number everything turns on. It is read off your
-- talents (how much of the melee kit you took, and whether you play it in melee: dual wield or
-- Summon Hawk), and blended with what the damage meter measured once there is enough of it.
-- Score unit: one point of "+Attack Power" on an item, which in Forever raises melee AND ranged
-- attack power, so ap = 1 and D is your damage in those units. Mana is priced over how long one
-- mana bar lasts in the encounter: a measured 180 s raid boss gives mp5 = 36 x manaW exactly.
-- Checked against MythicSim's Survival (weave) weights (26 Nov 2026, engine a667dce) and
-- SixtySim's weave and melee breakdowns (engine 5a8f45e). Derivation: docs/profile-drafts/survival.md.
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.survival = {
  name = "Survival", class = "HUNTER", tree = 3, unit = "Attack Power",
  -- "dual": a main hand and an off hand are both scored, the two-hander vs one-hand + off-hand
  -- layout comparison runs, and the ranged slot is scored through w.rangeddps.
  weapons = "dual", icon = "Ability_Hunter_SwiftStrike",
  -- The caps are the encounter's: a raid boss 8% hit / 6.5% dodge, a dungeon pull at 60 less,
  -- a mob your level 5% / 5% (and every encounter below 60).
  defaultCaps = function(level)
    local P = PROFILES.survival
    local hit, dodge = P.caps(level, P.ctxFor(level, CalHook.For("survival")))
    return { hit = hit, exp = dodge }
  end,
  agiCrit = 53, agiAP = 1, apLabel = "melee AP",
  agiRAP = 2, intAPLabel = "melee and ranged AP",   -- shown next to Agility / Careful Aim's Intellect
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T     fight length, sec          G     time out of combat before the next fight, sec
  --   gapW  how much of G goes to getting back mana you will need (0 = every fight starts full)
  --   hit   the target's miss chance (your hit cap)     dodge  its dodge (your expertise cap)
  -- raid:    a level 63 boss, 2.5 min (the sims run 1-3 min), started full. hit/dodge sourced
  --          (MythicSim, SixtySim). dungeon: a 5-man pull of level 61-62 mobs, 40 sec (guess,
  --          as Frost's). solo: one mob your level, 25 sec, then 20 sec drinking or walking
  --          (guess); 5% / 5% sourced (the leveling caps every melee profile uses).
  enc = {
    raid    = { T = 150, G = 0,  gapW = 0,   hit = 8, dodge = 6.5 },
    dungeon = { T = 40,  G = 15, gapW = 0.5, hit = 6, dodge = 5.5 },
    solo    = { T = 25,  G = 20, gapW = 1,   hit = 5, dodge = 5 },
  },
  -- Which encounter the weights are for: the gear context when solo, dungeon and raid are kept
  -- apart (/gm contexts on), else raid at 60 and solo below it (as PROFILES.frost).
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  caps = function(level, ctx)
    local P = PROFILES.survival
    local d = ((level or 0) >= 60 and P.enc[ctx]) or P.enc.solo   -- below 60 mobs are about your level
    return d.hit, d.dodge
  end,
  encounter = function(c)
    local P, cal = PROFILES.survival, c.cal
    local ctx = P.ctxFor(c.level, cal)
    local d = P.enc[ctx] or P.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    e.hit, e.dodge = P.caps(c.level, ctx)
    return e
  end,

  -- The model's assumptions, in one place. Each is derived in docs/profile-drafts/survival.md.
  S = {
    meleeBase   = 0.12,   -- share of your own damage that is melee with no melee talents (Raptor Strike while the pet tanks)
    weaveMelee  = 0.24,   -- added by the full melee kit played as a weave (two-hander, shooting between): 0.36 in all
    fullMelee   = 0.78,   -- added by the full melee kit played in melee (dual wield or Summon Hawk): 0.90 in all
    mixW = 0.60, mixA = 0.18, mixS = 0.22,   -- of your shots: weapon-based (Auto, Multi, Aimed) / Arcane Shot / Serpent Sting
    arcFlat  = 2170,      -- Arcane Shot: 217 + 10% RAP, so its base is 2170 RAP-equivalents (rank 8)
    serpFlat = 3700,      -- Serpent Sting: 555 + 15% RAP over 15 sec (rank 9)
    trapFlat = 5308,      -- Immolation Trap: 690 + 13% of the higher AP (rank 5)
    spec2h = 0.62, specDW = 0.40,   -- share of melee damage from specials (Raptor, Mongoose, Strider, Lacerating)
    normOfSpec   = 0.55,  -- of the specials, the normalized ones (Strider Kick, Mongoose Bite, its bleed)
    raptorOfSpec = 0.45,  -- of the specials, Raptor Strike, which gets Predator's Edge twice (2.69x crits at 5/5)
    ohWhite   = 0.26,     -- off-hand white share of melee damage per unit of off-hand multiplier (0.195 at 5/5 PE)
    autoHaste = 0.35,     -- share of your shots that haste speeds up (Auto Shot, net of the weave's walking)
    hawk      = 0.082,    -- two hawks' share of damage before Unleashed Fury (SixtySim melee: 12.2% at 5/5; -25% damage Dec 4, 2026)
    hawkFlat  = 700,      -- a hawk swing's flat part, in owner-RAP equivalents (wowsims/forever hawk.go fit)
    trap      = 0.025,    -- Immolation Trap's share in the weave (SixtySim: 2.4% fire)
    misc      = 0.03,     -- sappers, weapon-enchant and item procs at 60 (0.01 while leveling)
    petBase   = 0.33,     -- pet's share with no melee talents (BM's model uses 0.35; pet auto attacks -20% Dec 8, 2026)
    petOfHunter = 0.8,    -- the pet's base relative to yours (same as PROFILES.beastmastery)
    manaRate  = 0.6,      -- mana a second in combat per level (36 at 60: Arcane Shot alone is ~30; guess)
    spiRegen  = 0.1,      -- mana a second per Spirit out of casting (Classic hunter rate)
  },
  -- damage-meter source names (as Cal stores them) for the measured melee/ranged split
  MELEE_SRC = { ["Melee (white hits)"] = true, ["Raptor Strike"] = true, ["Mongoose Bite"] = true,
    ["Strider Kick"] = true, ["Lacerating Strikes"] = true, ["Wing Clip"] = true, ["Counterattack"] = true,
    ["Windfury Attack"] = true, ["Windfury Totem"] = true },
  RANGED_SRC = { ["Auto Shot"] = true, ["Shoot"] = true, ["Arcane Shot"] = true, ["Serpent Sting"] = true,
    ["Multi-Shot"] = true, ["Aimed Shot"] = true, ["Sniper Shot"] = true, ["Volley"] = true },
  TRAP_SRC = { ["Immolation Trap"] = true, ["Explosive Trap"] = true },

  -- Where the damage comes from, and how much each attack power moves it.
  -- measured = true blends in the damage meter (c.cal); false gives the pure model.
  parts = function(c, measured)
    local prof = PROFILES.survival
    local S = prof.S
    local L = c.level
    local f = (math.max(L, 1) / 60) ^ 1.5          -- ability base damage climbs with rank (fits Arcane / Serpent ranks)
    local PE, SK, EP = c.t("Predator's Edge"), c.t("Strider Kick"), c.t("Expose Prey")
    local UF = c.t("Unleashed Fury")
    -- how much of the melee kit is talented: 0 with none, 1 with Predator's Edge 5/5,
    -- Strider Kick and Expose Prey 2/2 (every 60 build takes all three)
    local weave = math.min(1, (PE + 5 * SK + 2.5 * EP) / 15)
    local inMelee = c.dualWield or c.t("Summon Hawk") > 0
    local mf = S.meleeBase + (inMelee and S.fullMelee or S.weaveMelee) * weave
    local mfModel = mf
    -- pet: none with Lone Wolf or before the level 10 Tame Beast quest
    local s = 0
    if c.t("Lone Wolf") == 0 and L >= 10 and (KnowsSpell("Call Pet") or KnowsSpell("Tame Beast")) then
      local petMul = (1 + 0.03 * UF) * (c.race == "Orc" and 1.05 or 1)
        * (c.t("Bestial Wrath") > 0 and 1.075 or 1) * (1 + 0.012 * c.t("Frenzy"))
      s = S.petBase * petMul / (S.petBase * petMul + (1 - S.petBase) * (1 + 0.4 * weave))
    end
    local h = c.t("Summon Hawk") > 0 and S.hawk * (1 + 0.03 * UF) or 0
    -- Immolation Trap from level 16; Clever Traps +15% a rank, Survivalist's Discipline 20% shorter cooldown a rank
    local t = 0
    if L >= 16 then
      t = S.trap * (1 + 0.15 * c.t("Clever Traps")) * (1 + 0.5 * c.t("Survivalist's Discipline")) * (0.4 + 0.6 * weave)
    end
    local misc = (L >= 60) and S.misc or 0.01
    local mfMeas
    local cal = measured and c.cal
    if cal then
      local b = cal.b or 0
      if cal.srcShare then
        local mel, rng, hwk, trp = 0, 0, 0, 0
        for name, share in pairs(cal.srcShare) do
          if type(share) == "number" and type(name) == "string" then
            if prof.MELEE_SRC[name] then mel = mel + share
            elseif prof.RANGED_SRC[name] then rng = rng + share
            elseif prof.TRAP_SRC[name] then trp = trp + share
            elseif name:find("Hawk") then hwk = hwk + share end
          end
        end
        if mel + rng > 0.05 then
          mfMeas = mel / (mel + rng)
          mf = math.max(0.03, math.min(0.97, Mix(mf, mfMeas, b)))
        end
        if h > 0 or hwk > 0.005 then h = math.max(0, math.min(0.4, Mix(h, hwk, b))) end
        if trp > 0.005 then t = math.max(0, math.min(0.3, Mix(t, trp, b))) end
      end
      if cal.pet and s > 0 then s = math.max(0, math.min(0.8, Mix(s, cal.pet, b))) end
    end
    local own = math.max(0.3, 1 - s - h - t - misc)
    local m, r = own * mf, own * (1 - mf)

    -- specials' share of melee: fewer white swings with a two-hander and Raptor replacing one
    local y = (c.dualWield and S.specDW or S.spec2h) * (0.5 + 0.5 * weave)
    -- off hand: 50% damage, +10% a rank of Predator's Edge (75% at 5/5)
    local ohMul = 0.5 * (1 + 0.1 * PE)
    local ohF = c.dualWield and S.ohWhite * ohMul or 0

    -- elasticities: the fraction of each part one point of its attack power adds
    local Dauto = math.max(c.rap + 14 * ((c.rdps or 0) + (c.ammodps or 0)), 50)
    local eR = S.mixW / Dauto + S.mixA / math.max(S.arcFlat * f + c.rap, 50)
      + S.mixS / math.max(S.serpFlat * f + c.rap, 50)
    local flatM = 100 * f                            -- Raptor's 70 and Mongoose's 57, as AP
    local baseMH = math.max(c.ap + 14 * (c.wdps or 0) + flatM, 50)
    local baseOH = math.max(c.ap + 14 * (c.ohdps or 0) + flatM, 50)
    local eM = (1 - ohF) / baseMH + ohF / baseOH
    local eH = 1 / math.max(c.rap + S.hawkFlat * f, 50)
    local rapHigh = c.rap >= c.ap                    -- the pet and the traps follow the higher one
    local eT = 1 / (S.trapFlat * f + math.max(c.ap, c.rap, 1))
    local ePet = 0.1 / (S.petOfHunter * (rapHigh and Dauto or baseMH))
    local side = t * eT + s * ePet
    local fR = r * eR + h * eH + (rapHigh and side or 0)
    local fM = m * eM + (rapHigh and 0 or side)
    local hitDep = r + m + h + 0.08 * s              -- pets take 8% of your hit, hawks all of it
    return { m = m, r = r, s = s, h = h, t = t, misc = misc, own = own, mf = mf, mfModel = mfModel, mfMeas = mfMeas,
      weave = weave, y = y, ohMul = ohMul, ohF = ohF, Dauto = Dauto, baseMH = baseMH, baseOH = baseOH,
      fR = fR, fM = fM, fAP = math.max(fR + fM, 1e-6), hitDep = hitDep,
      whiteHit = m * (1 - y) / math.max(hitDep, 0.01) }
  end,

  -- the pet's share as the model sees it (the Combat tab and the calibration note compare it)
  petShare = function(c) return PROFILES.survival.parts(c, false).s end,
  -- dual wield: white swings miss 19% more than specials, so hit keeps paying for them
  softHit = function(c)
    if not c.dualWield then return nil end
    return { extra = 19, factor = PROFILES.survival.parts(c, true).whiteHit }
  end,

  weights = function(c, manaW)
    local prof = PROFILES.survival
    local S = prof.S
    local e = prof.encounter(c)
    local x = prof.parts(c, true)
    local L = c.level
    local D = 1 / x.fAP
    local p = D / 100
    local m, r, s, h, y = x.m, x.r, x.s, x.h, x.y
    -- crit: each part with its own crit bonus. Shots: Mortal Shots +6% a rank (Auto Shot and
    -- Serpent Sting included). Specials: Predator's Edge +6% a rank, twice on Raptor Strike
    -- (2.69x at 5/5), and Savage Strikes +2% crit a rank on them. White swings and the pet: 2x.
    -- Hawks take half your crit.
    local pe = 1 + 0.06 * c.t("Predator's Edge")
    local bS = S.raptorOfSpec * pe * pe + (1 - S.raptorOfSpec) * pe
    local bR = 1 + 0.06 * c.t("Mortal Shots")
    local cr = c.crit or 5
    local critFrac = r * CritMul(bR, cr)
      + m * (y * CritMul(bS, cr + 2 * c.t("Savage Strikes")) + (1 - y) * CritMul(1, cr))
      + s * CritMul(1, cr) + h * 0.5 * CritMul(1, cr / 2)
    local critPct = p * critFrac
    -- hit: everything you roll (shots, swings, specials, hawks; the pet only 8%) below the cap
    local hitMul = 1 / (1 - math.max(e.hit - (c.hitNow or 0), 0) / 100)
    local hitPct = p * x.hitDep * hitMul
    -- expertise: melee only (shots are not dodged), hawks inherit yours
    local expPct = p * (m + h) / (1 - e.dodge / 100)
    -- haste: Auto Shot (part of it lost to the weave's walking) and white swings
    local hastePct = p * (r * S.autoHaste + m * (1 - y))

    -- Mana, priced over how long one mana bar lasts in this encounter instead of a fixed 3 min.
    -- Raid: one fight of T seconds, started full. Solo/dungeon: n fights per bar (bar / what a
    -- fight costs), each followed by gapW x G seconds of downtime that refills it. Intellect is
    -- 15 mana per bar; mp5 runs the whole horizon; Spirit runs out of combat and, with
    -- Bestial Discipline, while fighting. Resourcefulness (melee abilities and traps 30% cheaper
    -- a rank) stretches the bar over more fights.
    local pool = 25 * L + 0.75 * L * L               -- a hunter's bar by level, when the game won't say
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    if c.gearDelta and c.gearDelta.int then pool = math.max(100, pool + 15 * c.gearDelta.int) end
    local rate = S.manaRate * L * (1 - 0.15 * c.t("Resourcefulness"))
    local n = e.gapW > 0 and math.max(1, math.min(8, pool / (rate * e.T))) or 1
    local H = n * (e.T + e.gapW * e.G)
    local fightRegen = math.min(1, 0.28 * c.t("Bestial Discipline"))

    local lr = 1 + 0.03 * c.t("Lightning Reflexes")  -- 15% Agility at 5/5
    -- weapons: main hand feeds white swings and Raptor (14 AP a DPS) and the normalized
    -- specials (a little more, slow weapon vs 3.3 / 2.4 normalized speed); off hand only its
    -- white swings, priced even while you hold a two-hander so the layout comparison works
    local mhNorm = 1 + 0.15 * S.normOfSpec * y
    local wdpsW = m * (1 - x.ohF) * 14 * mhNorm / x.baseMH / x.fAP
    local ohW = m * S.ohWhite * x.ohMul * 14 / (c.dualWield and x.baseOH or x.baseMH) / x.fAP
    local rdpsW = r * S.mixW * 14 / x.Dauto / x.fAP
    local w = {
      ap = 1,                                         -- items' Attack Power feeds both
      rap = x.fR / x.fAP,
      str = x.fM / x.fAP,                             -- 1 Strength = 1 melee AP
      agi = lr * ((x.fM + 2 * x.fR) / x.fAP + critPct / ratingPer(53, L)) + 2 * ARMOR_W,
      int = 15 * manaW + 0.2 * c.t("Careful Aim"),   -- Careful Aim: Intellect to melee and ranged AP
      spi = manaW * S.spiRegen * n * (fightRegen * e.T + e.gapW * e.G) + 0.05,
      mp5 = manaW * H / 5,
      sta = 0.15 + 0.05 * x.mf, armor = ARMOR_W * (1 + x.mf),  -- melee takes hits
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      expp = expPct, expr = expPct / ratingPer(10, L),
      haster = hastePct / ratingPer(10, L),
      wdps = wdpsW, ohdps = ohW, rangeddps = rdpsW, ammodps = rdpsW,
      sp = 0, pierce = 0,
    }
    -- third value: the split, for the Character tab and tests. Deliberately no `model` key:
    -- Weights() reads x.model as the Enhancement spell share and would print a wrong note.
    return w, D, { melee = m, ranged = r, pet = s, hawks = h, traps = x.t, misc = x.misc,
      meleeModel = x.mfModel, meleeMeasured = x.mfMeas,
      enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H }
  end,

  intAP = function(c) return 0.2 * c.t("Careful Aim") end,
  intAPName = "Careful Aim",
  -- Describe() shows 2 x strMul AP per Strength for an "Attack Power" profile; a hunter gets 1
  strMul = function() return 0.5 end,
  talentHit = function(c) return c.t("Surefooted") end,   -- 1% hit a rank, 3% at 3/3
}
