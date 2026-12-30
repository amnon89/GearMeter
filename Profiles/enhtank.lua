-- Enhancement Tank profile (PROFILES.enhtank). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local EnhWeights, KnowsSpell, Mix, Uptime, ratingPer, ArmorDR, DB = ns.EnhWeights, ns.KnowsSpell, ns.Mix, ns.Uptime, ns.ratingPer, ns.ArmorDR, ns.DB

local TANK = {
  esUse = 0.5,      -- Earth Shock cast on half its cooldowns (mana)
  esThreat = 2,     -- Earth Shock threat = 2x its damage (Classic value; Forever: "high amount of threat")
  esCoef = 0.386,   -- Earth Shock spell power coefficient (Forever data)
  fnTargets = 3,    -- average pack size hit by Fire Nova
  fnUse = 0.5,      -- Fire Nova on half its cooldowns
  fnCoef = 0.143,   -- Fire Nova coefficient since Oct 15
  lsUse = 0.5,      -- Lightning Shield orbs firing half the time (recasts, Water Shield swaps)
  lsCoef = 0.33,    -- Lightning Shield coefficient (estimate, not published)
  phys = 0.85,      -- share of damage taken that is physical (estimate)
  mobLevels = 2,    -- mobs are this many levels above you (dungeon bosses)
}

