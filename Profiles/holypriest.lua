-- Holy Priest profile (PROFILES.holypriest). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CRIT_PER, CritMul, Mix, Uptime, ratingPer, ArmorDR, DB = ns.ARMOR_W, ns.CRIT_PER, ns.CritMul, ns.Mix, ns.Uptime, ns.ratingPer, ns.ArmorDR, ns.DB

-- Holy Priest (healer). Derivation: docs/profile-drafts/holypriest.md (Forever client 1.60.1.71139
-- via ForeverDB, 26 Nov 2026). As PROFILES.healing, everything is in healing-power units, then
-- scaled so 10 score = 1% more healing. A priest heals with several spells, each with its own
-- share of healing power, so +1 healing power adds  sum_i s_i * c_i / (b_i + c_i * HP)  of your
-- healing, and D (the healing base) is 1 over that. With one spell it is HealParts' base/share + HP.
-- Mana is priced over how long one full bar has to last in the encounter (as PROFILES.frost).
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.holypriest = {
  name = "Holy Priest", class = "PRIEST", tree = 2, unit = "spell power",
  weapons = "caster", icon = "Spell_Holy_HolyBolt",
  pctLabel = "healing", healing = true,
  defaultCaps = function() return { hit = 0, exp = 0 } end,
  -- school 2 = Holy: every priest heal is Holy, so the sheet's Holy crit already has Holy
  -- Specialization in it (not added again below)
  spSchool = 2, intCrit = 59.5,
  healNote = "Your heals take different shares of your healing power: Heal and Greater Heal about 86% (3 second cast / 3.5), Flash Heal and Prayer of Mending 43%, Renew 100% over 15 sec, Prayer of Healing 29% on each target. Forever cuts a low rank's share 5% a level once you are 12 levels past it (Heal rank 4 keeps about half at 60). The bigger a spell's own base, the less each extra point of healing power adds in %.",

  -- { level learned, average base heal, share of healing power } per rank (client data). Renew's 1.0
  -- is 0.2 on each of 5 ticks. Prayer of Healing rank 5 (649) is a book, so the trainer's rank 4.
  RANKS = {
    ["Lesser Heal"]       = { {1,51,0.429}, {4,94,0.571}, {10,163,0.714} },
    ["Heal"]              = { {16,270,0.857}, {22,375,0.857}, {28,523,0.857}, {34,651,0.857} },
    ["Greater Heal"]      = { {40,844,0.857}, {46,1099,0.857}, {52,1403,0.857}, {58,1782,0.857}, {60,1960,0.857} },
    ["Flash Heal"]        = { {20,194,0.429}, {26,249,0.429}, {32,312,0.429}, {38,383,0.429}, {44,507,0.429}, {50,644,0.429}, {56,825,0.429} },
    ["Renew"]             = { {8,45,1}, {14,75,1}, {20,125,1}, {26,160,1}, {32,205,1}, {38,270,1}, {44,370,1}, {50,510,1}, {56,670,1}, {60,830,1} },
    ["Prayer of Healing"] = { {30,178,0.286}, {40,265,0.286}, {50,401,0.286}, {60,583,0.286} },
    ["Prayer of Mending"] = { {40,172,0.429}, {50,298,0.429}, {60,413,0.429} },
  },
  -- A rank's max level is the level before the next rank; a spell whose last rank is replaced
  -- by another spell has its own (Lesser Heal -> Heal at 16, Heal -> Greater Heal at 40).
  LAST_MAX = { ["Lesser Heal"] = 15, ["Heal"] = 39 },
  -- Forever's low-rank rule (SixtySim method page, 3 Dec 2026, sourced): a rank loses 5% of its
  -- share of healing power for each level you are more than 12 past its max level. At 60: Heal
  -- rank 2 keeps none, rank 3 a quarter, rank 4 55% (SixtySim's Holy and Disc guides agree).
  keep = function(name, idx, L)
    local ranks = PROFILES.holypriest.RANKS[name]
    local nxt = ranks[idx + 1]
    local maxL = nxt and (nxt[1] - 1) or PROFILES.holypriest.LAST_MAX[name]
    if not maxL then return 1 end
    return math.max(0, math.min(1, 1 - 0.05 * (L - maxL - 12)))
  end,

  -- Assumptions: judgment calls (guess) unless marked sourced. holypriest.md explains each one.
  K = {
    -- share of your healing per spell before talents (guess, from the ForeverDB and Forever Hub
    -- priority lists). "main" is the slow big heal: from 40 Greater Heal 0.30 + Heal 0.15; before
    -- that Heal (16+) or Lesser Heal takes all 0.45.
    share = { ["Greater Heal"] = 0.30, ["Heal"] = 0.15, ["Flash Heal"] = 0.15, ["Renew"] = 0.20,
      ["Prayer of Mending"] = 0.12, ["Prayer of Healing"] = 0.08 },
    main = 0.45,
    critEff = 0.6,     -- guess: share of a crit's extra 50% that lands on missing health
    inspN = 4,         -- guess: direct heals on the tank per 15 sec window (Inspiration)
    tankShare = 0.6,   -- guess: share of your healing that goes to the tank
    phys = 0.9,        -- guess: share of the tank's damage taken that is physical
    tankArmor = 110,   -- guess: tank armor per level (6600 at 60)
    mobLevels = 2,     -- guess: the tank's attackers are this many levels above you
    alt = 0.6,         -- guess: share of casts that follow a different heal (Litany of Light)
    binding = 0.25,    -- guess: share of Holy Binding's self-heal that isn't overhealing
    haste = 0.5,       -- guess: haste as a share of throughput with mana no limit
    gapChain = 20,     -- guess: gaps up to this long (sec) are a reset, not a drink
    gapRest = 60,      -- guess: gaps this long or longer mean you drink after every fight
    lag = 3,           -- sourced (the five-second rule): seconds of each gap still inside it
  },
  -- How long one full mana bar has to last, until the Combat tab has measured your own fights:
  --   fight  sec in combat per fight      gap   sec out of combat between fights
  --   pulls  fights one full bar covers   out5  share of combat past the five-second rule
  -- raid:    one boss pulled with a full bar, casting throughout; 180 s is the 3-minute window
  --          every profile prices mp5 on (mp5 = 36 x manaW). fight guess (SixtySim runs 1-3 min),
  --          gap/pulls sourced by definition (one pull), out5 guess.
  -- dungeon: 5-man pull, short reset, pull; a bar lasts about three pulls (all guess).
  -- solo:    questing: short fights, long gaps, a drink every other fight or so (all guess).
  -- Measured fight length and gap blend in by cal.b; pulls and out5 are never measured.
  enc = {
    raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.05 },
    dungeon = { fight = 40,  gap = 20, pulls = 3, out5 = 0.15 },
    solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.30 },
  },
  -- Which encounter: the measured context when solo/dungeon/raid are kept apart (/gm contexts
  -- on), else raid at 60 and solo below it, as PROFILES.frost.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  horizon = function(c)
    local P, cal = PROFILES.holypriest, c.cal
    local K = P.K
    local ctx = P.ctxFor(c.level, cal)
    local E = P.enc[ctx] or P.enc.solo
    local F, G = E.fight, E.gap
    if cal and (cal.fightLen or 0) > 0 then F = Mix(E.fight, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then G = Mix(E.gap, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    -- long gaps are drinks: the bar starts full every fight, so it only has to last one
    local chain = math.max(0, math.min(1, (K.gapRest - G) / (K.gapRest - K.gapChain)))
    local pulls = 1 + (E.pulls - 1) * chain
    local H = pulls * F + (pulls - 1) * G
    return H, { ctx = ctx, fight = F, gap = G, pulls = pulls, out5 = E.out5 }
  end,

  -- The healing base D, the spells' own part of it, and the shares used. Measured shares
  -- (Combat tab, effective healing per spell) blend in once they cover 30% of your healing.
  parts = function(c)
    local P = PROFILES.holypriest
    local K, L = P.K, c.level or 60
    local hp = math.max(c.heal or 0, 0)
    local hasGH = L >= 40
    local raw = {
      ["Greater Heal"] = hasGH and K.share["Greater Heal"] or 0,
      ["Heal"] = (L >= 16) and (hasGH and K.share["Heal"] or K.main) or 0,
      ["Lesser Heal"] = (L < 16) and K.main or 0,
      ["Flash Heal"] = (L >= 20) and K.share["Flash Heal"] or 0,
      ["Renew"] = (L >= 8) and K.share["Renew"] or 0,
      ["Prayer of Healing"] = (L >= 30) and K.share["Prayer of Healing"] or 0,
      ["Prayer of Mending"] = (L >= 40 and c.t("Prayer of Mending") > 0) and K.share["Prayer of Mending"] or 0,
    }
    -- Divine Fury: Heal and Greater Heal 0.1 sec faster per rank (3.0 -> 2.5), so more of them
    local slow = 3 / (3 - 0.1 * c.t("Divine Fury"))
    raw["Greater Heal"] = raw["Greater Heal"] * slow
    raw["Heal"] = raw["Heal"] * slow
    -- Improved Renew +5% a rank; Twin Disciplines +1% a rank on instants (Renew, Prayer of Mending)
    local twin = 1 + 0.01 * c.t("Twin Disciplines")
    raw["Renew"] = raw["Renew"] * (1 + 0.05 * c.t("Improved Renew")) * twin
    raw["Prayer of Mending"] = raw["Prayer of Mending"] * twin
    -- Holy Binding: Flash Heal on someone else heals you for 50% too (mostly overheal)
    raw["Flash Heal"] = raw["Flash Heal"] * (1 + 0.5 * K.binding * c.t("Holy Binding"))

    local cal = c.cal
    local meas = cal and cal.healShare
    if meas then
      local seen = 0
      for name in pairs(raw) do seen = seen + (meas[name] or 0) end
      if seen >= 0.3 then
        local tot = 0
        for _, v in pairs(raw) do tot = tot + v end
        for name, v in pairs(raw) do
          raw[name] = Mix(tot > 0 and v / tot or 0, (meas[name] or 0) / seen, cal.b or 0)
        end
      end
    end

    -- only spells with a rank at this level count; shares then add up to 1
    local use, tot = {}, 0
    for name, v in pairs(raw) do
      local idx
      for i, r in ipairs(P.RANKS[name]) do if L >= r[1] then idx = i end end
      if idx and v > 0 then use[name] = { v, idx }; tot = tot + v end
    end
    local inv, shares = 0, {}
    for name, e in pairs(use) do
      local r = P.RANKS[name][e[2]]
      local cf = r[3] * P.keep(name, e[2], L)
      local s = e[1] / tot
      shares[name] = s
      inv = inv + s * cf / (r[2] + cf * hp)
    end
    local D = (inv > 0) and math.max(1 / inv, 20) or math.max(hp + 100, 20)
    return D, math.max(D - hp, 0), shares
  end,
  healParts = function(c)
    local D, own = PROFILES.holypriest.parts(c)
    return D, own
  end,

  weights = function(c, manaW)
    local P = PROFILES.holypriest
    local K, L = P.K, c.level or 60
    local D, _, sh = P.parts(c)
    local p = D / 100
    local scales = (c.cal and c.cal.healScales) or 1
    local crit = math.max(c.crit or 0, 0)

    -- Crit: heals (Renew too, in Forever) crit for 150%, diluted by the crit you have; only the
    -- part on missing health counts. Inspiration: a non-periodic crit gives the target +25% armor
    -- for 15 sec; +1% crit raises the share of time the tank has it by n(1-q)^(n-1) points.
    local critPct = p * CritMul(0.5, crit) * K.critEff
    local insp = c.t("Inspiration")
    if insp > 0 then
      local q = math.min(crit, 95) / 100
      local up = 0.01 * K.inspN * (1 - q) ^ (K.inspN - 1)
      local mob = L + K.mobLevels
      local A = K.tankArmor * L
      local dr0, dr1 = ArmorDR(A, mob), ArmorDR(A * (1 + 0.25 * insp / 3), mob)
      local saved = 1 - (1 - dr1) / (1 - dr0)
      critPct = critPct + D * up * saved * K.tankShare * K.phys
    end

    -- Mana: manaW is healing power per point of mana. Cheaper heals make each point heal more:
    -- Improved Healing -5% a rank (Lesser Heal, Heal, Greater Heal, Prayer of Mending), Litany of
    -- Light refunds 5% a rank when the previous heal was a different one.
    local cheap = (sh["Greater Heal"] or 0) + (sh["Heal"] or 0) + (sh["Lesser Heal"] or 0) + (sh["Prayer of Mending"] or 0)
    local cost = 1 - 0.05 * c.t("Improved Healing") * cheap - 0.05 * c.t("Litany of Light") * K.alt
    local mana = manaW / math.max(cost, 0.5)
    -- Over the horizon H one full bar has to last: Intellect 15 mana once; mp5 H/5; Spirit
    -- 0.125 mana/sec a point, in combat only past the five-second rule (Meditation keeps
    -- 17/33/50% while casting), in the gaps once the rule runs out. Spirit Tap (Shadow,
    -- leveling builds) doubles Spirit after kills (measured uptime, else about 30%).
    local H, E = P.horizon(c)
    local med = 0.5 * math.min(c.t("Meditation") / 3, 1)
    local tap = 1 + Uptime(c, "Spirit Tap", 0.3) * c.t("Spirit Tap") / 5
    local inCombat = E.pulls * E.fight * (E.out5 + (1 - E.out5) * med) * tap
    local inGaps = (E.pulls - 1) * math.max(E.gap - K.lag, 0)
    local spiMana = 0.125 * (inCombat + inGaps)
    -- Intellect also gives crit (1% per 59.5 at 60); Mental Strength +2% Intellect a rank
    local intMul = 1 + 0.02 * c.t("Mental Strength")
    local critPerInt = critPct / ratingPer(CRIT_PER.PRIEST.int, L)
    -- haste: more heals per second, worth less the more mana limits you
    local hasteEff = K.haste * (1 - 0.5 * math.min(manaW / 0.03, 1))

    local w = {
      heal = scales,
      -- spell damage alone doesn't heal ("+X Spell Power" lines also carry heal, which counts)
      sp = 0, sp_Holy = 0, sp_Shadow = 0, sp_Fire = 0, sp_Nature = 0, sp_Frost = 0, sp_Arcane = 0,
      int = intMul * (15 * mana + critPerInt),
      -- Spiritual Guidance: +5% of Spirit as healing power a rank; 0.05 = shorter drinking
      spi = 0.05 * c.t("Spiritual Guidance") * scales + spiMana * mana + 0.05,
      mp5 = mana * H / 5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      haster = p * hasteEff / ratingPer(10, L),
      sta = 0.3, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, wanddps = 0,
      hitp = 0, hitr = 0, expp = 0, expr = 0, pierce = 0,
    }
    for k, v in pairs(w) do w[k] = v / D * 1000 end
    -- third value: for display/tests only (Weights() only reads x.model, absent here)
    return w, 1000, { enc = E.ctx, horizon = H, pulls = E.pulls, fight = E.fight, gap = E.gap,
      shares = sh, D = D, cost = cost }
  end,
}
