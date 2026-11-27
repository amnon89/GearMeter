-- docs/profile-drafts/arcane.lua  (draft, 27 Nov 2026 - not loaded by the addon)
--
-- PROFILES.arcane: Arcane Mage (Arcane with a Fire sub-spec, 32/16/3 or 33/15/3 at 60; any
-- Arcane-heavy build while leveling). Paste the block marked [1] into UpgradeScout.lua right after
-- PROFILES.frost (before the `for k, p in pairs(PROFILES) do p.key = k end` line). It adds NO
-- top-level local: its tables and helpers hang off the profile itself (enc, spells, encounter,
-- stats, parts). Every upvalue it uses (PROFILES, Mix, Uptime, CritMul, ratingPer, KnowsSpell,
-- SpellCaps, ARMOR_W) is declared above PROFILES.fire already. No path in weights() returns early.
--
-- No shared helper changes. Blocks [2] to [7] are changes OUTSIDE PROFILES, written as comments.
-- [2] (AUTO) and [3] (ORDER) are needed for the profile to be picked; [4] to [7] are recommended.
-- Derivation, sources and the comparison tables: docs/profile-drafts/arcane.md.

------------------------------------------------------------------------
-- [1] the profile
------------------------------------------------------------------------
-- Arcane Mage. Checked against SixtySim (WoWSims Forever, 33/15/3 and 32/16/3, 26 Nov 2026) and
-- MythicSim (engine a667dce84, 32/16/3, 24-27 Nov 2026). Derivation: docs/profile-drafts/arcane.md.
PROFILES.arcane = {
  name = "Arcane Mage", class = "MAGE", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Holy_MagicalSentry",
  defaultCaps = SpellCaps, spSchool = 7, intCrit = 59.5,   -- school 7 = Arcane for GetSpellBonusDamage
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

  -- Which encounter the weights are for: what the Combat tab measured for the gear context you
  -- score for, else the context you chose (c.ctx, see the Frost draft's [5]), else raid at 60 and
  -- solo below it. Measured fight length and downtime are blended in by cal.b.
  encounter = function(c)
    local prof, cal = PROFILES.arcane, c.cal
    local ctx = (cal and cal.ctx) or c.ctx or (((c.level or 0) >= 60) and "raid" or "solo")
    local d = prof.enc[ctx] or prof.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    if (c.level or 0) < 60 and ctx == "raid" then e.miss = 6 end   -- a low-level "raid" is dungeon mobs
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
  -- 795 / 1.15, Fire Blast 453 / 0.429, Arcane Explosion 248.5 / 0.143. Lower ranks follow the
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
    local base = { ab = 550 * sc, am = 612 * sc, aw = wb + 0.05 * pool, ae = 1738 * sc, py = 691 * sc,
      fx = 1056 * sc, fbl = 620 * sc, ig = 620 * sc, fs = 2000 * sc, fr = 583 * sc, bz = 3476 * sc, cc = 2659 * sc }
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

------------------------------------------------------------------------
-- [2] AUTO (inside the ActiveProfile do-block), replace the MAGE line:
------------------------------------------------------------------------
--     MAGE    = { "arcane", "fire", "frost" },
-- Most points decides, a tie goes to the lower tree (the loop uses >), so:
--   32/16/3, 33/15/3, 31/17/3 (every Arcane sim build), 25/25/1 -> arcane
--   16/32/3 (MythicSim Fire), 0/29/22 Frostfire, 17/31/3 -> fire
--   18/0/33, 10/5/36 -> frost
-- Today map[1] is false, so a mage with most points in Arcane gets NO profile at all.
-- The no-talents fallback (`... or 2`, Fire) is left alone.

------------------------------------------------------------------------
-- [3] ORDER: tree order inside the class
------------------------------------------------------------------------
-- local ORDER = { "enhancement", "enhtank", "healing", "protection", "elemental", "feral",
--   "affliction", "destruction", "combat", "beastmastery", "arcane", "fire", "frost" }

------------------------------------------------------------------------
-- [4] Combat tab: measure the Arcane Blast buff's uptime (Cal block, WATCH table). Without it
--     the stacks stay at the encounter default.
------------------------------------------------------------------------
--     arcane = { { "player", "Arcane Blast" }, { "player", "Missile Barrage" }, { "player", "Clearcasting" }, { "player", "Arcane Power" } },
-- Optional disclosure in Weights() (the `for _, b in ipairs({ { "Shield Block", 0.7 } ...` list):
--     { "Arcane Blast", 0.91 }   -- the raid default; solo/dungeon assume less (see enc)

------------------------------------------------------------------------
-- [5] INFO.fire note (now wrong): replace
--     "Chosen automatically with most points in Fire (or /us profile fire). Arcane has no profile yet."
--   with
--     "Chosen automatically with most points in Fire (or /us profile fire). With more points in Arcane than in Fire, the Arcane profile is used instead."
------------------------------------------------------------------------

------------------------------------------------------------------------
-- [6] TALENT_CHECKS.MAGE (only after reading the live tooltips: a pattern that matches the wrong
--     number rescales c.t()). Candidate rows, values at max rank. The Arcane Blast row matters
--     most: the profile reads 0.12 x c.t("Arcane Blast"), so a changed 12% flows straight through.
--     Tooltip (wow-forever.gg, build 70755): "you gain 12% of your Intellect as Spell Damage".
------------------------------------------------------------------------
--     { "Arcane Blast", "(%d+)%% of your Intellect", 12 },
--     { "Arcane Impact", "by (%d+)%%", 6 },
--     { "Incineration", "by (%d+)%%", 10 },
--     { "Arcane Meditation", "(%d+)%% of your", 50 },
-- The existing { "Arcane Mind", "Intellect by (%d+)%%", 10 } row stays.

------------------------------------------------------------------------
-- [7] INFO.arcane (Talents tab text; INFO is declared later in the file, so this goes there).
--     REQUIRED: the Talents and Math tabs throw without it.
------------------------------------------------------------------------
--   arcane = {
--     talents = {
--       { "Arcane Blast", 1, "each cast gives 12% of your Intellect as spell damage for every spell, up to 4 stacks for 18 sec: Intellect is worth almost a point of spell damage" },
--       { "Arcane Mind", 5, "+10% Intellect, and Arcane crits hit for 200% instead of 150%: crit and Intellect are worth much more" },
--       { "Arcane Wrath", 1, "hits as if 5% of your mana were extra spell damage: Intellect is worth more" },
--       { "Missile Barrage", 2, "Arcane Blast (and half as often Wrath and Fireball) makes your next Arcane Missiles free and twice as fast: about a third of your damage" },
--       { "Arcane Impact", 3, "+2% crit per rank on Arcane spells; flat, but the crit you have lowers the value of more" },
--       { "Arcane Instability", 3, "+1% damage and crit per rank; multiplies, so it barely changes what stats are worth" },
--       { "Arcane Power", 1, "+30% damage and mana cost for 15 sec; multiplies everything" },
--       { "Presence of Mind", 1, "one instant cast every 3 min; doesn't change what stats are worth" },
--       { "Arcane Meditation", 3, "with Mage Armor all your Spirit regen keeps running while you cast: Spirit is worth more" },
--       { "Arcane Concentration", 5, "free casts: haste costs a bit less mana" },
--       { "Precision", 3, "+2% hit per rank for all spells, counted toward your hit cap" },
--       { "Incineration", 5, "+2% crit per rank on Arcane Blast and Fire Blast" },
--       { "Heating Up", 1, "Fire Blast and Pyroblast join the rotation: more of your damage is Fire" },
--       { "Ignite", 5, "Fire crits burn for 40% more: crit worth more on your Fire spells" },
--     },
--     notes = {
--       "Chosen automatically with most points in Arcane (or /us profile arcane). With more points in Fire, the Fire profile is used.",
--       "The weights are for one kind of fight: a raid boss at 60 (2.5 min, 17% to hit, four Arcane Blast stacks kept up), a dungeon pull (Arcane Explosion on trash), or one mob your level while leveling (25 sec fights, 20 sec between them, a few stacks). Once the Combat tab has 5 minutes of yours, your own fight length, downtime, spell mix and Arcane Blast uptime replace those.",
--       "Damage base = your spells' own base damage over their spell power coefficients, weighted by how much of your damage each one is (Arcane Missiles about 36%, Arcane Wrath 26%, Arcane Blast 26-33%, Fire spells the rest on a raid boss).",
--       "Intellect is close to a point of spell damage: Arcane Blast's stacks turn about 37% of it into spell damage, Arcane Wrath adds 5% of your mana, and it gives mana and crit (all +10% from Arcane Mind).",
--       "Crit: an Arcane crit hits for 200% with Arcane Mind, so 1% crit is about 0.75% damage at 60 (half that before Arcane Mind).",
--       "Hit: a missed Arcane Blast still adds its stack, so 1% hit is about 1.1% damage on a boss. Hit past the target's miss chance is worth 0 (solo at 60, Precision alone caps you).",
--       "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts in your fights. Arcane spends mana faster than the other specs, so haste costs more of it. How much mana matters at all is /us mana (or measured).",
--       "Checked against SixtySim and MythicSim at 60 (raid boss): per 1 spell damage, 1% hit 15.3-18.0, 1% crit 9.4-11.2, 1% haste 6.6-12.3, Intellect 0.93-1.05, Arcane damage 0.56-0.94. Sims assume a short raid fight; /us mana low is closest to SixtySim's 1-2 min fights.",
--       "Not modeled: Arcane Power and Presence of Mind timing, mana gems and potions, the Revelation enchant, overkill on dying mobs, and the Holy Smite off-hand (measured as 'other' once seen).",
--     },
--   },
