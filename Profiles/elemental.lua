-- Elemental profile (PROFILES.elemental). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CritMul, SpellCaps, SpellHitMul, casterBase, ratingPer = ns.ARMOR_W, ns.CritMul, ns.SpellCaps, ns.SpellHitMul, ns.casterBase, ns.ratingPer

PROFILES.elemental = {
  name = "Elemental", class = "SHAMAN", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Nature_Lightning",
  defaultCaps = SpellCaps, spSchool = 4,
  intCrit = 59.2,
  weights = function(c, manaW)
    local D, p = casterBase(c, 7)
    local ef, ak, mq = c.t("Elemental Fury"), c.t("Ancestral Knowledge"), c.t("Mental Quickness")
    local bonus = 0.5 * (1 + ef / 5)            -- Elemental Fury: +100% crit bonus at 5/5
    local critPct = p * CritMul(bonus, c.crit) + manaW * 20       -- + Water Shield mana on crit
    local hitPct = p * SpellHitMul(c)
    local akMul = 1 + 0.02 * ak
    return {
      sp = 1, sp_Nature = 0.88, sp_Fire = 0.09, sp_Frost = 0.03,
      int = akMul * (15 * manaW + critPct / 59.2 + 0.15 * mq),
      spi = 0.175 * 20 * manaW + 0.05 + (c.t("Mindfulness") > 0 and 10 * manaW or 0),
      mp5 = manaW * 36, sta = 0.1,
      critp = critPct, critr = critPct / ratingPer(14, c.level),
      hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
      haster = p * 0.82 / ratingPer(10, c.level),
      pierce = p * 0.185, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }, D
  end,
  talentHit = function(c) return c.t("Tidal Focus") end,
}
