-- run100: Discipline Priest profile (#223).
-- Reference character and tolerances: docs/profile-drafts/discipline.md §1, §7, §8 and §13.
--   1 automatic pick (most points in Discipline -> discipline; Holy -> holypriest)
--   2 manual pick and the list of choices
--   3 reference level 60 raid character: the draft's stat ratios (+-0.05) and order
--   4 level 30 solo: sane, non-zero, ordered weights
--   5 mana priced over one bar: a measured 180 s raid fight gives 36 x manaW (/ cost) for mp5
--   6 encounter defaults and switches (raid at 60, solo below; measured context wins; party row)
--   7 talents priced on the path (Divine Aegis, Inspiration, Meditation, Mental Strength)
--   8 measured spell mix, with and without shields in the meter
--   9 leveling spell mix (level 10, 30, 40)
--  10 Talents, Math and Character tabs open
local H = dofile("./harness.lua")
local UI = H.uiMock()
local T = H.talents
local A = __EC_ALL()
local DB = GearMeterDB
local failures = {}
local function section(name, fn)
  local s, e = pcall(fn)
  if not s then failures[#failures + 1] = name .. ": " .. tostring(e) end
end
local function ok(c, msg) if not c then error(msg, 0) end end
local function within(v, want, tol, what)
  ok(type(v) == "number" and math.abs(v - want) <= tol,
    string.format("%s: expected %.3f +- %.3f, got %s", what, want, tol, tostring(v)))
end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

local CRIT, HEAL = 12, 650
GetCritChance = function() return CRIT end
GetSpellCritChance = function() return CRIT end
GetSpellBonusHealing = function() return HEAL end

-- ConquestCapped's raid build, 31/20/0 (draft §4.1)
local REF = {
  ["Twin Disciplines"] = 5, ["Mental Strength"] = 5, Meditation = 3, ["Improved Power Word: Shield"] = 3, ["Inner Focus"] = 1,
  ["Soul Warding"] = 1, ["Mental Agility"] = 3, Penance = 1, ["Renewed Hope"] = 5, ["Divine Aegis"] = 3, ["Power Infusion"] = 1,
  ["Holy Specialization"] = 5, ["Divine Fury"] = 5, Inspiration = 3, ["Improved Renew"] = 3, ["Improved Healing"] = 3, ["Blessed Recovery"] = 1,
}
-- the 26/25/0 hybrid (Spiritual Guidance) and ForeverDB's most played Holy build, 18/33/0
local HYBRID = {
  ["Twin Disciplines"] = 5, ["Mental Strength"] = 5, Meditation = 3, ["Improved Power Word: Shield"] = 3, ["Inner Focus"] = 1,
  ["Soul Warding"] = 1, ["Mental Agility"] = 3, Penance = 1, ["Renewed Hope"] = 4,
  ["Holy Specialization"] = 5, ["Divine Fury"] = 5, Inspiration = 3, ["Improved Renew"] = 3, ["Improved Healing"] = 3, ["Spiritual Guidance"] = 5, ["Blessed Recovery"] = 1,
}
local HOLY = {
  ["Twin Disciplines"] = 5, ["Mental Strength"] = 5, ["Inner Focus"] = 1, ["Improved Power Word: Shield"] = 3, Meditation = 3, ["Soul Warding"] = 1,
  ["Improved Renew"] = 3, ["Holy Specialization"] = 5, ["Divine Fury"] = 5, ["Holy Nova"] = 1, Inspiration = 3, ["Improved Healing"] = 3,
  ["Holy Binding"] = 1, ["Litany of Light"] = 2, ["Spirit of Redemption"] = 1, ["Spiritual Guidance"] = 5, ["Spiritual Healing"] = 3, ["Prayer of Mending"] = 1,
}

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local function setup(level, talents, heal, race, crit)
  CRIT, HEAL = crit or 12, heal or 650
  setTalents(talents)
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  DB.manaAuto = false; DB.manaCare = 0.03
  H.set("PRIEST", race or "Dwarf", level, 0, 0)
  A.HandleSlash("profile discipline")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "discipline" and prof, "setup: '/gm profile discipline' did not give the profile (got " .. tostring(key) .. ")")
  return key, prof
end
local function weigh()
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  return w, D, c, key, prof
end
local function r(w, k) return w[k] / w.heal end

-- 1: automatic choice
section("1 (automatic profile)", function()
  H.set("PRIEST", "Dwarf", 60, 0, 0)
  setTalents(REF); auto()
  local key, prof, manual = A.ActiveProfile()
  ok(key == "discipline", "31/20/0: expected 'discipline', got " .. tostring(key))
  ok(manual == false, "an automatic pick must not be reported as manual")
  ok(prof.name == "Discipline Priest" and prof.class == "PRIEST" and prof.tree == 1 and prof.spSchool == 2
    and prof.healing == true and prof.pctLabel == "healing", "discipline profile fields wrong")
  local pts = A.TreePoints("PRIEST")
  ok(pts[1] == 31 and pts[2] == 20 and pts[3] == 0, string.format("TreePoints: expected 31/20/0, got %s/%s/%s", pts[1], pts[2], pts[3]))
  setTalents(HYBRID); auto()
  local ph = A.TreePoints("PRIEST")
  ok(ph[1] == 26 and ph[2] == 25, string.format("hybrid: expected 26/25/0, got %s/%s", ph[1], ph[2]))
  ok(A.ActiveProfile() == "discipline", "26/25/0: expected 'discipline', got " .. tostring((A.ActiveProfile())))
  setTalents(HOLY); auto()
  ok(A.ActiveProfile() == "holypriest", "18/33/0: expected 'holypriest', got " .. tostring((A.ActiveProfile())))
end)

-- 2: manual choice and the list of choices
section("2 (manual choice)", function()
  H.set("PRIEST", "Dwarf", 60, 0, 0)
  setTalents(HOLY); auto()
  UI.chat = {}
  A.HandleSlash("profile discipline")
  local key, _, manual = A.ActiveProfile()
  ok(key == "discipline" and manual == true, "/gm profile discipline: got " .. tostring(key) .. ", manual " .. tostring(manual))
  ok(UI.chatText():find("Discipline Priest", 1, true), "the reply should say 'Discipline Priest', got: " .. UI.chatText())
  local seen = {}
  for _, k in ipairs(A.ClassProfiles()) do seen[k] = true end
  ok(seen.discipline and seen.holypriest, "a priest's selectable profiles should include discipline and holypriest")
  A.HandleSlash("profile auto")
end)

-- 3: reference character (§7, §13): level 60 Dwarf, 31/20/0, 650 healing power, 12% crit, /gm mana
-- high, no data -> raid. The draft's raid ratios to healing power, +-0.05.
section("3 (reference level 60 raid character)", function()
  setup(60, REF)
  local w, D, c, _, prof = weigh()
  ok(D == 1000, "a healing profile returns the 1000 scale, got " .. tostring(D))
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.enc == "raid" and x.horizon == 180, "level 60 with no data: raid over 180 s, got " .. tostring(x.enc) .. " / " .. tostring(x.horizon))
  within(w.heal, 0.339, 0.01, "1 healing power in score, raid (draft §1)")
  within(r(w, "mp5"), 1.26, 0.05, "mp5 / healing power")
  within(r(w, "int"), 0.81, 0.05, "Intellect / healing power")
  within(r(w, "spi"), 0.46, 0.05, "Spirit / healing power")
  within(r(w, "critr"), 0.91, 0.05, "crit rating / healing power")
  within(r(w, "haster"), 0.50, 0.05, "haste rating / healing power")
  within(r(w, "sta"), 0.30, 1e-9, "Stamina / healing power")
  ok(w.hitp == 0 and w.expp == 0 and w.sp == 0 and w.sp_Holy == 0 and w.wanddps == 0, "hit, expertise, spell damage and wand dps must score 0")
  for k, v in pairs(w) do if type(v) == "number" then ok(finite(v) and v >= 0, "weight '" .. k .. "' not finite and >= 0: " .. tostring(v)) end end
  -- per point: mp5 > healing power > crit > Intellect > Spirit, haste > Stamina; Intellect over Spirit (no Spiritual Guidance)
  ok(w.mp5 > w.heal and w.heal > w.critr and w.critr > w.int and w.int > w.spi and w.haster > w.sta,
    string.format("stat order broken: mp5 %.3f heal %.3f crit %.3f int %.3f spi %.3f haste %.3f sta %.3f",
      w.mp5, w.heal, w.critr, w.int, w.spi, w.haster, w.sta))
  -- Disc vs the Holy model on the same character (§7): healing power worth less (shields), crit more
  local hp = A.PROFILES.holypriest
  local wh = hp.weights(A.GetChar(hp), 0.03)
  ok(w.heal < 0.8 * wh.heal and r(w, "critr") > r(wh, "critr"),
    string.format("Disc vs Holy: heal %.3f/%.3f, crit %.2f/%.2f", w.heal, wh.heal, r(w, "critr"), r(wh, "critr")))
end)

