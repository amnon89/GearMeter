-- Retribution Paladin profile (PROFILES.retribution). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CalHook, CritMul, Mix, ratingPer, DB = ns.ARMOR_W, ns.CalHook, ns.CritMul, ns.Mix, ns.ratingPer, ns.DB

-- Retribution Paladin. Two branches, because points can't tell them apart (12/8/31 takes Seal of
-- Command and Unsealed Wrath both):
--   command:    a slow two-hander with Seal of Command (ForeverDB's sim: white 48%, Seal of Command
--               29%, Holy Strike 18% at 60). Nearly all damage grows with weapon damage and AP.
--   righteous:  Seal of Righteousness, alone or twisted with Seal of Fury through Unsealed Wrath, on a
--               fast weapon, and the spell-power Shockadin (SixtySim's 12/8/31 setup). Half or more of
--               the damage grows with spell damage.
-- The branch is the Combat tab's measured seal damage once there is enough, else no Seal of Command
-- talent / a fast main hand (under 2.4 sec) / Holy Shock taken.
-- Unit: Attack Power. Your score = your damage, with each part's own base: weapon parts grow with
-- AP + 14 x weapon DPS, Holy spell parts with their base / spell-damage coefficient + spell damage.
-- Mana is priced over how long one mana bar lasts (as PROFILES.holypaladin): a measured 180 s raid
-- fight gives mp5 = 36 x manaW exactly. Derivation and source tables: docs/profile-drafts/retribution.md.
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.retribution = {
  name = "Retribution Paladin", class = "PALADIN", tree = 3, unit = "Attack Power",
  weapons = "2h", icon = "Spell_Holy_AuraOfLight",
  agiCrit = 19.77, intCrit = 54, spSchool = 2,   -- school 2 = Holy for GetSpellBonusDamage
  -- The hit cap is the encounter's melee miss chance (8% on a raid boss); expertise its dodge.
  defaultCaps = function(level)
    local P = PROFILES.retribution
    local e = P.rowFor(level, P.ctxFor(level, CalHook.For("retribution")))
    return { hit = e.miss, exp = e.dodge }
  end,
  -- past the melee cap, hit still lands Consecration and Exorcism up to the spell miss chance
  softHit = function(c)
    local _, _, x = PROFILES.retribution.weights(c, 0)
    if not x or x.soft <= 0 then return nil end
    return { extra = x.spellMiss - x.miss, factor = x.soft }
  end,

  -- What each kind of encounter looks like until the Combat tab has measured your own.
  --   fight/gap/pulls/out5: as PROFILES.holypaladin (sec in combat, sec between fights, fights one
  --     bar covers, share of combat past the five-second rule)
  --   miss/dodge/spellMiss: % before hit/expertise (raid: a level 63 boss, from behind; sourced)
  --   chain: fights Vengeance's 30 sec stacks carry through (gaps shorter than 30 sec; guess)
  enc = {
    raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.10, miss = 8, dodge = 6.5, spellMiss = 17, chain = 1 },
    dungeon = { fight = 40,  gap = 15, pulls = 3, out5 = 0.15, miss = 6, dodge = 5.6, spellMiss = 6,  chain = 3 },  -- guess
    solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.30, miss = 5, dodge = 5,   spellMiss = 4,  chain = 2 },  -- guess
  },
  -- Share of your damage per part, per branch and encounter.
  -- command raid: ForeverDB's level 60 sim (180 s, best gear), sourced; dungeon/solo: guesses
  -- (Consecration on packs; ForeverDB's 20-29 leveling sim for solo).
  -- righteous raid: SixtySim 1 boss 1 min log (28 Nov 2026), sourced; "other" = consumables and
  -- trinket procs that don't grow with your gear. dungeon: SixtySim 3-boss shares, guess; solo: guess.
  mix = {
    command = {
      raid    = { white = 0.48, soc = 0.29, hs = 0.18, jud = 0.03, cons = 0.02 },
      dungeon = { white = 0.42, soc = 0.25, hs = 0.15, jud = 0.03, cons = 0.15 },
      solo    = { white = 0.50, soc = 0.24, hs = 0.17, jud = 0.05, cons = 0.04 },
    },
    righteous = {
      raid    = { white = 0.178, sor = 0.253, fury = 0.103, jud = 0.138, cons = 0.092, hs = 0.072, how = 0.046, other = 0.117 },
      dungeon = { white = 0.16, sor = 0.22, fury = 0.09, jud = 0.12, cons = 0.22, hs = 0.06, how = 0.02, other = 0.11 },
      solo    = { white = 0.30, sor = 0.30, jud = 0.15, cons = 0.08, hs = 0.12, how = 0.05 },
    },
  },
  -- Each part:  w = share that grows with weapon damage and AP (the rest grows with spell damage),
  --   B = base / spell-damage coefficient at 60 (spell part), crit = extra damage of a crit
  --   (1 = a 200% crit; SixtySim's crit per 1% above its haste per 1% says seals and Judgement crit
  --   for 200%), tbl = attack table: "m" melee (dodge, haste), "r" ranged/no dodge, "s" spell
  --   L = level learned (guess where not sourced).
  -- Seal of Command: 70% of weapon damage as Holy (ForeverDB; the Classic rule). Judgement of
  -- Righteousness 0.429, Hammer of Wrath 433/0.429, Consecration 384/0.33, Holy Strike 50% weapon
  -- + 93 Holy at 0.21 (SixtySim). Seal of Righteousness / Seal of Fury: no published base, so B is
  -- fitted to SixtySim's spell damage = 4.2 AP (retribution.md section 4).
  PARTS = {
    white = { w = 1,    crit = 1,   tbl = "m", L = 1 },
    soc   = { w = 1,    crit = 1,   tbl = "m", L = 1 },
    fury  = { w = 0,    crit = 1,   tbl = "m", L = 1,  B = 1700 },
    sor   = { w = 0,    crit = 1,   tbl = "m", L = 1,  B = 1700 },
    hs    = { w = 0.75, crit = 1,   tbl = "m", L = 1,  B = 443 },
    jud   = { w = 0,    crit = 1,   tbl = "r", L = 4,  B = 475 },
    how   = { w = 0,    crit = 1,   tbl = "r", L = 44, B = 1009 },
    cons  = { w = 0,    crit = 0.5, tbl = "s", L = 20, B = 1160 },
    exo   = { w = 0,    crit = 0.5, tbl = "s", L = 20, B = 1245 },
    shock = { w = 0,    crit = 0.5, tbl = "s", L = 1,  B = 700 },
  },
  -- the game meter's spell names -> parts; anything else (trinkets, oils) is "other"
  NAMES = {
    ["Auto Attack"] = "white", ["Melee"] = "white", ["Attack"] = "white", ["Melee Attack"] = "white",
    ["Seal of Command"] = "soc", ["Seal of Righteousness"] = "sor", ["Seal of Fury"] = "fury",
    ["Judgement"] = "jud", ["Judgement of Command"] = "jud", ["Judgement of Righteousness"] = "jud",
    ["Judgement of Fury"] = "jud", ["Holy Strike"] = "hs", ["Consecration"] = "cons",
    ["Hammer of Wrath"] = "how", ["Exorcism"] = "exo", ["Holy Wrath"] = "exo", ["Holy Shock"] = "shock",
    ["Windfury Attack"] = "white",   -- Windfury Totem's extra swings (SixtySim counts them with white)
  },
  K = {
    fast = 2.4,        -- main hand faster than this (sec): the righteous branch (SixtySim's 2.0 Pummeler)
    shock = 0.10,      -- Holy Shock's share when taken (Shockadin, MythicSim 23/0/28; guess)
    events = 0.55,     -- crit-capable hits per sec at 60, for Vengeance's ramp (guess, by weapon below)
    spi = 0.125,       -- mana per sec per Spirit (as PROFILES.holypaladin)
    lag = 3,           -- seconds of each gap still inside the five-second rule
  },

  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  -- a "raid" below 60 is dungeon mobs (as PROFILES.frost)
  rowFor = function(level, ctx)
    local P = PROFILES.retribution
    if (level or 0) < 60 and ctx == "raid" then return P.enc.dungeon end
    return P.enc[ctx] or P.enc.solo
  end,
  encounter = function(c)
    local P, cal = PROFILES.retribution, c.cal
    local ctx = P.ctxFor(c.level, cal)
    if not P.enc[ctx] then ctx = "solo" end
    local d = P.rowFor(c.level, ctx)
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    local b = (cal and cal.b) or 0
    if cal and (cal.fightLen or 0) > 0 then e.fight = Mix(d.fight, math.max(8, math.min(600, cal.fightLen)), b) end
    if cal and cal.gap then e.gap = Mix(d.gap, math.max(0, math.min(180, cal.gap)), b) end
    -- long gaps are drinks: the bar starts full every fight (holypaladin's rule)
    local chain = math.max(0, math.min(1, (60 - e.gap) / 40))
    e.pulls = 1 + (d.pulls - 1) * chain
    e.H = e.pulls * e.fight + (e.pulls - 1) * e.gap
    if e.gap >= 30 then e.chain = 1 end
    return e
  end,

  -- Which branch: measured seal damage first, then the gear and talents.
  branch = function(c)
    local cal = c.cal
    local m = cal and cal.srcShare
    if m and (cal.b or 0) >= 0.3 then
      local soc = m["Seal of Command"] or 0
      local sor = (m["Seal of Righteousness"] or 0) + (m["Seal of Fury"] or 0)
      if soc + sor > 0.05 then return (sor > soc) and "righteous" or "command" end
    end
    if c.t("Seal of Command") == 0 or c.t("Holy Shock") > 0 then return "righteous" end
    if c.speed and c.speed < PROFILES.retribution.K.fast then return "righteous" end
    return "command"
  end,

  -- The shares, then D (damage in AP units: +1 AP = +1/D of your damage), what 1 spell damage is
  -- worth in AP, and the shares by attack table.
  parts = function(c, e, br)
    local P = PROFILES.retribution
    local L = c.level or 60
    local base = P.mix[br][e.ctx] or P.mix[br].solo
    local s = {}
    for k, v in pairs(base) do
      local part = P.PARTS[k]
      if k == "other" or (part and L >= part.L and not (k == "soc" and c.t("Seal of Command") == 0)) then s[k] = v end
    end
    -- without the talent, Seal of Command's share is Seal of Righteousness's
    if base.soc and not s.soc then s.sor = (s.sor or 0) + base.soc end
    if c.t("Holy Shock") > 0 then
      s.shock = P.K.shock
      s.white = math.max(0, (s.white or 0) - P.K.shock)
    end
    -- what you actually do, once the Combat tab has seen enough of it
    local cal = c.cal
    if cal and cal.srcShare then
      local meas, seen = {}, 0
      for name, v in pairs(cal.srcShare) do
        if type(v) == "number" then
          local k = P.NAMES[name] or "other"
          meas[k] = (meas[k] or 0) + v
          seen = seen + v
        end
      end
      if seen > 0.5 then
        for k in pairs(meas) do if not s[k] then s[k] = 0 end end
        for k, v in pairs(s) do s[k] = Mix(v, (meas[k] or 0) / seen, cal.b or 0) end
      end
    end
    local tot = 0
    for _, v in pairs(s) do tot = tot + v end
    if tot <= 0 then s, tot = { white = 1 }, 1 end
    for k, v in pairs(s) do s[k] = v / tot end
    -- weapon parts: per AP; spell parts: per spell damage, base scaled by level (guess: ~L^1.6)
    local wb = math.max((c.ap or 0) + 14 * (c.wdps or 0), 50)
    local sc = math.max(0.1, (L / 60) ^ 1.6)
    local sp = math.max(c.sp or 0, 0)
    local gAP, gSP = 0, 0
    for k, v in pairs(s) do
      local part = P.PARTS[k]
      if part then
        gAP = gAP + v * part.w / wb
        if part.w < 1 then gSP = gSP + v * (1 - part.w) / (part.B * sc + sp) end
      end
    end
    gAP = math.max(gAP, 1e-6)
    return s, 1 / gAP, gSP / gAP
  end,

  -- Vengeance: each crit adds 1% a rank for 30 sec, up to 5 stacks. Average bonus over Tv seconds
  -- of fighting when crits come k per second (linear ramp, then full).
  veng = function(rank, k, Tv)
    local a = 0.01 * rank
    if rank <= 0 or k <= 0 then return 0 end
    if k * Tv <= 5 then return a * k * Tv / 2 end
    return a * 5 * (1 - 5 / k / (2 * Tv))
  end,

  weights = function(c, manaW)
    local P = PROFILES.retribution
    local L = c.level or 60
    -- the swing speed the game reports is hasted (Pummeler, Flurry): read it out of combat only and
    -- keep the last clean reading for combat, so a haste buff doesn't flip the branch mid-fight
    if not c.speed then
      local fight = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player"))
      if UnitAttackSpeed and not fight then
        local ok, v = pcall(UnitAttackSpeed, "player")
        if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then P._speed = v end
      end
      c.speed = P._speed
    end
    -- scoring another set: Champion of the Light's share of that set's Intellect is spell damage too
    if c.gearDelta and c.gearDelta.int and not c.cotlDone then
      c.sp = math.max(0, (c.sp or 0) + 0.12 * c.t("Champion of the Light") * c.gearDelta.int)
      c.cotlDone = true
    end
    local e = P.encounter(c)
    local br = P.branch(c)
    local s, D, spAP = P.parts(c, e, br)
    local p = D / 100
    local cr = math.max(c.crit or 0, 0)

    local function sum(f)
      local t = 0
      for k, v in pairs(s) do
        local part = P.PARTS[k]
        if part and f(part, k) then t = t + v end
      end
      return t
    end
    local melee = sum(function(x) return x.tbl ~= "s" end)
    local spell = sum(function(x) return x.tbl == "s" end)
    local dodgeable = sum(function(x) return x.tbl == "m" end)
    local swing = (s.white or 0) + (s.soc or 0) + (s.sor or 0) + (s.fury or 0)   -- grows with swings

    -- Crit: each part's crit bonus, diluted by the crit you have; plus Vengeance's stacks, which
    -- matter while they ramp up (short fights, low crit) and hardly once they stay at 5.
    local direct = 0
    for k, v in pairs(s) do
      local part = P.PARTS[k]
      if part and cr < 100 then direct = direct + v * CritMul(part.crit, cr) end
    end
    local vr = c.t("Vengeance")
    local rate = P.K.events * math.min(1, L / 60 + 0.3)
    local Tv = e.fight * e.chain
    local v0 = P.veng(vr, rate * cr / 100, Tv)
    local v1 = P.veng(vr, rate * (cr + 1) / 100, Tv)
    local critPct = p * direct + D * (v1 - v0) / (1 + v0)

    -- Hit: melee parts and Judgement up to the melee miss chance; Consecration and Exorcism up to
    -- the spell miss chance (softHit carries that part past the melee cap).
    -- Each is the value of 1% under its cap; Caps() and softHit decide how much of an item's hit fits.
    local hn = c.hitNow or 0
    local sv = (hn < e.spellMiss) and p * spell / (1 - (e.spellMiss - hn) / 100) or 0
    local hitPct = p * melee / (1 - math.max(e.miss - hn, 0) / 100) + sv
    local soft = (hitPct > 0) and sv / hitPct or 0
    -- Expertise: melee swings and Holy Strike can be dodged; Judgement is ranged
    local en = c.expNow or 0
    local expPct = p * dodgeable / (1 - math.max(e.dodge - en, 0) / 100)

    -- Mana over one bar (holypaladin's horizon): Intellect 15 mana, mp5 H / 5, Spirit in the
    -- gaps and past the five-second rule.
    local spiMana = P.K.spi * (e.pulls * e.fight * e.out5 + (e.pulls - 1) * math.max(e.gap - P.K.lag, 0))
    local intMul = 1 + 0.02 * c.t("Divine Intellect")
    -- Champion of the Light: 12% of Intellect a rank as spell damage
    local cotl = 0.12 * c.t("Champion of the Light")

    local w = {
      ap = 1, str = 2 * (1 + 0.02 * c.t("Divine Strength")),
      agi = critPct / ratingPer(19.77, L) + 2 * ARMOR_W,
      int = intMul * (15 * manaW + critPct / ratingPer(54, L) + cotl * spAP),
      spi = spiMana * manaW + 0.02, mp5 = manaW * e.H / 5,
      sp = spAP, sp_Holy = spAP, sp_Fire = 0, sp_Frost = 0, sp_Nature = 0, sp_Shadow = 0, sp_Arcane = 0,
      heal = 0, wdps = 14, ohdps = 0,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      expp = expPct, expr = expPct / ratingPer(10, L),
      haster = p * swing / ratingPer(10, L),
      sta = 0.15, armor = ARMOR_W, pierce = 0,
    }
    return w, D, { branch = br, enc = e.ctx, horizon = e.H, shares = s, miss = e.miss, spellMiss = e.spellMiss,
      soft = soft, spAP = spAP, D = D, venge = v0 }
  end,
  talentHit = function(c) return c.t("Precision") end,   -- Protection tier: +1% hit a rank
  -- Champion of the Light: Intellect as spell damage, for the Character tab and item lines
  intSP = function(c) return 0.12 * c.t("Champion of the Light") end,
  intSPName = "Champion of the Light",
}
