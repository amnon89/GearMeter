-- run291: the Dec 2026 class tuning, checked against Blizzard's published numbers. Expected values
-- are the published change applied to the pre-tuning client value, or worked by hand below; none
-- is read back from the addon's output.
--
-- Sources:
--   [S1] Dec 1 (Stamina): https://us.forums.blizzard.com/en/wow/t/wow-forever-hotfixes-december-1-2026/2403040/1
--   [S4] Dec 4/7: https://us.forums.blizzard.com/en/wow/t/class-tuning-incoming-%E2%80%93-december-4-7/2438971
--   [S15] Dec 8/11/15 (third party collection of Blizzard's notes):
--         https://www.mmo-champion.com/content/14782-WoW-Forever-Class-Tuning-and-Hotfixes
--   [S22] Dec 22 Mage: https://us.forums.blizzard.com/en/wow/t/mage-tuning-incoming-december-22/2457893
--
-- UNVERIFIED (estimates, not derivable from any published number):
--   Fire perLevel 7.8; Hunter damage shares (pet 0.35 / 0.33, hawks 0.082, shot mix 0.60/0.18/0.22),
--   which take every pet attack as an auto attack; Maelstrom Lightning Bolts going out at 5 stacks;
--   Ignite's base following Fireball's +13%; Thick Hide's per-Defense armor left as it was.
local H = dofile("./harness.lua")
H.uiMock()
local A = __EC_ALL()
local P = A.PROFILES
local failures = {}
local function section(name, fn)
  local s, e = pcall(fn)
  if not s then failures[#failures + 1] = name .. ": " .. tostring(e) end
end
local function eq(got, want, what)
  if not (type(got) == "number" and math.abs(got - want) <= 1e-6 * math.max(1, math.abs(want))) then
    error(string.format("%s: expected %.6f, got %s", what, want, tostring(got)), 0)
  end
end
local function round(x) return math.floor(x + 0.5) end
-- ranks: { level, value, ... }; `old` = pre-tuning values in rank order, `mul` = 1 + published %
local function ranks(tbl, old, mul, what)
  for i, v in ipairs(old) do
    eq(tbl[i][2], round(v * (type(mul) == "table" and mul[i] or mul)), what .. " rank " .. i)
  end
end
local function none() return 0 end

section("rogue [S4]", function()
  for _, k in ipairs({ "assassination", "subtlety" }) do
    local p = P[k]
    ranks(p.EVIS, { 28, 58, 128, 208, 318, 478, 618, 758, 958 }, 1.11, k .. " Eviscerate +11%")
    ranks(p.IP, { 15, 30, 50, 72, 100, 130 }, 1.20, k .. " Instant Poison +20%")
    ranks(p.DP, { 24, 52, 80, 108, 136 }, 1.35, k .. " Deadly Poison +35%")
    eq(p.assume.ipAP, 0.15 * 1.20, k .. " Instant Poison AP share")
    eq(p.assume.dpAP, 0.06 * 1.35, k .. " Deadly Poison AP share")
  end
  local s = P.subtlety
  ranks(s.RUPT, { 87, 150, 230, 330, 450, 580 }, 1.18, "Rupture +18%")
  ranks(s.GAR, { 144, 204, 282, 354, 462, 576 }, 1.18, "Garrote +18%")
  eq(s.assume.ruptAP, 0.24 * 1.18, "Rupture AP share")
  eq(s.assume.garAP, 0.18 * 1.18, "Garrote AP share")
  eq(s.assume.hemo, 1.45, "Hemorrhage 145%")
  eq(s.assume.hemoDagger, 2.10, "Hemorrhage with a dagger 210%")
  eq(s.assume.hemoBleed, 0.40, "Hemorrhage bleed bonus 40%")
  eq(s.assume.dmCap, 578 * 1.5, "Death Mark cap +50%")
  eq(s.assume.dmCapAP, 0.04 * 1.5, "Death Mark cap AP +50%")
  local a = P.assassination.assume
  eq(a.mutWpn, 1.0, "Mutilate 100% weapon damage")
  eq(a.mutPoisoned, 0.5, "Mutilate +50% on poisoned")
  eq(a.aggression, 0.10, "Aggression 10% a rank")
end)

section("paladin [S4, S15]", function()
  local h = P.holypaladin
  ranks(h.RANKS.HS, { 114, 156, 230, 320 }, 1.2 * 2, "Holy Shock +20% then +100%")
  for i, v in ipairs({ 730, 1000, 1340 }) do eq(h.RANKS.LV[i][4], v * 0.8, "Light's Vigil cost -20% rank " .. i) end
  eq(round(h.K.oathPer.HL * 60), 600, "Oath of Light: Holy Light 400 +50% at 60")
  eq(round(h.K.oathPer.FoL * 60), 350, "Oath of Light: Flash of Light 350 at 60")
  eq(round(h.K.oathPer.HS * 60), 600, "Oath of Light: Holy Shock 600 at 60")
  eq(h.K.illum, 0.70, "Illumination returns 70%")
  local k = P.protpaladin.K     -- "reduced by approximately 18%", kept to two or three decimals
  eq(k.seal.base, 0.49, "Seal of Fury base 0.6 x 0.82");     eq(k.seal.coef, 0.082, "Seal of Fury coef")
  eq(k.shield.base, 3.02, "Holy Shield base 3.68 x 0.82");   eq(k.shield.coef, 0.041, "Holy Shield coef")
  eq(k.judge.base, 1.64, "Judgement base 2.0 x 0.82");       eq(k.judge.coef, 0.352, "Judgement coef")

  -- Holy Paladin healing base D by hand, level 60 raid, 650 healing, with Holy Shock, Light's
  -- Vigil and Oath of Light. D = 1 / sum(share / (B + healing)), B = (base + Oath) / coefficient.
  local t = { ["Holy Shock"] = 1, ["Light's Vigil"] = 1, ["Oath of Light"] = 1 }
  local D = h.parts({ level = 60, heal = 650, t = function(n) return t[n] or 0 end }, { ctx = "raid", duty = 0.85 })
  local want = 1 / (0.45 / ((1217 + 10.0 * 60 * 0.7) / 0.714 + 650)     -- Holy Light
    + 0.38 / ((303 + 5.83 * 60 * 0.5) / 0.429 + 650)                    -- Flash of Light
    + 0.07 / ((768 + 10.0 * 60 * 0.1) / 0.429 + 650)                    -- Holy Shock
    + 0.10 / (704 / 0.143 + 650))                                       -- Light's Vigil
  eq(D, want, "Holy Paladin D")

  -- Protection: threat with no talents, no spell power, no crit, hit and expertise capped.
  local _, _, x = P.protpaladin.threat({ level = 60, t = none, ap = 0, sp = 0, wdps = 0, crit = 0, hitNow = 100, expNow = 100 }, 0)
  eq(x.parts.judge, 1.64 * 60 * 1.8 * 1.9 / 10, "Judgement threat/s: base x Righteous Fury / 10 s")
  eq(x.parts.seal, 0.49 * 60 * 1.8 * 1.9 / 2.7, "Seal of Fury threat/s: base x Righteous Fury / swing")
end)

section("stamina [S1]", function()
  -- the fallback when the game won't answer: 15 health a point (was 10)
  local c = { level = 60, race = "Human", t = none, hp = 5000, armor = 3000, dodge = 10, parry = 5, block = 5 }
  for _, k in ipairs({ "protection", "protpaladin", "bear", "enhtank" }) do
    local _, x = P[k].survival(c)
    eq(x.staHP, 15, k .. " health per Stamina")
  end
end)

section("warrior [S15]", function()
  eq(P.arms.msMul, 1.5, "Mortal Strike 150% weapon damage")
  eq(P.arms.spear.rage, 15, "Spearing Strike generates 15 Rage")
  eq(P.arms.spear.cd, 15, "Spearing Strike 15 s cooldown")
  -- 15 Rage every 15 s is 1 Rage a second more than without the talent
  local function gen(spear)
    local i = P.arms.input({ level = 60, ap = 1000, wdps = 60, crit = 20, hitNow = 8, expNow = 0,
      t = function(n) return (n == "Spearing Strike") and spear or 0 end })
    local _, _, parts = P.arms.model(i)
    return parts.gen
  end
  eq(gen(1) - gen(0), 15 / 15, "Spearing Strike Rage a second")
end)

section("priest [S4, S15]", function()
  eq(P.shadow.weaving, 0.03, "Shadow Weaving 3% a stack")
  eq(P.shadow.mindFlay[1], 0.18, "Improved Mind Flay 18%"); eq(P.shadow.mindFlay[2], 0.25, "Improved Mind Flay 25%")
  local d = P.discipline
  ranks(d.RANKS["Power Word: Shield"], { 44, 86, 154, 226, 291, 368, 470, 591, 749, 928 },
    { 1.3, 1.3, 1.3, 1.3, 1.3, 1.3, 1.2, 1.15, 1.07, 1 }, "Power Word: Shield")
  ranks(d.RANKS["Penance"], { 133, 208, 279, 425 }, 2, "Penance +100%")
  eq(d.K.soulWarding, 0.60, "Soul Warding 60%")
end)

section("druid [S4]", function()
  local b = P.bear
  eq(b.K.maul.threat, 1.2, "Maul threat"); eq(b.K.bite.threat, 2.1, "Primal Bite threat")
  eq(b.K.lace.threat, 1.5, "Lacerate threat"); eq(b.K.lace.dotThreat, 2.3, "Lacerate bleed threat")
  eq(b.K.lace.stack, 0.20, "Lacerate 20% weapon damage a stack")
  -- by hand: level 60 raid, no weapon or AP, no crit, never missed, Primal Bite and Lacerate
  local t = { ["Primal Bite"] = 1, Lacerate = 1 }
  local _, _, x = b.threat({ level = 60, ap = 0, wdps = 0, crit = 0, hitNow = 100, expNow = 100,
    t = function(n) return t[n] or 0 end })
  eq(x.parts.maul, (1 / 2.5) * 0.6 * 1.2 * 2.13 * 60, "Maul threat/s")
  eq(x.parts.bite, 2.1 / 6 * 0.7 * 60, "Primal Bite threat/s")
  eq(x.parts.lace, (1 - 15 / (2 * 180)) * 2.3 * (20 / 60) * 60 * 5 / 15, "Lacerate bleed threat/s")
end)

section("shaman [S4]", function()
  local e = P.enhancement
  for i, v in ipairs({ 1, 3, 5, 7, 9 }) do eq(e.mwHit[i], v, "Maelstrom Weapon spell hit rank " .. i) end
  eq(e.mwBolt, 0.03, "Maelstrom Weapon: 3% Lightning Bolt damage a stack a rank")
  -- 5/5 gives the whole 9 points between the 8% and 17% caps: no soft hit band left
  assert(e.softHit({ level = 60, t = function(n) return n == "Maelstrom Weapon" and 5 or 0 end }) == nil,
    "Maelstrom Weapon 5/5: no soft hit cap")
end)

section("warlock, hunter [S15, S4]", function()
  eq(P.demonology.petAuto, 0.8, "pet auto attacks -20%")
  -- UNVERIFIED shares (see the header): 0.4 x 0.8 / (0.4 x 0.8 + 0.6) = 0.348
  eq(P.beastmastery.petBase, 0.35, "Beast Mastery pet share")
  local s = P.survival.S
  eq(s.petBase, 0.33, "Survival pet share"); eq(s.hawk, 0.082, "hawks -25%")
  eq(s.mixW, 0.60, "weapon shots"); eq(s.mixA, 0.18, "Arcane Shot -30%"); eq(s.mixS, 0.22, "Serpent Sting")
end)

section("mage [S22]", function()
  local b = P.arcane.BASE
  eq(b.ab, round(550 * 1.14), "Arcane Blast +14%")
  eq(b.am, round(612 * 1.13), "Arcane Missiles +13%")
  eq(P.arcane.awMul, 1.19, "Arcane Wrath +19%")
  eq(b.py, round(691 * 1.11), "Pyroblast +11%")
  eq(b.fx, round(1056 * 1.09), "Fire Blast +9%")
  eq(b.fbl, round(620 * 1.13), "Fireball +13%")
  eq(P.frost.BASE.am, round(612 * 1.13), "Frost's Arcane Missiles +13%")
  eq(P.frost.BASE.fx, round(1040 * 1.09), "Frost's Fire Blast +9%")
  eq(P.frost.fireballMul, 1.13, "Frost's Fireball +13%")
  eq(P.fire.perLevel, 7.8, "Fire base per level (UNVERIFIED estimate)")
  -- by hand: level 60, 700 spell damage, no talents: 5% Arcane Missiles, 0.5% Fire Blast,
  -- the rest Frostbolt. Base/coefficient scale with level as 0.162 x 60^2 / 583.
  local _, D = P.arcane.parts({ level = 60, sp = 700, t = none }, { T = 150, aoe = 0, fs = 0, opener = 0, pyro = 0 }, 5000, 300, 0)
  local sc = 0.162 * 60 * 60 / 583
  eq(D, 1 / (0.05 / (692 * sc + 700) + 0.005 / (1151 * sc + 700) + 0.945 / (583 * sc + 700)), "Arcane D")
end)

if #failures > 0 then error("run291 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run291 ok")