-- 4: level 30 solo, 21/0/0 shield-and-Penance (draft §8)
local L30 = { ["Twin Disciplines"] = 5, ["Mental Strength"] = 5, Meditation = 3, ["Improved Power Word: Shield"] = 3, ["Inner Focus"] = 1,
  ["Soul Warding"] = 1, ["Mental Agility"] = 2, Penance = 1 }
section("4 (level 30 solo weights)", function()
  local _, prof = setup(30, L30, 120, nil, 6)
  local w, _, c = weigh()
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.enc == "solo", "level 30 with no data should weigh for solo, got " .. tostring(x.enc))
  ok(x.shares["Penance"] and x.shares["Power Word: Shield"] and not x.shares["Greater Heal"], "level 30: Penance and the shield, no Greater Heal")
  for _, k in ipairs({ "heal", "int", "spi", "mp5", "critp", "critr", "haster", "sta" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  ok(w.heal > w.int and w.int > w.mp5 and w.mp5 > w.spi and w.int > w.critr,
    string.format("level 30 order broken: heal %.3f int %.3f mp5 %.3f spi %.3f crit %.3f", w.heal, w.int, w.mp5, w.spi, w.critr))
  ok(w.heal > 1.2, "level 30: a point of healing power should be worth far more than at 60, got " .. tostring(w.heal))
end)

-- 5: mana priced from measured fights
local function measured(fights, downN, down, ctx)
  DB.contexts = ctx ~= "solo" or nil
  DB.cal = { ["Tester-PvE"] = { discipline = { [ctx or "raid"] = {
    time = 1800, fights = fights, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    down = down, downN = downN, src = {}, heal = { ["Greater Heal"] = { h = 1000 } },
  } } } }
  A.Invalidate()
end
section("5 (mp5 over one bar)", function()
  local _, prof = setup(60, REF)
  -- without the cost talents mana is manaW itself: a measured 180 s raid -> exactly 36 x manaW
  setTalents({ Meditation = 3, Penance = 1 })
  A.HandleSlash("mana med")
  measured(10, 0, 0)
  local w, _, c = weigh()
  ok(c.cal, "setup: the measured raid data was not picked up")
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.cost == 1 and x.horizon == 180, "setup: no cost talents and a 180 s horizon, got " .. tostring(x.cost) .. " / " .. tostring(x.horizon))
  ok(math.abs(r(w, "mp5") - 36 * c.manaUsed) < 1e-9,
    string.format("180 s raid: mp5 should be 36 x manaW = %.6f, got %.6f", 36 * c.manaUsed, r(w, "mp5")))
  c.cal = { ctx = "raid", fightLen = 180, b = 1 }
  local wr = prof.weights(c, 0.017)
  ok(math.abs(wr.mp5 / wr.heal - 36 * 0.017) < 1e-9, "raid, measured 180 s: mp5 should be exactly 36 x manaW")
  -- Soul Warding, Mental Agility, Improved Healing: 36 x manaW / cost
  setTalents(REF)
  local cc = A.GetChar(prof); cc.cal = { ctx = "raid", fightLen = 180, b = 1 }
  local wc, _, xc = prof.weights(cc, 0.017)
  ok(xc.cost < 0.9 and math.abs(wc.mp5 / wc.heal - 36 * 0.017 / xc.cost) < 1e-9, "cost talents: mp5 should be 36 x manaW / cost")
end)

