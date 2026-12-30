-- Enhancement profile (PROFILES.enhancement). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local EnhWeights, MeleeCaps = ns.EnhWeights, ns.MeleeCaps

PROFILES.enhancement = {
  -- Maelstrom Weapon (Dec 7, 2026): spell hit by rank, Lightning Bolt damage per stack per rank
  mwHit = { 1, 3, 5, 7, 9 }, mwBolt = 0.03,
  name = "Enhancement", class = "SHAMAN", tree = 2, unit = "Attack Power",
  weapons = "2h", icon = "Spell_Nature_LightningShield",
  defaultCaps = MeleeCaps,
  -- level 60: past the 8% melee cap, hit still helps your spells up to 17%, less Maelstrom
  -- Weapon's own 1/3/5/7/9% spell hit (Dec 2026)
  softHit = function(c)
    if c.level < 60 then return nil end
    local mw = c.t("Maelstrom Weapon")
    local extra = 9 - (PROFILES.enhancement.mwHit[math.min(mw, 5)] or 0)
    if extra <= 0 then return nil end
    local _, _, x = EnhWeights(c, 0, false)
    return { extra = extra, factor = x.soft }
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
