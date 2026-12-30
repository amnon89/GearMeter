-- Shadow Priest profile (PROFILES.shadow). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CalHook, CritMul, KnowsSpell, Mix, Uptime, ratingPer, DB = ns.ARMOR_W, ns.CalHook, ns.CritMul, ns.KnowsSpell, ns.Mix, ns.Uptime, ns.ratingPer, ns.DB

-- Shadow Priest. Derivation, sources and the sim comparison: docs/profile-drafts/shadow.md (Forever
-- client 1.60.1.71139 via ForeverDB and the Icy Veins Forever database, 26 Nov 2026). Checked
-- against ForeverDB's simulator (9/0/42, 180 s), SixtySim (14/0/37), MythicSim (17/0/34).
-- The model builds the rotation the guides and sims agree on (Shadow Word: Pain and Devouring
-- Plague kept up, Mind Blast and Shadow Word: Death on cooldown, Mind Flay in every gap) per
-- second of fight, split into damage that doesn't grow with spell power (B) and C x spell power.
-- D = spell power + B / C (+ wand time) is your damage in spell power units.
-- Mana: the sims disagree 15x on Intellect (0.26 to 3.85) because some run dry and some don't.
-- So the model works out from your own pool and regen whether one fight's rotation runs dry; if
-- it does, a point of mana is worth the spells it buys back, else /gm mana (manaW) is used. Mana
-- is priced over how long one mana bar lasts in the encounter (as PROFILES.frost).
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.shadow = {
  weaving = 0.03,                     -- Shadow Weaving per stack (Dec 7, 2026; was 0.02), 5 stacks
  mindFlay = { 0.18, 0.25 },          -- Improved Mind Flay per subsequent tick (Dec 7, 2026; was 0.10/0.20)
  name = "Shadow Priest", class = "PRIEST", tree = 3, unit = "spell power",
  weapons = "caster", icon = "Spell_Shadow_ShadowWordPain",
  spSchool = 6, intCrit = 59.5,   -- school 6 = Shadow for GetSpellBonusDamage
  -- Shadow Focus: +1% hit with Shadow spells per rank in Forever (was -2% resist in Classic)
  talentHit = function(c) return c.t("Shadow Focus") end,
  -- the hit cap is the miss chance of the encounter the weights are for (as PROFILES.frost)
  defaultCaps = function(level)
    local P = PROFILES.shadow
    return { hit = P.miss(level, P.ctxFor(level, CalHook.For("shadow"))), exp = 0 }
  end,

  -- { level learned, base damage of one cast at Forever's tooltip value, mana cost }.
  -- Base damage: ForeverDB rank tables (client). Costs: Icy Veins Forever DB for the top ranks;
  -- lower ranks use Classic's costs, which the top ranks match exactly (estimate).
  ranks = {
    -- Mind Blast: 1.5 sec cast, 8 sec cooldown, coefficient 0.429 at every rank
    mb  = { {10,39,50},{16,68,80},{22,101,110},{28,151,150},{34,196,185},{40,258,225},{46,324,265},{52,405,310},{58,485,350} },
    -- Shadow Word: Pain: 18 sec, 0.2 per 3 sec tick (1.2 over 18 sec), ticks can crit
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

  -- Tunables: judgment calls or estimates (guess) unless marked sourced; shadow.md explains each.
  tune = {
    refresh = 0.5,    -- guess: seconds lost re-applying Shadow Word: Pain after it falls off
    dpGap = 3,        -- sourced (SixtySim, 2.0 casts a minute): Devouring Plague every 27 sec, not 24
    mbWait = 0.6,     -- sourced (SixtySim, 7.9 a minute): Mind Blast waits for the Mind Flay channel
    swdGap = 0.75,    -- sourced (SixtySim, 3.2 a minute): Shadow Word: Death on cooldown
    ramp = 0.3,       -- guess: mana 0 = 15% or more to spare, 1 = 15% or more short, linear between
    dotMiss = 0.4,    -- guess: a missed DoT costs a recast (a GCD and part of a tick), not its damage
    wandMax = 0.3,    -- guess: at most 30% of the time is spent wanding when short; the rest is drinking
    consum = 1500,    -- guess: at 60, mana from one potion or rune per raid boss
    darkSac = 1600,   -- sourced (SixtySim): Undead Dark Sacrifice at 60, 1600 mana + your Spirit
  },
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T     fight length, sec          G      time out of combat before the next fight, sec
  --   gapW  share of G that refills mana you will need (0 = every fight starts full)
  --   miss  your spell miss chance before hit          tap   Spirit Tap uptime (after kills)
  --   finish share of the time spent finishing mobs with the wand
  --   bow   Blessing of Wisdom mp5 at 60, used only when the game won't say your regen
  -- raid:    one level 63 boss, 3 min (ForeverDB's sim runs 180 s, sourced; SixtySim 1-3 min),
  --          started full, a potion or rune (consum). Spirit Tap rarely procs (adds die).
  -- dungeon: a 5-man pull of level 61-62 mobs, 40 sec, short reset (all guess).
  -- solo:    one mob your level, 25 sec, then 20 sec of walking or drinking (all guess;
  --          tap and finish are the draft's leveling estimates).
  enc = {
    raid    = { T = 180, G = 0,  gapW = 0,   miss = 17, tap = 0.05, finish = 0,    bow = 33 },
    dungeon = { T = 40,  G = 15, gapW = 0.5, miss = 6,  tap = 0.15, finish = 0.04, bow = 33 },
    solo    = { T = 25,  G = 20, gapW = 1,   miss = 4,  tap = 0.35, finish = 0.08, bow = 0 },
  },
  -- Which encounter: the measured context when solo/dungeon/raid are kept apart (/gm contexts
  -- on), else raid at 60 and solo below it, as PROFILES.frost.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  miss = function(level, ctx)
    if (level or 0) < 60 and ctx == "raid" then return 6 end   -- a low-level "raid" is dungeon mobs
    return (PROFILES.shadow.enc[ctx] or PROFILES.shadow.enc.solo).miss
  end,
  encounter = function(c)
    local P, cal = PROFILES.shadow, c.cal
    local ctx = P.ctxFor(c.level, cal)
    local d = P.enc[ctx] or P.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    e.miss = P.miss(c.level, ctx)
    return e
  end,

  _last = {},         -- last clean live readings (the sheet goes secret in combat)

  -- highest rank learned at level L (the trainer sells every rank at its level)
  Row = function(tbl, L)
    local r
    for _, x in ipairs(tbl) do if L >= x[1] then r = x end end
    return r
  end,

  -- Max mana, mana regen per second while casting, and Spirit, from the character sheet. In
  -- combat the client hands these back as secret numbers that throw on comparison, so the last
  -- clean reading is reused. nil for anything it can't read; the model then estimates it.
  Live = function()
    local last = PROFILES.shadow._last
    local function clean(k, ok, v, allowZero)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number"
        and (v > 0 or (allowZero and v == 0)) then
        last[k] = v
        return v
      end
      return last[k]
    end
    local mana, regen, spi
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      mana = clean("mana", ok, v)
    end
    if GetManaRegen then
      local ok, _, v = pcall(GetManaRegen)       -- (not casting, casting) per second
      regen = clean("regen", ok, v, true)
    end
    if UnitStat then
      local ok, _, v = pcall(UnitStat, "player", 5)
      spi = clean("spi", ok, v)
    end
    return mana, regen, spi
  end,

  weights = function(c, manaW)
    local P = PROFILES.shadow
    local K, T = P.ranks, P.tune
    local L, t = c.level, c.t
    local e = P.encounter(c)
    local gcd = 1.5
    local form = t("Shadowform") > 0
    -- Shadow damage multipliers. They scale every Shadow spell alike, so they only matter
    -- against the wand and Starshards. Shadow Weaving: 3% x 5 stacks (Dec 2026, was 2%), ~95% of a fight at 3/3.
    local gm = (form and 1.1 or 1) * (1 + 0.02 * t("Darkness")) * (1 + P.weaving * 5 * 0.95 / 3 * t("Shadow Weaving"))
    local td = 1 + 0.01 * t("Twin Disciplines")        -- instants: SW:P, DP, SW:D (+5% at 5/5)
    local bonus = form and 1 or 0.5                    -- Shadowform: Shadow crits deal 200%
    local costMul = form and 0.5 or 1                  -- Shadowform: Shadow spells cost 50% less
    local inst = costMul * (1 - 0.1 * t("Mental Agility") / 3)
    local x = P.mindFlay[math.min(t("Improved Mind Flay"), 2)] or 0   -- each tick this much more than the last
    local imf = (1 + (1 + x) + (1 + x) * (1 + x)) / 3  -- 3.81 / 3 = +27% per channel at 2/2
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
    local smite = C <= 0                   -- levels 1-3: nothing learned yet but Smite (Holy; rough)
    if smite then C, B = 0.1, 2 * L end
    local SP = math.max(c.sp or 0, 0)
    local Dsp = SP + B / C                 -- spell damage in spell power units

    local sh, tot = {}, 0
    for _, a in ipairs(ab) do sh[a.k] = a.B + a.C * SP; tot = tot + sh[a.k] end
    for k, v in pairs(sh) do sh[k] = v / math.max(tot, 1e-9) end
    local dotShare, arcShare = (sh.swp or 0) + (sh.dp or 0), sh.ss or 0
    local hn = c.hitNow or 0
    local miss = math.max(0, e.miss - hn) / 100
    local HK = (1 - miss) * (1 + (c.crit or 0) / 100 * bonus)

    -- Mana over one fight of T seconds: pool + regen while casting + extras, against the rotation.
    local intMul = (1 + 0.02 * t("Mental Strength")) * (c.race == "Gnome" and 1.05 or 1)
    local medF = 0.5 * t("Meditation") / 3            -- 17/33/50% of regen while casting
    local u = 0
    if t("Spirit Tap") > 0 then u = Uptime(c, "Spirit Tap", e.tap) end
    local diM = 1 + 0.03 * t("Dark Inspiration") * Uptime(c, "Dark Inspiration", 0.95)
    local mana, regen, spi = P.Live()
    local fromSheet = mana ~= nil
    spi = spi or (2.3 * L + 0.2 * SP)                 -- estimate when the sheet can't be read
    local spRegen = spi * diM / 8 + 6.25              -- Spirit/4 + 12.5 per 2 sec, outside the 5 sec rule
    regen = regen or (medF * spRegen + ((L >= 60) and e.bow / 5 or 0))
    local stExtra = u * math.max(0, spRegen - medF * spRegen)   -- Spirit Tap: x2 Spirit, 50% while casting
    if fromSheet and c.gearDelta then mana = mana + 15 * intMul * (c.gearDelta.int or 0) end
    mana = math.max(mana or (22.9 * L + 15 * intMul * (2.2 * L + 0.3 * SP)), 100)   -- base + estimated Int
    local ds = 0
    if (c.race == "Scourge" or c.race == "Undead") and KnowsSpell("Dark Sacrifice") then ds = T.darkSac * L / 60 + spi end
    local consum = (e.ctx == "raid" and L >= 60) and T.consum or 0
    local S = mana + e.T * (regen + stExtra) + consum + ds
    local demand = math.max(dem * e.T, 1)
    local xs = (demand - S) / demand                  -- > 0: one fight runs the bar dry
    local f = math.max(0, math.min(1, 0.5 + xs / T.ramp))
    local cal = c.cal
    if cal and cal.manaScore then f = Mix(f, cal.manaScore, cal.b or 0) end   -- your own fights
    local short = math.max(0, xs)
    local wandExtra = math.min(short, T.wandMax)
    local aC = 1 - wandExtra                          -- share of the rotation you can afford

    local W0 = (c.rdps or 0) * (1 + 0.125 * t("Wand Specialization"))
    local wandTime = wandFill + (1 - wandFill) * wandExtra + e.finish * (1 - wandFill)
    local spellRate = aC * C * HK                     -- damage per second per spell power
    local D = Dsp + wandTime * W0 / spellRate
    -- value of one mana when short: it buys spells instead of wand (or instead of drinking)
    local wandSP = W0 / (C * HK)
    local disp = (short > 0) and math.min(1, T.wandMax / short) or 1
    local mFull = math.max(0, Dsp - wandSP * disp) / S
    local manaV = math.max(manaW, f * mFull)

    -- How long one bar lasts (as PROFILES.frost): raid is one fight started full; solo and
    -- dungeon run n fights on a bar (bar / what a fight costs), each followed by gapW x G
    -- seconds that refill it. Intellect is 15 mana once per bar, mp5 runs the whole horizon,
    -- Spirit runs in combat (Meditation, Spirit Tap, wand time outside the five-second rule)
    -- and in the gaps.
    local net = math.max(1, (dem - regen - stExtra) * e.T)
    local n = e.gapW > 0 and math.max(1, math.min(8, mana / net)) or 1
    local H = n * (e.T + e.gapW * e.G)
    local perSpi = aC * ((1 - u) * medF + u * 2 * math.max(medF, 0.5)) + 0.4 * (1 - aC)

    local critPct = Dsp / 100 * ((1 - arcShare) * CritMul(bonus, c.crit)
      + arcShare * CritMul(0.5, c.crit))
    -- hit, against this encounter's own miss chance; past it hit is worth nothing. A missed DoT
    -- costs a recast, not its damage, unless you are short of mana (the mana is lost too).
    local hitPct = 0
    if hn < e.miss then
      hitPct = Dsp / 100 / (1 - (e.miss - hn) / 100)
        * ((1 - dotShare) + dotShare * (T.dotMiss + (1 - T.dotMiss) * f))
    end
    -- haste only shortens Mind Blast and the GCDs; the time it frees goes to Mind Flay
    local fill = mf and ((mf.B + mf.C * SP) / math.max(rest, 0.01) / C) or wandSP
    local hastePct = 0.01 * hs * fill * (1 - 0.5 * f)

    local w = {
      sp = 1, sp_Shadow = smite and 0 or (C - Car) / C, sp_Arcane = Car / C, sp_Holy = smite and 1 or 0,
      sp_Fire = 0, sp_Frost = 0, sp_Nature = 0,
      int = intMul * (15 * manaV + critPct / ratingPer(59.5, L)),
      spi = manaV * (diM / 8 * n * (e.T * perSpi + e.gapW * e.G) + ((ds > 0) and 1 or 0))
        + 0.016 * t("Spiritual Guidance") + 0.02,
      mp5 = manaV * H / 5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      haster = hastePct / ratingPer(10, L),
      pierce = Dsp / 100 * 0.185 * (1 - 0.9 * (sh.swp or 0)),   -- SW:P ticks meet a tenth of resistance
      wanddps = wandTime / spellRate,
      sta = 0.1, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }
    -- third value: for display/tests only (Weights() only reads x.model, absent here)
    return w, D, { enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H, shares = sh, Dsp = Dsp,
      mana = { pool = mana, supply = S, demand = demand, short = f, value = manaV, regen = regen, wand = wandTime } }
  end,
}