-- 6: encounters, straight through prof.weights
section("6 (encounters)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof)
  c.cal = nil
  local wr, _, xr = prof.weights(c, 0.03)
  ok(xr.enc == "raid", "level 60 with no data: raid, got " .. tostring(xr.enc))
  c.cal = { ctx = "solo", fightLen = 180, b = 1 }
  local _, _, xo = prof.weights(c, 0.03)
  ok(xo.enc == "raid", "contexts off, level 60: raid weights, got " .. tostring(xo.enc))
  DB.contexts = true
  c.cal = { ctx = "dungeon", b = 0 }
  local wd, _, xd = prof.weights(c, 0.03)
  ok(xd.enc == "dungeon" and xd.horizon == 160, "dungeon: 3 x 40 s + 2 x 20 s = 160 s, got " .. tostring(xd.horizon))
  -- draft §1 dungeon column
  within(wd.heal, 0.355, 0.01, "dungeon: 1 healing power in score")
  within(r(wd, "mp5"), 1.11, 0.05, "dungeon mp5"); within(r(wd, "int"), 0.78, 0.05, "dungeon Intellect")
  within(r(wd, "spi"), 0.50, 0.05, "dungeon Spirit"); within(r(wd, "critr"), 0.80, 0.05, "dungeon crit rating")
  within(r(wd, "haster"), 0.43, 0.05, "dungeon haste rating")
  ok(wd.int > wd.spi, "dungeon: Intellect over Spirit")
  ok(wd.mp5 / wd.heal < wr.mp5 / wr.heal, "dungeon mp5 below raid")
  -- measured dungeon pulls (§13.6): 55 s / 35 s -> pulls 2.25, H 167.5
  c.cal = { ctx = "dungeon", fightLen = 55, gap = 35, b = 1 }
  local wm, _, xm = prof.weights(c, 0.03)
  within(xm.horizon, 167.5, 1e-9, "measured dungeon horizon")
  within(r(wm, "mp5"), 1.17, 0.05, "measured dungeon mp5")
  within(r(wm, "spi"), 0.53, 0.05, "measured dungeon Spirit")
  c.cal = { ctx = "dungeon", fightLen = 55, gap = 35, b = 0.5 }
  local _, _, xh = prof.weights(c, 0.03)
  within(xh.fight, 47.5, 1e-9, "blended fight length"); within(xh.gap, 27.5, 1e-9, "blended gap")
  c.cal = { ctx = "dungeon", fightLen = 55, gap = 90, b = 1 }
  local _, _, xg = prof.weights(c, 0.03)
  ok(xg.pulls == 1, "90 s gaps: one pull per bar")
  -- solo: you are the one hit; Stamina up, shield the biggest share
  c.cal = { ctx = "solo", b = 0 }
  local ws, _, xs = prof.weights(c, 0.03)
  ok(xs.enc == "solo" and r(ws, "sta") == 0.5 and xs.shares["Power Word: Shield"] > xd.shares["Power Word: Shield"], "solo row")
  -- party row: priced, finite (inert in play until a party context records fights)
  c.cal = { ctx = "party", b = 0 }
  local wp, _, xp = prof.weights(c, 0.03)
  ok(xp.enc == "party" and xp.horizon == 80, "party row: 3 x 20 s + 2 x 10 s = 80 s, got " .. tostring(xp.horizon))
  within(r(wp, "mp5"), 0.55, 0.05, "party mp5")
  DB.contexts = nil
  local c30 = A.GetChar(prof); c30.level = 30; c30.cal = nil
  local _, _, x30 = prof.weights(c30, 0.03)
  ok(x30.enc == "solo", "below 60 with no data: solo, got " .. tostring(x30.enc))
end)

