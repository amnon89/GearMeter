-- docs/profile-drafts/holypaladin.lua
-- LANDED in GearMeter.lua (#225); this draft is kept as the record. Differences: holypaladin.md (top).
-- DRAFT, not loaded by anything. The proposed PROFILES.holypaladin entry for GearMeter.lua,
-- written to drop in as is. Research, derivation and comparison tables: holypaladin.md.
--
-- WHERE IT GOES
--   After PROFILES.healing (GearMeter.lua ~line 1134; after PROFILES.holypriest if that lands
--   first), before `for k, p in pairs(PROFILES) do p.key = k end` (~line 1505).
--   Names used, all in scope there: PROFILES, CalHook, CritMul, Mix, Uptime, ratingPer, CRIT_PER,
--   ARMOR_W. Optional globals, each guarded: UnitPowerMax, GetManaRegen, issecretvalue.
--   NO new top-level local (200-local ceiling): ranks, assumptions and helpers are fields.
--
-- NO EARLY RETURN: weights() has one path and every talent is priced on it, at every level,
-- build and encounter. horizon(), budget() and parts() return only at their end.
--
-- This file holds the canonical TREES.PALADIN (51 talents, client order), which the
-- protpaladin and retribution drafts rely on. See CHANGES NEEDED OUTSIDE PROFILES at the bottom.

------------------------------------------------------------------------
-- Holy Paladin (healer). Same scale as PROFILES.healing: weights in healing-power units, then
-- 10 score = 1% more healing. Four heals, each with its own base, coefficient and share of
-- your healing, so one point of healing power adds  sum_i share_i / (B_i + healing power)
-- of your healing, with B_i = (base_i + Oath bonus on the Oath target) / coef_i. D is 1 over
-- that sum. Multipliers on every heal cancel out of the %; Healing Light (HL/FoL/HS, not the
-- Vigil) only moves the shares.
-- Mana is priced over how long one full bar has to last in the encounter (the horizon), as in
-- the Holy Priest draft: a raid boss = 180 s gives mp5 = 36 x manaW exactly.
-- Spell data: Forever client 1.60.1.71139 (ForeverDB, 26 Nov 2026), costs from wow-forever.gg
-- and SixtySim, Light's Vigil and Oath rows from MythicSim's engine notes.
------------------------------------------------------------------------
PROFILES.holypaladin = {
  name = "Holy Paladin", class = "PALADIN", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Holy_HolyBolt",
  pctLabel = "healing", healing = true,
  defaultCaps = function() return { hit = 0, exp = 0 } end,
  -- 2 = Holy: every paladin heal is Holy, so GetChar reads the Holy crit (Conviction included)
  spSchool = 2, intCrit = 54,
  -- Proposed: TabCharacter shows this instead of its Healing Wave sentence (outside change 6)
  healNote = "Holy Light takes 71% of your healing power, Flash of Light and Holy Shock 43%, Light's Vigil 14% on each of the five it heals. Oath of Light's flat bonus on your tank adds to the spells' own base, so the more of your healing lands on the Oath target, the less each point of healing power adds in %.",

  -- { level learned, average base heal, share of healing power, base mana cost }, highest
  -- trainer rank at your level. Holy Light rank 9 (60, 1495-1665, 660 mana) is a book, so the
  -- trainer's rank 8 is used, as SixtySim does. Light's Vigil: heal per party member (5 of them).
  RANKS = {
    HL  = { {1,43,0.714,35}, {6,83,0.714,60}, {14,155,0.714,110}, {22,287,0.714,190}, {30,452,0.714,275},
            {38,646,0.714,365}, {46,899,0.714,465}, {54,1217,0.714,580} },
    FoL = { {20,46,0.429,35}, {26,66,0.429,50}, {34,101,0.429,70}, {42,151,0.429,90}, {50,223,0.429,115},
            {58,303,0.429,140} },
    HS  = { {30,114,0.429,160}, {40,156,0.429,225}, {48,230,0.429,275}, {56,320,0.429,325} },
    LV  = { {40,324,0.143,730}, {50,514,0.143,1000}, {60,704,0.143,1340} },
  },
  -- the game meter's heal names -> the parts above; anything else (Lay on Hands, Seal of Light,
  -- potions) counts only through the measured share of these four
  NAMES = { ["Holy Light"] = "HL", ["Flash of Light"] = "FoL", ["Holy Shock"] = "HS",
    ["Light's Vigil"] = "LV", ["Light's Vigil Heal"] = "LV" },

  -- Assumptions: judgment calls, each explained in holypaladin.md section 6.
  K = {
    -- share of your healing from each spell before talents, per encounter. Guides make Flash of
    -- Light the main heal; the sims (SixtySim, MythicSim) cast Holy Light almost only. This is
    -- between them; the Combat tab's measured mix replaces it.
    mix = {
      raid    = { HL = 0.45, FoL = 0.38, HS = 0.07, LV = 0.10 },
      dungeon = { HL = 0.38, FoL = 0.37, HS = 0.08, LV = 0.17 },
      party   = { HL = 0.38, FoL = 0.37, HS = 0.08, LV = 0.17 },
      solo    = { HL = 0.45, FoL = 0.45, HS = 0.10, LV = 0 },
    },
    oath    = { HL = 0.70, FoL = 0.50, HS = 0.10, LV = 0 },     -- share of each spell's healing on the Oath target
    oathPer = { HL = 6.67, FoL = 1.92, HS = 3.83, LV = 0 },     -- Oath bonus per level (400 / 115 / 230 at 60, client rows)
    critEff = { HL = 0.55, FoL = 0.70, HS = 0.65, LV = 0.45 },  -- share of a crit's extra that isn't overhealing
    castT   = { HL = 2.5, FoL = 1.5, HS = 1.5, LV = 1.5 },      -- seconds per cast (the Vigil's Holy Shock is in HS)
    lvTargets = 5,
    haste = 0.5,     -- haste as a share of throughput when mana is no limit (SixtySim: 0.62 at 1 min, 0.22 at 2-3)
    spi = 0.125,     -- mana per second per Spirit (6.25 + Spirit/8: measured on a Forever shaman, SixtySim's paladin rule)
    ioWaste = 0.25,  -- share of Infusion of Light procs lost to one already up (measured uptime replaces it)
    cannibal = { solo = 0.5, party = 0.3, dungeon = 0.2, raid = 0 },  -- Undead: Cannibalize uses per full bar
    -- Encounter patterns, for how long one full bar has to last. Measured fight length and gap
    -- blend in by cal.b; pulls, out5 and duty are never measured.
    --   fight: sec in combat per fight   gap: sec out of combat between fights
    --   pulls: fights one bar covers     out5: share of combat past the five-second rule
    --   duty: share of combat time spent casting heals
    enc = {
      raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.05, duty = 0.85 },  -- one boss, bar full at the pull
      dungeon = { fight = 40,  gap = 20, pulls = 3, out5 = 0.15, duty = 0.70 },  -- pull, short reset, pull; drink every ~3
      party   = { fight = 25,  gap = 15, pulls = 3, out5 = 0.25, duty = 0.55 },  -- group quests (needs the party context)
      solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.40, duty = 0.40 },  -- questing: mostly melee, heal yourself
    },
    gapChain = 20,   -- gaps up to this long (sec) are a reset: pulls chain fully
    gapRest = 60,    -- gaps this long or longer are a drink after every fight (pulls = 1)
    lag = 3,         -- seconds of each gap still inside the five-second rule
  },

  -- The encounter and how long one full bar has to last. Context: measured (cal.ctx), else your
  -- /us gear choice (CalHook.Ctx, outside change 4, or c.ctx), else raid at 60 and dungeon
  -- below it (a Holy paladin who levels heals dungeons; see holypaladin.md section 9).
  horizon = function(c)
    local K = PROFILES.holypaladin.K
    local cal = c.cal
    local ctx = cal and cal.ctx
    if not ctx and CalHook.Ctx then
      local pick, auto = CalHook.Ctx("holypaladin")
      if pick and not auto then ctx = pick end
    end
    ctx = ctx or c.ctx or (((c.level or 60) >= 60) and "raid" or "dungeon")
    if not K.enc[ctx] then ctx = "dungeon" end
    local E0 = K.enc[ctx]
    local b = (cal and cal.b) or 0
    local F, G = E0.fight, E0.gap
    if cal and (cal.fightLen or 0) > 0 then F = Mix(E0.fight, math.max(8, math.min(600, cal.fightLen)), b) end
    if cal and cal.gap then G = Mix(E0.gap, math.max(0, math.min(180, cal.gap)), b) end
    -- long gaps are drinks: the bar starts full every fight, so it only has to last one
    local chain = math.max(0, math.min(1, (K.gapRest - G) / (K.gapRest - K.gapChain)))
    local pulls = 1 + (E0.pulls - 1) * chain
    local H = pulls * F + (pulls - 1) * G
    return H, { ctx = ctx, fight = F, gap = G, pulls = pulls, out5 = E0.out5, duty = E0.duty,
      measured = (cal and (cal.fightLen or 0) > 0) and true or false }
  end,

  -- Mana spent over the horizon: one full bar plus what you regenerate. Secret-safe reads of
  -- the live bar and regen rates, with by-level fallbacks (guesses) when the game won't say.
  budget = function(c, E)
    local K, L = PROFILES.holypaladin.K, c.level or 60
    local pool = 20 * L + 2.2 * L * L                  -- ~9100 at 60, ~2600 at 30
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    if c.gearDelta and c.gearDelta.int then pool = math.max(100, pool + 15 * c.gearDelta.int) end
    local base, cast = 0.6 * L, 0.35 * L               -- mana per sec out of / while casting (guess)
    if GetManaRegen then
      local ok, b2, c2 = pcall(GetManaRegen)
      if ok and not (issecretvalue and (issecretvalue(b2) or issecretvalue(c2)))
        and type(b2) == "number" and type(c2) == "number" and b2 > 0 then base, cast = b2, c2 end
    end
    local regen = E.pulls * E.fight * (E.out5 * base + (1 - E.out5) * cast)
      + (E.pulls - 1) * math.max(E.gap - K.lag, 0) * base
    return pool + regen
  end,

  -- The healing base D, the spells' own part of it, the shares, and per-spell cast rates
  -- (casts per second of fight) and mana shares, for the crit and mana terms.
  parts = function(c, E)
    local P = PROFILES.holypaladin
    local K, L = P.K, c.level or 60
    local hp = math.max(c.heal or 0, 0)
    local mix = K.mix[E.ctx] or K.mix.dungeon
    local has = { HL = true, FoL = L >= 20, HS = c.t("Holy Shock") > 0, LV = c.t("Light's Vigil") > 0 }
    local light = 1 + 0.04 * c.t("Healing Light")      -- 4% a rank: Holy Light, Flash of Light, Holy Shock
    local oathOn = c.t("Oath of Light") > 0
    local raw, sp = {}, {}
    for name, list in pairs(P.RANKS) do
      local r
      for _, x in ipairs(list) do if L >= x[1] then r = x end end
      if r and has[name] and (mix[name] or 0) > 0 then
        local oath = oathOn and K.oathPer[name] * L * K.oath[name] or 0
        local B = (r[2] + oath) / r[3]
        raw[name] = mix[name] * ((name == "LV") and 1 or light)
        sp[name] = { B = B, cost = r[4], heal = ((name == "LV") and K.lvTargets or light) * r[3] * (B + hp) }
      end
    end
    -- what you actually cast, once there is enough of it (effective healing per spell)
    local cal = c.cal
    local meas = cal and cal.healShare
    if meas then
      local m, seen = {}, 0
      for nm, v in pairs(meas) do
        local k = P.NAMES[nm]
        if k and raw[k] and type(v) == "number" then m[k] = (m[k] or 0) + v; seen = seen + v end
      end
      if seen >= 0.3 then
        local tot = 0
        for _, v in pairs(raw) do tot = tot + v end
        for k, v in pairs(raw) do raw[k] = Mix(tot > 0 and v / tot or 0, (m[k] or 0) / seen, cal.b or 0) end
      end
    end
    local tot = 0
    for _, v in pairs(raw) do tot = tot + v end
    local s, inv = {}, 0
    for k, v in pairs(raw) do
      if v > 0 and tot > 0 then s[k] = v / tot; inv = inv + s[k] / (sp[k].B + hp) end
    end
    local D = (inv > 0) and math.max(1 / inv, 20) or math.max(hp + 100, 20)
    -- casts follow from healing share / heal size; time and mana follow from casts
    local cn, tT, mT = {}, 0, 0
    for k, v in pairs(s) do
      cn[k] = v / sp[k].heal
      tT = tT + cn[k] * K.castT[k]
      mT = mT + cn[k] * sp[k].cost
    end
    local cps, ms = {}, {}
    for k in pairs(s) do
      cps[k] = (tT > 0) and E.duty * cn[k] / tT or 0
      ms[k] = (mT > 0) and cn[k] * sp[k].cost / mT or 0
    end
    return D, math.max(D - hp, 0), s, cps, ms
  end,

  healParts = function(c)
    local P = PROFILES.holypaladin
    local _, E = P.horizon(c)
    local D, own = P.parts(c, E)
    return D, own
  end,

  weights = function(c, manaW)
    local P = PROFILES.holypaladin
    local K, L = P.K, c.level or 60
    local H, E = P.horizon(c)
    local D, _, s, cps, ms = P.parts(c, E)
    local p = D / 100
    local scales = (c.cal and c.cal.healScales) or 1
    local cr = math.max(c.crit or 0, 0)

    -- Crit chance per spell: the sheet's Holy crit; Boundless Light +15% a rank on Holy Shock
    -- heals that don't land on your Oath target.
    local crit = {}
    for k in pairs(s) do
      local x = cr
      if k == "HS" then x = x + 15 * c.t("Boundless Light") * (1 - K.oath.HS) end
      crit[k] = math.min(x, 100)
    end
    -- Holy Power: the crit heal grows 10% a rank, 150% -> 225% at 5/5 (both sims and the
    -- client aura type; the "bonus x 1.5 = 175%" reading is open, holypaladin.md section 11)
    local bonus = 1.5 * (1 + 0.1 * c.t("Holy Power")) - 1
    local direct = 0
    for k, v in pairs(s) do
      if crit[k] < 100 then direct = direct + v * CritMul(bonus, crit[k]) * K.critEff[k] end
    end
    direct = p * direct

    -- Mana efficiency. Illumination: a crit Holy Light, Flash of Light or Holy Shock returns
    -- 50% of its base cost (20% chance a rank); the Vigil's heal has no cost to refund (MythicSim).
    -- Benediction: -2% a rank on instants (Holy Shock). Cheaper heals make every mana point heal more.
    local illum = c.t("Illumination") / 5
    local elig, refund = 0, 0
    for _, k in ipairs({ "HL", "FoL", "HS" }) do
      if ms[k] then
        elig = elig + ms[k]
        refund = refund + 0.5 * illum * ms[k] * crit[k] / 100
      end
    end
    local cost = 1 - refund - 0.02 * c.t("Benediction") * (ms.HS or 0)
    local mana = manaW / math.max(cost, 0.5)
    local M = P.budget(c, E)
    -- +1% crit returns 0.5% x Illumination of all the heal mana spent over the horizon
    local illumCrit = 0.005 * illum * elig * M * mana

    -- Haste: more heals per second, worth less the more mana limits you
    local hasteEff = K.haste * (1 - 0.5 * math.min(manaW / 0.03, 1))
    -- Infusion of Light: Flash of Light and Holy Shock crits take 0.5 sec a rank off the next
    -- Holy Light. +1% crit frees 0.01 x (their casts per sec) x 0.5 x rank of casting time.
    local io = (s.HL and 1 or 0) * c.t("Infusion of Light")
    local ioUse = 1 - Uptime(c, "Infusion of Light", K.ioWaste)
    local iolCrit = p * ((cps.FoL or 0) + (cps.HS or 0)) * 0.5 * io * ioUse * hasteEff

    local critPct = direct + illumCrit + iolCrit

    -- What each stat adds to one full bar over the horizon H:
    --   Intellect: 15 mana (the pool); Divine Intellect +2% a rank; Undead Cannibalize refills
    --     35% of the bar per use. Plus crit at the class rate (CRIT_PER.PALADIN, as GetChar).
    --   mp5: H / 5 mana.   Spirit: 0.125 mana/s, in combat past the five-second rule, Reverence
    --     keeps 15% a rank of it while casting, and in the gaps after the rule runs out.
    local rev = 0.15 * c.t("Reverence")
    local spiMana = K.spi * (E.pulls * E.fight * (E.out5 + (1 - E.out5) * rev)
      + (E.pulls - 1) * math.max(E.gap - K.lag, 0))
    local cann = (c.race == "Scourge" or c.race == "Undead") and (K.cannibal[E.ctx] or 0) or 0
    local intMul = 1 + 0.02 * c.t("Divine Intellect")

    local w = {
      heal = scales,
      -- spell damage alone doesn't heal ("+X Spell Power" lines also carry heal, which counts)
      sp = 0, sp_Holy = 0, sp_Shadow = 0, sp_Fire = 0, sp_Nature = 0, sp_Frost = 0, sp_Arcane = 0,
      int = intMul * (15 * mana * (1 + 0.35 * cann) + critPct / ratingPer(CRIT_PER.PALADIN.int, L)),
      spi = spiMana * mana + 0.05,      -- 0.05: shorter drinking once the bar is empty (every healer)
      mp5 = mana * H / 5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      haster = p * hasteEff / ratingPer(10, L),
      sta = 0.3, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, wanddps = 0,
      hitp = 0, hitr = 0, expp = 0, expr = 0, pierce = 0,
    }
    -- same scale as PROFILES.healing: 10 score = 1% more healing
    for k, v in pairs(w) do w[k] = v / D * 1000 end
    -- third value: diagnostics only (Weights reads x.model / x.spell, which stay nil)
    return w, 1000, { horizon = H, enc = E, shares = s, casts = cps, manaShares = ms, D = D,
      budget = M, cost = cost, critBonus = bonus,
      crit = { direct = direct, illumination = illumCrit, infusion = iolCrit } }
  end,
}

