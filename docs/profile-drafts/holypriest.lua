-- docs/profile-drafts/holypriest.lua
-- DRAFT, not loaded by anything. The proposed PROFILES.holypriest entry for UpgradeScout.lua,
-- written to drop in as is. The research and derivation are in holypriest.md, next to this file.
--
-- WHERE IT GOES
--   Right after PROFILES.healing (UpgradeScout.lua, ~line 1134), before
--   `for k, p in pairs(PROFILES) do p.key = k end` (~line 1328).
--   It only uses names that are already in scope there:
--     PROFILES, CalHook, CritMul, Mix, Uptime, ratingPer, CRIT_PER, ARMOR_W, ArmorDR.
--   It declares NO new top-level local (the 200-local ceiling, see CLAUDE.md): the rank
--   tables, the assumptions and the spell-mix helper are all fields of the entry itself.
--   HealParts (the shaman helper) is not touched or reused. It covers one spell (Healing
--   Wave) and folds multipliers into the base. This entry has its own multi-spell
--   version, `parts`, which a later generalisation could share (holypriest.md, section 7).
--
-- NO EARLY RETURN: weights() has one path, and every talent is priced on it, whatever the
-- build, level or encounter. parts() returns only at its end.
--
-- Changes needed OUTSIDE PROFILES are listed at the bottom of this file. This file holds
-- the canonical TREES.PRIEST list (all 52 talents, in tree order), which the Shadow and
-- Discipline drafts rely on.

