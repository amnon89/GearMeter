-- DRAFT, not loaded by anything. The proposed PROFILES.shadow entry for UpgradeScout.lua
-- (Shadow Priest, WoW Forever). Research, derivations and the sim comparison are in
-- docs/profile-drafts/shadow.md.
--
-- WHERE IT GOES
--   Anywhere among the PROFILES entries, before the line
--       for k, p in pairs(PROFILES) do p.key = k end        (UpgradeScout.lua ~line 1328)
--   Suggested: right after PROFILES.fire (~line 1247). It only uses names that are already
--   declared above that point: KnowsSpell, ratingPer, ARMOR_W, SpellCaps, SpellHitMul,
--   CritMul, Mix, Uptime, PROFILES.
--
-- LOCALS
--   No new top-level local. The rank tables, the tunables, the live-sheet reader and the
--   model are fields of the PROFILES.shadow table; the only locals are inside functions.
--
-- NO EARLY RETURN
--   Model() has a single return at the end. Every stat is priced on every path: levels 1-3
--   (no Shadow spell yet), no Mind Flay talent (wand is the filler), no Shadowform, and the
--   mana-limited and mana-comfortable cases all fall through to the same weight table.
--
-- Changes needed OUTSIDE PROFILES are listed at the bottom of this file.

------------------------------------------------------------------------
-- Shadow Priest. Every number here is from the Forever client (ForeverDB and the Icy Veins
-- Forever database, build 1.60.1.71139, read 26 Nov 2026) unless marked as an estimate.
-- Checked against ForeverDB's simulator (9/0/42, 180 s), SixtySim / wowsims-forever
-- (14/0/37, 1-3 min), MythicSim (17/0/34, ~2 min) and DistillNote (2 min): see shadow.md.
--
-- The model builds the rotation the guides and sims agree on (Shadow Word: Pain and
-- Devouring Plague kept up, Mind Blast and Shadow Word: Death on cooldown, full Mind Flay
-- channels in every gap) as damage per second, split into the part that does not grow with
-- spell power (B) and the part that does (C x spell power). D = spell power + B / C is then
-- "your damage in spell power units", the same thing casterBase() approximates for the
-- other casters with a flat per-level number. Crit, hit and haste are % of D.
--
-- Mana is the one thing this spec cannot share with the other casters: published sims
-- disagree by a factor of 15 on Intellect (0.26 to 3.85 spell power) because some of them
-- run out of mana and some do not. So the model works out, from your own mana pool and
-- in-combat regeneration, whether the rotation runs dry over a 3 minute fight. If it does,
-- a point of mana is worth what it buys (more spells instead of wand); if it does not, the
-- addon's normal "how much mana matters" setting (manaW) is used unchanged.
------------------------------------------------------------------------
PROFILES.shadow = {
  name = "Shadow Priest", class = "PRIEST", tree = 3, unit = "spell power",
  weapons = "caster", icon = "Spell_Shadow_ShadowWordPain",
  defaultCaps = SpellCaps, spSchool = 6, intCrit = 59.5,   -- 6 = Shadow; 59.5 Int per 1% at 60 (client)
  -- Shadow Focus: +1% hit with Shadow spells per rank in Forever (was -2% resist in Classic)
  talentHit = function(c) return c.t("Shadow Focus") end,

  -- { level learned, base damage of one cast at Forever's tooltip value, mana cost }.
  -- Base damage: ForeverDB rank tables (client). Costs: Icy Veins Forever DB for the top
  -- ranks (SW:P 470, MB 350, MF 205, DP 985, SW:D 175/205/250/340, Starshards 50); lower
  -- ranks use Classic's costs, which the top ranks match exactly (estimate).
  ranks = {
    -- Mind Blast: 1.5 sec cast, 8 sec cooldown, coefficient 0.429 at every rank
    mb  = { {10,39,50},{16,68,80},{22,101,110},{28,151,150},{34,196,185},{40,258,225},{46,324,265},{52,405,310},{58,485,350} },
    -- Shadow Word: Pain: damage over 18 sec, 0.2 per 3 sec tick (1.2 over 18 sec), ticks can crit
    swp = { {4,30,25},{10,60,50},{18,108,95},{26,180,155},{34,288,230},{42,426,305},{50,582,385},{58,762,470} },
    -- Mind Flay (talent): 3 sec channel, 0.167 per tick (0.5 per cast), ticks can crit
    mf  = { {20,63,45},{28,102,70},{36,153,100},{44,225,135},{52,294,165},{60,390,205} },
    -- Devouring Plague (baseline in Forever): 24 sec, 24 sec cooldown, 0.1 per tick (0.8), can crit
    dp  = { {20,128,215},{28,232,350},{36,344,495},{44,488,645},{52,656,810},{60,848,985} },
    -- Shadow Word: Death (baseline, new): instant, 18 sec cooldown, coefficient 0.43
    swd = { {32,295,175},{40,370,205},{48,403,250},{56,448,340} },
    -- Starshards (Night Elf racial, Arcane): 6 sec channel, 30 sec cooldown, 1.0 per cast.
    -- Costs above rank 1 are Classic's (estimate).
    ss  = { {10,162,50},{18,300,85},{26,528,140},{34,762,185},{42,1068,240},{50,1440,300},{58,1800,350} },
  },

  -- Tunables. Each is a judgment call or an estimate, kept in one place on purpose.
  tune = {
    T = 180,          -- seconds the mana budget must cover (a 3 min boss); also 1 mp5 = T/5 mana,
                      -- the same 36 every other profile uses
    refresh = 0.5,    -- seconds lost re-applying Shadow Word: Pain after it falls off
    dpGap = 3,        -- Devouring Plague recast every 27 sec, not 24 (SixtySim: 2.0 casts a minute)
    mbWait = 0.6,     -- Mind Blast waits for the Mind Flay channel to finish (SixtySim: 7.9 a minute)
    swdGap = 0.75,    -- Shadow Word: Death on cooldown (SixtySim: 3.2 a minute)
    ramp = 0.3,       -- mana: 0 = enough by 15% or more, 1 = short by 15% or more, linear between
    dotMiss = 0.4,    -- a missed DoT costs a recast (a GCD and part of a tick), not its whole damage
    wandMax = 0.3,    -- at most 30% of the time is spent wanding when short; the rest is drinking
    finish = 0.08,    -- below 60, time spent finishing mobs with the wand
    consum = 1500,    -- at 60: mana from one potion or rune per boss (estimate)
    bow = 33,         -- at 60: Blessing of Wisdom mp5, only used when the sheet can't be read
    darkSac = 1600,   -- Undead Dark Sacrifice at 60: 1600 mana + your Spirit (SixtySim's figure)
  },

  _last = {},         -- last clean live readings (the sheet goes secret in combat)

  -- highest rank learned at level L (the trainer sells every rank at its level)
  Row = function(tbl, L)
    local r
    for _, x in ipairs(tbl) do if L >= x[1] then r = x end end
    return r
  end,

  -- Max mana, mana regen per second while casting, and Spirit, from the character sheet.
  -- GetChar() does not carry these yet (see "Outside PROFILES" 6); this reads them the way
  -- EnhWeights reads UnitAttackSpeed, plus a secret-value guard: in combat the client hands
  -- these back as secret numbers that throw on comparison, so the last clean reading is
  -- reused. Returns nil for anything it can't read; the model then estimates it.
  Live = function(c)
    local last = PROFILES.shadow._last
    local function clean(k, ok, v, allowZero)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number"
        and (v > 0 or (allowZero and v == 0)) then
        last[k] = v
        return v
      end
      return last[k]
    end
    local mana, regen, spi = c.mana, c.manaRegenCast, c.spi
    local fromSheet = false
    if mana == nil and UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      mana = clean("mana", ok, v)
      fromSheet = mana ~= nil
    end
    if regen == nil and GetManaRegen then
      local ok, _, v = pcall(GetManaRegen)       -- (not casting, casting) per second
      regen = clean("regen", ok, v, true)
    end
    if spi == nil and UnitStat then
      local ok, _, v = pcall(UnitStat, "player", 5)
      spi = clean("spi", ok, v)
    end
    return mana, regen, spi, fromSheet
  end,

  Model = function(c, manaW)
    local P = PROFILES.shadow
    local K, T = P.ranks, P.tune
    local L, t = c.level, c.t
    local gcd = 1.5
    local form = t("Shadowform") > 0
    -- Shadow damage multipliers. They scale every Shadow spell alike, so they only matter
    -- against the wand and Starshards. Shadow Weaving: 2% x 5 stacks, ~95% of a fight at 3/3.
    local gm = (form and 1.1 or 1) * (1 + 0.02 * t("Darkness")) * (1 + 0.032 * t("Shadow Weaving"))
    local td = 1 + 0.01 * t("Twin Disciplines")        -- instants: SW:P, DP, SW:D (+5% at 5/5)
    local bonus = form and 1 or 0.5                    -- Shadowform: Shadow crits deal 200%
    local costMul = form and 0.5 or 1                  -- Shadowform: Shadow spells cost 50% less
    local inst = costMul * (1 - 0.1 * t("Mental Agility") / 3)
    local x = 0.1 * t("Improved Mind Flay")            -- each tick 20% more than the last at 2/2
    local imf = (1 + (1 + x) + (1 + x) * (1 + x)) / 3  -- 3.64 / 3 = +21% per channel
    local hasMF = t("Mind Flay") > 0 and L >= 20

    -- the rotation, per second of fight: time used, damage (B + C x spell power), mana
    local ab, used = {}, 0
    local function add(k, rate, secs, base, coef, mul, cost, arcane)
      ab[#ab + 1] = { k = k, secs = secs * rate, B = base * rate * mul, C = coef * rate * mul,
        cost = cost * rate, arcane = arcane }
      used = used + secs * rate
    end
    local r = P.Row(K.swp, L)
    if r then
      local dur = 18 + 3 * t("Improved Shadow Word: Pain")   -- one more tick per rank
      add("swp", 1 / (dur + T.refresh), gcd, r[2] * dur / 18, 1.2 * dur / 18, gm * td, r[3] * inst)
    end
    r = P.Row(K.dp, L)
    if r then
      add("dp", 1 / (24 + T.dpGap), gcd, r[2], 0.8, gm * td,
        r[3] * inst * (1 - 0.25 * t("Devouring Contagion")))   -- -50% cost at 2/2
    end
    r = P.Row(K.mb, L)
    if r then
      local cd = 8 - 0.5 * t("Improved Mind Blast")            -- 5.5 sec at 5/5
      add("mb", 1 / (1.5 + cd + (hasMF and T.mbWait or 0.3)), 1.5, r[2], 0.429, gm, r[3] * costMul)
    end
    r = P.Row(K.swd, L)
    if r then add("swd", 1 / (18 + T.swdGap), gcd, r[2], 0.429, gm * td, r[3] * inst) end
    if c.race == "NightElf" and KnowsSpell("Starshards") then
      r = P.Row(K.ss, L)
      if r then add("ss", 1 / 31, 6, r[2], 1.0, 1, r[3], true) end   -- Arcane: no Shadow bonuses
    end
    local rest = math.max(0, 1 - used)
    local wandFill, mf = 0, nil
    r = hasMF and P.Row(K.mf, L)
    if r then
      add("mf", rest / 3, 3, r[2] * imf, 0.5 * imf, gm, r[3] * costMul)
      mf = ab[#ab]
    else
      wandFill = rest            -- no Mind Flay yet: the wand fills the gaps
    end

    local B, C, Car, dem, hs = 0, 0, 0, 0, 0
    for _, a in ipairs(ab) do
      B, C, dem = B + a.B, C + a.C, dem + a.cost
      if a.arcane then Car = Car + a.C end
      if a.k ~= "mf" and a.k ~= "ss" then hs = hs + a.secs end   -- time haste can shorten
    end
    if C <= 0 then C, B = 0.1, 2 * L end   -- levels 1-3: nothing learned yet but Smite (rough)
    local SP = math.max(c.sp or 0, 0)
    local Dsp = SP + B / C                 -- spell damage in spell power units

    local sh, tot = {}, 0
    for _, a in ipairs(ab) do sh[a.k] = a.B + a.C * SP; tot = tot + sh[a.k] end
    for k, v in pairs(sh) do sh[k] = v / math.max(tot, 1e-9) end
    local dotShare, arcShare = (sh.swp or 0) + (sh.dp or 0), sh.ss or 0
    local miss = math.max(0, ((L >= 60) and 17 or 4) - (c.hitNow or 0)) / 100
    local HK = (1 - miss) * (1 + (c.crit or 0) / 100 * bonus)

    -- Mana budget over T seconds: pool + regen while casting + extras, against the rotation.
    local intMul = (1 + 0.02 * t("Mental Strength")) * (c.race == "Gnome" and 1.05 or 1)
    local medF = 0.5 * t("Meditation") / 3            -- 17/33/50% of regen while casting
    local u = 0
    if t("Spirit Tap") > 0 then u = Uptime(c, "Spirit Tap", (L >= 60) and 0.05 or 0.35) end
    local diM = 1 + 0.03 * t("Dark Inspiration") * Uptime(c, "Dark Inspiration", 0.95)
    local mana, regen, spi, fromSheet = P.Live(c)
    spi = spi or (2.3 * L + 0.2 * SP)                 -- estimate when the sheet can't be read
    local spRegen = spi * diM / 8 + 6.25              -- Spirit/4 + 12.5 per 2 sec, outside the 5 sec rule
    regen = regen or (medF * spRegen + ((L >= 60) and T.bow / 5 or 0))
    local stExtra = u * math.max(0, spRegen - medF * spRegen)   -- Spirit Tap: x2 Spirit, 50% while casting
    if mana and fromSheet and c.gearDelta then mana = mana + 15 * intMul * (c.gearDelta.int or 0) end
    mana = mana or (22.9 * L + 15 * intMul * (2.2 * L + 0.3 * SP))   -- base mana + estimated Intellect
    local ds = 0
    if c.race == "Scourge" and KnowsSpell("Dark Sacrifice") then ds = T.darkSac * L / 60 + spi end
    local S = math.max(mana, 100) + T.T * (regen + stExtra) + ((L >= 60) and T.consum or 0) + ds
    local demand = math.max(dem * T.T, 1)
    local xs = (demand - S) / demand                  -- > 0: the rotation runs dry
    local f = math.max(0, math.min(1, 0.5 + xs / T.ramp))
    local cal = c.cal
    if cal and cal.manaScore then f = Mix(f, cal.manaScore, cal.b or 0) end   -- your own fights
    local short = math.max(0, xs)
    local wandExtra = math.min(short, T.wandMax)
    local aC = 1 - wandExtra                          -- share of the rotation you can afford

    local W0 = (c.rdps or 0) * (1 + 0.125 * t("Wand Specialization"))
    local wandTime = wandFill + (1 - wandFill) * wandExtra + ((L < 60) and T.finish or 0) * (1 - wandFill)
    local spellRate = aC * C * HK                     -- damage per second per spell power
    local D = Dsp + wandTime * W0 / spellRate
    -- value of one mana when short: it buys spells instead of wand (or instead of drinking)
    local wandSP = W0 / (C * HK)
    local disp = (short > 0) and math.min(1, T.wandMax / short) or 1
    local mFull = math.max(0, Dsp - wandSP * disp) / S
    local manaV = math.max(manaW, f * mFull)

    local critPct = Dsp / 100 * ((1 - arcShare) * CritMul(bonus, c.crit)
      + arcShare * CritMul(0.5, c.crit))
    local hitPct = Dsp / 100 * SpellHitMul(c)
      * ((1 - dotShare) + dotShare * (T.dotMiss + (1 - T.dotMiss) * f))
    -- haste only shortens Mind Blast and the GCDs; the time it frees goes to Mind Flay
    local fill = mf and ((mf.B + mf.C * SP) / math.max(rest, 0.01) / C) or wandSP
    local hastePct = 0.01 * hs * fill * (1 - 0.5 * f)
    local perSpi = aC * ((1 - u) * medF + u * 2 * math.max(medF, 0.5)) + 0.4 * (1 - aC)

    local w = {
      sp = 1, sp_Shadow = (C - Car) / C, sp_Arcane = Car / C, sp_Fire = 0, sp_Frost = 0, sp_Nature = 0,
      int = intMul * (15 * manaV + critPct / ratingPer(59.5, L)),
      spi = manaV * (T.T / 8 * diM * perSpi + ((ds > 0) and 1 or 0))
        + 0.016 * t("Spiritual Guidance") + 0.05,
      mp5 = manaV * T.T / 5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      haster = hastePct / ratingPer(10, L),
      pierce = Dsp / 100 * 0.185 * (1 - 0.9 * (sh.swp or 0)),   -- SW:P ticks meet a tenth of resistance
      wanddps = wandTime / spellRate,
      sta = 0.1, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }
    -- diagnostics only (Weights reads x.model / x.spell, which this leaves nil on purpose)
    return w, D, { mana = { pool = mana, supply = S, demand = demand, short = f, value = manaV,
      regen = regen, wand = wandTime }, shares = sh }
  end,

  weights = function(c, manaW) return PROFILES.shadow.Model(c, manaW) end,
}

------------------------------------------------------------------------
-- CHANGES NEEDED OUTSIDE PROFILES (not part of the block above)
------------------------------------------------------------------------
--
-- 1) ORDER (~line 1329). Append "shadow" after the other priest keys (the Holy draft
--    appends "discipline", "holypriest"):
--      local ORDER = { "enhancement", "enhtank", "healing", "protection", "elemental", "feral",
--        "affliction", "destruction", "combat", "beastmastery", "fire", "discipline", "holypriest", "shadow" }
--
-- 2) AUTO (ActiveProfile do-block, ~line 1347). Forever's tree order is 1 Discipline,
--    2 Holy, 3 Shadow Magic (ForeverDB talent calculator, client 1.60.1.71139):
--      PRIEST  = { "discipline", "holypriest", "shadow" },
--    Ties go to the lower tree (the loop uses >); every Shadow build (13/0/38, 15/3/33,
--    9/0/42, 14/0/37) has its most points in tree 3, so nothing else is needed for them.
--    DECISION FOR THE LEAD: with 0 talent points (levels 1-9) the fallback picks tree 2,
--    i.e. Holy. A priest under 10 is soloing with Smite, SW:P and a wand, which is a damage
--    job; I'd add PRIEST to the fallback:
--      best = (class == "SHAMAN" and 2) or (class == "WARLOCK" and 1) or (class == "HUNTER" and 1)
--        or (class == "PRIEST" and 3) or 2
--    The Holy draft expects tree 2 here; pick one.
--
-- 3) TREES.PRIEST (TreePoints do-block, ~line 497). REQUIRED, and shared with the
--    Discipline and Holy drafts (theirs lists the same 52 names; add it once):
--      PRIEST = {
--        { "Power in Light","Wand Specialization","Twin Disciplines","Silent Resolve","Holy Precision","Mental Strength","Martyrdom","Mental Agility","Inner Focus","Improved Power Word: Shield","Meditation","Improved Inner Fire","Improved Mana Burn","Soul Warding","Penance","Renewed Hope","Divine Aegis","Power Infusion" },
--        { "Twilight Focus","Improved Renew","Holy Specialization","Spell Warding","Divine Fury","Holy Nova","Blessed Recovery","Inspiration","Holy Reach","Improved Healing","Searing Light","Holy Binding","Litany of Light","Spirit of Redemption","Spiritual Guidance","Spiritual Healing","Prayer of Mending" },
--        { "Shadow Focus","Blackout","Spirit Tap","Improved Mind Blast","Improved Shadow Word: Pain","Shadow Reach","Improved Psychic Scream","Mind Flay","Improved Mind Flay","Dark Inspiration","Vampiric Embrace","Shadow Weaving","Silence","Devouring Contagion","Early Demise","Darkness","Shadowform" },
--      },
--
-- 4) TALENT_CHECKS.PRIEST (CheckTalents do-block, ~line 339). Merge with the Holy draft's
--    list. Values at max rank as the Forever tooltips state them; every one is used
--    linearly in rank above, so talentFactor scales it correctly:
--        { "Shadow Focus", "Shadow spells by (%d+)%%", 5 },
--        { "Improved Mind Blast", "by ([%d%.]+) sec", 2.5 },      -- needs the "sec" case the Holy draft notes
--        { "Improved Shadow Word: Pain", "by (%d+) sec", 6 },
--        { "Improved Mind Flay", "deals (%d+)%% more", 20 },
--        { "Shadow Weaving", "(%d+)%% chance", 100 },
--        { "Darkness", "Shadow damage done by (%d+)%%", 10 },
--        { "Dark Inspiration", "Spirit by (%d+)%%", 15 },
--        { "Devouring Contagion", "Devouring Plague by (%d+)%%", 50 },
--        { "Spirit Tap", "Spirit by (%d+)%%", 100 },
--        { "Mental Agility", "instant cast spells by (%d+)%%", 10 },
--        { "Wand Specialization", "Wands by (%d+)%%", 25 },
--      (Meditation, Mental Strength, Twin Disciplines and Spiritual Guidance are already in
--      the Holy draft's list.)
--
-- 5) Combat measurement (Cal section). Without these the Combat tab can't tell a Shadow
--    priest's damage school and its buff uptimes stay at the model's guesses:
--    a) SCHOOLS (~line 3641): add to Shadow
--         "Mind Flay", "Mind Blast", "Shadow Word: Pain", "Devouring Plague", "Shadow Word: Death",
--         "Shadowguard", "Touch of Weakness"
--       and to Arcane: "Starshards". (Unlisted spells count as "Other" and are left out, so
--       a partial list is safe, just less informative.)
--    b) WATCH (~line 3651):
--         shadow = { { "player", "Spirit Tap" }, { "player", "Dark Inspiration" } },
--       The model already reads both through Uptime().
--    c) Optional, Weights notes list (~line 1714): add { "Spirit Tap", 0.05 } and
--       { "Dark Inspiration", 0.95 } so a measured difference shows on the Talents tab.
--
-- 6) Optional, GetChar (~line 1552): carry the mana sheet on c, through its num() guard,
--    so the profile doesn't have to read it itself:
--      c.mana = num("mana", UnitPowerMax and UnitPowerMax("player", 0))   (+ 15 x d.int for a set)
--      c.manaRegenCast = select(2, GetManaRegen())                         (via num)
--      c.spi = num("spi", select(2, UnitStat("player", 5)))
--    Live() uses c.mana / c.manaRegenCast / c.spi when they exist. If c.mana is added, the
--    set adjustment must be done there (Live only adjusts what it read itself).
--
-- 7) Optional, Sets SET_HINT (~line 1401):
--      shadow = { "shadow", "dps", "damage", "dmg" },
--    The name words alone ("shadow", "priest") would let "priest" match a set called
--    "Priest heal" when no set says "shadow".
--
-- 8) Weights (~line 1749) adds 15 x manaCare x 0.05 to Intellect for Gnomes. This profile
--    already prices the Gnome +5% Intellect itself (intMul), against its own mana value,
--    so a Gnome gets that small generic extra twice (at most 0.02 spell power). Harmless;
--    skip PRIEST there if you want it exact.
