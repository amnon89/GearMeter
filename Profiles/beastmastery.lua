-- Beast Mastery profile (PROFILES.beastmastery). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, KnowsSpell, Mix, RangedCaps, ratingPer = ns.ARMOR_W, ns.KnowsSpell, ns.Mix, ns.RangedCaps, ns.ratingPer

PROFILES.beastmastery = {
  petBase = 0.35,                     -- pet's share of a ranged hunter's damage (0.4 before pet auto attacks -20%)
  name = "Beast Mastery", class = "HUNTER", tree = 1, unit = "ranged Attack Power",
  weapons = "hunter", icon = "Ability_Hunter_BeastTaming",
  defaultCaps = RangedCaps,
  agiCrit = 53, agiAP = 2, apLabel = "RAP", intCrit = 60,
  -- Model: your damage = your shots + your pet. In Forever the pet gets 10% of your
  -- Attack Power and 100% of your crit chance (not your hit).
  petShare = function(c)
    if c.t("Lone Wolf") > 0 then return 0 end
    -- hunters get their pet at level 10 (Tame Beast quest)
    if c.level < 10 or not (KnowsSpell("Call Pet") or KnowsSpell("Tame Beast")) then return 0 end
    local petMul = (1 + 0.03 * c.t("Unleashed Fury")) * (c.race == "Orc" and 1.05 or 1)
      * (c.t("Bestial Wrath") > 0 and 1.075 or 1) * (1 + 0.012 * c.t("Frenzy"))
    local huntMul = 1 + 0.01 * c.t("Ranged Weapon Specialization")
    local b = PROFILES.beastmastery.petBase
    return b * petMul / (b * petMul + 0.6 * huntMul)
  end,
  weights = function(c, manaW)
    local prof = PROFILES.beastmastery
    local s = prof.petShare(c)
    if c.cal and c.cal.pet and s > 0 then s = math.max(0, math.min(0.8, Mix(s, c.cal.pet, c.cal.b))) end
    local Dh = math.max(c.rap + 14 * (c.rdps + c.ammodps), 50)
    -- fraction of total damage per 1 RAP: your shots + 10% of it for the pet
    -- (pet damage base assumed ~0.8x yours)
    local u = ((1 - s) + s * 0.1 / 0.8) / Dh
    local function pct(frac) return 0.01 * frac / u end
    local lr = 1 + 0.03 * c.t("Lightning Reflexes")
    local critMult = (1 - s) * (1 + 0.024 * c.t("Mortal Shots")) + s * (1 + 0.1 * c.t("Frenzy"))
    local critPct = pct(critMult)
    local hitPct = pct((1 - s) * 1.02)
    local rdpsW = 14 * (1 - s) / Dh / u
    local bd = c.t("Bestial Discipline")
    return {
      rap = 1, ap = 1,
      agi = 2 * lr + critPct / 53 * lr + 2 * ARMOR_W,
      str = 0.02,
      int = 15 * manaW + 0.2 * c.t("Careful Aim"),
      critp = critPct, critr = critPct / ratingPer(14, c.level),
      hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
      haster = pct((1 - s) * 0.6) / ratingPer(10, c.level),
      rangeddps = rdpsW, ammodps = rdpsW,
      mp5 = manaW * 36, spi = 0.175 * 20 * manaW + 0.05 + 5 * manaW * bd,
      sta = 0.15, armor = ARMOR_W,
      wdps = 0, ohdps = 0, sp = 0, pierce = 0, expp = 0, expr = 0,
    }, 1 / u
  end,
  intAP = function(c) return 0.2 * c.t("Careful Aim") end,
  intAPName = "Careful Aim",
  talentHit = function(c) return c.t("Surefooted") end,
}
