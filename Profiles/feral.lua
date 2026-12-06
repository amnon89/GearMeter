-- Feral (Cat) profile (PROFILES.feral). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CritMul, MeleeCaps, meleeBase, ratingPer = ns.ARMOR_W, ns.CritMul, ns.MeleeCaps, ns.meleeBase, ns.ratingPer

PROFILES.feral = {
  name = "Feral (Cat)", class = "DRUID", tree = 2, unit = "Attack Power",
  weapons = "any", icon = "Ability_Racial_BearForm",
  defaultCaps = MeleeCaps,
  other = function() return 0.22, "Bleeds and ability base damage" end,
  agiCrit = 20, agiAP = 1, intCrit = 60,
  -- #179: the paw keeps the weapon's DPS (MythicSim engine forms.rs), but only white swings
  -- and Shred/Claw use it; Rip, Rake and Ferocious Bite don't. MythicSim Feral EP: weapon
  -- damage 3.31 / Attack Power 0.36 = 9.2 AP per weapon DPS.
  wdpsAP = 9.2,
  wdpsWhy = "your paws swing with your weapon's DPS; Rip, Rake and Ferocious Bite don't use it (1 DPS = 9.2 AP)",
  weights = function(c, manaW)
    local wAP = PROFILES.feral.wdpsAP
    local D, p = meleeBase(c, c.wdps * wAP / 14)
    -- about 22% of a cat's damage (bleeds, ability base damage) doesn't grow with Attack Power
    D = D / 0.78; p = D / 100
    local ni, hotw = c.t("Natural Instinct"), c.t("Heart of the Wild")
    local critPct = p * CritMul(1 + 0.1 * ni, c.crit)   -- Natural Instinct: +20% crit bonus at 2/2
    local hitPct = p * 0.52                             -- most of a missed ability's energy comes back
    return {
      str = 2 * (1 + 0.04 * hotw), ap = 1,
      agi = 1 + critPct / 20 + 2 * ARMOR_W,
      int = 15 * manaW * 0.3, spi = 0.02, mp5 = manaW * 8,
      sta = 0.15, wdps = wAP,
      critp = critPct, critr = critPct / ratingPer(14, c.level),
      hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
      expp = hitPct * 0.97, expr = hitPct * 0.97 / ratingPer(10, c.level),
      haster = p * 0.42 / ratingPer(10, c.level),
      sp = 0, pierce = 0, armor = ARMOR_W * 2,
    }, D
  end,
  strMul = function(c) return 1 + 0.04 * c.t("Heart of the Wild") end,
}