------------------------------------------------------------------------
-- Holy Priest (healer). Like PROFILES.healing, everything is in "healing power" units and
-- then scaled so that 10 score = 1% more healing. A priest heals with several spells, and
-- each takes a different share of healing power (its coefficient), so one point of healing
-- power raises total healing by
--     sum over spells of  share_i / (base_i / coef_i + healing power)
-- and D, the healing base, is 1 over that sum. With one spell this is exactly HealParts'
-- "base / share + healing power". Talents that multiply a single spell (Improved Renew,
-- Twin Disciplines) only move that spell's share. Talents that multiply every heal
-- (Spiritual Healing) cancel out of the %.
--
-- Mana is priced over the stretch one full bar has to last, not over a fixed fight length.
-- That stretch is a boss fight in a raid, and a few pulls with short gaps between them in a
-- dungeon or out questing. Your measured average fight length and the time between fights
-- (Combat tab, c.cal.fightLen / c.cal.gap) replace the defaults when there is data.
-- Spell data: Forever client, build 1.60.1.71139 (ForeverDB, 26 Nov 2026).
------------------------------------------------------------------------
PROFILES.holypriest = {
  name = "Holy Priest", class = "PRIEST", tree = 2, unit = "spell power",
  weapons = "caster", icon = "Spell_Holy_HolyBolt",
  pctLabel = "healing", healing = true,
  defaultCaps = function() return { hit = 0, exp = 0 } end,
  -- 2 = Holy: every priest heal is Holy, so the sheet's Holy crit already includes
  -- Holy Specialization (+1% per rank). That is why the talent is not added again below.
  spSchool = 2, intCrit = 59.5,
  -- Proposed: TabCharacter shows this instead of its Healing Wave sentence (see the bottom)
  healNote = "Your heals take different shares of your healing power: Heal and Greater Heal about 86% (a 3 second cast / 3.5), Flash Heal and Prayer of Mending 43%, Renew 100% over its 15 sec, Prayer of Healing 29% on each target. The bigger a spell's own base, the less each extra point of healing power adds in %.",

  -- { level learned, average base heal, share of healing power }, highest rank you can have
  -- at your level. Renew's 1.0 is 0.2 on each of its 5 ticks. Prayer of Healing rank 5
  -- (649) also shows level 60 but comes from a book, so the trainer's rank 4 is used.
  RANKS = {
    ["Lesser Heal"]       = { {1,51,0.429}, {4,94,0.571}, {10,163,0.714} },
    ["Heal"]              = { {16,270,0.857}, {22,375,0.857}, {28,523,0.857}, {34,651,0.857} },
    ["Greater Heal"]      = { {40,844,0.857}, {46,1099,0.857}, {52,1403,0.857}, {58,1782,0.857}, {60,1960,0.857} },
    ["Flash Heal"]        = { {20,194,0.429}, {26,249,0.429}, {32,312,0.429}, {38,383,0.429}, {44,507,0.429}, {50,644,0.429}, {56,825,0.429} },
    ["Renew"]             = { {8,45,1}, {14,75,1}, {20,125,1}, {26,160,1}, {32,205,1}, {38,270,1}, {44,370,1}, {50,510,1}, {56,670,1}, {60,830,1} },
    ["Prayer of Healing"] = { {30,178,0.286}, {40,265,0.286}, {50,401,0.286}, {60,583,0.286} },
    ["Prayer of Mending"] = { {40,172,0.429}, {50,298,0.429}, {60,413,0.429} },
  },

  -- Assumptions: judgment calls, none of them published. holypriest.md explains each one.
  K = {
    -- share of your healing from each spell, before talents (tank and party healing, from the
    -- ForeverDB and Forever Hub priority lists). "Main" is the slow big heal: from 40,
    -- Greater Heal 0.30 + Heal 0.15; before that, Heal (16+) or Lesser Heal takes all 0.45.
    share = { ["Greater Heal"] = 0.30, ["Heal"] = 0.15, ["Flash Heal"] = 0.15, ["Renew"] = 0.20,
      ["Prayer of Mending"] = 0.12, ["Prayer of Healing"] = 0.08 },
    main = 0.45,
    critEff = 0.6,     -- share of a crit's extra 50% that lands on missing health (not overhealing)
    inspN = 4,         -- direct heals you land on the tank in each 15 sec window (Inspiration)
    tankShare = 0.6,   -- share of your healing that goes to the tank
    phys = 0.9,        -- share of the tank's damage taken that is physical (armor applies)
    tankArmor = 110,   -- tank armor per level (6600 at 60), for what +25% armor saves
    mobLevels = 2,     -- the tank's attackers are this many levels above you (as TANK.mobLevels)
    alt = 0.6,         -- share of casts that follow a different heal (the Litany of Light refund)
    binding = 0.25,    -- share of Holy Binding's self-heal that isn't overhealing
    haste = 0.5,       -- haste as a share of throughput when mana is no limit (reactive healing overheals)

    -- Encounter patterns, for how long one full mana bar has to last. Measured fight length
    -- and gap replace `fight` and `gap`; `pulls` and `out5` are never measured.
    --   fight: seconds in combat per fight     gap: seconds out of combat between fights
    --   pulls: fights one full bar must cover (you drink after them)
    --   out5:  share of combat time past the five-second rule (full Spirit regen)
    enc = {
      -- one raid boss: full bar at the pull, casting all the time. 180 s = the 3-minute
      -- window every other profile prices mp5 on (mp5 = 36 x manaW).
      raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.05 },
      -- a 5-man: pull, short reset, pull; a full bar lasts about three pulls, then you drink
      dungeon = { fight = 40,  gap = 20, pulls = 3, out5 = 0.15 },
      -- questing: short fights, long gaps, drink every other fight or so
      solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.30 },
    },
    -- With no measurements and no /us gear choice: dungeon healing (raids open on 9 Dec 2026,
    -- and a Holy priest solo-questing is not healing, so it is not what this profile is for)
    defaultCtx = "dungeon",
    gapChain = 20,     -- gaps up to this long (sec) are a reset, not a drink: pulls chain fully
    gapRest = 60,      -- gaps this long or longer mean you drink after every fight (pulls = 1)
    lag = 3,           -- seconds of each gap still inside the five-second rule
  },

  -- The healing base D, the part of it that is the spells' own base, and the shares used.
  -- Measured shares (Combat tab, per spell, effective healing) replace the model's
  -- shares as data comes in, the way the damage profiles blend the spell share.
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
    -- Divine Fury: Heal and Greater Heal 0.1 sec faster per rank (3.0 -> 2.5 sec), so more of them
    local slow = 3 / (3 - 0.1 * c.t("Divine Fury"))
    raw["Greater Heal"] = raw["Greater Heal"] * slow
    raw["Heal"] = raw["Heal"] * slow
    -- Improved Renew +5% per rank; Twin Disciplines +1% per rank to instants (Renew, Prayer of Mending)
    local twin = 1 + 0.01 * c.t("Twin Disciplines")
    raw["Renew"] = raw["Renew"] * (1 + 0.05 * c.t("Improved Renew")) * twin
    raw["Prayer of Mending"] = raw["Prayer of Mending"] * twin
    -- Holy Binding: Flash Heal on someone else also heals you for 50% (mostly overheal)
    raw["Flash Heal"] = raw["Flash Heal"] * (1 + 0.5 * K.binding * c.t("Holy Binding"))

    -- What you actually cast, once there is enough of it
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

    -- Only spells with a rank at this level count, then shares add up to 1
    local sh, tot = {}, 0
    for name, v in pairs(raw) do
      local base, coef
      for _, r in ipairs(P.RANKS[name]) do if L >= r[1] then base, coef = r[2], r[3] end end
      if base and v > 0 then sh[name] = { v, base / coef }; tot = tot + v end
    end
    local inv, shares = 0, {}
    for name, e in pairs(sh) do
      local s = e[1] / tot
      shares[name] = s
      inv = inv + s / (e[2] + hp)
    end
    local D = (inv > 0) and math.max(1 / inv, 20) or math.max(hp + 100, 20)
    return D, math.max(D - hp, 0), shares
  end,

  -- How long one full mana bar has to last, for the context you gear for.
  -- Returns the horizon in seconds and its parts, for weights() and for display/tests.
  horizon = function(c)
    local K = PROFILES.holypriest.K
    local cal = c.cal
    -- the context: measured data says which; else your /us gear choice (CalHook.Ctx, see the
    -- bottom); else dungeon. GearCtx's own fallback ("solo" when nothing is measured) is not
    -- used: that is a guess, and for a healing profile dungeon is the better one.
    local ctx = cal and cal.ctx
    if not ctx then
      local pick, auto = nil, true
      if CalHook.Ctx then pick, auto = CalHook.Ctx("holypriest") end
      ctx = (pick and not auto) and pick or K.defaultCtx
    end
    local E = K.enc[ctx] or K.enc[K.defaultCtx]
    local F = (cal and (cal.fightLen or 0) > 5) and cal.fightLen or E.fight
    local G = (cal and cal.gap) or E.gap
    -- long gaps are drinks: the bar starts full every fight, so it only has to last one
    local chain = math.max(0, math.min(1, (K.gapRest - G) / (K.gapRest - K.gapChain)))
    local pulls = 1 + (E.pulls - 1) * chain
    local H = pulls * F + (pulls - 1) * G
    return H, { ctx = ctx, fight = F, gap = G, pulls = pulls, out5 = E.out5,
      measured = (cal and (cal.fightLen or 0) > 5) and true or false }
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
    -- healing that doesn't grow with your gear makes healing power worth less (measured)
    local scales = (c.cal and c.cal.healScales) or 1
    local crit = math.max(c.crit or 0, 0)

    -- Crit: heals crit for 150% (Renew too, in Forever), diluted by the crit you have, and
    -- only the part that lands on missing health counts.
    local critPct = p * CritMul(0.5, crit) * K.critEff
    -- Inspiration: a non-periodic crit gives the target +25% armor (8/16/25% by rank) for
    -- 15 sec. +1% crit raises the share of time the tank has it by n(1-q)^(n-1) points
    -- (n direct heals per window). Damage the tank doesn't take is healing you don't need.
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

    -- Mana. manaW is what one point of mana is worth in healing power (DB.manaCare or
    -- measured), as in every profile. Cheaper heals make each point of mana heal more:
    -- Improved Healing -5% per rank on Lesser Heal, Heal, Greater Heal and Prayer of Mending;
    -- Litany of Light refunds 5% of the base cost per rank when the previous heal differs.
    local cheap = (sh["Greater Heal"] or 0) + (sh["Heal"] or 0) + (sh["Lesser Heal"] or 0) + (sh["Prayer of Mending"] or 0)
    local cost = 1 - 0.05 * c.t("Improved Healing") * cheap - 0.05 * c.t("Litany of Light") * K.alt
    local mana = manaW / math.max(cost, 0.5)

    -- What each stat adds to one full bar's worth of mana, over the horizon H:
    --   Intellect: 15 mana, once (the pool).
    --   mp5: H / 5 mana (it ticks in and out of combat).
    --   Spirit: 12.5 + Spirit/4 mana every 2 sec, so 0.125 mana per second per point. In
    --     combat it is full only past the five-second rule (out5); Meditation keeps
    --     17/33/50% of it while you cast. In the gaps it is full after the rule runs out.
    --     Spirit Tap (Shadow, leveling builds) doubles Spirit after kills; its uptime is
    --     measured where the Combat tab watches it, else about 30%.
    local H, E = P.horizon(c)
    local med = 0.5 * math.min(c.t("Meditation") / 3, 1)
    local tap = 1 + Uptime(c, "Spirit Tap", 0.3) * c.t("Spirit Tap") / 5
    local inCombat = E.pulls * E.fight * (E.out5 + (1 - E.out5) * med) * tap
    local inGaps = (E.pulls - 1) * math.max(E.gap - K.lag, 0)
    local spiMana = 0.125 * (inCombat + inGaps)
    local mp5 = mana * H / 5
    -- Intellect also gives crit: 1% per 59.5 at 60 (fewer at lower levels); Mental Strength +2% Intellect per rank
    local intMul = 1 + 0.02 * c.t("Mental Strength")
    local critPerInt = critPct / ratingPer(CRIT_PER.PRIEST.int, L)
    -- Haste: more heals per second, worth less the more mana limits you
    local hasteEff = K.haste * (1 - 0.5 * math.min(manaW / 0.03, 1))

    local w = {
      heal = scales,
      -- spell damage alone doesn't heal ("+X Spell Power" lines also carry heal, which counts)
      sp = 0, sp_Holy = 0, sp_Shadow = 0, sp_Fire = 0, sp_Nature = 0, sp_Frost = 0, sp_Arcane = 0,
      int = intMul * (15 * mana + critPerInt),
      -- Spiritual Guidance: +5% of your Spirit as healing power per rank (25% at 5/5). The Human
      -- Spirit's +10% is applied afterwards by Weights(), and it covers this part as well.
      -- The 0.05 is shorter drinking after the bar runs out, the constant every profile uses.
      spi = 0.05 * c.t("Spiritual Guidance") * scales + spiMana * mana + 0.05,
      mp5 = mp5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      haster = p * hasteEff / ratingPer(10, L),
      sta = 0.3, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, wanddps = 0,
      hitp = 0, hitr = 0, expp = 0, expr = 0, pierce = 0,
    }
    -- same scale as PROFILES.healing: 10 score = 1% more healing
    for k, v in pairs(w) do w[k] = v / D * 1000 end
    -- third value: diagnostics only (Weights reads x.model / x.spell, which stay nil)
    return w, 1000, { horizon = H, enc = E, shares = sh, D = D }
  end,
}