------------------------------------------------------------------------
-- CHANGES NEEDED OUTSIDE PROFILES (not part of the block above)
------------------------------------------------------------------------
--
-- 1) TREES.PALADIN (TreePoints do-block, ~line 497). REQUIRED: without it TreePoints("PALADIN")
--    returns {0,0,0}. Canonical list for all three Paladin drafts; add it once. 51 names, 17 a
--    tree, in the client's order (ForeverDB talent calculator, build 1.60.1.71139; the same order
--    and icons as Forever Hub's calculator, and the same names as wow-forever.gg's tree view).
--    The index of each inner list is the AUTO index below.
--      PALADIN = {
--        { "Spiritual Focus","Divine Strength","Healing Light","Reverence","Improved Seals","Purifying Power","Divine Favor","Illumination","Holy Conduit","Divine Precision","Infusion of Light","Oath of Light","Consecrated Ground","Holy Shock","Boundless Light","Holy Power","Light's Vigil" },
--        { "Divine Intellect","Redoubt","Precision","Guardian's Favor","Sacred Duty","Templar's Bulwark","Improved Hammer of Justice","Shield Specialization","Toughness","Swift Judgement","Improved Righteous Fury","Anticipation","Stoicism","Holy Shield","Reckoning","Iron Creed","Shieldsworn" },
--        { "Deflection","Benediction","Improved Judgement","Conviction","Sanctified Judgement","Vindication","Unyielding Faith","Seal of Command","Pursuit of Justice","Eye for an Eye","Sacred Arbiter","Two-Handed Weapon Specialization","Turn Evil","Repentance","Vengeance","Champion of the Light","Unsealed Wrath" },
--      },
--    Name collisions to know about (TreePoints sums by name over all trees of one class only,
--    so none of these double-count): "Precision" and "Anticipation" also exist for other classes,
--    "Holy Shield" is also a trained spell (rank 4 at 60), "Seal of Command" and "Holy Shock" are
--    also spellbook spells. ReadTalents reads the talent tree, so it reports talent ranks only.
--
-- 2) AUTO (ActiveProfile do-block, ~line 1524):
--      PALADIN = { "holypaladin", "protpaladin", "retribution" },
--    Use false for a sibling key that hasn't landed. Most points wins; ties go to the lower tree
--    (the loop uses >). 31/5/15, 31/7/13, 34/5/12, 32/7/12, 33/18/0 -> Holy; 0/35/16, 23/28/0 ->
--    Protection; 12/8/31 -> Retribution.
--    0 talent points (levels 1-9): recommend Retribution (tree 3), not today's default tree 2
--    (Protection). Under 10 every paladin melees with Seal of Righteousness and Holy Strike, and
--    Righteous Fury (the tank tool) only arrives at 10:
--      best = (class == "SHAMAN" and 2) or (class == "WARLOCK" and 1) or (class == "HUNTER" and 1)
--        or (class == "PALADIN" and 3) or 2
--    DO NOT add a "shield equipped -> protpaladin" override for paladins the way warriors have one:
--    Holy paladins heal with a one-hander and a shield. If the protpaladin draft wants a gear
--    signal, Righteous Fury on the player is one; a shield is not.
--
-- 3) ORDER (~line 1506): append "holypaladin" (with "protpaladin", "retribution" from the siblings).
--
-- 4) CalHook.Ctx (Cal section, next to CalHook.For ~line 4376), shared with the Holy Priest draft:
--      CalHook.Ctx = function(key) return Cal.GearCtx(key) end
--    horizon() only uses a non-automatic pick (a /us gear choice). Without the line the profile
--    still works (measured ctx, else raid at 60 / dungeon below).
--
-- 5) TALENT_CHECKS.PALADIN (CheckTalents do-block, ~line 339). Recommended; values at max rank as
--    the live tooltips state them (ForeverDB client text). Merge with the sibling drafts' rows.
--      PALADIN = {
--        { "Holy Power", "healing bonus of your Holy spells by (%d+)%%", 50 },
--        { "Illumination", "(%d+)%% chance to gain Mana", 100 },
--        { "Reverence", "Allows (%d+)%% of your Mana", 30 },
--        { "Healing Light", "Holy Shock spells by (%d+)%%", 12 },
--        { "Boundless Light", "Holy Shock spell by (%d+)%%", 30 },
--        { "Infusion of Light", "within 15 sec by ([%d%.]+) sec", 1.0 },
--        { "Divine Intellect", "Intellect by (%d+)%%", 10 },
--        { "Benediction", "abilities by (%d+)%%", 10 },
--      },
--    Not checked: Oath of Light (its numbers grow with level, so a fixed expected value would read
--    as "changed" below 60) and Conviction (read live through the sheet's crit).
--
-- 6) TabCharacter (~line 3540) hard-codes the Healing Wave sentence for every healer. Same proposal
--    as the Holy Priest draft:
--      t[#t + 1] = GRAY .. (prof.healNote or "Healing Wave takes about 86% ...") .. "|r"
--
-- 7) INFO.holypaladin (REQUIRED: the Talents and Math tabs error without it):
--      holypaladin = {
--        talents = {
--          { "Holy Power", 5, "crit heals for 225% instead of 150% at 5/5: crit is your best stat per point" },
--          { "Illumination", 5, "crit Holy Light, Flash of Light and Holy Shock return half their base cost: crit also saves mana" },
--          { "Infusion of Light", 2, "Flash of Light and Holy Shock crits make the next Holy Light 1 sec faster" },
--          { "Boundless Light", 2, "+30% crit on Holy Shock heals away from your Oath target, so crit adds less to Holy Shock" },
--          { "Oath of Light", 1, "adds 400 to Holy Light, 115 to Flash of Light, 230 to Holy Shock on your tank: a bigger base, so healing power adds a little less in %" },
--          { "Healing Light", 3, "+12% Holy Light, Flash of Light, Holy Shock; multiplies, so it doesn't change what stats are worth" },
--          { "Reverence", 2, "30% of your Spirit regen keeps running while you cast: without it Spirit is worth little in a fight" },
--          { "Divine Intellect", 5, "+10% Intellect (Protection tier 1)" },
--          { "Benediction", 5, "-10% mana on instants (Holy Shock)" },
--          { "Light's Vigil", 1, "your group heal: big base, small share of healing power (14% per target)" },
--          { "Conviction", 3, "+6% crit with a melee weapon (read live from your character)" },
--          { "Divine Favor", 1, "one sure crit every 2 min; not priced" },
--        },
--        notes = {
--          "Chosen automatically with most points in Holy (or /us profile holypaladin).",
--          "Score = healing. 10 score = 1% more healing. Heals can't miss: hit scores 0.",
--          "Your heals: Holy Light (71% of healing power), Flash of Light and Holy Shock (43%), Light's Vigil (14% on each of five). The mix is 45/38/7/10 on a raid boss and 38/37/8/17 in a dungeon until the Combat tab measures yours.",
--          "Crit: with Holy Power a crit heals for 225%, Illumination refunds half its base cost and Infusion of Light speeds up your next Holy Light. Part of a crit's extra is overhealing, counted at 45-70% by spell.",
--          "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts in your fights (a 3 min boss, or about three dungeon pulls), not a fixed 3 minutes. How much mana matters at all is /us mana (or measured).",
--          "Spirit is your weakest mana stat: only Reverence's 30% runs while you cast.",
--          "Spell damage alone doesn't heal and scores 0; '+X Spell Power' lines count in full as healing.",
--          "Not modeled: Divine Favor, Lay on Hands, seal and Judgement mana (flat), Blessing of Wisdom (flat), downranking, Holy Light rank 9 (a book).",
--        },
--      },
--
-- 8) Cal WATCH (~line 3855), so Infusion of Light's uptime is measured (Uptime() above reads it):
--      holypaladin = { { "player", "Infusion of Light" } },
--
-- 9) Optional: Sets SET_HINT (~line 1578)  holypaladin = { "heal", "holy" }.
--    Optional: Cal HEAL_SCALE (~line 4303) adds the paladin heals that don't grow with gear:
--      ["Lay on Hands"] = 0, ["Seal of Light"] = 0, ["Judgement of Light"] = 0,
--    so c.cal.healScales discounts healing power for them (every healing profile reads it).
