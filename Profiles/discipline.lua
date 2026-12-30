-- Discipline Priest profile (PROFILES.discipline). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CRIT_PER, CritMul, Mix, Uptime, ratingPer, ArmorDR = ns.ARMOR_W, ns.CRIT_PER, ns.CritMul, ns.Mix, ns.Uptime, ns.ratingPer, ns.ArmorDR

-- Discipline Priest (healer). Derivation: docs/profile-drafts/discipline.md (Forever client
-- 1.60.1.71139 via ForeverDB, 26-27 Nov 2026). Same units as PROFILES.holypriest: healing power,
-- scaled so 10 score = 1% more healing, shields counted as healing. A big share of Disc healing
-- is Power Word: Shield, which takes only 10% of healing power on a 928 absorb, so each point of
-- healing power is worth about 30% less in % than for Holy. Crit is worth more (Divine Aegis,
-- Renewed Hope, Inspiration) and Spirit less (no Spiritual Guidance). No healer sim publishes
-- Disc weights, so the split from Holy rests on this talent logic. The heal ranks and Forever's
-- low-rank rule are PROFILES.holypriest's; only the shield and Penance ranks are Disc's own.
PROFILES.discipline = {
  name = "Discipline Priest", class = "PRIEST", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Holy_PowerWordShield",
  pctLabel = "healing", healing = true,
  defaultCaps = function() return { hit = 0, exp = 0 } end,
  -- school 2 = Holy: every priest heal is Holy, so the sheet's Holy crit has Holy Specialization
  spSchool = 2, intCrit = 59.5,
  healNote = "Your healing takes different shares of your healing power: Greater Heal about 86%, Penance 19% on each of its 3 bolts, Renew 100% over 15 sec, but Power Word: Shield only 10% of it on a 928 absorb. The more of your healing is shields, the less each point of healing power adds in %.",

  -- { level learned, base absorb or heal, share of healing power }. Power Word: Shield 0.1 (US
  -- forums; not in client data, discipline.md open question 1). Penance per bolt (3 bolts), 0.19
  -- (wowforeverbuilder / SixtySim). Dec 2026 tuning: shield base ranks 1-6 +30%, 7 +20%, 8 +15%,
  -- 9 +7% (10 unchanged); Penance base healing +100%. Every other heal: PROFILES.holypriest.RANKS.
  RANKS = {
    ["Power Word: Shield"] = { {6,57,0.1}, {12,112,0.1}, {18,200,0.1}, {24,294,0.1}, {30,378,0.1}, {36,478,0.1}, {42,564,0.1}, {48,680,0.1}, {54,801,0.1}, {60,928,0.1} },
    ["Penance"]            = { {30,266,0.19}, {40,416,0.19}, {50,558,0.19}, {60,850,0.19} },
  },
  ranks = function(name)
    return PROFILES.discipline.RANKS[name] or PROFILES.holypriest.RANKS[name]
  end,

  -- Assumptions: judgment calls (guess) unless marked sourced. discipline.md section 6 explains each.
  K = {
    critEff = 0.6,     -- guess: share of a crit's extra 50% that isn't overheal (as holypriest)
    soulWarding = 0.6, -- sourced (Dec 15, 2026; was 0.15): Power Word: Shield mana discount
    daEff = 0.8,       -- guess: share of a Divine Aegis shield used before its 12 sec run out
    phys = 0.9,        -- guess: share of the tank's damage that armor reduces (Inspiration)
    tankArmor = 110,   -- guess: tank armor per level (6600 at 60)
    haste = 0.5,       -- guess: haste as a share of throughput with mana no limit (as holypriest)
    -- guess: mana per point of effective healing, relative; only weights the cost talents by
    -- where the mana goes
    mpe = { ["Power Word: Shield"] = 1.0, ["Penance"] = 0.75, ["Renew"] = 0.7, ["Greater Heal"] = 1.05,
      ["Heal"] = 0.9, ["Lesser Heal"] = 0.9, ["Flash Heal"] = 1.2, ["Prayer of Healing"] = 1.0 },
    gapChain = 20,     -- guess: gaps up to this long (sec) are a reset, not a drink
    gapRest = 60,      -- guess: gaps this long or longer mean you drink after every fight
    lag = 3,           -- sourced (the five-second rule): seconds of each gap still inside it
  },
  -- Encounters (all guess unless marked). fight/gap/pulls/out5: holypriest's mana horizon
  -- (raid 180 s = mp5 36 x manaW; gap/pulls of raid sourced by definition). Measured fight
  -- length and gap blend in by cal.b; the rest is never measured.
  --   pws pen renew main flash poh: share of effective healing per spell for the reference
  --     31/20/0 build (ForeverDB / ConquestCapped priority lists). "main" is Greater Heal from
  --     40, else Heal from 16, else Lesser Heal. Talents move them from there.
  --   tank: share of your healing on the one being hit (Inspiration)   ws: share of direct
  --     heals on a target with Weakened Soul (Renewed Hope)   n: direct heals on the tank per
  --     15 sec (Penance bolts count)   mob: attacker levels above you   sta, armorW: Stamina,
  --     and armor as a share of ARMOR_W   self: you are the one being hit
  -- party: grouped outdoors; takes effect once a party context records fights.
  enc = {
    raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.05,
                pws = 0.20, pen = 0.14, renew = 0.12, main = 0.42, flash = 0.08, poh = 0.04,
                tank = 0.85, ws = 0.85, n = 7, mob = 3, sta = 0.3, armorW = 0.5 },
    dungeon = { fight = 40,  gap = 20, pulls = 3, out5 = 0.15,
                pws = 0.22, pen = 0.16, renew = 0.18, main = 0.30, flash = 0.08, poh = 0.06,
                tank = 0.65, ws = 0.70, n = 6, mob = 2, sta = 0.3, armorW = 0.5 },
    party   = { fight = 20,  gap = 10, pulls = 3, out5 = 0.25,
                pws = 0.30, pen = 0.10, renew = 0.25, main = 0.15, flash = 0.15, poh = 0.05,
                tank = 0.25, ws = 0.40, n = 3, mob = 1, sta = 0.3, armorW = 0.5 },
    solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.30,
                pws = 0.45, pen = 0.10, renew = 0.25, main = 0.05, flash = 0.15, poh = 0,
                tank = 1.0, ws = 0.90, n = 4, mob = 0, sta = 0.5, armorW = 1, self = true },
  },

  -- The encounter (holypriest's ctxFor: raid at 60, solo below, cal.ctx with /gm contexts on),
  -- with measured fight length and gap blended in, and the horizon one full bar has to last.
  encounter = function(c)
    local P, cal = PROFILES.discipline, c.cal
    local K = P.K
    local ctx = PROFILES.holypriest.ctxFor(c.level, cal)
    if not P.enc[ctx] then ctx = "solo" end
    local d = P.enc[ctx]
    local E = { ctx = ctx }
    for k, v in pairs(d) do E[k] = v end
    local b = (cal and cal.b) or 0
    if cal and (cal.fightLen or 0) > 0 then E.fight = Mix(d.fight, math.max(8, math.min(600, cal.fightLen)), b) end
    if cal and cal.gap then E.gap = Mix(d.gap, math.max(0, math.min(180, cal.gap)), b) end
    -- long gaps are drinks: the bar starts full every fight, so it only has to last one
    local chain = math.max(0, math.min(1, (K.gapRest - E.gap) / (K.gapRest - K.gapChain)))
    E.pulls = 1 + (d.pulls - 1) * chain
    E.H = E.pulls * E.fight + (E.pulls - 1) * E.gap
    return E
  end,

  -- The healing base D, the spells' own part of it, and the shares used.
  parts = function(c, E)
    local P = PROFILES.discipline
    local L, t = c.level or 60, c.t
    E = E or P.encounter(c)
    local hp = math.max(c.heal or 0, 0)
    -- talents scale each share relative to the reference 31/20/0 the encounter rows describe
    local td = (1 + 0.01 * t("Twin Disciplines")) / 1.05          -- shield, Renew, Penance
    -- Renewed Hope cuts 1 sec of Weakened Soul per rank per heal on the target: more shields
    -- (half the openings taken)
    local function rate(r) return 1 + 0.5 * r * E.n / 15 end
    local main = (L >= 40 and "Greater Heal") or (L >= 16 and "Heal") or "Lesser Heal"
    -- Divine Fury: Heal and Greater Heal 0.1 sec faster per rank (3.0 -> 2.5 sec)
    local slow = (main == "Lesser Heal") and 1 or (3 / (3 - 0.1 * t("Divine Fury"))) / 1.2
    local raw = {
      ["Power Word: Shield"] = (L >= 6) and E.pws * (1 + 0.2 * t("Improved Power Word: Shield") / 3) / 1.2 * td
        * rate(t("Renewed Hope")) / rate(5) * (0.9 + 0.1 * t("Soul Warding")) or 0,
      ["Penance"] = (L >= 30 and t("Penance") > 0) and E.pen * td or 0,
      ["Renew"] = (L >= 8) and E.renew * (1 + 0.05 * t("Improved Renew")) / 1.15 * td or 0,
      ["Flash Heal"] = (L >= 20) and E.flash or 0,
      ["Prayer of Healing"] = (L >= 30) and E.poh or 0,
    }
    raw[main] = E.main * slow

    -- Your own mix (Combat tab, effective healing per spell) once it covers 30% of your
    -- healing. Divine Aegis is a by-product of crits, not a share. If the meter shows no Power
    -- Word: Shield it is taken to leave absorbs out (unverified, discipline.md 4.6): the
    -- model's shield share is kept and only the split of the rest is measured.
    local cal = c.cal
    local meas = cal and cal.healShare
    if meas then
      local seen, sum = 0, 0
      for name, v in pairs(raw) do seen = seen + (meas[name] or 0); sum = sum + v end
      if seen >= 0.3 and sum > 0 then
        local pws = "Power Word: Shield"
        local keep = ((meas[pws] or 0) > 0) and 0 or raw[pws] / sum
        for name, v in pairs(raw) do
          local m = (name == pws and keep > 0) and keep or (1 - keep) * (meas[name] or 0) / seen
          raw[name] = Mix(v / sum, m, cal.b or 0)
        end
      end
    end

    -- only spells with a rank at this level count; shares then add up to 1. Heals use
    -- holypriest's low-rank rule; the shield and Penance always use their top rank.
    local use, tot = {}, 0
    for name, v in pairs(raw) do
      local idx
      for i, r in ipairs(P.ranks(name)) do if L >= r[1] then idx = i end end
      if idx and v > 0 then use[name] = { v, idx }; tot = tot + v end
    end
    local inv, shares = 0, {}
    for name, e in pairs(use) do
      local r = P.ranks(name)[e[2]]
      local cf = r[3] * (P.RANKS[name] and 1 or PROFILES.holypriest.keep(name, e[2], L))
      local s = e[1] / tot
      shares[name] = s
      inv = inv + s * cf / (r[2] + cf * hp)
    end
    local D = (inv > 0) and math.max(1 / inv, 20) or math.max(hp + 100, 20)
    return D, math.max(D - hp, 0), shares
  end,
  healParts = function(c)
    local D, own = PROFILES.discipline.parts(c)
    return D, own
  end,

  weights = function(c, manaW)
    local P = PROFILES.discipline
    local K, L, t = P.K, c.level or 60, c.t
    local E = P.encounter(c)
    local D, _, sh = P.parts(c, E)
    local p = D / 100
    local scales = (c.cal and c.cal.healScales) or 1
    local function s(n) return sh[n] or 0 end

    -- Crit. A direct heal's crit adds 50% (critEff of it lands) plus a Divine Aegis shield of
    -- 15% of the crit (1.5 x 15% = 22.5% of the heal at 3/3, daEff of it used). Renew crits
    -- for +50% only (periodic: no shield, no Inspiration). Shields can't crit. Renewed Hope
    -- adds 2% crit per rank to Flash, Lesser Heal, Heal, Greater Heal and Penance on a target
    -- with Weakened Soul, which dilutes what one more 1% adds (CritMul).
    local crit = math.max(c.crit or 0, 0)
    local rh = 2 * t("Renewed Hope") * E.ws
    local bD = 0.5 * K.critEff + 0.075 * t("Divine Aegis") * K.daEff
    local bR = 0.5 * K.critEff
    local rhS = s("Greater Heal") + s("Heal") + s("Lesser Heal") + s("Flash Heal") + s("Penance")
    local direct = rhS + s("Prayer of Healing")
    local critPct = p * (rhS * CritMul(bD, crit + rh) + s("Prayer of Healing") * CritMul(bD, crit)
      + s("Renew") * CritMul(bR, crit))
    -- Inspiration: a non-periodic crit gives the target +25% armor (3/3) for 15 sec; +1% crit
    -- raises the share of time the tank has it by n(1-q)^(n-1) points. Solo the tank is you.
    local insp = t("Inspiration")
    if insp > 0 and E.tank > 0 then
      local q = math.min(crit + rh, 95) / 100
      local up = 0.01 * E.n * (1 - q) ^ (E.n - 1)
      local A = E.self and math.max(c.armor or 0, 25 * L) or K.tankArmor * L
      local mob = L + E.mob
      local dr0, dr1 = ArmorDR(A, mob), ArmorDR(A * (1 + 0.25 * insp / 3), mob)
      critPct = critPct + D * up * (1 - (1 - dr1) / (1 - dr0)) * E.tank * K.phys * direct
    end

    -- Mana: manaW is healing power per point of mana. Cheaper spells make each point heal more:
    -- Soul Warding -60% (Dec 2026) and Mental Agility -10% on the shield, Mental Agility on Renew,
    -- Improved Healing -15% on Greater Heal, Heal, Lesser Heal and Penance; weighted by where
    -- the mana goes (K.mpe).
    local save = {
      ["Power Word: Shield"] = 1 - (1 - K.soulWarding * t("Soul Warding")) * (1 - 0.1 * t("Mental Agility") / 3),
      ["Renew"] = 0.1 * t("Mental Agility") / 3,
      ["Greater Heal"] = 0.05 * t("Improved Healing"), ["Heal"] = 0.05 * t("Improved Healing"),
      ["Lesser Heal"] = 0.05 * t("Improved Healing"), ["Penance"] = 0.05 * t("Improved Healing"),
    }
    local mt, ms = 0, 0
    for name, v in pairs(sh) do mt = mt + v * (K.mpe[name] or 1) end
    for name, v in pairs(sh) do ms = ms + v * (K.mpe[name] or 1) / math.max(mt, 1e-9) * (save[name] or 0) end
    local cost = 1 - ms
    local mana = manaW / math.max(cost, 0.5)

    -- Over the horizon H (one full bar): Intellect 15 mana once; mp5 H/5; Spirit 0.125 mana/sec
    -- a point, in full past the five-second rule and in the gaps, Meditation 17/33/50% of it
    -- while casting, Spirit Tap (leveling builds) doubling it after kills.
    local H = E.H
    local med = 0.5 * math.min(t("Meditation") / 3, 1)
    local tap = 1 + Uptime(c, "Spirit Tap", 0.3) * t("Spirit Tap") / 5
    local inCombat = E.pulls * E.fight * (E.out5 + (1 - E.out5) * med) * tap
    local inGaps = (E.pulls - 1) * math.max(E.gap - K.lag, 0)
    local spiMana = 0.125 * (inCombat + inGaps)
    local intMul = 1 + 0.02 * t("Mental Strength")
    -- haste speeds cast-time heals fully and instants only through the global cooldown
    local castS = s("Greater Heal") + s("Heal") + s("Lesser Heal") + s("Flash Heal") + s("Prayer of Healing")
    local hasteEff = K.haste * (castS + 0.3 * (1 - castS)) * (1 - 0.5 * math.min(manaW / 0.03, 1))

    local w = {
      heal = scales,
      -- spell damage alone doesn't heal ("+X Spell Power" lines also carry heal, which counts)
      sp = 0, sp_Holy = 0, sp_Shadow = 0, sp_Fire = 0, sp_Nature = 0, sp_Frost = 0, sp_Arcane = 0,
      int = intMul * (15 * mana + critPct / ratingPer(CRIT_PER.PRIEST.int, L)),
      -- Spiritual Guidance only for Holy-deep hybrids (26/25); 0.05 = shorter drinking
      spi = 0.05 * t("Spiritual Guidance") * scales + spiMana * mana + 0.05,
      mp5 = mana * H / 5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      haster = p * hasteEff / ratingPer(10, L),
      sta = E.sta, armor = ARMOR_W * E.armorW,
      str = 0, agi = 0, ap = 0, wdps = 0, wanddps = 0,
      hitp = 0, hitr = 0, expp = 0, expr = 0, pierce = 0,
    }
    for k, v in pairs(w) do w[k] = v / D * 1000 end
    -- third value: for display/tests only (Weights() only reads x.model, absent here)
    return w, 1000, { enc = E.ctx, horizon = H, pulls = E.pulls, fight = E.fight, gap = E.gap,
      shares = sh, D = D, cost = cost, critPct = critPct }
  end,
}
