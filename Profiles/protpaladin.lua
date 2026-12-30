-- Protection Paladin profile (PROFILES.protpaladin). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local CRIT_PER, CalHook, CritMul, Mix, Uptime, ratingPer, ArmorDR, DB = ns.CRIT_PER, ns.CalHook, ns.CritMul, ns.Mix, ns.Uptime, ns.ratingPer, ns.ArmorDR, ns.DB

------------------------------------------------------------------------
-- Protection Paladin. Your score = threat share x (% more threat) + survival share x
-- (% more effective health), x 1000, as PROFILES.protection: 10 points = 1% of your score.
-- Righteous Fury multiplies all threat, Holy threat more, so spell damage is the paladin's main threat
-- stat. Checked against SixtySim's threat weights (28 Nov 2026) and ForeverDB's talents and
-- armory builds (client 1.60.1.71139). Derivation: docs/profile-drafts/protpaladin.md.
------------------------------------------------------------------------
PROFILES.protpaladin = {
  name = "Protection Paladin", class = "PALADIN", tree = 2, unit = "Attack Power",
  weapons = "tank", tank = true, mix = 45, icon = "Spell_Holy_DevotionAura", pctLabel = "overall",
  spSchool = 2,              -- 2 = Holy: GetChar reads your Holy spell damage
  agiCrit = 19.77, intCrit = 54,
  talentHit = function(c) return c.t("Precision") end,   -- +1% hit a rank (Protection tier 2)

  -- Hit, expertise and defense caps follow the encounter the weights are for. A raid boss
  -- (63): 8% melee hit, 6.5% expertise (its dodge; parry stays), defense 440. Spells (Holy
  -- Shield, Consecration) need 17% against it: hit past 8% keeps the spells' share of its
  -- value (softHit).
  defaultCaps = function(level)
    local P = PROFILES.protpaladin
    local E = P.K.enc[P.ctxFor(level, CalHook.For("protpaladin"))] or P.K.enc.solo
    return { hit = E.miss, exp = E.dodge, def = (level >= 60) and E.def or 0 }
  end,
  softHit = function(c)
    local x = c.protHit
    if not x or x.spell <= 0 or x.full <= 0 then return nil end
    return { extra = math.max(x.smiss - x.miss, 0), factor = x.spell / x.full }
  end,

  -- Values the math uses. "sourced" = read from a source in protpaladin.md, "guess" = a
  -- judgment call explained there. Per-level bases are the level 60 value / 60.
  K = {
    rfAll = 1.8,       -- Righteous Fury: all threat +80% (Dec 7, 2026 tuning; was 33%). sourced
    rf = 1.9,          -- and Holy threat +90% more (in-game tooltip); multiplying the two is a guess. sourced
    rfLevel = 16,      -- Righteous Fury learned (classic trainer level). guess
    speed = 2.7,       -- main-hand swing, sec (a one-hander tank weapon). guess
    -- Seal of Fury: 35 Holy a swing at 58 (rank 7, ForeverDB), 10% of spell damage (SixtySim). sourced
    seal = { base = 0.49, coef = 0.082 },   -- -18% Dec 7, 2026
    -- Holy Strike: 50% weapon damage + 81-105 Holy at 60 (ForeverDB), ~0.21 of spell damage
    -- (SixtySim: 0.429 through its 50% share), 10 sec cooldown, Shieldsworn -4 sec. The
    -- whole strike counts as Holy (guess: the client calls it a Holy attack). sourced, school guess
    strike = { wpn = 0.5, norm = 2.4, base = 1.55, coef = 0.21, cd = 10, level = 4, cost = 0 },
    -- Holy Shield: +30% block, 4 charges, 10 sec; 221 Holy per block at 60 (MythicSim, rank 4)
    -- with 20% more threat; 240 mana. Spell damage share 0.05 a proc (classic's; guess)
    shield = { base = 3.02, coef = 0.041, charges = 4, cd = 10, block = 0.30, threat = 1.2, cost = 4.0 },
    -- Consecration: 8 sec, 0.042 spell damage a tick x 8 (SixtySim); 384 over 8 sec at 60 and
    -- 565 mana (classic rank 5; guess), hits up to 4 targets
    cons = { base = 6.4, coef = 0.336, dur = 8, cost = 9.4, level = 20, targets = 4 },
    -- Judgement: 0.429 of spell damage (SixtySim), 10 sec, -1 sec a rank of Improved
    -- Judgement; base 120 at 60 and its mana are guesses. Swift Judgement: one more a minute
    judge = { base = 1.64, coef = 0.352, cd = 10, level = 4, cost = 1.3 },
    reck = 0.08,       -- Reckoning: 8% a rank chance of an extra swing per block (40% at 5/5, ForeverDB). sourced
    ssMana = 0.02,     -- Shield Specialization: 2% of max mana a rank per block, once per 3 sec (ForeverDB). sourced
    ssICD = 3,
    hsUp = 0.75,       -- Holy Shield up (charges last ~8 of every 10 sec on a boss); the Combat tab measures it. guess
    avoid = 0.5,       -- dodge/parry vs the same effective health (warrior: 0.25; no rage to lose). guess
    bossHit = 1700,    -- a level 60 boss hit after armor, for what block value saves (as PROFILES.protection)
    defEP = 15,        -- 1 defense below the cap = 15 Stamina (wowsims warrior weight, reused). guess
    spi = 0.125,       -- mana a sec per Spirit outside the five-second rule (as holypaladin)
    lag = 3, gapChain = 20, gapRest = 60,
    -- Encounters (all guesses except the boss table, which is SixtySim's):
    --   fight, gap: sec in and out of combat      pulls: fights one mana bar covers
    --   out5: share of combat past the five-second rule    targets: mobs on you
    --   swing: sec between swings at you from one mob    cons: share of the fight Consecration is down
    --   miss/dodge/parry: your melee misses before hit and expertise; smiss: spell miss
    --   def: the defense that stops crits
    enc = {
      raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.05, targets = 1,   swing = 2.0, cons = 0.9,
                  miss = 8, dodge = 6.5, parry = 14, smiss = 17, def = 440 },
      dungeon = { fight = 40,  gap = 20, pulls = 3, out5 = 0.10, targets = 3,   swing = 2.0, cons = 0.9,
                  miss = 6, dodge = 5.5, parry = 5.5, smiss = 6, def = 440 },
      solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.30, targets = 1.3, swing = 2.0, cons = 0.3,
                  miss = 5, dodge = 5, parry = 5, smiss = 4, def = 0 },
    },
  },

  -- Which encounter: the gear context you score for with /gm contexts on, else raid at 60
  -- and solo below it (as PROFILES.frost).
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,

  -- The encounter and how long one full mana bar has to last (as PROFILES.holypaladin).
  horizon = function(c)
    local K = PROFILES.protpaladin.K
    local cal = c.cal
    local ctx = PROFILES.protpaladin.ctxFor(c.level, cal)
    if not K.enc[ctx] then ctx = "solo" end
    local E0 = K.enc[ctx]
    local b = (cal and cal.b) or 0
    local F, G = E0.fight, E0.gap
    if cal and (cal.fightLen or 0) > 0 then F = Mix(E0.fight, math.max(8, math.min(600, cal.fightLen)), b) end
    if cal and cal.gap then G = Mix(E0.gap, math.max(0, math.min(180, cal.gap)), b) end
    local chain = math.max(0, math.min(1, (K.gapRest - G) / (K.gapRest - K.gapChain)))
    local pulls = 1 + (E0.pulls - 1) * chain
    local E = { ctx = ctx, fight = F, gap = G, pulls = pulls }
    for k, v in pairs(E0) do if E[k] == nil then E[k] = v end end
    return pulls * F + (pulls - 1) * G, E
  end,

  -- Threat per second from each source, and what one point of each stat adds to it.
  threat = function(c, manaW)
    local P = PROFILES.protpaladin
    local K, L = P.K, c.level or 60
    local H, E = P.horizon(c)
    local ap, sp, wd = math.max(c.ap or 0, 0), math.max(c.sp or 0, 0), math.max(c.wdps or 0, 0)
    local p = math.min(math.max(c.crit or 0, 0), 100) / 100
    local hit, exp = c.hitNow or 0, c.expNow or 0
    local missM, missS = math.max(E.miss - hit, 0), math.max(E.smiss - hit, 0)
    local dodge, parry = math.max(E.dodge - exp, 0), math.max(E.parry - exp, 0)
    local landM = 1 - (missM + dodge + parry) / 100       -- swings, Holy Strike: from the front
    local landR = 1 - (missM + dodge) / 100               -- Judgement: a ranged attack, can't be parried
    local landS = 1 - missS / 100                          -- Holy Shield, Consecration, seal: one spell roll
    local all = (L >= K.rfLevel) and K.rfAll or 1          -- Righteous Fury on all threat
    local h = (L >= K.rfLevel) and all * K.rf or 1         -- and on Holy threat
    local shield = c.shield and c.t("Holy Shield") > 0

    -- Swings at you and blocks: block chance with Holy Shield up, as a share of all swings
    local swings = E.targets / E.swing
    local avoid = math.min(((c.dodge or 0) + (c.parry or 0) + 5) / 100, 0.6)
    local hsUp = shield and Uptime(c, "Holy Shield", K.hsUp) or 0
    local blk = c.shield and math.min(1 - avoid, P.baseBlock(c) / 100 + K.shield.block * hsUp) or 0
    local blocks = swings * blk
    local procCap = K.shield.charges / K.shield.cd
    local strikeCD = K.strike.cd - 4 * c.t("Shieldsworn")
    local strikes = (L >= K.strike.level) and 1 / strikeCD or 0
    local sworn = (shield and c.t("Shieldsworn") > 0) and strikes * landM or 0
    local hsProcs = shield and (math.min(blocks, procCap) + sworn) or 0
    local reckRate = math.min(blocks * K.reck * c.t("Reckoning"), 1 / 1.5)   -- extra swings: at most one per 1.5 sec
    local nSw = 1 / K.speed + reckRate                     -- swings a sec, Reckoning's extra ones included

    -- each source: T threat/s; dAP, dSP, dW per point; crit kind and bonus; hit kind; haste
    local S = {}
    local function add(name, T, dAP, dSP, dW, crit, bonus, hitKind, haste)
      S[#S + 1] = { name = name, T = T, ap = dAP, sp = dSP, w = dW, crit = crit, bonus = bonus, hit = hitKind, haste = haste }
    end
    local cm, cs = 1 + p, 1 + 0.5 * p                      -- melee crits x2, spell crits x1.5
    local perSwing = K.speed * (wd + ap / 14)
    add("white", nSw * perSwing * landM * cm * all, nSw * K.speed / 14 * landM * cm * all, 0, nSw * K.speed * landM * cm * all, "m", 1, "m", true)
    local sealDmg = K.seal.base * L + K.seal.coef * sp
    -- the seal rides on a landed swing, then makes its own spell roll: hit kind "ms" (both)
    add("seal", nSw * landM * landS * sealDmg * h * cs, 0, nSw * landM * landS * K.seal.coef * h * cs, 0, "s", 0.5, "ms", true)
    local ic = 1 + 0.1 * c.t("Iron Creed")
    local sk = K.strike
    local stDmg = sk.wpn * sk.norm * (wd + ap / 14) + sk.base * L + sk.coef * sp
    local stMul = strikes * landM * ic * h * cm
    add("strike", stMul * stDmg, stMul * sk.wpn * sk.norm / 14, stMul * sk.coef, stMul * sk.wpn * sk.norm, "m", 1, "m", false)
    local hs = K.shield
    local hsMul = hsProcs * landS * hs.threat * h * cs
    add("shield", hsMul * (hs.base * L + hs.coef * sp), 0, hsMul * hs.coef, 0, "s", 0.5, "s", false)
    local co = K.cons
    local coMul = (L >= co.level) and E.cons * math.min(E.targets, co.targets) / co.dur * landS * h or 0
    add("cons", coMul * (co.base * L + co.coef * sp), 0, coMul * co.coef, 0, nil, 0, "s", false)
    local ju = K.judge
    local juRate = (L >= ju.level) and (1 / (ju.cd - c.t("Improved Judgement")) + c.t("Swift Judgement") / 60) or 0
    local juMul = juRate * landR * h * cm
    add("judge", juMul * (ju.base * L + ju.coef * sp), 0, juMul * ju.coef, 0, "m", 1, "r", false)

    local U, dAP, dSP, dW, critM, critS, hitM, hitS, expP, hasteP = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    for _, s in ipairs(S) do
      U = U + s.T; dAP = dAP + s.ap; dSP = dSP + s.sp; dW = dW + s.w
      local cr = s.crit and 0.01 * s.T * CritMul(s.bonus, 100 * p) or 0
      if s.crit == "m" then critM = critM + cr elseif s.crit == "s" then critS = critS + cr end
      if s.hit == "s" or s.hit == "ms" then
        if hit < E.smiss then hitS = hitS + 0.01 * s.T / landS end   -- spells already at their cap: none
      end
      if s.hit ~= "s" then
        hitM = hitM + 0.01 * s.T / (s.hit == "r" and landR or landM)
        -- expertise: 1% off the mob's dodge, and off its parry for what can be parried
        expP = expP + 0.01 * s.T * ((dodge > 0 and 1 or 0) + ((s.hit ~= "r" and parry > 0) and 1 or 0)) / (s.hit == "r" and landR or landM)
      end
      if s.haste then hasteP = hasteP + 0.01 * s.T end
    end
    -- +1% block: more Holy Shield procs (until its charges run out), Reckoning swings and their seals
    local blockP = 0
    if c.shield and blk < 1 - avoid then
      local more = 0.01 * swings
      if shield and blocks < procCap then blockP = blockP + more * landS * hs.threat * h * cs * (hs.base * L + hs.coef * sp) end
      if reckRate < 1 / 1.5 then blockP = blockP + more * K.reck * c.t("Reckoning") * landM * (perSwing * cm * all + landS * sealDmg * h * cs) end
    end
    -- hit past the melee cap still helps the spells (softHit): keep both parts for ItemValue
    c.protHit = { full = hitM + hitS, spell = hitS, miss = E.miss, smiss = E.smiss }

    -- Mana: priced over one bar (horizon H), in spell damage: 1 mana = manaW spell damage, x how
    -- much of your spending Shield Specialization's block refunds leave uncovered (need).
    local pool = 20 * L + 1.5 * L * L                      -- ~6600 at 60 (guess, the sheet replaces it)
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    local spend = (coMul > 0 and E.cons * co.cost * L / co.dur or 0) + (shield and hs.cost * L / hs.cd or 0)
      + juRate * ju.cost * L + strikes * sk.cost * L
    local refund = K.ssMana * c.t("Shield Specialization") * pool
      * math.min(blocks + ((c.t("Shieldsworn") > 0 and c.shield) and strikes * landM or 0), 1 / K.ssICD)
    local need = (spend > 0) and math.max(0, math.min(1, 1 - refund / spend)) or 0
    local mana = manaW * need * dSP
    local spiMana = K.spi * (E.pulls * E.fight * E.out5 + (E.pulls - 1) * math.max(E.gap - K.lag, 0))
    local intMul = 1 + 0.02 * c.t("Divine Intellect")

    local agiCrit = ratingPer(CRIT_PER.PALADIN.agi, L)
    local w = {
      ap = dAP, wdps = dW, sp = dSP, sp_Holy = dSP,
      sp_Shadow = 0, sp_Fire = 0, sp_Nature = 0, sp_Frost = 0, sp_Arcane = 0, heal = 0,
      critp = critM + critS, critr = (critM + critS) / ratingPer(14, L),
      agi = critM / agiCrit,
      int = intMul * (15 * mana + critS / ratingPer(CRIT_PER.PALADIN.int, L)),
      spi = mana * spiMana, mp5 = mana * H / 5,
      hitp = hitM + hitS, hitr = (hitM + hitS) / ratingPer(10, L),
      expp = expP, expr = expP / ratingPer(10, L),
      haster = hasteP / ratingPer(10, L),
      blockp = blockP, blockr = blockP / ratingPer(5, L),
    }
    w.str = (2 * dAP) * (1 + 0.02 * c.t("Divine Strength"))
    local parts = {}
    for _, s in ipairs(S) do parts[s.name] = s.T end
    return w, math.max(U, 1), { parts = parts, horizon = H, enc = E, need = need, spend = spend, refund = refund,
      blocks = blocks, hsProcs = hsProcs, land = { m = landM, r = landR, s = landS } }
  end,

  -- Block chance without Holy Shield: the sheet's, less the 30% Holy Shield adds while it is up
  -- (the model adds Holy Shield by its uptime). A hidden buff (in combat) keeps the last state seen.
  hsSeen = false,
  baseBlock = function(c)
    local P = PROFILES.protpaladin
    local b = c.block or 5
    local has = CalHook.HasBuff and CalHook.HasBuff("player", "Holy Shield")
    if has ~= nil then P.hsSeen = has end
    if c.t("Holy Shield") > 0 and P.hsSeen then b = b - 100 * P.K.shield.block end
    return math.max(b, 0)
  end,

  -- Survival part: as PROFILES.protection's, with Holy Shield for Shield Block and the
  -- paladin's own talents (Toughness is armor from items here, not Stamina).
  survival = function(c)
    local K, L = PROFILES.protpaladin.K, c.level or 60
    local hpPerSta = 15                             -- Dec 1, 2026 hotfix (was 10)
    if UnitHPPerStamina then
      local ok, v = pcall(UnitHPPerStamina, "player")
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then hpPerSta = v end
    end
    local hp = math.max(c.hp or 0, 100)
    local mob = L + (L >= 60 and 3 or 2)
    local armor = math.max(c.armor or 0, 0)
    local dr0, dr1 = ArmorDR(armor, mob), ArmorDR(armor + 100, mob)
    local phys = 0.9
    local armorW = phys * (dr1 - dr0) / 100 / (1 - dr0)
    local avoid = math.min(((c.dodge or 0) + (c.parry or 0) + 5) / 100, 0.6)
    local perPct = K.avoid * phys * 0.01 / (1 - avoid)
    local avgHit = (L >= 60) and K.bossHit or (20 + 5 * L)
    local bv = c.shield and (c.blockTotal or c.blockValue or 0) or 0
    local hsUp = (c.shield and c.t("Holy Shield") > 0) and Uptime(c, "Holy Shield", K.hsUp) or 0
    local blocked = c.shield and math.min(1 - avoid, PROFILES.protpaladin.baseBlock(c) / 100 + K.shield.block * hsUp) or 0
    local blockFrac = math.min(bv / avgHit, 1)
    local s = {
      sta = hpPerSta / hp,
      armor = armorW * (1 + 0.02 * c.t("Toughness")),   -- Toughness: +2% armor from items a rank
      agi = 2 * armorW + perPct / 20,
      dodgep = perPct, parryp = perPct,
      blockp = c.shield and perPct * blockFrac or 0,
      blockv = blocked * phys / avgHit / (1 - avoid),
    }
    s.str = c.shield and s.blockv / 20 or 0                 -- 20 Strength = 1 block value
    s.def = 0.04 * (3 * perPct + s.blockp)                  -- past the crit cap: dodge, parry, miss, block
    s.dodger = s.dodgep / ratingPer(12, L)
    s.parryr = s.parryp / ratingPer(15, L)
    s.blockr = s.blockp / ratingPer(5, L)
    s.defr = s.def
    return s, { hp = hp, mob = mob, dr = dr0, avoid = avoid, staHP = hpPerSta, avgHit = avgHit, parry = true }
  end,

  weights = function(c, manaW)
    local P = PROFILES.protpaladin
    local thr, U, x = P.threat(c, manaW)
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
    local _, U, x = PROFILES.protpaladin.threat(c, DB.manaCare)
    local p = x.parts
    return { { "White hits", p.white, "gold" }, { "Seal of Fury", p.seal, "orange" }, { "Holy Strike", p.strike, "teal" },
      { "Holy Shield", p.shield, "blue" }, { "Consecration", p.cons, "purple" }, { "Judgement", p.judge, "green" } }, U,
      "Righteous Fury: all threat x1.8, Holy threat x1.9 on top. That is why spell damage is your best threat stat."
  end,
}
