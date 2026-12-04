-- Healing profile (PROFILES.healing). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CritMul, ratingPer = ns.ARMOR_W, ns.CritMul, ns.ratingPer

------------------------------------------------------------------------
-- Healing (shaman). Written for an off-spec healer: it reads whatever talents
-- you actually have, so it works on Enhancement or Elemental points as well as
-- Restoration ones. Everything below is in "healing power" units: one cast heals
-- for the spell's own base divided by its share of your healing power, plus your
-- healing power. A spell's share is its cast time / 3.5, so Healing Wave's is
-- about 0.86 (Forever keeps the Classic formula).
local HealParts
do -- scoped: only HealParts reads these (main chunk's 200-local cap, see docs/engineering.md)
  -- { level learned, base healing, share of healing power, mana }
  local HEAL_WAVE = { {1,42,0.429,25}, {6,76,0.571,45}, {12,139,0.714,80}, {18,268,0.857,155},
    {24,356,0.857,200}, {32,501,0.857,265}, {40,705,0.857,340}, {48,996,0.857,440},
    {56,1366,0.857,560}, {60,1615,0.857,620} }
  local function HealSpell(c)
    local base, coef, mana = 42, 0.429, 25
    for _, r in ipairs(HEAL_WAVE) do
      if c.level >= r[1] then base, coef, mana = r[2], r[3], r[4] end
    end
    return base, coef, mana
  end

  function HealParts(c)
    local base, coef = HealSpell(c)
    local mul = (1 + 0.02 * c.t("Purification")) * (1 + 0.06 * c.t("Healing Way"))
    local own = base * mul / coef
    local D = own + math.max(c.heal or 0, 0)
    return D, own
  end
end

PROFILES.healing = {
  name = "Healing", class = "SHAMAN", tree = 3, unit = "spell power",
  weapons = "caster", icon = "Spell_Nature_MagicImmunity",
  pctLabel = "healing", healing = true,
  defaultCaps = function() return { hit = 0, exp = 0 } end,
  spSchool = 4, intCrit = 59.2,
  healParts = HealParts,
  weights = function(c, manaW)
    local D = HealParts(c)
    local p = D / 100
    -- healing that doesn't grow with your gear (totems, Water Shield) makes healing power worth less
    local scales = (c.cal and c.cal.healScales) or 1
    local mq, ak = c.t("Mental Quickness"), c.t("Ancestral Knowledge")
    -- heals crit for 150%; Tidal Mastery adds crit on heals only
    local critPct = p * CritMul(0.5, (c.crit or 0) + c.t("Tidal Mastery"))
    local w = {
      heal = scales, sp = 0, sp_Nature = 0, sp_Fire = 0, sp_Frost = 0,
      -- Mental Quickness turns 15% of Intellect per rank into healing power
      int = (1 + 0.02 * ak) * (0.15 * mq + critPct / 59.2 + 18 * manaW),
      spi = 0.175 * 25 * manaW + 0.05 + (c.t("Mindfulness") > 0 and 12 * manaW or 0),
      mp5 = manaW * 45,
      critp = critPct, critr = critPct / ratingPer(14, c.level),
      haster = p * 0.5 / ratingPer(10, c.level),
      sta = 0.3, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, hitp = 0, hitr = 0, expp = 0, expr = 0, pierce = 0,
    }
    -- same scale as the tank profiles: 10 score = 1% more healing
    for k, v in pairs(w) do w[k] = v / D * 1000 end
    return w, 1000
  end,
}
