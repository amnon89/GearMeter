-- Enhancement profile (PROFILES.enhancement). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local EnhWeights, MeleeCaps = ns.EnhWeights, ns.MeleeCaps

PROFILES.enhancement = {
  name = "Enhancement", class = "SHAMAN", tree = 2, unit = "Attack Power",
  weapons = "2h", icon = "Spell_Nature_LightningShield",
  defaultCaps = MeleeCaps,
  -- level 60: past the 8% melee cap, hit still helps your spells up to 17%
  softHit = function(c)
    if c.level < 60 then return nil end
    local _, _, x = EnhWeights(c, 0, false)
    return { extra = 9, factor = x.soft }
  end,
  other = function(c)
    local _, _, x = EnhWeights(c, 0, false)
    return x.spell, "Spells"
  end,
  agiCrit = 20, intCrit = 59.2,
  weights = function(c, manaW) return EnhWeights(c, manaW, false) end,
  intAP = function(c) return (1 + 0.02 * c.t("Ancestral Knowledge")) * c.t("Mental Dexterity") / 3 end,
  intAPName = "Mental Dexterity",
}