-- 7: talents on the path (draft §8 toggles, dungeon)
section("7 (talents)", function()
  local _, prof = setup(60, REF)
  DB.contexts = true
  local function dw(t)
    setTalents(t)
    local c = A.GetChar(prof); c.cal = { ctx = "dungeon", b = 0 }
    return prof.weights(c, 0.03)
  end
  local function without(name)
    local t = {}
    for k, v in pairs(REF) do if k ~= name then t[k] = v end end
    return dw(t)
  end
  local w0, _, x0 = dw(REF)
  within(x0.D, 2819, 20, "dungeon reference D (§6.1)")
  within(r(without("Divine Aegis"), "critr"), 0.61, 0.05, "no Divine Aegis: crit rating")
  within(r(without("Inspiration"), "critr"), 0.64, 0.05, "no Inspiration: crit rating")
  within(r(without("Meditation"), "spi"), 0.28, 0.05, "no Meditation: Spirit")
  local wms = without("Mental Strength")
  within(w0.int / wms.int, 1.1, 1e-9, "Mental Strength 5/5: Intellect x 1.1")
  local _, _, x0 = dw(REF)
  local _, _, xrh = without("Renewed Hope")
  within(xrh.D, 2590, 30, "no Renewed Hope: D")
  local _, _, xip = without("Improved Power Word: Shield")
  within(xip.D, 2744, 30, "no Improved Power Word: Shield: D")
  ok(x0.D > xip.D, "a bigger shield share raises D")
  DB.contexts = nil
end)