local TankThreat
do -- scoped: only TankThreat reads these (main chunk's 200-local cap, see docs/engineering.md)
  -- Highest learned rank's base value at your level: { learn level, value }.
  -- Values are Forever's level-60 tooltip numbers (Wowhead Forever data).
  local function RankValue(tbl, L)
    local v = 0
    for _, r in ipairs(tbl) do if L >= r[1] then v = r[2] end end
    return v
  end
  local EARTH_SHOCK = { {4,22},{8,40},{14,71},{24,135},{36,248},{48,391},{60,548} }
  local FIRE_NOVA   = { {12,35},{22,58},{32,134},{42,207},{52,313} }
  local LIGHT_SHIELD = { {8,13},{16,24},{24,40},{32,64},{40,96},{48,134},{56,178} }

  -- Threat part of the tank score. Threat in AP units (14 AP = 1 damage per second),
  -- x 1.3 from Spirit Weapons on everything (cancels out in the %).
  -- Melee with Rockbiter + Earth Shock + Fire Nova + Lightning Shield.
  function TankThreat(c, manaW)
    local lsUp = Uptime(c, "Lightning Shield", TANK.lsUse)
    local w, Dm = EnhWeights(c, manaW, true)
    local L = c.level
    local es = KnowsSpell("Earth Shock") and RankValue(EARTH_SHOCK, L) or 0
    local fn = KnowsSpell("Fire Nova") and RankValue(FIRE_NOVA, L) or 0
    local ls = KnowsSpell("Lightning Shield") and RankValue(LIGHT_SHIELD, L) or 0
    local ils = 1 + 0.05 * c.t("Improved Lightning Shield")
    local T = TANK
    -- per-second threat, converted to AP units (x14)
    local esCD = 6 - 0.2 * c.t("Reverberation")                  -- 5/5: 5 sec cooldown
    local conc = 1 + 0.01 * c.t("Concussion")
    es = es * conc
    local esD = 14 * T.esThreat * es / esCD * T.esUse
    local fnD = 14 * fn * T.fnTargets / 10 * T.fnUse
    local lsD = 14 * ls * ils / 3.5 * lsUp
    local spES = es > 0 and 14 * T.esThreat * T.esCoef * conc / esCD * T.esUse or 0
    local spFN = fn > 0 and 14 * T.fnCoef * T.fnTargets / 10 * T.fnUse or 0
    local spLS = ls > 0 and 14 * T.lsCoef * ils / 3.5 * lsUp or 0
    local D = Dm + esD + fnD + lsD
    local sp = spES + spFN + spLS
    w.sp = sp
    w.sp_Nature = spES + spLS
    w.sp_Fire = spFN
    -- Mental Quickness: Intellect as spell damage
    w.int = w.int + 0.15 * c.t("Mental Quickness") * (1 + 0.02 * c.t("Ancestral Knowledge")) * sp
    -- Forever unifies hit and crit: they also apply to the spell share of your threat
    local spellD = D - Dm
    w.hitp = w.hitp + spellD / 100
    w.hitr = w.hitp / ratingPer(10, L)
    w.expp = w.expp                                               -- expertise is melee only
    w.critp = w.critp + spellD / 100 * 0.5                          -- spell crits: +50%
    w.critr = w.critp / ratingPer(14, L)
    -- Improved Stormstrike: each dodge or parry has a 50% (per rank) chance to reset
    -- Stormstrike. Extra Stormstrikes per second per +1% avoidance, at ~0.5 enemy
    -- swings per second, with Stormstrike on cooldown ~80% of the time.
    local iss = c.t("Improved Stormstrike")
    if iss > 0 and c.t("Stormstrike") > 0 then
      local speed = 2.5
      if UnitAttackSpeed then
        local ok, v = pcall(UnitAttackSpeed, "player")
        if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then speed = v end
      end
      local ssHit = speed * ((c.wdps or 0) + (c.ap or 0) / 14)      -- 100% weapon damage
      -- Enemy swings per second: 0.5 is the model's guess, but if the avoidance counter has
      -- seen real fights, use what actually swung at you. Killing things that die in three
      -- hits is nothing like standing in melee, and this talent is worth what your exposure
      -- says it is, not what a default assumes.
      local swings = 0.5
      local meas = c.cal and c.cal.avoid
      if meas and meas.swings >= 50 and (c.cal.fightLen or 0) > 0 then
        swings = Mix(0.5, meas.perFight / c.cal.fightLen, c.cal.b or 0)
      end
      local perPct = swings * 0.01 * 0.5 * iss * 0.8 * ssHit * 14    -- AP units per +1%
      local parry = (c.parry or 0) > 0
      w.dodgep = (w.dodgep or 0) + perPct
      w.parryp = (w.parryp or 0) + (parry and perPct or 0)
      w.dodger = (w.dodger or 0) + perPct / ratingPer(12, L)
      w.parryr = (w.parryr or 0) + (parry and perPct / ratingPer(15, L) or 0)
      w.agi = w.agi + perPct / 20
      w.def = (w.def or 0) + perPct * 0.04 * (parry and 2 or 1)
      w.defr = (w.defr or 0) + perPct * 0.04 * (parry and 2 or 1)
    end
    return w, D, { melee = Dm, es = esD, fn = fnD, ls = lsD }
  end
end

-- Survival part of the tank score: how much each stat raises your effective
-- health (damage you can take before dying, after armor and avoidance), as a
-- fraction. Uses your live health, armor, dodge, parry and block.
local function TankSurvival(c)
  local L = c.level
  local T = TANK
  local tough = 1 + 0.02 * c.t("Toughness")
  local hpPerSta = 15                               -- Dec 1, 2026 hotfix (was 10); the live API wins when it answers
  if UnitHPPerStamina then
    local ok, v = pcall(UnitHPPerStamina, "player")
    if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then hpPerSta = v end
  end
  local reinc = 1 + 0.04 * c.t("Improved Reincarnation")          -- +4% max health per rank
  local staHP = hpPerSta * tough * reinc * (c.race == "Tauren" and 1.05 or 1)
  local hp = math.max(c.hp or 0, 100)
  local mob = L + T.mobLevels
  local armor = math.max(c.armor or 0, 0)
  local dr0, dr1 = ArmorDR(armor, mob), ArmorDR(armor + 100, mob)
  local armorW = T.phys * (dr1 - dr0) / 100 / (1 - dr0)   -- +1 armor: fraction more effective health
  local parry = (c.parry or 0) > 0
  local avoid = math.min(((c.dodge or 0) + (c.parry or 0) + 5) / 100, 0.6)
  local perPct = T.phys * 0.01 / (1 - avoid)               -- +1% dodge/parry
  local avgHit = 20 + 5 * L                                 -- typical mob hit (estimate) for block value
  local blockFrac = c.shield and math.min((c.blockValue or 0) / avgHit, 1) or 0
  local s = {
    sta = staHP / hp,
    armor = armorW,
    agi = 2 * armorW + perPct / 20,                         -- 2 armor + dodge (20 Agility per 1%)
    dodgep = perPct,
    parryp = parry and perPct or 0,
    -- 1 defense = 0.04% dodge, miss, parry (if you can parry), block, and 0.04% fewer crits taken
    -- crits taken count double: a crit is 2 hits at once, the spike that kills tanks
    def = perPct * 0.04 * (2 + (parry and 1 or 0) + 2) + perPct * 0.04 * blockFrac,
    blockp = perPct * blockFrac,
    blockv = c.shield and ((c.block or 0) / 100) * T.phys / (1 - avoid) / avgHit or 0,
  }
  if c.shield then s.str = s.blockv / 20 end                -- 20 Strength = 1 block value
  s.dodger = s.dodgep / ratingPer(12, L)
  s.parryr = s.parryp / ratingPer(15, L)
  s.blockr = s.blockp / ratingPer(5, L)
  s.defr = s.def                                            -- Forever: 1 Defense Rating = 1 defense
  return s, { hp = hp, mob = mob, dr = dr0, avoid = avoid, staHP = staHP, avgHit = avgHit, parry = parry }
end

-- Tank score = threat share x (% more threat) + survival share x (% more effective
-- health), x 1000. So 10 score = 1% overall. /gm tank <survival %> sets the mix.
PROFILES.enhtank = {
  name = "Enhancement Tank", class = "SHAMAN", tree = 2, unit = "Attack Power",
  weapons = "tank", tank = true, icon = "Spell_Nature_RockBiter", pctLabel = "overall",
  threatParts = function(c)
    local _, Dt, p = TankThreat(c, DB.manaCare * 2)
    return { { "Melee (Rockbiter)", p.melee, "gold" }, { "Earth Shock", p.es, "teal" }, { "Fire Nova", p.fn, "orange" },
      { "Lightning Shield", p.ls, "blue" } }, Dt,
      "All of it x1.3 from Spirit Weapons. Spell power raises the spell parts; hit and crit help all of it."
  end,
  survival = function(c) return TankSurvival(c) end,
  defaultCaps = { hit = 5, exp = 10 },  -- from the front mobs dodge (5%) and parry (5%)
  agiCrit = 20, intCrit = 59.2,
  weights = function(c, manaW)
    local thr, Dt = TankThreat(c, manaW * 2)        -- mana is a tank's main limit
    local surv = TankSurvival(c)
    local a = math.max(0, math.min(100, DB.tankSurvival or 50)) / 100
    local w = {}
    for k, v in pairs(thr) do w[k] = (w[k] or 0) + (1 - a) * v / Dt * 1000 end
    for k, v in pairs(surv) do w[k] = (w[k] or 0) + a * v * 1000 end
    return w, 1000
  end,
  intAP = function(c) return (1 + 0.02 * c.t("Ancestral Knowledge")) * c.t("Mental Dexterity") / 3 end,
  intAPName = "Mental Dexterity",
}
