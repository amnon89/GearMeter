-- docs/profile-drafts/frost.lua  (draft, 26 Nov 2026 - not loaded by the addon)
--
-- PROFILES.frost: Frost Mage (Frost with Arcane filler, 18/0/33 or 17/0/34 at 60; any Frost-heavy
-- build while leveling). Paste the block marked [1] into UpgradeScout.lua right after PROFILES.fire
-- (before the `for k, p in pairs(PROFILES) do p.key = k end` line). It adds NO top-level local:
-- its tables and helpers hang off the profile itself (enc, spells, encounter, parts).
-- Every upvalue it uses (PROFILES, Mix, Uptime, CritMul, ratingPer, KnowsSpell, SpellCaps,
-- ARMOR_W) is declared above PROFILES.fire already. No path in weights() returns early.
--
-- The blocks marked [2] to [7] are changes OUTSIDE PROFILES, written as comments. [2] (AUTO) and
-- [3] (ORDER) are needed for the profile to be picked; [4] to [7] are recommended.
-- Derivation, sources and the comparison table: docs/profile-drafts/frost.md.

------------------------------------------------------------------------
-- [1] the profile
------------------------------------------------------------------------
-- Frost Mage. Checked against SixtySim (WoWSims Forever engine 5a8f45e, 17/0/34, 26 Nov 2026),
-- MythicSim (engine a667dce84, 14/5/32, 24-26 Nov 2026) and wowsims/forever's own test weights.
PROFILES.frost = {
  name = "Frost Mage", class = "MAGE", tree = 3, unit = "spell power",
  weapons = "caster", icon = "Spell_Frost_FrostBolt02",
  defaultCaps = SpellCaps, spSchool = 5, intCrit = 59.5,   -- school 5 = Frost for GetSpellBonusDamage
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T      fight length, sec            G     time out of combat before the next fight, sec
  --   gapW   how much of G goes to getting back mana you will need (0 = every fight starts full)
  --   miss   your spell miss chance before hit
  --   frozen share of Frostbolts that land on a target held by Frost Nova (Frostbite adds to it)
  --   lance  Ice Lance share added by those freezes      aoe   Blizzard share (packs)
  -- raid:    one level 63 boss, 2.5 min (the sims run 1-3 min), raid buffs, can't be frozen: Shatter
  --          only through Fingers of Frost charges. You start the fight full; Evocation is in play.
  -- dungeon: a 5-man pull of level 61-62 mobs, 40 sec, some trash freezable, Blizzard on packs.
  -- solo:    one mob of your level, 25 sec, then 20 sec of walking or drinking; freezable.
  enc = {
    raid    = { T = 150, G = 0,  gapW = 0,   miss = 17, frozen = 0,    lance = 0,    aoe = 0 },
    dungeon = { T = 40,  G = 15, gapW = 0.5, miss = 6,  frozen = 0.05, lance = 0.03, aoe = 0.15 },
    solo    = { T = 25,  G = 20, gapW = 1,   miss = 4,  frozen = 0.10, lance = 0.06, aoe = 0 },
  },
  -- the game meter's spell names -> the parts below; anything else (wand, Holy Smite off-hand,
  -- trinket procs) is "other": damage that does not grow with spell power
  spells = {
    ["Frostbolt"] = "fb", ["Cone of Cold"] = "cc", ["Ice Lance"] = "il", ["Arcane Missiles"] = "am",
    ["Blizzard"] = "bz", ["Arcane Explosion"] = "ae", ["Fire Blast"] = "fx",
  },

  -- Which encounter the weights are for: what the Combat tab measured for the gear context you
  -- score for, else the context you chose (c.ctx, see [5]), else raid at 60 and solo below it
  -- (the same split the hit-cap defaults already make). Measured fight length and downtime are
  -- blended in by how much data there is (cal.b), like every other measurement.
  encounter = function(c)
    local prof, cal = PROFILES.frost, c.cal
    local ctx = (cal and cal.ctx) or c.ctx or (((c.level or 0) >= 60) and "raid" or "solo")
    local d = prof.enc[ctx] or prof.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    if (c.level or 0) < 60 and ctx == "raid" then e.miss = 6 end   -- a low-level "raid" is dungeon mobs
    return e
  end,

  -- Your damage, split by spell. Each spell's own base is its base damage / its spell-power
  -- coefficient (Forever client data via wowsims/forever): Frostbolt 475 / 0.814 at 60; Cone of
  -- Cold 343 / (0.129 + 0.07 per Winter's Chill stack); Ice Lance 148 / 0.143; Arcane Missiles
  -- 175 / 0.286 per missile; Blizzard 1168 / 0.336. Lower ranks scale with Frostbolt's.
  -- Returns the shares, D (damage in spell-power units: +1 spell power = +1/D of your damage)
  -- and the Arcane and Fire parts of what spell power adds.
  parts = function(c, e)
    local prof = PROFILES.frost
    local L, sp = c.level, math.max(c.sp or 0, 0)
    local fb = math.max(0.162 * L * L, 5.5 * L)    -- Frostbolt's base / coefficient by rank (fit, 8 to 60)
    local sc = fb / 583
    local wc, fof = c.t("Winter's Chill"), c.t("Fingers of Frost")
    -- Cone of Cold goes out at 5 Winter's Chill stacks: a short fight wastes the last ones.
    -- SixtySim's 20% share is for a 1 min fight (24 casts, factor 0.79).
    local casts = e.T / 2.5
    local fcc = math.min(1.25, math.max(0, (casts - 5) / casts) / 0.79)
    local s = {
      cc = 0.20 * wc / 5 * fcc,
      il = c.t("Ice Lance") > 0 and (0.03 + 0.025 * fof + e.lance) or 0,
      am = 0.135 * c.t("Missile Barrage") / 2,
      bz = L >= 20 and e.aoe * (0.5 + 0.5 * c.t("Improved Blizzard") / 3) or 0,
      ae = 0, fx = 0, other = 0,
    }
    s.fb = 1 - s.cc - s.il - s.am - s.bz
    -- your own spell mix, once the Combat tab has seen enough of it (AoE grinding lands here)
    local cal = c.cal
    if cal and cal.srcShare then
      local meas, seen = { fb = 0, cc = 0, il = 0, am = 0, bz = 0, ae = 0, fx = 0, other = 0 }, 0
      for name, v in pairs(cal.srcShare) do
        if type(v) == "number" then
          local k = prof.spells[name] or "other"
          meas[k] = meas[k] + v
          seen = seen + v
        end
      end
      if seen > 0.5 then
        for k, v in pairs(meas) do s[k] = Mix(s[k] or 0, v / seen, cal.b or 0) end
      end
    end
    local base = { fb = fb, cc = 343 * sc / (0.129 + 0.07 * wc), il = 1038 * sc, am = 612 * sc,
      bz = 3476 * sc, ae = 1750 * sc, fx = 1040 * sc }
    local inv, arc, fire = 0, 0, 0
    for k, b in pairs(base) do
      local x = (s[k] or 0) / (b + sp)
      inv = inv + x
      if k == "am" or k == "ae" then arc = arc + x elseif k == "fx" then fire = fire + x end
    end
    inv = math.max(inv, 1e-6)
    return s, 1 / inv, arc / inv, fire / inv
  end,

  weights = function(c, manaW)
    local prof = PROFILES.frost
    local L = c.level
    local e = prof.encounter(c)
    local s, D, arc, fire = prof.parts(c, e)
    local p = D / 100
    local other = s.other or 0

    -- Crit. Ice Shards: a Frost crit hits for 200% at 5/5 (Arcane Missiles stay at 150% unless
    -- Arcane Mind). Fingers of Frost charges count the target as Frozen, so Shatter's +50% crit
    -- reaches some casts even on a boss: SixtySim's 17/0/34 log shows Frostbolt +11, Cone of
    -- Cold +9.4, Ice Lance +50, Arcane Missiles +15 points of crit over the sheet. Solo, Frost
    -- Nova and Frostbite freezes add to it. More crit already means each extra 1% adds less
    -- (CritMul), and a spell past 100% gains nothing.
    local sh = c.t("Shatter") / 3
    local fofU = c.t("Fingers of Frost") > 0 and math.min(3, Uptime(c, "Fingers of Frost", 0.15) / 0.15) or 0
    local fz = e.frozen * (1 + 0.4 * c.t("Frostbite"))
    local bF = 0.5 * (1 + 0.2 * c.t("Ice Shards"))
    local bA = 0.5 * (1 + 0.2 * c.t("Arcane Mind"))
    local cr = c.crit or 0
    local function cm(b, x) return (cr + x < 100) and CritMul(b, cr + x) or 0 end
    local critPct = p * (s.fb * cm(bF, sh * (11 * fofU + 50 * fz)) + s.cc * cm(bF, 9.4 * sh * fofU)
      + s.il * cm(bF, 50 * sh + 2 * c.t("Incineration"))
      + s.am * cm(bA, 15 * sh * fofU + 2 * c.t("Arcane Impact"))
      + s.bz * cm(bF, 0) + s.ae * cm(bA, 2 * c.t("Arcane Impact")) + s.fx * cm(0.5, 2 * c.t("Incineration")))
      + manaW * 10 * c.t("Master of Elements") * (1 - arc)      -- Fire/Frost crits refund mana (Fire tree)

    -- Hit, against this encounter's own miss chance (17% raid boss, 6% dungeon, 4% your level).
    -- A Frostbolt that misses also adds no Winter's Chill stack, grants no Fingers of Frost and no
    -- Missile Barrage: the procs' net gain over the Frostbolt time they replace comes with it
    -- (Cone of Cold 66%, Ice Lance 53%, Arcane Missiles 30% of their damage). Past the miss
    -- chance hit is worth nothing.
    local hn = c.hitNow or 0
    local hitPct = 0
    if hn < e.miss then
      hitPct = p / (1 - (e.miss - hn) / 100) * (1 - other) * (1 + 0.66 * s.cc + 0.53 * s.il + 0.30 * s.am)
    end

    -- Mana, priced over how long one mana bar lasts in this encounter instead of a fixed 3 min.
    -- Raid: one fight of T seconds, started full. Solo/dungeon: n fights per bar (bar / what a
    -- fight costs), each followed by gapW x G seconds of downtime that refills it. Intellect is
    -- 15 mana per bar (Evocation refills the bar once per 8 min, half counted for Intellect, half
    -- for Spirit, see the notes). mp5 runs the whole horizon; Spirit runs out of combat and,
    -- with Mage Armor (50%) and Arcane Meditation (17% a point), while casting.
    local pool = 30 * L + 1.2 * L * L                -- a mage's bar by level, when the game won't say
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    if c.gearDelta and c.gearDelta.int then pool = math.max(100, pool + 15 * c.gearDelta.int) end
    local rate = 1.8 * L * (1 - 0.05 * c.t("Frost Channeling")) * (1 - 0.02 * c.t("Arcane Concentration"))
      * (1 + 0.5 * s.bz)                             -- mana per sec while casting (108 at 60, SixtySim)
    local n = e.gapW > 0 and math.max(1, math.min(8, pool / (rate * e.T))) or 1
    local H = n * (e.T + e.gapW * e.G)
    local evo = 0
    if L >= 20 then
      evo = (e.gapW > 0) and math.min(1, H / 480) or math.min(1, math.max(0, (e.T - 60) / 120))
    end
    local armor = (KnowsSpell("Mage Armor") or L >= 60) and ((e.ctx == "solo") and 0.25 or 0.5) or 0
    local castRegen = math.min(1, armor + 0.5 * c.t("Arcane Meditation") / 3)
    local SPI = 0.125                                 -- mana per sec per Spirit (Classic mage rate)

    local w = {
      sp = 1, sp_Frost = 1 - arc - fire, sp_Arcane = arc, sp_Fire = fire,
      int = (1 + 0.02 * c.t("Arcane Mind")) * (15 * manaW * (1 + 0.5 * evo) + critPct / ratingPer(59.5, L)),
      spi = manaW * (SPI * n * (castRegen * e.T + e.gapW * e.G) + 8 * evo) + 0.02,
      mp5 = manaW * H / 5, sta = 0.1,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      -- haste: 1% more casts is 1% more damage, and 1% more of the mana a bar's worth of fights costs
      haster = math.max(0.3 * p, p * (1 - other) - manaW * 0.01 * rate * n * e.T) / ratingPer(10, L),
      pierce = p * 0.185 * (1 - other), armor = ARMOR_W * 0.5,
      wanddps = L < 60 and 0.4 or 0.1,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }
    -- third value: for display/tests only (Weights() only reads x.model, which is absent here)
    return w, D, { enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H, shares = s }
  end,
  talentHit = function(c) return 2 * c.t("Precision") end,   -- 2/4/6% to every school since Oct 28
}

