-- Feral Bear tank profile (PROFILES.bear). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local CalHook, CritMul, Mix, ratingPer, ArmorDR, DB = ns.CalHook, ns.CritMul, ns.Mix, ns.ratingPer, ns.ArmorDR, ns.DB

------------------------------------------------------------------------
-- Feral Bear tank. Your score = threat share x (% more threat) + survival share x (% more
-- effective health), x 1000, as PROFILES.protection: 10 points = 1% of your score.
-- No parry, no block: armor (x4.6 from items in Dire Bear Form), Stamina and dodge are the
-- survival side. Threat is white swings, Maul, Primal Bite, Lacerate and Swipe, all of which
-- grow with Attack Power and the paw's weapon DPS. Checked against Method's Forever bear EP
-- table (1 Dec 2026) and ForeverDB's talent text. Derivation: docs/profile-drafts/bear.md.
------------------------------------------------------------------------
PROFILES.bear = {
  name = "Feral Bear tank", class = "DRUID", tree = 2, unit = "Attack Power",
  weapons = "any", tank = true, mix = 45, icon = "Ability_Racial_BearForm", pctLabel = "overall",
  agiCrit = 20,

  -- Hit, expertise and defense caps follow the encounter. A raid boss (63) from the front:
  -- 8% hit, 6.5% expertise (its dodge; parry stays), defense 440 stops its crits.
  defaultCaps = function(level)
    local P = PROFILES.bear
    local E = P.K.enc[P.ctxFor(level, CalHook.For("bear"))] or P.K.enc.solo
    return { hit = E.miss, exp = E.dodge, def = (level >= 60) and E.def or 0 }
  end,

  -- Values the math uses. "sourced" = read from a source in bear.md, "guess" = a judgment call
  -- explained there. Per-level bases are the level 60 value / 60.
  K = {
    speed = 2.5,       -- paw swing in Bear Form, sec; the weapon's DPS rides on it (Method). sourced
    direMul = 4.6,     -- Dire Bear Form (40+): armor from items x4.6 (Method; Classic's +360%). sourced
    bearMul = 2.8,     -- Bear Form (10-39): x2.8 (Classic's +180%). guess
    direLevel = 40, bearLevel = 10,
    hotw = 0.04,       -- Heart of the Wild: +4% Stamina a rank in bear forms (ForeverDB, 20% at 5/5). sourced
    thickHide = 2 / 3, -- Thick Hide: 2 base armor per defense point past 5 x level at 3/3 (ForeverDB). sourced
    -- Maul: replaces a swing, +128 damage at 60 (Classic rank 7; guess), x1.2 threat (Dec 2026 tuning; was 1.75). sourced threat
    maul = { base = 2.13, threat = 1.2, level = 10 },
    -- Primal Bite: a normal swing + 42 (ForeverDB), x2.1 threat (Dec 2026 tuning; was 3); 6 sec cooldown. cooldown guess
    bite = { base = 0.7, threat = 2.1, cd = 6 },
    -- Lacerate: the filler, every 3 sec; its hit deals 20% weapon damage a stack (5 kept up), its
    -- bleed 20 a stack over 15 sec (ForeverDB). Threat: hit x1.5, bleed x2.3 (Dec 2026 tuning;
    -- was 10% and x10/3 for both). Per-stack hit and rate guess
    lace = { stack = 0.2, stacks = 5, every = 3, bleed = 20 / 60, dur = 15, threat = 1.5, dotThreat = 2.3 },
    -- Swipe: up to 3 targets, 0.07 AP + 83 at 60 (Classic rank 5 base; AP share guess), x1.75 threat
    swipe = { base = 1.38, ap = 0.07, threat = 1.75, targets = 3, cd = 3, level = 16 },
    flatTPS = 1.5,     -- Demoralizing Roar, Faerie Fire, rage-gain threat a sec per level (60 -> 90). guess
    avoid = 0.15,      -- dodge vs the same effective health: dodge costs a bear Rage (Method EP ~0). guess
    hpPerSta = 15,     -- sourced: health per Stamina, Dec 1, 2026 hotfix (was 10)
    bossHit = 1700,    -- a level 60 boss hit after armor (as PROFILES.protection)
    defEP = 15,        -- 1 defense below the cap = 15 Stamina (wowsims warrior weight, reused). guess
    rageCrit = 0.1,    -- Blood Frenzy 2/2: crits feed Rage, so more Mauls (+10% on crit's value). guess
    -- Encounters (guesses except the boss hit table):
    --   fight: sec      targets: mobs on you      maul: share of swings that are Mauls (Rage)
    --   lace: Lacerate kept up (single target)    swipe: share of GCDs spent on Swipe
    --   miss/dodge/parry: your misses before hit and expertise, from the front     def: crit cap
    enc = {
      raid    = { fight = 180, targets = 1, maul = 0.6, lace = 1,   swipe = 0,   miss = 8, dodge = 6.5, parry = 14, def = 440 },
      dungeon = { fight = 40,  targets = 3, maul = 0.5, lace = 0.3, swipe = 0.8, miss = 6, dodge = 5.5, parry = 5.5, def = 440 },
      solo    = { fight = 25,  targets = 1.2, maul = 0.5, lace = 0.5, swipe = 0.2, miss = 5, dodge = 5, parry = 5, def = 0 },
    },
  },

  -- Which encounter: the gear context you score for with /gm contexts on, else raid at 60 and
  -- solo below it (as PROFILES.frost). Measured fight length is blended in by cal.b.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  encounter = function(c)
    local P, cal = PROFILES.bear, c.cal
    local ctx = P.ctxFor(c.level, cal)
    if not P.K.enc[ctx] then ctx = "solo" end
    local E = { ctx = ctx }
    for k, v in pairs(P.K.enc[ctx]) do E[k] = v end
    if cal and (cal.fightLen or 0) > 0 then E.fight = Mix(E.fight, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if (c.level or 60) < 60 and ctx == "raid" then E.miss, E.dodge, E.parry = 6, 5.5, 5.5 end   -- low-level "raid" = dungeon mobs
    return E
  end,

  -- Armor from items is multiplied in bear forms. Returns the multiplier at your level.
  formMul = function(level)
    local K = PROFILES.bear.K
    if (level or 0) >= K.direLevel then return K.direMul end
    if (level or 0) >= K.bearLevel then return K.bearMul end
    return 1
  end,
  -- Your form, as the game says it: "bear", "cat", "other" (caster, travel...) or nil (can't tell).
  -- GetShapeshiftFormID: 5 Bear, 8 Dire Bear, 1 Cat; else the active form's spell name.
  Form = function()
    if GetShapeshiftFormID then
      local ok, id = pcall(GetShapeshiftFormID)
      if ok and not (issecretvalue and issecretvalue(id)) then
        if id == 5 or id == 8 then return "bear" elseif id == 1 then return "cat" end
        if type(id) == "number" then return "other" end
      end
    end
    if GetShapeshiftForm and GetShapeshiftFormInfo then
      local ok, i = pcall(GetShapeshiftForm)
      if not ok or type(i) ~= "number" then return nil end
      if i == 0 then return "other" end
      local ok2, a, b, _, d = pcall(GetShapeshiftFormInfo, i)
      if not ok2 then return nil end
      local name = type(b) == "string" and b or nil
      if not name and type(d) == "number" and GetSpellInfo then name = GetSpellInfo(d) end
      if type(name) ~= "string" then name = type(a) == "string" and a or "" end
      if name:find("Bear") then return "bear" elseif name:find("Cat") then return "cat" end
      return "other"
    end
    return nil
  end,

  -- Threat a second from each source, and what one point of each stat adds to it.
  threat = function(c)
    local P = PROFILES.bear
    local K, L = P.K, c.level or 60
    local E = P.encounter(c)
    local f = L / 60
    local ap, wd = math.max(c.ap or 0, 0), math.max(c.wdps or 0, 0)
    local p = math.min(math.max(c.crit or 0, 0), 100) / 100
    local hit, exp = c.hitNow or 0, c.expNow or 0
    local miss, dodge, parry = math.max(E.miss - hit, 0), math.max(E.dodge - exp, 0), math.max(E.parry - exp, 0)
    local land = 1 - (miss + dodge + parry) / 100
    local bonus = 1 + 0.1 * c.t("Natural Instinct")             -- crit damage bonus (+20% at 2/2)
    local cm = 1 + p * bonus
    local sf = 1 + 0.05 * c.t("Savage Fury")                     -- Maul, Swipe +10% at 2/2
    local perSwing = K.speed * (wd + ap / 14)                    -- one paw swing (the abilities normalize to it)
    local dSw = K.speed / 14                                     -- its growth per AP (x 14 per weapon DPS)
    local nSw = 1 / K.speed

    local S = {}
    local function add(name, T, per, crit, haste, flatT)
      -- T: threat/s; per: threat/s per unit of perSwing; flatT: the part no stat raises
      S[#S + 1] = { name = name, T = T, per = per, crit = crit, haste = haste, flat = flatT or 0 }
    end
    -- swings: Mauls replace some of them (Rage permitting)
    local m = (L >= K.maul.level) and E.maul or 0
    local mT = K.maul.threat * sf
    add("white", nSw * (1 - m) * land * cm * perSwing, nSw * (1 - m) * land * cm, true, true)
    local maulFlat = nSw * m * land * cm * mT * K.maul.base * L
    add("maul", nSw * m * land * cm * mT * perSwing + maulFlat, nSw * m * land * cm * mT, true, true, maulFlat)
    -- Primal Bite on cooldown
    if c.t("Primal Bite") > 0 then
      local r = land * cm * K.bite.threat / K.bite.cd
      add("bite", r * (perSwing + K.bite.base * L), r, true, false, r * K.bite.base * L)
    end
    -- Lacerate: the hit (can miss and crit; haste doesn't speed it) and the bleed (flat)
    -- (5 stacks take 15 sec to build: a short fight averages fewer, so fight length matters)
    if c.t("Lacerate") > 0 and E.lace > 0 then
      local la = K.lace
      local ramp = la.stacks * la.every
      local up = (E.fight >= ramp) and (1 - ramp / (2 * E.fight)) or (E.fight / (2 * ramp))
      local r = E.lace * up * la.threat * land * cm * la.stack * la.stacks / la.every
      local bleed = E.lace * up * la.dotThreat * la.bleed * L * la.stacks / la.dur
      add("lace", r * perSwing + bleed, r, true, false, bleed)
    end
    -- Swipe on packs: flat base plus a little AP, up to 3 targets
    if L >= K.swipe.level and E.swipe > 0 then
      local sw = K.swipe
      local fi = 1 + 0.1 * c.t("Feral Instinct")                 -- +30% at 3/3
      local r = E.swipe / sw.cd * math.min(E.targets, sw.targets) * land * cm * sw.threat * sf * fi
      add("swipe", r * (sw.base * L + sw.ap * ap), 0, true, false, r * sw.base * L)
      S[#S].ap = r * sw.ap
    end
    add("flat", K.flatTPS * L, 0, false, false, K.flatTPS * L)

    local U, dPer, dAPx, crit, hitP, hasteP = 0, 0, 0, 0, 0, 0
    for _, s in ipairs(S) do
      U = U + s.T
      dPer = dPer + s.per
      dAPx = dAPx + (s.ap or 0)
      local dmg = s.T - (s.name == "lace" and s.flat or 0) - (s.name == "flat" and s.T or 0)   -- what can miss and crit
      if s.crit then crit = crit + 0.01 * dmg * CritMul(bonus, 100 * p) end
      hitP = hitP + 0.01 * dmg / land
      if s.haste then hasteP = hasteP + 0.01 * s.T end
    end
    crit = crit * (1 + K.rageCrit * c.t("Blood Frenzy") / 2)
    -- expertise: 1% off the boss's dodge and 1% off its parry (from the front), while they last
    local expP = hitP * ((dodge > 0 and 1 or 0) + (parry > 0 and 1 or 0))
    local apW = dPer * dSw + dAPx
    local w = {
      ap = apW, wdps = dPer * K.speed,
      critp = crit, critr = crit / ratingPer(14, L), agi = crit / 20,
      hitp = hitP, hitr = hitP / ratingPer(10, L),
      expp = expP, expr = expP / ratingPer(10, L),
      haster = hasteP / ratingPer(10, L),
      int = 0, spi = 0, mp5 = 0, sp = 0,
    }
    w.str = 2 * apW
    local parts = {}
    for _, s in ipairs(S) do parts[s.name] = s.T end
    return w, math.max(U, 1), { parts = parts, enc = E, land = land, perSwing = perSwing }
  end,

  -- Survival part: effective health from Stamina, armor and dodge. No parry or block. Armor
  -- from items counts x4.6 in Dire Bear Form; Agility's 2 armor doesn't.
  survival = function(c)
    local P = PROFILES.bear
    local K, L = P.K, c.level or 60
    local hpPerSta = K.hpPerSta                     -- the live API wins when it answers
    if UnitHPPerStamina then
      local ok, v = pcall(UnitHPPerStamina, "player")
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then hpPerSta = v end
    end
    local staHP = hpPerSta * (1 + K.hotw * c.t("Heart of the Wild")) * (c.race == "Tauren" and 1.05 or 1)
    local mul = P.formMul(L)
    -- Known to be out of form (caster, Cat): the sheet is the caster's, so scale armor and health
    -- to what Bear Form would show (Heart of the Wild's Stamina is most of the health it adds).
    -- A form the game won't tell is taken as the sheet as it is.
    local f = P.Form()
    local out = (f == "cat" or f == "other") and mul > 1
    local hp = math.max(c.hp or 0, 100) * (out and (1 + K.hotw * c.t("Heart of the Wild")) or 1)
    local mob = L + (L >= 60 and 3 or 2)
    local armor = math.max(c.armor or 0, 0)
    if out then
      armor = armor * mul
    elseif c.gear and c.gearDelta and mul > 1 then
      armor = math.max(0, armor + (mul - 1) * (c.gearDelta.armor or 0))   -- a set's item armor, in form
    end
    local dr0, dr1 = ArmorDR(armor, mob), ArmorDR(armor + 100, mob)
    local phys = 0.9
    local armorW = phys * (dr1 - dr0) / 100 / (1 - dr0)
    local avoid = math.min(((c.dodge or 0) + 5) / 100, 0.6)
    local perPct = K.avoid * phys * 0.01 / (1 - avoid)
    local avgHit = (L >= 60) and K.bossHit or (20 + 5 * L)
    local s = {
      sta = staHP / hp,
      armor = armorW * mul,
      agi = 2 * armorW + perPct / 20,
      dodgep = perPct, parryp = 0, blockp = 0, blockv = 0, str = 0,
    }
    -- defense past the crit cap: 0.04% dodge and miss each; Thick Hide adds 2 base armor a point
    s.def = 0.04 * 2 * perPct + K.thickHide * c.t("Thick Hide") * armorW
    s.dodger = s.dodgep / ratingPer(12, L)
    s.parryr, s.blockr = 0, 0
    s.defr = s.def
    return s, { hp = hp, mob = mob, dr = dr0, avoid = avoid, staHP = staHP, avgHit = avgHit, parry = false, armor = armor, mul = mul }
  end,

  weights = function(c)
    local P = PROFILES.bear
    local thr, U, x = P.threat(c)
    local surv = P.survival(c)
    local a = math.max(0, math.min(100, DB.tankSurvival or P.mix)) / 100
    local w = {}
    for k, v in pairs(thr) do w[k] = (w[k] or 0) + (1 - a) * v / U * 1000 end
    for k, v in pairs(surv) do w[k] = (w[k] or 0) + a * v * 1000 end
    -- below the defense cap bosses can crit you: each point is worth defEP Stamina
    w.defcap = math.max(P.K.defEP * a * surv.sta * 1000, w.def)
    x.U, x.a = U, a
    return w, 1000, x
  end,

  threatParts = function(c)
    local _, U, x = PROFILES.bear.threat(c)
    local p = x.parts
    return { { "White hits", p.white or 0, "gold" }, { "Maul", p.maul or 0, "orange" }, { "Primal Bite", p.bite or 0, "teal" },
      { "Lacerate", p.lace or 0, "purple" }, { "Swipe", p.swipe or 0, "blue" }, { "Roar, Faerie Fire, Rage", p.flat or 0, "green" } }, U,
      "Bear Form's threat bonus multiplies all of it, which doesn't change what stats are worth. Roar, Faerie Fire and Rage-gain threat don't grow with gear."
  end,
}
