-- docs/profile-drafts/discipline.lua
-- DRAFT, not loaded by anything. The proposed PROFILES.discipline entry for UpgradeScout.lua,
-- written to drop in as is. Research and derivation: discipline.md, next to this file.
--
-- WHERE IT GOES
--   Next to PROFILES.holypriest (after PROFILES.healing), before
--   `for k, p in pairs(PROFILES) do p.key = k end`.
--   Names it uses, all already in scope there:
--     PROFILES, CalHook, CritMul, Mix, Uptime, ratingPer, CRIT_PER, ARMOR_W, ArmorDR.
--   It declares NO new top-level local (200-local ceiling, CLAUDE.md). Rank tables, assumptions
--   and helpers are fields of the entry. It does not call PROFILES.holypriest: Disc is its own model.
--
-- NO EARLY RETURN: weights() has one path; every priced talent is on it at every level, build
-- and encounter. encounter() and parts() return only at their end.
--
-- No shared helper changes. Changes needed outside PROFILES are listed at the bottom.

------------------------------------------------------------------------
-- Discipline Priest (healer). Same units as PROFILES.healing and the Holy draft: everything in
-- healing power, then scaled so 10 score = 1% more healing (shields count as healing).
-- One point of healing power raises total healing by
--     sum over spells of  share_i / (base_i / coef_i + healing power)
-- and D, the healing base, is 1 over that sum. What makes Disc different is that a big share of
-- its healing is Power Word: Shield, whose own base is 928 / 0.1 = 9280 healing power at 60:
-- shields hardly grow with gear, so each point of healing power is worth ~30% less in % than for
-- Holy (D ~2820 against ~1970). Crit is worth more (Divine Aegis, Renewed Hope, Inspiration),
-- and Spirit less (no Spiritual Guidance), than for Holy.
--
-- Mana is priced over how long one full bar has to last in the encounter (the Holy draft's
-- horizon, unchanged). Measured fight length and gap (Combat tab) are blended in by cal.b.
-- Spell data: Forever client 1.60.1.71139 (ForeverDB, 26 Nov 2026); Penance coefficient 0.19
-- per bolt (wowforeverbuilder / SixtySim); Power Word: Shield coefficient 0.1 (US forums,
-- unconfirmed in client data: discipline.md, open question 1).
------------------------------------------------------------------------
PROFILES.discipline = {
  name = "Discipline Priest", class = "PRIEST", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Holy_PowerWordShield",
  pctLabel = "healing", healing = true,
  defaultCaps = function() return { hit = 0, exp = 0 } end,
  -- 2 = Holy: every priest heal is Holy, so the sheet's Holy crit already includes Holy Specialization
  spSchool = 2, intCrit = 59.5,
  -- Proposed: TabCharacter shows this instead of its Healing Wave sentence (Holy draft, outside change 6)
  healNote = "Your healing takes different shares of your healing power: Greater Heal about 86%, Penance 19% on each of its 3 bolts, Renew 100% over 15 sec, but Power Word: Shield only 10% of it on a 928 absorb. The more of your healing is shields, the less each point of healing power adds in %.",

  -- { level learned, base (average heal or absorb), share of healing power }, highest rank at
  -- your level. Same heal ranks as the Holy draft (ForeverDB client data). Penance is per bolt
  -- (3 bolts): rank 1 is 126-134 depending on the source, 133 used.
  RANKS = {
    ["Lesser Heal"]        = { {1,51,0.429}, {4,94,0.571}, {10,163,0.714} },
    ["Heal"]               = { {16,270,0.857}, {22,375,0.857}, {28,523,0.857}, {34,651,0.857} },
    ["Greater Heal"]       = { {40,844,0.857}, {46,1099,0.857}, {52,1403,0.857}, {58,1782,0.857}, {60,1960,0.857} },
    ["Flash Heal"]         = { {20,194,0.429}, {26,249,0.429}, {32,312,0.429}, {38,383,0.429}, {44,507,0.429}, {50,644,0.429}, {56,825,0.429} },
    ["Renew"]              = { {8,45,1}, {14,75,1}, {20,125,1}, {26,160,1}, {32,205,1}, {38,270,1}, {44,370,1}, {50,510,1}, {56,670,1}, {60,830,1} },
    ["Prayer of Healing"]  = { {30,178,0.286}, {40,265,0.286}, {50,401,0.286}, {60,583,0.286} },
    ["Power Word: Shield"] = { {6,44,0.1}, {12,86,0.1}, {18,154,0.1}, {24,226,0.1}, {30,291,0.1}, {36,368,0.1}, {42,470,0.1}, {48,591,0.1}, {54,749,0.1}, {60,928,0.1} },
    ["Penance"]            = { {30,133,0.19}, {40,208,0.19}, {50,279,0.19}, {60,425,0.19} },
  },

  -- Assumptions (judgment calls unless marked). discipline.md section 6 explains each.
  K = {
    critEff = 0.6,     -- share of a crit's extra 50% that isn't overheal (same as the Holy draft)
    daEff = 0.8,       -- share of a Divine Aegis shield that gets used before its 12 sec run out
    phys = 0.9,        -- share of the tank's damage that armor reduces (Inspiration)
    tankArmor = 110,   -- tank armor per level (6600 at 60)
    haste = 0.5,       -- haste as a share of throughput when mana is no limit (Holy draft)
    -- mana spent per point of effective healing, relative (pre-talent costs / ForeverDB sizes,
    -- rough overheal): shields and Flash are expensive, Penance and Renew cheap. Only used to
    -- weight the mana talents by where the mana goes.
    mpe = { ["Power Word: Shield"] = 1.0, ["Penance"] = 0.75, ["Renew"] = 0.7, ["Greater Heal"] = 1.05,
      ["Heal"] = 0.9, ["Lesser Heal"] = 0.9, ["Flash Heal"] = 1.2, ["Prayer of Healing"] = 1.0 },

    -- Encounter defaults (future Cal.ENC rows; S = sourced, G = guess).
    --   fight, gap, pulls, out5: the Holy draft's mana horizon, unchanged (G; party from
    --     context-weights-plan.md, G). Measured fightLen and gap replace fight and gap.
    --   pws pen renew main flash poh: share of effective healing per spell for the reference
    --     31/20/0 build (G, from the ForeverDB / ConquestCapped priority lists: shield the tank,
    --     Penance on cooldown, Renew up, Greater Heal as filler, Flash for spikes). "main" is
    --     Greater Heal from 40, else Heal from 16, else Lesser Heal. Talents move them from there.
    --   tank: share of your healing on the one being hit (Inspiration)   ws: share of your
    --     direct heals that land on a target with Weakened Soul (Renewed Hope)
    --   n: direct heals (Penance bolts count) on the tank per 15 sec   mob: attacker levels above you
    --   sta, armorW: Stamina weight, and armor as a share of ARMOR_W (G)
    enc = {
      raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.05,
                  pws = 0.20, pen = 0.14, renew = 0.12, main = 0.42, flash = 0.08, poh = 0.04,
                  tank = 0.85, ws = 0.85, n = 7, mob = 3, sta = 0.3, armorW = 0.5 },
      dungeon = { fight = 40,  gap = 20, pulls = 3, out5 = 0.15,
                  pws = 0.22, pen = 0.16, renew = 0.18, main = 0.30, flash = 0.08, poh = 0.06,
                  tank = 0.65, ws = 0.70, n = 6, mob = 2, sta = 0.3, armorW = 0.5 },
      -- grouped outdoors, someone else tanks: low damage, shields and Renew on whoever is hit
      party   = { fight = 20,  gap = 10, pulls = 3, out5 = 0.25,
                  pws = 0.30, pen = 0.10, renew = 0.25, main = 0.15, flash = 0.15, poh = 0.05,
                  tank = 0.25, ws = 0.40, n = 3, mob = 1, sta = 0.3, armorW = 0.5 },
      -- questing alone: you are the one being hit, the shield is most of your healing
      solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.30,
                  pws = 0.45, pen = 0.10, renew = 0.25, main = 0.05, flash = 0.15, poh = 0,
                  tank = 1.0, ws = 0.90, n = 4, mob = 0, sta = 0.5, armorW = 1, self = true },
    },
    defaultCtx = "dungeon",   -- no data and no /us gear choice: Disc is mostly 5-man tank healing
    gapChain = 20, gapRest = 60, lag = 3,   -- as the Holy draft
  },

  -- The encounter you gear for, with measured fight length and gap blended in.
  encounter = function(c)
    local K, cal = PROFILES.discipline.K, c.cal
    local ctx = (cal and cal.ctx) or c.ctx
    if not ctx then
      local pick, auto = nil, true
      if CalHook.Ctx then pick, auto = CalHook.Ctx("discipline") end
      ctx = (pick and not auto) and pick or K.defaultCtx
    end
    if not K.enc[ctx] then ctx = K.defaultCtx end
    local d = K.enc[ctx]
    local E = { ctx = ctx, measured = false }
    for k, v in pairs(d) do E[k] = v end
    local b = (cal and cal.b) or 0
    if cal and (cal.fightLen or 0) > 5 then
      E.fight = Mix(d.fight, math.max(8, math.min(600, cal.fightLen)), b)
      E.measured = true
    end
    if cal and cal.gap then E.gap = Mix(d.gap, math.max(0, math.min(180, cal.gap)), b) end
    -- long gaps are drinks: the bar starts full every fight, so it only has to last one
    local chain = math.max(0, math.min(1, (K.gapRest - E.gap) / (K.gapRest - K.gapChain)))
    E.pulls = 1 + (d.pulls - 1) * chain
    E.H = E.pulls * E.fight + (E.pulls - 1) * E.gap
    return E
  end,

  -- D, the part of it that is the spells' own base, and the shares used.
  parts = function(c, E)
    local P = PROFILES.discipline
    local L, t = c.level or 60, c.t
    E = E or P.encounter(c)
    local hp = math.max(c.heal or 0, 0)
    -- talents scale each share relative to the reference 31/20/0 ranks the table describes
    local td = (1 + 0.01 * t("Twin Disciplines")) / 1.05          -- shield, Renew, Penance
    -- Renewed Hope cuts 1 sec of Weakened Soul per rank per heal: more shields on the tank
    -- (half the openings taken, the other half you don't need the shield)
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

    -- What you actually heal with (Combat tab, effective healing per spell), once there is
    -- enough of it. Divine Aegis is a by-product of crits, so it isn't a share here. If the
    -- game's meter shows no Power Word: Shield at all, it is taken to leave absorbs out
    -- (unverified, discipline.md 4.6): the model's shield share is kept and only the split of
    -- the rest is measured.
    local cal = c.cal
    local meas = cal and cal.healShare
    if meas then
      local seen, sum = 0, 0
      for name, v in pairs(raw) do seen = seen + (meas[name] or 0); sum = sum + v end
      if seen >= 0.3 and sum > 0 then
        local pws = "Power Word: Shield"
        local keep = ((meas[pws] or 0) > 0) and 0 or raw[pws] / sum
        for name, v in pairs(raw) do
          local m
          if name == pws and keep > 0 then m = keep
          else m = (1 - keep) * (meas[name] or 0) / seen end
          raw[name] = Mix(v / sum, m, cal.b or 0)
        end
      end
    end

    -- only spells with a rank at this level count, then the shares add up to 1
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
    -- 15% of the crit (1.5 x 15% = 22.5% of the heal at 3/3, daEff of it used). Renew crits for
    -- +50% only (periodic: no shield, no Inspiration). The shield can't crit. Renewed Hope adds
    -- 2% crit per rank to Flash, Lesser Heal, Heal, Greater Heal and Penance on a target with
    -- Weakened Soul, which dilutes what one more 1% adds (CritMul).
    local crit = math.max(c.crit or 0, 0)
    local rh = 2 * t("Renewed Hope") * E.ws
    local bD = 0.5 * K.critEff + 0.075 * t("Divine Aegis") * K.daEff
    local bR = 0.5 * K.critEff
    local rhS = s("Greater Heal") + s("Heal") + s("Lesser Heal") + s("Flash Heal") + s("Penance")
    local direct = rhS + s("Prayer of Healing")
    local critPct = p * (rhS * CritMul(bD, crit + rh) + s("Prayer of Healing") * CritMul(bD, crit)
      + s("Renew") * CritMul(bR, crit))
    -- Inspiration: a non-periodic crit gives the target +25% armor (3/3) for 15 sec. +1% crit
    -- raises the share of time the tank has it by n(1-q)^(n-1) points. Damage not taken is
    -- healing not needed. Solo the "tank" is you, in cloth.
    local insp = t("Inspiration")
    if insp > 0 and E.tank > 0 then
      local q = math.min(crit + rh, 95) / 100
      local up = 0.01 * E.n * (1 - q) ^ (E.n - 1)
      local A = E.self and math.max(c.armor or 0, 25 * L) or K.tankArmor * L
      local mob = L + E.mob
      local dr0, dr1 = ArmorDR(A, mob), ArmorDR(A * (1 + 0.25 * insp / 3), mob)
      critPct = critPct + D * up * (1 - (1 - dr1) / (1 - dr0)) * E.tank * K.phys * direct
    end

    -- Mana. manaW is healing power per point of mana (DB.manaCare or measured), as in every
    -- profile. Cheaper spells make each point heal more: Soul Warding -15% and Mental Agility
    -- -10% on the shield, Mental Agility on Renew, Improved Healing -15% on Greater Heal, Heal,
    -- Lesser Heal and Penance; weighted by where the mana goes (K.mpe).
    local save = {
      ["Power Word: Shield"] = 1 - (1 - 0.15 * t("Soul Warding")) * (1 - 0.1 * t("Mental Agility") / 3),
      ["Renew"] = 0.1 * t("Mental Agility") / 3,
      ["Greater Heal"] = 0.05 * t("Improved Healing"), ["Heal"] = 0.05 * t("Improved Healing"),
      ["Lesser Heal"] = 0.05 * t("Improved Healing"), ["Penance"] = 0.05 * t("Improved Healing"),
    }
    local mt, ms = 0, 0
    for name, v in pairs(sh) do mt = mt + v * (K.mpe[name] or 1) end
    for name, v in pairs(sh) do ms = ms + v * (K.mpe[name] or 1) / math.max(mt, 1e-9) * (save[name] or 0) end
    local cost = 1 - ms
    local mana = manaW / math.max(cost, 0.5)

    -- Over the horizon H (one full bar): Intellect 15 mana once; mp5 H / 5; Spirit 0.125 mana
    -- per second per point, full past the five-second rule (out5) and in the gaps, Meditation
    -- 17/33/50% of it while casting, Spirit Tap (leveling builds) doubling it after kills.
    -- Divine Spirit is a flat +Spirit buff: it changes your totals, not what a point is worth.
    local H = E.H
    local med = 0.5 * math.min(t("Meditation") / 3, 1)
    local tap = 1 + Uptime(c, "Spirit Tap", 0.3) * t("Spirit Tap") / 5
    local inCombat = E.pulls * E.fight * (E.out5 + (1 - E.out5) * med) * tap
    local inGaps = (E.pulls - 1) * math.max(E.gap - K.lag, 0)
    local spiMana = 0.125 * (inCombat + inGaps)
    local intMul = 1 + 0.02 * t("Mental Strength")
    -- Haste speeds the cast-time heals fully and the instants only through the global cooldown
    local castS = s("Greater Heal") + s("Heal") + s("Lesser Heal") + s("Flash Heal") + s("Prayer of Healing")
    local hasteEff = K.haste * (castS + 0.3 * (1 - castS)) * (1 - 0.5 * math.min(manaW / 0.03, 1))

    local w = {
      heal = scales,
      -- spell damage alone doesn't heal ("+X Spell Power" lines also carry heal, which counts)
      sp = 0, sp_Holy = 0, sp_Shadow = 0, sp_Fire = 0, sp_Nature = 0, sp_Frost = 0, sp_Arcane = 0,
      int = intMul * (15 * mana + critPct / ratingPer(CRIT_PER.PRIEST.int, L)),
      -- Spiritual Guidance only for Holy-deep hybrids (26/25); 0.05 = shorter drinking, as every profile
      spi = 0.05 * t("Spiritual Guidance") * scales + spiMana * mana + 0.05,
      mp5 = mana * H / 5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      haster = p * hasteEff / ratingPer(10, L),
      sta = E.sta, armor = ARMOR_W * E.armorW,
      str = 0, agi = 0, ap = 0, wdps = 0, wanddps = 0,
      hitp = 0, hitr = 0, expp = 0, expr = 0, pierce = 0,
    }
    -- same scale as PROFILES.healing: 10 score = 1% more healing
    for k, v in pairs(w) do w[k] = v / D * 1000 end
    -- third value: diagnostics only (Weights reads x.model / x.spell, which stay nil)
    return w, 1000, { enc = E, horizon = H, shares = sh, D = D, cost = cost, critPct = critPct }
  end,
}

