-- Combat profile (PROFILES.combat). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CritMul, MeleeCaps, meleeBase, ratingPer = ns.ARMOR_W, ns.CritMul, ns.MeleeCaps, ns.meleeBase, ns.ratingPer

PROFILES.combat = {
  name = "Combat", class = "ROGUE", tree = 2, unit = "Attack Power",
  weapons = "dual", icon = "Ability_BackStab",
  defaultCaps = MeleeCaps,
  agiCrit = 29, agiAP = 1,
  weights = function(c, manaW)
    local dws = c.t("Dual Wield Specialization")
    local ohMul = 0.5 * (1 + 0.25 * dws)        -- off-hand: 50% damage, +50% at 2/2
    local D, p = meleeBase(c, c.wdps + c.ohdps * ohMul)
    -- about three quarters of a rogue's damage can crit for double; Lethality raises ability crits
    local critPct = p * 0.74 * CritMul(1 + 0.1 * c.t("Lethality") * 0.6, c.crit)
    local hitPct = p * 0.75
    local expPct = p * 0.92
    return {
      str = 1, ap = 1,
      agi = 1 + critPct / 29 + 2 * ARMOR_W,
      sta = 0.15, wdps = 16, ohdps = 14 * ohMul,
      critp = critPct, critr = critPct / ratingPer(14, c.level),
      hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
      expp = expPct, expr = expPct / ratingPer(10, c.level),
      haster = p * 0.52 / ratingPer(10, c.level),
      int = 0, spi = 0.02, mp5 = 0, sp = 0, pierce = 0, armor = ARMOR_W,
    }, D
  end,
  talentHit = function(c) return c.t("Precision") end,
  talentExp = function(c) return c.t("Weapon Expertise") end,
  softHit = { extra = 19, factor = 0.4 },       -- dual-wield white hits miss more
}
