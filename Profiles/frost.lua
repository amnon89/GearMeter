-- Frost Mage profile (PROFILES.frost). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CalHook, CritMul, KnowsSpell, Mix, Uptime, ratingPer, DB = ns.ARMOR_W, ns.CalHook, ns.CritMul, ns.KnowsSpell, ns.Mix, ns.Uptime, ns.ratingPer, ns.DB

-- Frost Mage. Checked against SixtySim (WoWSims Forever engine 5a8f45e, 17/0/34, 26 Nov 2026),
-- MythicSim (engine a667dce84, 14/5/32, 24-26 Nov 2026) and wowsims/forever's own test weights.
-- Derivation and sources: docs/profile-drafts/frost.md. Its tables and helpers hang off the
-- profile itself (no new top-level local).
PROFILES.frost = {
  -- Dec 22, 2026 tuning: Arcane Missiles, Fire Blast (612, 1040 before) and Fireball (+13%)
  BASE = { am = 692, fx = 1134 }, fireballMul = 1.13,
  name = "Frost Mage", class = "MAGE", tree = 3, unit = "spell power",
  weapons = "caster", icon = "Spell_Frost_FrostBolt02",
  spSchool = 5, intCrit = 59.5,   -- school 5 = Frost for GetSpellBonusDamage
  -- The hit cap is the miss chance of the encounter the weights are for, so item hit past it
  -- scores 0 there too (a dungeon pull at 60 is 6%, not a raid boss's 17%).
  defaultCaps = function(level)
    local prof = PROFILES.frost
    return { hit = prof.miss(level, prof.ctxFor(level, CalHook.For("frost"))), exp = 0 }
  end,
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
  -- trinket procs) is "other": damage that does not grow with spell power. Fireball and
  -- Frostfire Bolt (leveling, hybrids) scale like Frostbolt but count as Fire.
  spells = {
    ["Frostbolt"] = "fb", ["Cone of Cold"] = "cc", ["Ice Lance"] = "il", ["Arcane Missiles"] = "am",
    ["Blizzard"] = "bz", ["Arcane Explosion"] = "ae", ["Fire Blast"] = "fx", ["Scorch"] = "fx",
    ["Fireball"] = "fi", ["Frostfire Bolt"] = "fi",
  },

  -- Which encounter the weights are for: the gear context you score for when solo, dungeon and
  -- raid are kept apart (/gm contexts on), else raid at 60 and solo below it (the same split the
  -- hit-cap defaults make). With the split off every fight is filed under "solo", so cal.ctx
  -- says nothing about the encounter then. Measured fight length and downtime are blended in by
  -- how much data there is (cal.b) either way.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  miss = function(level, ctx)
    if (level or 0) < 60 and ctx == "raid" then return 6 end   -- a low-level "raid" is dungeon mobs
    return (PROFILES.frost.enc[ctx] or PROFILES.frost.enc.solo).miss
  end,
  encounter = function(c)
    local prof, cal = PROFILES.frost, c.cal
    local ctx = prof.ctxFor(c.level, cal)
    local d = prof.enc[ctx] or prof.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    e.miss = prof.miss(c.level, ctx)
    return e
  end,

  -- Your damage, split by spell. Each spell's own base is its base damage / its spell-power
  -- coefficient (Forever client data via wowsims/forever): Frostbolt 475 / 0.814 at 60; Cone of
  -- Cold 343 / (0.129 + 0.07 per Winter's Chill stack); Ice Lance 148 / 0.143; Arcane Missiles
  -- 175 / 0.286 per missile (+13% base,
  -- Dec 22, 2026; Fire Blast +9% and Fireball +13% likewise); Blizzard 1168 / 0.336. Lower ranks scale with Frostbolt's.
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
      ae = 0, fx = 0, fi = 0, other = 0,
    }
    s.fb = 1 - s.cc - s.il - s.am - s.bz
    -- your own spell mix, once the Combat tab has seen enough of it (AoE grinding lands here)
    local cal = c.cal
    if cal and cal.srcShare then
      local meas, seen = { fb = 0, cc = 0, il = 0, am = 0, bz = 0, ae = 0, fx = 0, fi = 0, other = 0 }, 0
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
    local base = { fb = fb, cc = 343 * sc / (0.129 + 0.07 * wc), il = 1038 * sc, am = prof.BASE.am * sc,
      bz = 3476 * sc, ae = 1750 * sc, fx = prof.BASE.fx * sc, fi = prof.fireballMul * fb }
    local inv, arc, fire = 0, 0, 0
    for k, b in pairs(base) do
      local x = (s[k] or 0) / (b + sp)
      inv = inv + x
      if k == "am" or k == "ae" then arc = arc + x elseif k == "fx" or k == "fi" then fire = fire + x end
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
      + s.bz * cm(bF, 0) + s.ae * cm(bA, 2 * c.t("Arcane Impact")) + s.fx * cm(0.5, 2 * c.t("Incineration"))
      + s.fi * cm(0.5, 0))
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
    -- for Spirit). mp5 runs the whole horizon; Spirit runs out of combat and, with Mage Armor
    -- (50%) and Arcane Meditation (17% a point), while casting.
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