------------------------------------------------------------------------
-- [2] AUTO (inside the ActiveProfile do-block), replace the MAGE line:
------------------------------------------------------------------------
--     MAGE    = { "arcane", "fire", "frost" },    -- "arcane" from the sibling draft; use false
--                                                 -- there if it lands after this one
-- The no-talents fallback (`... or 2`) keeps picking Fire for a fresh mage. Frost is the more
-- common leveling start; changing it to 3 for MAGE is a product call, not required:
--     best = (class == "SHAMAN" and 2) or (class == "WARLOCK" and 1) or (class == "HUNTER" and 1)
--       or (class == "MAGE" and 3) or 2

------------------------------------------------------------------------
-- [3] ORDER: tree order inside the class
------------------------------------------------------------------------
-- local ORDER = { "enhancement", "enhtank", "healing", "protection", "elemental", "feral",
--   "affliction", "destruction", "combat", "beastmastery", "arcane", "fire", "frost" }

------------------------------------------------------------------------
-- [4] Combat tab: measure Fingers of Frost uptime (Cal block, WATCH table), and disclose it in
--     Weights() next to the other buffs (the list at `for _, b in ipairs({ { "Shield Block", 0.7 } ...`)
------------------------------------------------------------------------
--     frost = { { "player", "Fingers of Frost" }, { "player", "Missile Barrage" }, { "player", "Frigid Power" } },
--   and add { "Fingers of Frost", 0.15 } to that Weights() list.

