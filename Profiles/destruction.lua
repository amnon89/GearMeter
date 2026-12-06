-- Destruction profile (PROFILES.destruction). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local SpellCaps, warlockWeights = ns.SpellCaps, ns.warlockWeights

PROFILES.destruction = {
  name = "Destruction", class = "WARLOCK", tree = 3, unit = "spell power",
  weapons = "caster", icon = "Spell_Shadow_RainOfFire",
  defaultCaps = SpellCaps, spSchool = 3, intCrit = 60.6,
  weights = function(c, m) return warlockWeights(c, m, "destruction") end,
  talentHit = function(c) return c.t("Suppression") end,
}
