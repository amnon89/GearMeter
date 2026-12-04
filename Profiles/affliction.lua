-- Affliction profile (PROFILES.affliction). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CritMul, SpellCaps, SpellHitMul, casterBase, ratingPer = ns.ARMOR_W, ns.CritMul, ns.SpellCaps, ns.SpellHitMul, ns.casterBase, ns.ratingPer

local function warlockWeights(c, manaW, kind)
  local D, p = casterBase(c, kind == "affliction" and 6 or 7)
  local pandemic, ruin = c.t("Pandemic"), c.t("Ruin")
  local bonus
  if kind == "affliction" then
    bonus = 0.5 * (1 + pandemic / 3)           -- DoTs can crit in Forever; Pandemic +100% at 3/3
  else
    bonus = 0.5 * (1 + ruin / 5)               -- Ruin: +100% at 5/5
  end
  local critPct = p * CritMul(bonus, c.crit)
  if kind ~= "affliction" then critPct = critPct * (1 + 0.04 * c.t("Improved Shadow Bolt")) end  -- crits also put up the Shadow debuff
  -- a missed DoT is recast and costs one cast, not its whole damage
  local hitPct = p * SpellHitMul(c) * (kind == "affliction" and 0.45 or 1)
  local manaMul = 1 + 0.05 * c.t("Fel Vitality")
  local lt = 1 + 0.1 * c.t("Improved Life Tap")
  -- share of damage by school: Affliction is mostly Shadow but Immolate is Fire;
  -- Destruction is mostly Fire with some Shadow (Shadow Bolt, Shadowburn)
  -- Destruction: Shadow Bolt build unless you took Incinerate (the Fire build)
  local fireBuild = kind ~= "affliction" and c.t("Incinerate") > 0
  local affFire = (c.level >= 60) and 0 or 0.15      -- Immolate while leveling; none in the level 60 rotation
  local sh = kind == "affliction" and (1 - affFire) or (fireBuild and 0.35 or 0.78)
  local fi = kind == "affliction" and affFire or (fireBuild and 0.65 or 0.22)
  return {
    sp = 1, sp_Shadow = sh, sp_Fire = fi,
    int = 15 * manaW * manaMul + critPct / 60.6,
    spi = 10 * manaW * lt + 0.05,
    sta = 0.2 * (1 + 0.03 * c.t("Demonic Embrace")),
    mp5 = manaW * 36,
    critp = critPct, critr = critPct / ratingPer(14, c.level),
    hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
    haster = p * (kind == "affliction" and 0.25 or (fireBuild and 0.85 or 0.7)) / ratingPer(10, c.level),
    pierce = p * 0.185, armor = ARMOR_W * 0.5,
    wanddps = c.level < 60 and 0.6 or 0.2,
    str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
  }, D
end

PROFILES.affliction = {
  name = "Affliction", class = "WARLOCK", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Shadow_DeathCoil",
  defaultCaps = SpellCaps, spSchool = 6, intCrit = 60.6,
  weights = function(c, m) return warlockWeights(c, m, "affliction") end,
  talentHit = function(c) return c.t("Suppression") end,
}
ns.warlockWeights = warlockWeights  -- Destruction shares it (loads after this file)