------------------------------------------------------------------------
-- CHANGES NEEDED OUTSIDE PROFILES (not part of the block above)
------------------------------------------------------------------------
--
-- 1) ORDER: the Holy draft's line already appends "discipline", "holypriest", "shadow".
--
-- 2) AUTO (ActiveProfile do-block):  PRIEST = { "discipline", "holypriest", "shadow" },
--    ForeverDB armory, level 60 Disc splits: 31/20/0 46%, 33/18/0 12%, 32/19/0 7.1%,
--    26/25/0 5.9%, 31/19/0 3.5%. All of them have most points in tree 1 -> "discipline".
--    The 0-point fallback is the open decision in the Holy draft (Holy vs Shadow); Disc isn't
--    a candidate for it (a priest under 10 has no shield talents to describe).
--
-- 3) TREES.PRIEST: REQUIRED, use the Holy draft's list (holypriest.lua item 3) unchanged.
--    Its 18 Discipline names match the client list on ForeverDB (build 71139) exactly.
--
-- 4) CalHook.Ctx: the Holy draft's one-liner. This entry reads it the same way and works without it.
--
-- 5) TALENT_CHECKS.PRIEST: merge these with the Holy and Shadow drafts' rows (the Holy list
--    already has Meditation, Mental Strength, Twin Disciplines, Improved Healing, Improved
--    Renew, Inspiration, Divine Fury). Texts from ForeverDB's client tooltips:
--      { "Improved Power Word: Shield", "Power Word: Shield by (%d+)%%", 20 },
--      { "Mental Agility", "instant cast spells by (%d+)%%", 10 },
--      { "Soul Warding", "mana cost by (%d+)%%", 15 },
--      { "Renewed Hope", "gain (%d+)%% increased critical", 10 },
--      { "Divine Aegis", "absorbing (%d+)%%", 15 },
--
-- 6) INFO.discipline (REQUIRED: the Talents and Math tabs throw without it):
--      discipline = {
--        talents = {
--          { "Improved Power Word: Shield", 3, "+20% shield absorb: more of your healing is shield, which takes only 10% of your healing power, so each point of healing power adds a little less in %" },
--          { "Penance", 1, "three bolts with 19% of your healing power each, on a 12 sec cooldown: a big, cheap part of your healing from level 30" },
--          { "Renewed Hope", 5, "+10% crit on heals cast on a target with Weakened Soul (most of your tank heals) and a shield sooner: more shields, and the extra crit lowers what more crit adds" },
--          { "Divine Aegis", 3, "a crit heal also leaves a shield of 15% of it: crit is worth about half as much again" },
--          { "Inspiration", 3, "crit heals give the target +25% armor: crit worth more while you heal a tank" },
--          { "Meditation", 3, "half your Spirit regeneration keeps running while you cast: Spirit is worth much more with it" },
--          { "Mental Strength", 5, "+10% Intellect" },
--          { "Soul Warding", 1, "Power Word: Shield 15% cheaper with no cooldown" },
--          { "Mental Agility", 3, "-10% mana on instants (shield, Renew)" },
--          { "Improved Healing", 3, "-15% mana on Greater Heal, Heal and Penance" },
--          { "Twin Disciplines", 5, "+5% to the shield, Renew and Penance; multiplies, so it barely changes what stats are worth" },
--          { "Divine Fury", 5, "faster Greater Heal: it becomes a bigger share of your healing" },
--          { "Inner Focus", 1, "one free spell every 3 min; not priced (it doesn't change what a point of a stat is worth)" },
--          { "Power Infusion", 1, "+20% for 15 sec; multiplies everything, not priced" },
--        },
--        notes = {
--          "Chosen automatically with most points in Discipline (or /us profile discipline).",
--          "Score = healing, shields included. 10 score = 1% more healing. Heals never miss, so hit and expertise score 0.",
--          "Your shield is a big part of your healing but takes only 10% of your healing power, so a point of healing power is worth less in % than for a Holy priest (about +28 healing per 1% at 60, Holy about +20).",
--          "Crit pays three ways: +50% on the heal, a Divine Aegis shield of 15% of it, and Inspiration armor on the tank. Renew can crit too, for the 50% only.",
--          "Mana weights are priced over how long one mana bar lasts in your fights: a raid boss, a few dungeon pulls with short resets, or questing. With no Combat tab data it assumes dungeon healing.",
--          "Intellect is above Spirit for Discipline (no Spiritual Guidance); mp5 is the best mana stat per point.",
--          "Once the Combat tab has 5 minutes of your healing, your own spell mix replaces the assumed one. If the game's meter shows no shields, the assumed shield share is kept.",
--          "Not modeled: overhealing per spell (one assumed rate), downranking, Power Infusion, Inner Focus, Holy Nova.",
--        },
--      },
--
-- 7) Cal WATCH: discipline = { { "player", "Spirit Tap" } }  (leveling builds; Uptime() reads it)
--
-- 8) Optional: Sets SET_HINT.discipline = { "heal", "disc", "shield" }.
--
-- 9) Recommended, Cal section (HealType): it takes the first Enum.DamageMeterType key containing
--    "heal" in pairs() order, which can be HealingDone or Hps. Prefer M.HealingDone explicitly.
--    Then check in game whether HealingDone already carries Power Word: Shield / Divine Aegis
--    (retail stores HealingDone as "healing and absorbs"); if it doesn't, read M.Absorbs too
--    and add it into s.heal. parts() above works either way.