------------------------------------------------------------------------
-- CHANGES NEEDED OUTSIDE PROFILES (not part of the block above)
------------------------------------------------------------------------
--
-- 1) ORDER (UpgradeScout.lua ~line 1329). Append the three priest profiles. ClassProfiles()
--    filters by class, so the position only affects `/us profile` listings:
--      local ORDER = { "enhancement", "enhtank", "healing", "protection", "elemental", "feral",
--        "affliction", "destruction", "combat", "beastmastery", "fire", "discipline", "holypriest", "shadow" }
--
-- 2) AUTO (inside the ActiveProfile do-block, ~line 1347). Forever's tree order, from the
--    client (ForeverDB talent calculator, build 1.60.1.71139): 1 Discipline, 2 Holy, 3 Shadow.
--      PRIEST  = { "discipline", "holypriest", "shadow" },
--    Ties go to the lower tree (the loop uses >), so the 21/30/0 "Holy dungeon hybrid" is
--    Holy, and 31/20/0 or the 34/17/0 Holy PvP build is Discipline.
--    OPEN DECISION (the user's): with 0 talent points (levels 1-9) the fallback picks tree 2
--    (Holy). The Shadow draft proposes tree 3 instead:
--      best = (class == "SHAMAN" and 2) or (class == "WARLOCK" and 1) or (class == "HUNTER" and 1)
--        or (class == "PRIEST" and 3) or 2
--    holypriest.md, section 8, gives the case both ways. This draft works either way.
--
-- 3) TREES.PRIEST (inside the TreePoints do-block, ~line 497). REQUIRED: without it
--    TreePoints("PRIEST") returns {0,0,0} and every priest gets the 0-point fallback.
--    This is the canonical list for all three priest drafts; add it once. All 52 names, in
--    tree and talent order, exactly as the Forever client names them (ForeverDB talent
--    calculator, build 1.60.1.71139: Discipline 18, Holy 17, Shadow 17). The index of each
--    inner list is the AUTO index above.
--      PRIEST = {
--        { "Power in Light","Wand Specialization","Twin Disciplines","Silent Resolve","Holy Precision","Mental Strength","Martyrdom","Mental Agility","Inner Focus","Improved Power Word: Shield","Meditation","Improved Inner Fire","Improved Mana Burn","Soul Warding","Penance","Renewed Hope","Divine Aegis","Power Infusion" },
--        { "Twilight Focus","Improved Renew","Holy Specialization","Spell Warding","Divine Fury","Holy Nova","Blessed Recovery","Inspiration","Holy Reach","Improved Healing","Searing Light","Holy Binding","Litany of Light","Spirit of Redemption","Spiritual Guidance","Spiritual Healing","Prayer of Mending" },
--        { "Shadow Focus","Blackout","Spirit Tap","Improved Mind Blast","Improved Shadow Word: Pain","Shadow Reach","Improved Psychic Scream","Mind Flay","Improved Mind Flay","Dark Inspiration","Vampiric Embrace","Shadow Weaving","Silence","Devouring Contagion","Early Demise","Darkness","Shadowform" },
--      },
--    (TreePoints only sums ranks by name, so the order inside a tree does not matter to it;
--    the order is kept as the client's for readability.)
--
-- 4) CalHook.Ctx (Cal section, next to CalHook.For at ~line 4171). Lets a profile know which
--    context you gear for when nothing is measured yet. One line, no new local:
--      CalHook.Ctx = function(key) return Cal.GearCtx(key) end
--    Without it the profile still works: measured data carries its own ctx, and with no data
--    it falls back to K.defaultCtx (dungeon).
--
-- 5) TALENT_CHECKS.PRIEST (inside the CheckTalents do-block, ~line 339). Optional but
--    recommended: the talent values the math above relies on, at max rank, as the live
--    tooltip states them. Merge with the Shadow draft's list (it adds the Shadow talents):
--      PRIEST = {
--        { "Spiritual Guidance", "healing by up to (%d+)%%", 25 },
--        { "Spiritual Healing", "spells by (%d+)%%", 10 },
--        { "Meditation", "Allows (%d+)%%", 50 },
--        { "Improved Healing", "spells by (%d+)%%", 15 },
--        { "Litany of Light", "equal to (%d+)%%", 10 },
--        { "Inspiration", "Armor by (%d+)%%", 25 },
--        { "Improved Renew", "Renew spell by (%d+)%%", 15 },
--        { "Twin Disciplines", "instant cast spells by (%d+)%%", 5 },
--        { "Mental Strength", "Intellect by (%d+)%%", 10 },
--        { "Holy Binding", "healed for (%d+)%%", 50 },
--        { "Divine Fury", "by ([%d%.]+) sec", 0.5 },   -- TalentValue() would also need a "sec" case for it
--      },
--
-- 6) TabCharacter (~line 3336) hard-codes the Healing Wave sentence for every healer. Proposed:
--      t[#t + 1] = GRAY .. (prof.healNote or "Healing Wave takes about 86% ...") .. "|r"
--
-- 7) Optional: Sets SET_HINT (~line 1401) gets  holypriest = { "heal", "holy" }.  Without it the
--    name words "holy" and "priest" already match a set called "Holy" or "Priest heal".
--
-- 8) Optional: Cal WATCH (~line 3651) gets  holypriest = { { "player", "Spirit Tap" } }  so a
--    Holy leveling build that took Spirit Tap has its uptime measured (Uptime() above reads it).
