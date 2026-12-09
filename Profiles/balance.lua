-- Balance Druid profile (PROFILES.balance). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CalHook, CritMul, Mix, Uptime, ratingPer, DB = ns.ARMOR_W, ns.CalHook, ns.CritMul, ns.Mix, ns.Uptime, ns.ratingPer, ns.DB

-- Balance Druid. Checked against MythicSim (Rust engine 89a501bf7, the 38/0/13 board reference,
-- one level 63 boss, 2 min, pinned 3 Dec 2026: per spell power, hit rating 1.16, haste rating
-- 1.00, crit rating 0.71, Intellect 0.21, Arcane 0.62 / Nature 0.38). The spell mix is its
-- wowsims fixture production-balance-druid (41/0/10, 2 min, 3000 runs). Derivation and the
-- Forever talent changes of 25 Nov 2026: docs/profile-drafts/balance.md. Its tables and helpers
-- hang off the profile itself (no new top-level local).
PROFILES.balance = {
  name = "Balance Druid", class = "DRUID", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Nature_StarFall",
  spSchool = 7, intCrit = 60,   -- school 7 = Arcane (Starfire and Moonfire, the larger share)
  -- The hit cap is the encounter's miss chance less 1: a spell never lands more than 99% of the
  -- time (16% on a raid boss, as MythicSim has it; 5% on dungeon mobs, 3% on your level).
  defaultCaps = function(level)
    local prof = PROFILES.balance
    return { hit = prof.cap(level, prof.ctxFor(level, CalHook.For("balance"))), exp = 0 }
  end,
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T     fight length, sec            G     time out of combat before the next fight, sec
  --   gapW  how much of G goes to getting back mana you will need (0 = every fight starts full)
  --   miss  your spell miss chance before hit
  --   sf wr mfd mft is hu: damage share of Starfire, Wrath, Moonfire's hit, Moonfire's DoT, Insect
  --   Swarm, Hurricane
  -- raid:    one level 63 boss, 2 min, both DoTs up, Wrath to bank Eclipse, Starfire on the charges.
  --          Sourced: the wowsims fixture (Starfire 54.6%, Moonfire 5.0% + 13.1%, Insect Swarm
  --          15.0%, Wrath 12.2%) and MythicSim's 2 min boss.
  -- dungeon: 5-man pulls of level 61-62 mobs, 40 sec, Hurricane on packs. Guess.
  -- solo:    one mob of your level, 25 sec, then 20 sec of walking or drinking; mostly Wrath, a
  --          Starfire to open, Moonfire, Insect Swarm. Guess (Icy Veins' leveling advice).
  enc = {
    raid    = { T = 120, G = 0,  gapW = 0,   miss = 17, sf = 0.55, wr = 0.12, mfd = 0.05, mft = 0.13, is = 0.15, hu = 0 },
    dungeon = { T = 40,  G = 15, gapW = 0.5, miss = 6,  sf = 0.38, wr = 0.14, mfd = 0.07, mft = 0.11, is = 0.12, hu = 0.18 },
    solo    = { T = 25,  G = 20, gapW = 1,   miss = 4,  sf = 0.15, wr = 0.50, mfd = 0.14, mft = 0.11, is = 0.10, hu = 0 },
  },
  -- the game meter's spell names -> the parts below (Moonfire's hit and DoT share one name);
  -- anything else (forms' melee, Thorns, Entangling Roots, trinket procs) is "other"
  spells = { ["Starfire"] = "sf", ["Wrath"] = "wr", ["Moonfire"] = "mf", ["Insect Swarm"] = "is", ["Hurricane"] = "hu" },

  -- Which encounter the weights are for: the gear context you score for when solo, dungeon and
  -- raid are kept apart (/gm contexts on), else raid at 60 and solo below it (as PROFILES.frost).
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  miss = function(level, ctx)
    if (level or 0) < 60 and ctx == "raid" then return 6 end   -- a low-level "raid" is dungeon mobs
    return (PROFILES.balance.enc[ctx] or PROFILES.balance.enc.solo).miss
  end,
  cap = function(level, ctx) return PROFILES.balance.miss(level, ctx) - 1 end,
  encounter = function(c)
    local prof, cal = PROFILES.balance, c.cal
    local ctx = prof.ctxFor(c.level, cal)
    local d = prof.enc[ctx] or prof.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    e.miss = prof.miss(c.level, ctx)
    e.cap = e.miss - 1
    return e
  end,

  -- Your damage, split by spell. Each spell's own base is its base damage / its spell-power
  -- coefficient at 60: Starfire rank 7 533 / 1.0, Wrath rank 8 251 / 0.571, Moonfire rank 10
  -- 212 / 0.15 on hit and 384 / 0.52 over the DoT, Insect Swarm rank 5 186 / 0.948, Hurricane
  -- rank 3 1340 / 0.333 a target. Lower ranks scale with PROFILES.frost's Frostbolt fit.
  -- Spells you don't have yet (Moonfire 4, Starfire 20, Hurricane 40, the Insect Swarm talent)
  -- hand their share to Starfire and Wrath. Returns the shares, D (damage in spell-power units:
  -- +1 spell power = +1/D of your damage) and the Arcane part of what spell power adds.
  parts = function(c, e)
    local prof = PROFILES.balance
    local L, sp = c.level, math.max(c.sp or 0, 0)
    local s = { sf = e.sf, wr = e.wr, mfd = e.mfd, mft = e.mft, is = e.is, hu = e.hu, other = 0 }
    local free = 0
    if L < 4 then free = free + s.mfd + s.mft; s.mfd, s.mft = 0, 0 end
    if L < 20 or c.t("Insect Swarm") == 0 then free = free + s.is; s.is = 0 end
    if L < 40 then free = free + s.hu; s.hu = 0 end
    if L < 20 then s.wr = s.wr + s.sf; s.sf = 0 end
    local f = s.sf + s.wr
    if f > 0 then s.sf, s.wr = s.sf + free * s.sf / f, s.wr + free * s.wr / f else s.wr = free end
    -- your own spell mix, once the Combat tab has seen enough of it
    local cal = c.cal
    if cal and cal.srcShare then
      local meas, seen = { sf = 0, wr = 0, mf = 0, is = 0, hu = 0, other = 0 }, 0
      for name, v in pairs(cal.srcShare) do
        if type(v) == "number" then
          local k = prof.spells[name] or "other"
          meas[k] = meas[k] + v
          seen = seen + v
        end
      end
      if seen > 0.5 then
        local b = cal.b or 0
        local mf = s.mfd + s.mft
        local hitPart = (mf > 0) and s.mfd / mf or 0.28
        for _, k in ipairs({ "sf", "wr", "is", "hu", "other" }) do s[k] = Mix(s[k], meas[k] / seen, b) end
        mf = Mix(mf, meas.mf / seen, b)
        s.mfd, s.mft = mf * hitPart, mf * (1 - hitPart)
      end
    end
    local sc = math.max(0.162 * L * L, 5.5 * L) / 583
    local base = { sf = 533 * sc, wr = 440 * sc, mfd = 1413 * sc, mft = 738 * sc, is = 196 * sc, hu = 4020 * sc }
    local inv, arc = 0, 0
    for k, b in pairs(base) do
      local x = (s[k] or 0) / (b + sp)
      inv = inv + x
      if k == "sf" or k == "mfd" or k == "mft" then arc = arc + x end
    end
    inv = math.max(inv, 1e-6)
    return s, 1 / inv, arc / inv
  end,

  weights = function(c, manaW)
    local prof = PROFILES.balance
    local L = c.level
    local e = prof.encounter(c)
    local s, D, arc = prof.parts(c, e)
    local p = D / 100
    local other = s.other or 0
    local dot = s.mfd + s.mft + s.is
    local fill = s.sf + s.wr + s.hu
    local ecl = math.min(3, c.t("Eclipse"))
    -- renamed Starlight Wrath on 25 Nov 2026: read whichever name the client reports
    local iw = math.max(c.t("Improved Wrath"), c.t("Starlight Wrath"))

    -- Haste speeds every cast and the global cooldown, not the DoT ticks: the time it frees goes
    -- to Starfire and Wrath. The DoTs' recasts (Moonfire every 12 sec, Insect Swarm every 12, +1
    -- tick each with Nature's Splendor) hold their global cooldowns of the fight.
    local spl = c.t("Nature's Splendor")
    local mfOn, isOn = (s.mfd + s.mft) > 0, s.is > 0
    local gcdDot = (mfOn and 1.5 / (12 + 3 * spl) or 0) + (isOn and 1.5 / (12 + 2 * spl) or 0)
    local fillT = math.max(0.3, 1 - gcdDot)
    local hasteV = p * fill / fillT                     -- 1% haste, in spell power

    -- Crit. Vengeance: +20% crit bonus a rank on every Balance spell, ticks included (a crit
    -- hits for 200% at 5/5). Improved Moonfire +5% crit a point on Moonfire; Eclipse +7/13/20%
    -- crit on Wrath (25 Nov). Nature's Grace: a crit from a cast (not a tick) gives 10% cast
    -- speed for 3 sec, worth what that haste buys (the fixture: up 23% of a boss fight).
    local b = 0.5 * (1 + 0.2 * c.t("Vengeance"))
    local cr = c.crit or 0
    local function cm(x) return (cr + x < 100) and CritMul(b, cr + x) or 0 end
    local wrX = ({ 7, 13, 20 })[ecl] or 0
    local mfX = 5 * c.t("Improved Moonfire")
    local fsf = (s.sf + s.wr > 0) and s.sf / (s.sf + s.wr) or 0
    local csf = 3.5 - 0.1 * iw - ((ecl > 0) and 0.5 or 0)   -- Starlight Wrath and Eclipse's charges
    local cwr = 2.0 - 0.1 * iw
    local casts = fillT / (fsf * csf + (1 - fsf) * cwr) + (mfOn and 1 / (12 + 3 * spl) or 0)
    local ng = 0
    if c.t("Nature's Grace") > 0 then
      ng = hasteV * 0.3 * casts * (1 - Uptime(c, "Nature's Grace", 0.23))
    end
    local critPct = p * (s.sf * cm(0) + s.wr * cm(wrX) + (s.mfd + s.mft) * cm(mfX) + (s.is + s.hu) * cm(0)) + ng

    -- Hit, against this encounter's miss chance, up to 1% short of it (99% is the most a spell
    -- lands). A missed Starfire, Wrath or Hurricane is lost; a missed DoT costs its recast (about
    -- 60% of what the cast deals). A Wrath that misses banks no Eclipse charges either: about 1 sec
    -- of Starfire casting lost with it, as much again as the Wrath itself (at 3/3).
    local hn = c.hitNow or 0
    local hitPct = 0
    if hn < e.cap then
      hitPct = p / (1 - (e.miss - hn) / 100) * (fill + 0.6 * dot + (ecl / 3) * s.wr)
    end

    -- Mana, priced over how long one mana bar lasts in this encounter (as PROFILES.frost).
    -- About 2 mana a level a second while casting (Starfire rank 7 is 340 a 2.5 sec cast at 60);
    -- Moonglow -3% a rank, Improved Wrath -10% a rank on Wrath, Omen of Clarity a free Starfire
    -- now and then (twice as often in Moonkin Form). Spirit: 0.1 mana/sec a point out of combat,
    -- and Reflection's 5% a rank of it while casting. Intellect: 15 mana and 1/60% crit, Heart of
    -- the Wild +4% Intellect a rank.
    local pool = 30 * L + 1.2 * L * L
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    local intMul = 1 + 0.04 * c.t("Heart of the Wild")
    if c.gearDelta and c.gearDelta.int then pool = math.max(100, pool + 15 * intMul * c.gearDelta.int) end
    local wrT = fillT * (1 - fsf) * cwr / (fsf * csf + (1 - fsf) * cwr)   -- Wrath's share of casting time
    local rate = 2.0 * L * (1 - 0.03 * c.t("Moonglow")) * (1 - 0.1 * iw * wrT)
      * (1 - 0.065 * (1 + c.t("Moonkin Form"))) * (1 + 0.5 * s.hu)
    local n = e.gapW > 0 and math.max(1, math.min(8, pool / (rate * e.T))) or 1
    local H = n * (e.T + e.gapW * e.G)
    local castRegen = math.min(1, 0.05 * c.t("Reflection"))
    local SPI = 0.1

    local w = {
      sp = 1, sp_Arcane = arc, sp_Nature = 1 - arc, sp_Fire = 0, sp_Frost = 0,
      int = intMul * (15 * manaW + critPct / ratingPer(60, L)),
      spi = manaW * SPI * n * (castRegen * e.T + e.gapW * e.G) + 0.02,
      mp5 = manaW * H / 5, sta = 0.1,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      -- 1% more casts, and 1% more of the mana a bar's worth of fights costs
      haster = math.max(0.3 * p * fill, hasteV - manaW * 0.01 * rate * n * e.T) / ratingPer(10, L),
      pierce = p * 0.185 * (1 - other), armor = ARMOR_W * 0.5,
      wanddps = 0, str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }
    -- third value: for display/tests only (Weights() only reads x.model, which is absent here)
    return w, D, { enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H, shares = s, miss = e.miss,
      cap = e.cap, arcane = arc, hasteV = hasteV, ng = ng }
  end,
  talentHit = function(c) return 2 * c.t("Nature's Reach") end,   -- 2/4% spell hit
}
