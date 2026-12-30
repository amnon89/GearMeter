-- Arcane Mage profile (PROFILES.arcane). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CalHook, CritMul, KnowsSpell, Mix, Uptime, ratingPer, DB = ns.ARMOR_W, ns.CalHook, ns.CritMul, ns.KnowsSpell, ns.Mix, ns.Uptime, ns.ratingPer, ns.DB

-- Arcane Mage. Checked against SixtySim (WoWSims Forever, 33/15/3 and 32/16/3, 26 Nov 2026) and
-- MythicSim (engine a667dce84, 32/16/3, 24-27 Nov 2026). Derivation: docs/profile-drafts/arcane.md.
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.arcane = {
  -- base damage over spell power coefficient at 60, Dec 22, 2026 tuning included
  BASE = { ab = 627, am = 692, py = 767, fx = 1151, fbl = 701, ig = 701 },
  awMul = 1.19,                       -- Arcane Wrath's base damage
  name = "Arcane Mage", class = "MAGE", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Holy_MagicalSentry",
  spSchool = 7, intCrit = 59.5,   -- school 7 = Arcane for GetSpellBonusDamage
  -- The hit cap is the miss chance of the encounter the weights are for (as in PROFILES.frost).
  defaultCaps = function(level)
    local prof = PROFILES.arcane
    return { hit = prof.miss(level, prof.ctxFor(level, CalHook.For("arcane"))), exp = 0 }
  end,
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T      fight length, sec            G     time out of combat before the next fight, sec
  --   gapW   how much of G goes to getting back mana you will need (0 = every fight starts full)
  --   miss   your spell miss chance before hit
  --   abUp   share of the fight the Arcane Blast buff is up   stk  its stacks while it is up
  --   aoe    Arcane Explosion share      fs  Flamestrike share     opener  Frostbolt share (slow)
  --   pyro   how often you open with a Pyroblast cast before the pull (1 = every fight)
  -- raid:    one level 63 boss, 2.5 min, four stacks kept up (SixtySim: buff up 91% of the fight)
  -- dungeon: 5-man pulls of level 61-62 mobs, 40 sec; trash is Arcane Explosion and Flamestrike
  -- party:   a group outdoors, 20 sec fights, some Arcane Explosion (no context records it yet)
  -- solo:    one mob of your level, 25 sec, then 20 sec of walking or drinking; 1-3 Arcane Blasts
  --          and let the stacks drop (Icy Veins leveling), Frostbolt to slow
  -- Values are guesses except raid abUp (SixtySim log) and the miss chances. See arcane.md, sec. 4.
  enc = {
    raid    = { T = 150, G = 0,  gapW = 0,   miss = 17, abUp = 0.91, stk = 3.4, aoe = 0,    fs = 0,    opener = 0,    pyro = 1 },
    dungeon = { T = 40,  G = 15, gapW = 0.5, miss = 6,  abUp = 0.5,  stk = 3.0, aoe = 0.40, fs = 0.10, opener = 0,    pyro = 0.3 },
    party   = { T = 20,  G = 10, gapW = 0.5, miss = 4,  abUp = 0.6,  stk = 2.5, aoe = 0.20, fs = 0,    opener = 0.04, pyro = 0 },
    solo    = { T = 25,  G = 20, gapW = 1,   miss = 4,  abUp = 0.7,  stk = 2.2, aoe = 0,    fs = 0,    opener = 0.08, pyro = 0 },
  },
  -- the game meter's spell names -> the parts below; anything else (wand, Holy Smite off-hand,
  -- trinket procs, Frost Nova) is "other": damage that does not grow with spell power
  spells = {
    ["Arcane Blast"] = "ab", ["Arcane Missiles"] = "am", ["Arcane Wrath"] = "aw", ["Arcane Explosion"] = "ae",
    ["Pyroblast"] = "py", ["Fire Blast"] = "fx", ["Scorch"] = "fx", ["Fireball"] = "fbl", ["Ignite"] = "ig",
    ["Flamestrike"] = "fs", ["Frostbolt"] = "fr", ["Blizzard"] = "bz", ["Cone of Cold"] = "cc",
  },

  -- Which encounter the weights are for: the gear context you score for when solo, dungeon and
  -- raid are kept apart (/gm contexts on), else raid at 60 and solo below it. With the split off
  -- every fight is filed under "solo", so cal.ctx says nothing about the encounter then. The
  -- party row takes effect once a party context records fights. Measured fight length and
  -- downtime are blended in by how much data there is (cal.b) either way.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  miss = function(level, ctx)
    if (level or 0) < 60 and ctx == "raid" then return 6 end   -- a low-level "raid" is dungeon mobs
    return (PROFILES.arcane.enc[ctx] or PROFILES.arcane.enc.solo).miss
  end,
  encounter = function(c)
    local prof, cal = PROFILES.arcane, c.cal
    local ctx = prof.ctxFor(c.level, cal)
    local d = prof.enc[ctx] or prof.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    e.miss = prof.miss(c.level, ctx)
    return e
  end,

  -- Your mana bar and your Intellect as the character sheet shows them (Arcane Mind included),
  -- secret-safe, with a by-level guess when the game won't say. A set comparison moves both by
  -- the set's Intellect (x Arcane Mind; 15 mana a point).
  stats = function(c)
    local L = c.level
    local pool, int = 30 * L + 1.2 * L * L, 1.6 * L + 0.075 * L * L
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    if UnitStat then
      local ok, _, v = pcall(UnitStat, "player", 4)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then int = v end
    end
    local d = c.gearDelta and c.gearDelta.int
    if d then
      local gi = d * (1 + 0.02 * c.t("Arcane Mind"))
      int = math.max(0, int + gi)
      pool = math.max(100, pool + 15 * gi)
    end
    return pool, int
  end,

  -- Your damage, split by spell. Each spell's own base is its base damage / its spell-power
  -- coefficient (Forever client data via wowsims/forever and wowfdb): Arcane Blast 236 / 0.429,
  -- Arcane Missiles 175 / 0.286 a missile, Arcane Wrath (451 + 5% of your mana) / 1.0, Pyroblast
  -- 795 / 1.15, Fire Blast 453 / 0.429, Arcane Explosion 248.5 / 0.143. The Dec 22, 2026 tuning
  -- raised the bases: Arcane Blast +14%, Missiles +13%, Wrath +19% (not its 5% of mana), Fireball
  -- +13%, Pyroblast +11%, Fire Blast +9% (the ratios below include it). Lower ranks follow the
  -- Frost draft's Frostbolt fit; Arcane Wrath has its own rank table.
  -- abI is the spell damage one point of sheet Intellect gives through Arcane Blast's stacks.
  -- Returns the shares, D (damage in spell-power units: +1 spell power = +1/D of your damage)
  -- and the Arcane, Fire, Frost and Arcane Wrath parts of what spell power adds.
  parts = function(c, e, pool, int, abI)
    local prof = PROFILES.arcane
    local L = c.level
    local sc = math.max(0.162 * L * L, 5.5 * L) / 583
    local mb = c.t("Missile Barrage")
    local abT = c.t("Arcane Blast") > 0 and L >= 20
    local awT = c.t("Arcane Wrath") > 0 and L >= 25
    local pyT = c.t("Pyroblast") > 0 and L >= 20
    local s = { am = 0, ab = 0, aw = 0, ae = 0, py = 0, fx = 0, fbl = 0, ig = 0, fs = 0, fr = 0, bz = 0, cc = 0, other = 0 }
    local aoe = (L >= 14) and e.aoe or 0
    local fs = (L >= 16) and e.fs or 0
    -- Single target (SixtySim 1 min, Holy Smite taken out): Arcane Missiles on Missile Barrage
    -- 35.7%, Arcane Wrath 26.3%, the pre-pull Pyroblast 4.4% (one cast, so less in longer fights),
    -- Arcane Blast the rest. Past 1 min mana runs short and Fireball fills at four stacks (SixtySim
    -- Arcane share 0.94 -> 0.85). Heating Up (Icy Veins' build) adds Fire Blast on cooldown and a
    -- Pyroblast every third stack. Without Arcane Blast, Missile Barrage procs only from
    -- Fireball/Frostbolt/Wrath (13.5%, as for Frost) and Frostbolt is the filler.
    s.am = (L >= 8) and (0.05 + (abT and 0.307 or 0.085) * mb / 2) or 0
    s.aw = awT and 0.263 or 0
    local pre = pyT and 0.044 * e.pyro * math.min(1, 60 / e.T) or 0
    s.py = pre
    s.fbl = abT and 0.10 * math.max(0, math.min(1, (e.T - 60) / 60)) or 0
    s.fx = 0.005
    if pyT and c.t("Heating Up") > 0 then s.fx = s.fx + 0.06; s.py = s.py + 0.10 end
    s.fr = e.opener
    local rest = math.max(0, 1 - s.am - s.aw - s.py - s.fbl - s.fx - s.fr)
    if abT then s.ab = rest else s.fr = s.fr + rest end
    local st = 1 - aoe - fs                         -- packs: Arcane Explosion and Flamestrike first
    for key, v in pairs(s) do s[key] = v * st end
    s.ae, s.fs = aoe, fs
    pre = pre * st
    -- your own spell mix, once the Combat tab has seen enough of it (AoE grinding lands here)
    local cal = c.cal
    if cal and cal.srcShare then
      local meas, seen = { am = 0, ab = 0, aw = 0, ae = 0, py = 0, fx = 0, fbl = 0, ig = 0, fs = 0, fr = 0, bz = 0, cc = 0, other = 0 }, 0
      for name, v in pairs(cal.srcShare) do
        if type(v) == "number" then
          local key = prof.spells[name] or "other"
          meas[key] = meas[key] + v
          seen = seen + v
        end
      end
      if seen > 0.5 then
        for key, v in pairs(meas) do s[key] = Mix(s[key] or 0, v / seen, cal.b or 0) end
        pre = math.min(pre, s.py)
      end
    end
    local wb = (L >= 60 and 451) or (L >= 48 and 300 + 2.4 * (L - 48)) or (L >= 36 and 187 + 2.3 * (L - 36))
      or (120 + 1.4 * math.max(0, L - 25))           -- Arcane Wrath ranks 1-4 (25/36/48/60), + per level
    local B = prof.BASE
    local base = { ab = B.ab * sc, am = B.am * sc, aw = prof.awMul * wb + 0.05 * pool, ae = 1738 * sc, py = B.py * sc,
      fx = B.fx * sc, fbl = B.fbl * sc, ig = B.ig * sc, fs = 2000 * sc, fr = 583 * sc, bz = 3476 * sc, cc = 2659 * sc }
    -- spell damage while you fight: the sheet, plus what the Arcane Blast stacks give
    local sp = math.max(c.sp or 0, 0) + abI * int
    local inv, arc, fire, frost, aw = 0, 0, 0, 0, 0
    for key, b in pairs(base) do
      local x = (s[key] or 0) / (b + sp)
      inv = inv + x
      if key == "ab" or key == "am" or key == "aw" or key == "ae" then arc = arc + x
      elseif key == "py" or key == "fx" or key == "fbl" or key == "ig" or key == "fs" then fire = fire + x
      else frost = frost + x end
      if key == "aw" then aw = x end
    end
    inv = math.max(inv, 1e-6)
    s.pre = pre                                      -- the pre-pull Pyroblast: haste doesn't add it
    return s, 1 / inv, arc / inv, fire / inv, frost / inv, aw / inv
  end,

  weights = function(c, manaW)
    local prof = PROFILES.arcane
    local L = c.level
    local e = prof.encounter(c)
    local pool, int = prof.stats(c)
    -- Arcane Blast: each stack is 12% of your Intellect as spell damage for every spell, 18 sec
    -- from the first stack. Average stacks = stacks while up x measured uptime (Combat tab).
    local abR = (L >= 20) and c.t("Arcane Blast") or 0   -- 1 with the talent; rescaled if the 12% changes
    local stacks = (abR > 0) and e.stk * Uptime(c, "Arcane Blast", e.abUp) or 0
    local abI = 0.12 * abR * stacks
    local s, D, arc, fire, frost, awF = prof.parts(c, e, pool, int, abI)
    local p = D / 100
    local other = s.other or 0

    -- Crit. Arcane Mind: an Arcane crit hits for 200% at 5/5. Fire crits hit for 150% and Ignite
    -- adds 40% of that (as in PROFILES.fire). Incineration adds 2% a point to Arcane Blast and Fire
    -- Blast. The sheet's Arcane crit holds Arcane Impact, which Fire spells don't get (Critical Mass
    -- instead). Pyroblast's DoT and Flamestrike's burn don't crit. With Heating Up a Fire Blast
    -- crit is a second stack, worth half a crit more. More crit already means each 1% adds less.
    local cr = c.crit or 0
    local bA = 0.5 * (1 + 0.2 * c.t("Arcane Mind"))
    local bF = 0.5 + 1.5 * 0.08 * c.t("Ignite")
    local inc = 2 * c.t("Incineration")
    local crF = cr - 2 * c.t("Arcane Impact") + 2 * c.t("Critical Mass")
    local hu = (c.t("Heating Up") > 0 and c.t("Pyroblast") > 0) and 0.5 or 0
    local function cm(b, x) return (x < 100) and CritMul(b, math.max(x, 0)) or 0 end
    local critPct = p * (s.ab * cm(bA, cr + inc) + s.am * cm(bA, cr) + s.aw * cm(bA, cr) + s.ae * cm(bA, cr)
      + s.py * 0.73 * cm(bF, crF) + s.fx * cm(bF + hu, crF + inc) + s.fbl * cm(bF, crF) + s.fs * 0.5 * cm(bF, crF)
      + (s.fr + s.bz + s.cc) * cm(0.5, cr))
      + manaW * 10 * c.t("Master of Elements") * fire          -- Fire crits refund mana (3-target build)

    -- Hit, against this encounter's own miss chance (17% raid boss, 6% dungeon, 4% your level).
    -- A missed Arcane Blast still adds its stack and rolls Missile Barrage (SixtySim), so only the
    -- procs from spells that must land are lost with the miss: Wrath/Fireball's share (1/8 of the
    -- procs with Arcane Blast, all of them without), at the 76% net gain of a free Missiles channel.
    local hn = c.hitNow or 0
    local hitPct = 0
    if hn < e.miss then
      local landed = (abR > 0) and 0.125 or 1
      hitPct = p / (1 - (e.miss - hn) / 100) * (1 - other) * (1 + 0.76 * s.am * landed)
    end

    -- Mana, priced over how long one mana bar lasts in this encounter (as in PROFILES.frost).
    -- Arcane burns more per second than Frost: each Arcane Blast stack adds the base cost again,
    -- and Arcane Explosion is cast every global cooldown. Mage Armor (50%, from 34) and Arcane
    -- Meditation (17% a point) keep up to all of your Spirit regen running while you cast.
    local rate = L * (1.8 + 0.5 * stacks) * (1 - 0.02 * c.t("Arcane Concentration")) * (1 + s.ae + 0.5 * s.fs)
    local n = e.gapW > 0 and math.max(1, math.min(8, pool / (rate * e.T))) or 1
    local H = n * (e.T + e.gapW * e.G)
    local evo = 0
    if L >= 20 then
      evo = (e.gapW > 0) and math.min(1, H / 480) or math.min(1, math.max(0, (e.T - 60) / 120))
    end
    local armor = (KnowsSpell("Mage Armor") or L >= 60) and 0.5 or 0
    local castRegen = math.min(1, armor + 0.5 * c.t("Arcane Meditation") / 3)
    local SPI = 0.125                                 -- mana per sec per Spirit (6.25 + Spirit/8)
    local intMul = 1 + 0.02 * c.t("Arcane Mind")

    local w = {
      sp = 1, sp_Arcane = arc, sp_Fire = fire, sp_Frost = frost,
      -- Intellect: mana (15 a point, Evocation half counted), crit (59.5 a 1%), Arcane Blast's
      -- stacks (abI spell damage a point) and Arcane Wrath (5% of the 15 mana = 0.75 spell damage
      -- on Wrath only), all x Arcane Mind's +10% Intellect
      int = intMul * (15 * manaW * (1 + 0.5 * evo) + critPct / ratingPer(59.5, L) + abI + 0.75 * awF),
      spi = manaW * (SPI * n * (castRegen * e.T + e.gapW * e.G) + 8 * evo) + 0.02,
      mp5 = manaW * H / 5, sta = 0.1,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      -- haste: 1% more casts (not the pre-pull Pyroblast), and 1% more of the mana they cost
      haster = math.max(0.3 * p, p * (1 - other) * (1 - (s.pre or 0)) - manaW * 0.01 * rate * n * e.T) / ratingPer(10, L),
      pierce = p * 0.185 * (1 - other), armor = ARMOR_W * 0.5,
      wanddps = L < 60 and 0.4 or 0.1,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }
    -- third value: for display/tests only (Weights() only reads x.model, which is absent here)
    return w, D, { enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H, shares = s,
      stacks = stacks, abInt = abI, int = int, pool = pool }
  end,
  talentHit = function(c) return 2 * c.t("Precision") end,   -- 2/4/6% to every school since Oct 28
}