------------------------------------------------------------------------
-- [5] encounter context when nothing is measured yet (optional but recommended)
------------------------------------------------------------------------
-- c.cal.ctx is only there once a context has 5+ minutes of data. To honour /us gear before that,
-- inside the Cal do-block (after Cal.GearCtx):
--     CalHook.Ctx = function(key)
--       local pick = DB.gearFor and DB.gearFor[CharKey()]
--       if pick then return pick end
--       local g = Cal.GearCtx(key)
--       return CtxStore(key, g) and g or nil        -- never the bare "solo" default: at 60 that
--     end                                           -- would silently switch a raider to solo weights
-- and in GetChar, next to `c.cal = CalHook.For(prof.key)`:
--     c.ctx = CalHook.Ctx and CalHook.Ctx(prof.key) or nil

------------------------------------------------------------------------
-- [6] TALENT_CHECKS.MAGE (only after reading the live tooltips: a pattern that matches the wrong
--     number rescales c.t() for that talent). Candidate rows, values at max rank:
------------------------------------------------------------------------
--     { "Ice Shards", "bonus of your Frost spells by (%d+)%%", 100 },
--     { "Shatter", "by (%d+)%%", 50 },
--     { "Improved Cone of Cold", "by (%d+)%%", 35 },
--     { "Arcane Meditation", "(%d+)%% of your", 50 },