-- 8: measured spell mix (§13.7)
section("8 (measured mix and absorbs)", function()
  local _, prof = setup(60, REF)
  DB.contexts = true
  local c = A.GetChar(prof)
  c.cal = { ctx = "dungeon", b = 1, healShare = { ["Greater Heal"] = 0.6, Renew = 0.4 } }
  local _, _, x = prof.weights(c, 0.03)
  within(x.shares["Power Word: Shield"], 0.22, 0.005, "meter without shields: the model's shield share stays")
  within(x.shares["Greater Heal"] / x.shares["Renew"], 1.5, 1e-9, "meter without shields: the rest split as measured")
  c.cal = { ctx = "dungeon", b = 1, healShare = { ["Greater Heal"] = 0.3, Renew = 0.2, ["Power Word: Shield"] = 0.5 } }
  local _, _, xs = prof.weights(c, 0.03)
  within(xs.shares["Power Word: Shield"], 0.5, 1e-9, "meter with shields: the measured shield share")
  c.cal = { ctx = "dungeon", b = 1, healShare = { ["Divine Aegis"] = 0.9, Renew = 0.1 } }
  local _, _, xa = prof.weights(c, 0.03)
  ok(xa.shares["Divine Aegis"] == nil, "Divine Aegis is a by-product of crits, not a share")
  local D, own = prof.healParts(c)
  ok(D == xa.D and own >= 0 and own < D, "healParts returns D and the spells' own part")
  DB.contexts = nil
end)

-- 9: leveling (§13.8)
section("9 (leveling)", function()
  local _, prof = setup(10, {}, 0)
  local w, _, c = weigh()
  local _, _, x = prof.weights(c, 0.03)
  for k in pairs(x.shares) do ok(k == "Lesser Heal" or k == "Renew" or k == "Power Word: Shield", "level 10 heal " .. k) end
  ok(x.shares["Power Word: Shield"] and w.heal > 8, "level 10: shield in the mix, healing power near 1% a point (" .. tostring(w.heal) .. ")")
  for k, v in pairs(w) do if type(v) == "number" then ok(finite(v) and v >= 0, "level 10 weight " .. k .. " = " .. tostring(v)) end end
  setup(30, { ["Twin Disciplines"] = 5 }, 120)
  local _, _, cn = weigh()
  local _, _, xn = prof.weights(cn, 0.03)
  ok(xn.shares["Penance"] == nil, "level 30 without the Penance talent: no Penance")
  setup(45, REF, 300)
  local _, _, c45 = weigh()
  local _, _, x45 = prof.weights(c45, 0.03)
  ok(x45.shares["Greater Heal"] and not x45.shares["Heal"] and x45.shares["Penance"], "level 45: Greater Heal, no Heal, Penance")
end)

-- 10: tabs
section("10 (tabs)", function()
  setup(60, REF)
  local errs0 = #A.Errs()
  local k, p = A.ActiveProfile()
  local okT, eT = pcall(A.TabTalents, k, p)
  ok(okT, "Talents tab threw: " .. tostring(eT))
  local okM, eM = pcall(A.TabMath, k, p)
  ok(okM, "Math tab threw: " .. tostring(eM))
  local c = A.GetChar(p)
  local _, D = A.Weights(k, p, c)
  local hc, ec = A.Caps(k, p)
  local okC, tab = pcall(A.TabCharacter, k, p, false, c, D, hc, ec)
  ok(okC and type(tab) == "string", "Character tab threw: " .. tostring(tab))
  ok(tab:find("Power Word: Shield", 1, true) and not tab:find("Healing Wave", 1, true), "Character tab should explain the shield, not Healing Wave")
  ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
end)

DB.contexts = nil
if #failures > 0 then error("run100 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run100 ok")
