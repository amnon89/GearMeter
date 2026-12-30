-- Fire Mage profile (PROFILES.fire). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CritMul, SpellCaps, SpellHitMul, Uptime, casterBase, ratingPer = ns.ARMOR_W, ns.CritMul, ns.SpellCaps, ns.SpellHitMul, ns.Uptime, ns.casterBase, ns.ratingPer

-- Fire Mage. Checked against MythicSim (16/32/3) and SixtySim's Fire weights.
PROFILES.fire = {
  -- base damage per level in spell power units: 7.8, not 7, since the Dec 22, 2026 tuning (estimate)
  perLevel = 7.8,
  name = "Fire Mage", class = "MAGE", tree = 2, unit = "spell power",
  weapons = "caster", icon = "Spell_Fire_FireBolt02",
  defaultCaps = SpellCaps, spSchool = 3, intCrit = 59.5,
  weights = function(c, manaW)
    -- 7.8, not 7: the Dec 22, 2026 tuning raised Fire base damage (Fireball +13%,
    -- Scorch +12%, Pyroblast +11% on impact, Fire Blast +9%) with no coefficient change,
    -- so a bigger share of each cast is base damage and crit/hit are worth more per point.
    local D, p = casterBase(c, PROFILES.fire.perLevel)
    local ignite = 0.08 * c.t("Ignite")                  -- 40% of the crit's damage at 5/5
    local bonus = 0.5 + 1.5 * ignite                     -- a Fire crit hits for 150%, then burns
    -- the model assumes Heating Up is up about half the time; measured uptime replaces that
    local heat = 1 + 0.05 * c.t("Heating Up") * (Uptime(c, "Heating Up", 0.5) / 0.5)
    local fireCrit = c.crit or 0                         -- your sheet crit for Fire already includes Critical Mass
    local critPct = p * CritMul(bonus, fireCrit) * heat + manaW * 10 * c.t("Master of Elements")
    -- a miss also loses its Ignite and its Heating Up stack
    local hitPct = p * SpellHitMul(c) * (1 + 0.1 * c.t("Ignite") / 5 + 0.05 * c.t("Heating Up"))
    local blast = c.t("Arcane Blast") > 0 and 0.12 or 0  -- one Arcane Blast stack kept up: 12% of Intellect
    local intMul = 1 + 0.02 * c.t("Arcane Mind")
    return {
      sp = 1, sp_Fire = 0.92, sp_Arcane = (blast > 0) and 0.08 or 0.02, sp_Frost = 0,
      int = intMul * (15 * manaW + critPct / 59.5 + blast),
      spi = 0.175 * 20 * manaW * 0.5 + 0.05, mp5 = manaW * 36, sta = 0.1,
      critp = critPct, critr = critPct / ratingPer(14, c.level),
      hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
      haster = p * 0.7 / ratingPer(10, c.level),         -- faster casts, but mana runs out sooner
      pierce = p * 0.185, armor = ARMOR_W * 0.5,
      wanddps = c.level < 60 and 0.4 or 0.1,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }, D
  end,
  talentHit = function(c) return 2 * c.t("Precision") end,
}