------------------------------------------------------------------------
-- [7] INFO.frost (Talents tab text; INFO is declared later in the file, so this goes there)
------------------------------------------------------------------------
--   frost = {
--     talents = {
--       { "Ice Shards", 5, "Frost crits hit for 200% at 5/5 instead of 150%: crit is worth twice as much" },
--       { "Shatter", 3, "+50% crit on Frozen targets; on a boss only through Fingers of Frost charges, so the crit you have lowers what more adds" },
--       { "Fingers of Frost", 2, "Chills have a 15% chance to treat the target as Frozen for your next 2 spells: Ice Lance x4 and Shatter on bosses" },
--       { "Winter's Chill", 5, "every Frostbolt that lands adds a stack; 5 stacks double your next Cone of Cold and add 35% of your spell damage to it. Hit is worth more: a miss is a lost stack" },
--       { "Improved Cone of Cold", 3, "+35% Cone of Cold; multiplies, so it doesn't change what stats are worth" },
--       { "Ice Barrier", 1, "+15% Frost damage for 1 min, +5% while the shield holds; multiplies everything Frost" },
--       { "Precision", 3, "+2% hit per rank for all spells, counted toward your hit cap" },
--       { "Missile Barrage", 2, "Frostbolt makes your next Arcane Missiles free and twice as fast: about 13% of your damage is Arcane" },
--       { "Arcane Meditation", 3, "17% of your Spirit regen per rank keeps running while you cast: Spirit is worth more" },
--       { "Frost Channeling", 3, "-5% Frost spell cost per rank: haste costs less mana" },
--       { "Incineration", 5, "+2% crit per rank on Ice Lance and Fire Blast" },
--       { "Frostbite", 3, "chills can freeze (not bosses): more of your casts are Shatter crits while leveling" },
--     },
--     notes = {
--       "Chosen automatically with most points in Frost (or /us profile frost).",
--       "The weights are for one kind of fight: a raid boss at 60 (2.5 min, can't be frozen, 17% to hit), a dungeon pull, or one mob your level while leveling (25 sec fights, 20 sec between them, 4% to hit). Once the Combat tab has 5 minutes of yours, your own fight length, downtime and spell mix replace those.",
--       "Damage base = your spells' own base damage over their spell power coefficients, weighted by how much of your damage each one is (Frostbolt about 55%, Cone of Cold 20%, Arcane Missiles 13%, Ice Lance 8% on a raid boss).",
--       "Crit: a Frost crit hits for 200% with Ice Shards. Shatter's +50% only reaches casts on a Frozen target (Fingers of Frost charges on a boss, Frost Nova and Frostbite solo), and the crit you already have lowers what more adds.",
--       "Hit: a missed Frostbolt also loses its Winter's Chill stack and its proc chances, so 1% hit is worth about 1.3% damage on a boss. Hit past the target's miss chance is worth 0 (solo at 60, Precision alone caps you).",
--       "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts in your fights, not a fixed 3 minutes. How much mana matters at all is /us mana (or measured).",
--       "Frost damage counts 86% of spell damage with Missile Barrage (Arcane Missiles are the rest), 100% without it.",
--       "Checked against SixtySim and MythicSim at 60 (raid boss): per 1 spell damage, 1% hit 11.4-17.0, 1% haste 10.9-12.5, 1% crit 8.5-9.1, Frost damage 0.85-0.86, Intellect 0.15-0.29. Sims assume a short raid fight; /us mana low matches that.",
--       "Not modeled: overkill on dying mobs, Evocation timing, Cold Snap, trinkets and the Holy Smite off-hand (measured as 'other' once seen), Blizzard's coefficient (an estimate).",
--     },
--   },
