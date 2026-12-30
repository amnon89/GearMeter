-- Protection Warrior profile (PROFILES.protection). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local KnowsSpell, Uptime, ratingPer, ArmorDR, DB = ns.KnowsSpell, ns.Uptime, ns.ratingPer, ns.ArmorDR, ns.DB

------------------------------------------------------------------------
-- Protection Warrior. Numbers checked against the wowsims/forever sim, the
-- wowsims-based stat weights (Pre-BiS, defense cap, 5/15/31) and MythicSim's
-- threat weights (0/20/31). See INFO.<key>.talents for what is assumed.
------------------------------------------------------------------------
local PROT = {
  revAP = 0.575,      -- Revenge: 22.5% AP, with its threat modifier, per white-AP unit of threat
  revBase = 623,      -- Revenge's base damage in the same units, at level 60
  slamBV = 4.67,      -- Shield Slam: 2x block value every 6 sec, in the same units
  sunderAP = 1.74,    -- Sunder Armor / Heroic Strike threat that scales with Attack Power
  flat = { sunder = 1700, revenge = 1400, slam = 900, other = 800 },  -- flat ability threat at 60
  hit = 0.0124, exp = 0.0248,  -- +1% hit; +1% expertise (takes 1% off dodge and 1% off parry)
  blockUp = 0.7,      -- share of hits blocked with Shield Block kept up
  avoid = 0.25,       -- avoidance vs the same effective health: sims value it low for a warrior
  bossHit = 1700,     -- a level 60 boss hit after armor, for what block value saves
  defEP = 15,         -- 1 defense below the crit cap = 15 Stamina (wowsims stat weights)
}
local function ProtThreat(c)
  local L, P = c.level, PROT
  local f = L / 60
  local bv = c.shield and (c.blockTotal or c.blockValue or 0) or 0
  local white = c.ap + 14 * c.wdps
  local hasRev, hasSun = KnowsSpell("Revenge"), KnowsSpell("Sunder Armor")
  local hasSlam = c.shield and c.t("Shield Slam") > 0
  local rAP = hasRev and P.revAP * (1 + 0.2 * c.t("Improved Revenge")) or 0
  local rev = hasRev and (rAP * c.ap + P.revBase * f) or 0
  local slam = hasSlam and (P.slamBV * bv + 1003 + (L - 40) * 26) or 0
  local sun = hasSun and P.sunderAP * c.ap or 0
  local flat = f * ((hasSun and P.flat.sunder or 0) + (hasRev and P.flat.revenge or 0)
    + (hasSlam and P.flat.slam or 0) + P.flat.other)
  local U = white + rev + slam + sun + flat
  local dmg = white + rev + slam
  local apW = 1 + rAP + (hasSun and P.sunderAP or 0)
  local critp = 0.01 * dmg * (1 + 0.1 * c.t("Impale")) * 1.4   -- crits also give rage and Deep Wounds
  local hasteP = 0.01 * (white + 0.3 * (U - white))
  local w = {
    ap = apW, wdps = 14, blockv = hasSlam and P.slamBV or 0,
    critp = critp, critr = critp / ratingPer(14, L), agi = critp / 20,
    hitp = P.hit * U, hitr = P.hit * U / ratingPer(10, L),
    expp = P.exp * U, expr = P.exp * U / ratingPer(10, L),
    haster = hasteP / ratingPer(10, L),
    int = 0, spi = 0, sp = 0, mp5 = 0,
  }
  w.str = 2 * apW + w.blockv / 20              -- 1 Strength = 2 AP; 20 Strength = 1 block value
  return w, U, { white = white, rev = rev, slam = slam, sun = sun, flat = flat }
end

local function ProtSurvival(c)
  local L, P = c.level, PROT
  local hpPerSta = 15                               -- Dec 1, 2026 hotfix (was 10); the live API wins when it answers
  if UnitHPPerStamina then
    local ok, v = pcall(UnitHPPerStamina, "player")
    if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then hpPerSta = v end
  end
  local staHP = hpPerSta * (c.race == "Tauren" and 1.05 or 1)
  local hp = math.max(c.hp or 0, 100)
  local mob = L + (L >= 60 and 3 or 2)
  local armor = math.max(c.armor or 0, 0)
  local dr0, dr1 = ArmorDR(armor, mob), ArmorDR(armor + 100, mob)
  local phys = 0.9
  local armorW = phys * (dr1 - dr0) / 100 / (1 - dr0)
  local avoid = math.min(((c.dodge or 0) + (c.parry or 0) + 5) / 100, 0.6)
  local perPct = P.avoid * phys * 0.01 / (1 - avoid)
  local avgHit = (L >= 60) and P.bossHit or (20 + 5 * L)
  local bv = c.shield and (c.blockTotal or c.blockValue or 0) or 0
  local blockUp = Uptime(c, "Shield Block", P.blockUp)
  local blocked = c.shield and math.min(1, math.max(blockUp, (c.block or 0) / 100)) or 0
  local blockFrac = math.min(bv / avgHit, 1)
  local s = {
    sta = staHP / hp, armor = armorW,
    agi = 2 * armorW + perPct / 20,
    dodgep = perPct, parryp = perPct,
    blockp = perPct * blockFrac * (1 - blockUp) * 2,       -- Shield Block already covers most hits
    blockv = blocked * phys / avgHit,
  }
  if c.shield then s.str = s.blockv / 20 end
  -- past the crit cap: 0.04% dodge, parry, miss and block per point
  s.def = 0.04 * (3 * perPct + s.blockp)
  s.dodger = s.dodgep / ratingPer(12, L)
  s.parryr = s.parryp / ratingPer(15, L)
  s.blockr = s.blockp / ratingPer(5, L)
  s.defr = s.def
  return s, { hp = hp, mob = mob, dr = dr0, avoid = avoid, staHP = staHP, avgHit = avgHit, parry = true }
end

PROFILES.protection = {
  name = "Protection Warrior", class = "WARRIOR", tree = 3, unit = "Attack Power",
  weapons = "tank", tank = true, mix = 45, icon = "Ability_Warrior_DefensiveStance", pctLabel = "overall",
  -- level 60 bosses (63): 8% hit, 6.5% expertise takes dodge off the table. Leveling: 5% / 5%.
  defaultCaps = function(level)
    if level >= 60 then return { hit = 8, exp = 6.5, def = 440 } end
    return { hit = 5, exp = 5, def = 0 }
  end,
  agiCrit = 20,
  weights = function(c)
    local thr, U = ProtThreat(c)
    local surv = ProtSurvival(c)
    local a = math.max(0, math.min(100, DB.tankSurvival or 45)) / 100
    local w = {}
    for k, v in pairs(thr) do w[k] = (w[k] or 0) + (1 - a) * v / U * 1000 end
    for k, v in pairs(surv) do w[k] = (w[k] or 0) + a * v * 1000 end
    -- below the defense cap bosses can crit you: each point is worth 15 Stamina (sim weights)
    w.defcap = math.max(PROT.defEP * a * surv.sta * 1000, w.def)
    return w, 1000
  end,
  threatParts = function(c)
    local _, U, p = ProtThreat(c)
    return { { "White hits", p.white, "gold" }, { "Revenge", p.rev, "teal" }, { "Shield Slam", p.slam, "orange" },
      { "Sunder / Heroic Strike", p.sun, "blue" }, { "Flat ability threat", p.flat, "purple" } }, U,
      "All of it x1.8 from Defensive Stance (and Defiance), which doesn't change what stats are worth. Flat ability threat doesn't grow with gear."
  end,
  survival = function(c) return ProtSurvival(c) end,
}
