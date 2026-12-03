-- run232: Restoration Druid profile (#232). Reference character and tolerances: docs/profile-drafts/restodruid.md.
--   1 automatic pick (most points in Restoration -> restodruid) and the manual pick
--   2 reference level 60 raid character (SixtySim's 11/0/40 sheet): the published stat order, within 15%
--   3 mana priced over one bar: a measured 180 s raid fight gives exactly 36 x manaW for mp5
--   4 Bloom: Spirit heals directly; without the talent it doesn't
--   5 encounter defaults and switches (raid at 60, solo below; measured context wins)
--   6 level 30 solo: sane, non-zero, ordered weights
--   7 talents and the measured spell mix
--   8 items: druid weapons and armor, healing vs spell power
--   9 a fresh level 10 druid with no talents: finite weights; Talents/Math/Character tabs open
local H = dofile("./harness.lua")
local UI = H.uiMock()
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc = loc; I[tostring(id)].sub = sub; return "|Hitem:" .. id .. ":0|h[" .. id .. "]|h" end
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
local function near(v, want, rel, what) within(v, want, math.abs(want) * rel, what) end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

-- SixtySim's benchmark sheet (build/resto_druid, 1 boss, pre-raid): 917 healing, 18.75% crit, 328 Spirit
local CRIT, HEAL, SPI = 18.75, 917, 328
GetCritChance = function() return CRIT end
GetSpellCritChance = function() return CRIT end
GetSpellBonusHealing = function() return HEAL end
local realUnitStat = UnitStat
UnitStat = function(_, i) if i == 5 then return SPI, SPI end return 0, 0 end

-- SixtySim's tuned 11/0/40 (talent string 05302001--5352035103113251)
local REF = {
  Genesis = 5, Moonglow = 3, ["Nature's Majesty"] = 2, ["Nature's Splendor"] = 1,
  ["Nature's Focus"] = 5, ["Heart of the Wild"] = 3, Naturalist = 5, Reflection = 2, Subtlety = 3, ["Gift of Nature"] = 5,
  Bloom = 1, ["Improved Rejuvenation"] = 3, Swiftmend = 1, ["Nature's Swiftness"] = 1, ["Living Spirit"] = 3,
  ["Improved Tranquility"] = 2, ["Improved Regrowth"] = 5, ["Wild Growth"] = 1,
}
local FERAL = { Ferocity = 5, ["Feral Instinct"] = 3, ["Thick Hide"] = 3, ["Sharpened Claws"] = 3, ["Predatory Strikes"] = 3 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local function setup(level, talents, heal, crit, spi)
  CRIT, HEAL, SPI = crit or 18.75, heal or 917, spi or 328
  setTalents(talents)
  for k in pairs(E) do E[k] = nil end
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  DB.manaAuto = false; DB.manaCare = 0.03
  H.set("DRUID", "Night Elf", level, 0, 0)
  A.HandleSlash("profile restodruid")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "restodruid" and prof, "setup: '/gm profile restodruid' did not give the profile (got " .. tostring(key) .. ")")
  return key, prof
end
local function weigh()
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  return w, D, c, key, prof
end
local function r(w, k) return w[k] / w.heal end

-- 1: automatic and manual choice
section("1 (profile choice)", function()
  H.set("DRUID", "Night Elf", 60, 0, 0)
  setTalents(REF); auto()
  local key, prof, manual = A.ActiveProfile()
  ok(key == "restodruid", "11/0/40: expected 'restodruid', got " .. tostring(key))
  ok(manual == false, "an automatic pick must not be reported as manual")
  ok(prof.name == "Restoration Druid" and prof.class == "DRUID" and prof.tree == 3 and prof.spSchool == 4
    and prof.healing == true and prof.pctLabel == "healing", "restodruid profile fields wrong")
  local pts = A.TreePoints("DRUID")
  ok(pts[1] == 11 and pts[2] == 0 and pts[3] == 40, string.format("TreePoints(DRUID): expected 11/0/40, got %s/%s/%s", pts[1], pts[2], pts[3]))
  setTalents(FERAL); auto()
  ok(A.ActiveProfile() ~= "restodruid", "Feral points must not pick restodruid")
  setTalents({}); auto()
  ok(A.ActiveProfile() ~= "restodruid", "no talent points must not pick restodruid")
  -- a leveling cat with Heart of the Wild (Restoration tier 1) and Attack Power gear stays Feral (run179's player);
  -- with healing gear on, the same points are a healer
  H.set("DRUID", "Night Elf", 20, 560, 0)
  setTalents({ ["Heart of the Wild"] = 5, ["Natural Instinct"] = 2 })
  for k in pairs(E) do E[k] = nil end
  E[1] = item(690, "INVTYPE_HEAD", "Leather", { "Head", "+12 Agility", "+10 Strength" })
  auto()
  ok(A.ActiveProfile() ~= "restodruid", "HotW 5 + Natural Instinct 2 with Agility gear: expected Feral, got " .. tostring((A.ActiveProfile())))
  E[1] = item(691, "INVTYPE_HEAD", "Leather", { "Head", "+12 Intellect", "Equip: Increases healing done by up to 20." })
  auto()
  ok(A.ActiveProfile() == "restodruid", "the same points with healing gear: expected restodruid, got " .. tostring((A.ActiveProfile())))
  for k in pairs(E) do E[k] = nil end
  H.set("DRUID", "Night Elf", 60, 0, 0)
  UI.chat = {}
  A.HandleSlash("profile restodruid")
  local k2, _, m2 = A.ActiveProfile()
  ok(k2 == "restodruid" and m2 == true, "/gm profile restodruid: got " .. tostring(k2) .. ", manual " .. tostring(m2))
  ok(UI.chatText():find("Restoration Druid", 1, true), "the reply should say 'Restoration Druid', got: " .. UI.chatText())
  local listed = false
  for _, k in ipairs(A.ClassProfiles()) do if k == "restodruid" then listed = true end end
  ok(listed, "restodruid should be among a druid's selectable profiles")
  A.HandleSlash("profile auto")
end)

-- 2: reference character, raid at 60, no data
section("2 (reference level 60 raid character)", function()
  local _, prof = setup(60, REF)
  local w, D, c = weigh()
  ok(D == 1000, "a healing profile returns the 1000 scale, got " .. tostring(D))
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.enc == "raid" and x.horizon == 180, "level 60 with no data: raid over 180 s, got " .. tostring(x.enc) .. " / " .. tostring(x.horizon))
  within(x.D, 2593, 25, "healing base D (draft §3)")
  within(x.bloom, 0.026, 0.005, "Bloom's share of your healing (SixtySim 3.1%)")
  within(w.heal, 1000 / x.D, 1e-9, "healing power weight = 1000 / D")
  -- the model's own numbers at /gm mana high (draft §3), +-0.05
  within(r(w, "mp5"), 1.08, 0.05, "mp5 / healing power")
  within(r(w, "spi"), 0.92, 0.05, "Spirit / healing power")
  within(r(w, "int"), 0.60, 0.05, "Intellect / healing power")
  within(r(w, "critr"), 0.49, 0.05, "crit rating / healing power")
  within(r(w, "sta"), 0.30, 1e-9, "Stamina / healing power")
  ok(w.hitp == 0 and w.expp == 0 and w.sp == 0 and w.sp_Nature == 0 and w.agi == 0 and w.ap == 0,
    "hit, expertise, spell damage, Agility and Attack Power must score 0")
  -- SixtySim 1 boss 3 min (draft §4): put the sim's own assumptions in (it runs dry, mp5 = 2.50 healing power,
  -- so manaW = 2.50 / 36; it counts no overhealing). Then within 15% and the same order.
  local K = prof.K
  local ce = K.critEff
  K.critEff = 1
  local ws = prof.weights(c, 2.50 / 36)
  K.critEff = ce
  within(r(ws, "mp5"), 2.50, 1e-9, "SixtySim mp5 (by construction)")
  near(r(ws, "spi"), 1.62, 0.15, "SixtySim Spirit")
  near(r(ws, "int"), 1.39, 0.15, "SixtySim Intellect")
  near(r(ws, "critr"), 0.81, 0.15, "SixtySim crit rating (1 min; crit hardly moves with fight length)")
  ok(ws.mp5 > ws.spi and ws.spi > ws.int and ws.int > ws.heal and ws.heal > ws.critr,
    string.format("SixtySim's 3 min order mp5 > Spirit > Intellect > healing > crit broken: %.3f %.3f %.3f %.3f %.3f",
      ws.mp5, ws.spi, ws.int, ws.heal, ws.critr))
  -- haste falls inside SixtySim's 3 min .. 1 min range (0.28 .. 2.43)
  ok(r(ws, "haster") > 0.28 and r(ws, "haster") < 2.43, "haste rating outside SixtySim's range: " .. tostring(r(ws, "haster")))
end)

-- 3: mana priced from measured fights
local function measured(fights, downN, down, ctx)
  DB.contexts = ctx ~= "solo" or nil
  DB.cal = { ["Tester-PvE"] = { restodruid = { [ctx or "raid"] = {
    time = 1800, fights = fights, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    down = down, downN = downN, src = {}, heal = { ["Healing Touch"] = { h = 1000 } },
  } } } }
  A.Invalidate()
end
section("3 (mp5 over one bar)", function()
  local _, prof = setup(60, REF)
  A.HandleSlash("mana med")
  measured(10, 0, 0)
  local w, _, c = weigh()
  ok(c.cal, "setup: the measured raid data was not picked up")
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.cost == 1 and x.horizon == 180, "setup: no cost talents and a 180 s horizon, got " .. tostring(x.cost) .. " / " .. tostring(x.horizon))
  ok(math.abs(r(w, "mp5") - 36 * c.manaUsed) < 1e-9,
    string.format("180 s raid: mp5 should be 36 x manaW = %.6f healing power, got %.6f", 36 * c.manaUsed, w.mp5 / w.heal))
  c.cal = { ctx = "raid", fightLen = 180, b = 1 }
  local wr = prof.weights(c, 0.017)
  ok(math.abs(wr.mp5 / wr.heal - 36 * 0.017) < 1e-9, "raid, measured 180 s: mp5 should be exactly 36 x manaW")
  -- Tranquil Spirit: Healing Touch 10% cheaper, so each point of mana heals more: 36 x manaW / cost
  local t = {}
  for k, v in pairs(REF) do t[k] = v end
  t["Tranquil Spirit"] = 5
  setTalents(t)
  local wc, _, xc = prof.weights(A.GetChar(prof), 0.017)
  ok(xc.cost < 0.96 and math.abs(wc.mp5 / wc.heal - 36 * 0.017 / xc.cost) < 1e-9, "Tranquil Spirit: mp5 should be 36 x manaW / cost")
  setTalents(REF)
  measured(72, 5, 100)
  local w2, _, c2 = weigh()
  ok(finite(w2.mp5) and math.abs(w2.mp5 / w2.heal - 36 * c2.manaUsed) > 1e-6, "25 s fights with downtime: mp5 should differ from 36 x manaW")
end)

-- 4: Bloom
section("4 (Bloom)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof)
  local w0, _, x0 = prof.weights(c, 0.03)
  local _, _, _, px = prof.parts(c)
  local t = {}
  for k, v in pairs(REF) do if k ~= "Bloom" then t[k] = v end end
  setTalents(t)
  local cb = A.GetChar(prof)
  local wb, _, xb = prof.weights(cb, 0.03)
  ok(xb.bloom == 0 and x0.bloom > 0, "Bloom share only with the talent")
  ok(xb.D < x0.D, "Bloom doesn't grow with healing power: D is bigger with it")
  -- per point of healing power, Bloom puts Spirit up by bloom / Spirit / inv x 1.15 (Living Spirit)
  local bloomSpi = 1.15 * px.bloom / px.spi / px.inv
  within((w0.spi - wb.spi * xb.D / x0.D) / w0.heal, bloomSpi, 1e-6, "Bloom's part of Spirit")
  ok(bloomSpi > 0.15 and bloomSpi < 0.4, "Bloom adds about a quarter of a healing power per Spirit, got " .. tostring(bloomSpi))
  -- more Spirit: a bigger Bloom share
  setTalents(REF)
  local c2 = A.GetChar(prof); c2.spi = 656
  local _, _, x2 = prof.weights(c2, 0.03)
  ok(x2.bloom > 1.8 * x0.bloom and x2.spirit == 656, "twice the Spirit should nearly double Bloom's share")
  -- the sheet's Spirit is read (UnitStat 5); with none, about 5 a level
  ok(x0.spirit == 328, "Spirit should come from the sheet, got " .. tostring(x0.spirit))
end)

-- 5: encounter defaults and switches
section("5 (encounters)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof)
  c.cal = nil
  local wr, _, xr = prof.weights(c, 0.03)
  ok(xr.enc == "raid", "level 60 with no data should weigh for raid, got " .. tostring(xr.enc))
  ok(xr.shares["Wild Growth"] == nil and math.abs(xr.shares["Healing Touch"] - 0.583 / 1.0) < 1e-9,
    "raid mix: SixtySim's single target (no Wild Growth), Healing Touch 58.3%")
  c.cal = { ctx = "solo", fightLen = 180, b = 1 }
  local _, _, xo = prof.weights(c, 0.03)
  ok(xo.enc == "raid", "contexts off, level 60: expected raid weights, got " .. tostring(xo.enc))
  DB.contexts = true
  c.cal = { ctx = "dungeon", b = 0 }
  local wd, _, xd = prof.weights(c, 0.03)
  ok(xd.enc == "dungeon" and xd.horizon == 160, "dungeon default: 3 pulls of 40 s with 20 s gaps = 160 s, got " .. tostring(xd.horizon))
  ok(xd.shares["Wild Growth"] and xd.shares["Tranquility"], "dungeon mix has Wild Growth and Tranquility")
  ok(wd.mp5 / wd.heal < wr.mp5 / wr.heal, "dungeon vs raid: mp5 lower (shorter horizon)")
  c.cal = { ctx = "dungeon", fightLen = 55, gap = 35, b = 1 }
  local _, _, xm = prof.weights(c, 0.03)
  within(xm.horizon, 167.5, 1e-9, "measured dungeon horizon (2.25 pulls)")
  c.cal = { ctx = "dungeon", fightLen = 55, gap = 35, b = 0.5 }
  local _, _, xh = prof.weights(c, 0.03)
  within(xh.fight, 47.5, 1e-9, "blended fight length")
  within(xh.gap, 27.5, 1e-9, "blended gap")
  c.cal = { ctx = "solo", b = 0 }
  local ws, _, xs = prof.weights(c, 0.03)
  ok(xs.enc == "solo" and ws.mp5 < wd.mp5, "solo: shortest horizon")
  DB.contexts = nil
  local c30 = A.GetChar(prof); c30.level = 30; c30.cal = nil
  local _, _, x30 = prof.weights(c30, 0.03)
  ok(x30.enc == "solo", "below 60 with no data should weigh for solo, got " .. tostring(x30.enc))
end)

-- 6: level 30 solo
section("6 (level 30 solo weights)", function()
  local _, prof = setup(30, { ["Nature's Focus"] = 5, ["Heart of the Wild"] = 2, Naturalist = 5, Reflection = 3,
    ["Gift of Nature"] = 5, Bloom = 1, ["Improved Rejuvenation"] = 3, Swiftmend = 1, ["Living Spirit"] = 1 }, 150, 6, 90)
  local w, _, c = weigh()
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.enc == "solo", "level 30 with no data should weigh for solo, got " .. tostring(x.enc))
  ok(x.shares["Wild Growth"] == nil and x.shares["Healing Touch"] and x.shares["Regrowth"] and x.shares["Rejuvenation"] and x.shares["Swiftmend"],
    "level 30: Healing Touch, Regrowth, Rejuvenation and Swiftmend, no Wild Growth")
  for _, k in ipairs({ "heal", "int", "spi", "mp5", "critp", "critr", "haster", "sta" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  -- healing power leads; Spirit (regen between fights with Reflection, Bloom) over Intellect over mp5
  ok(w.heal > w.spi and w.spi > w.int and w.int > w.mp5 and w.int > w.critr,
    string.format("level 30 order broken: heal %.3f spi %.3f int %.3f mp5 %.3f crit %.3f", w.heal, w.spi, w.int, w.mp5, w.critr))
  ok(w.heal > 1.2, "level 30: a point of healing power should be worth far more than at 60, got " .. tostring(w.heal))
end)

-- 7: talents on the path, and the measured spell mix
section("7 (talents and spell mix)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof)
  local w0, _, x0 = prof.weights(c, 0.03)
  local function without(name)
    local t = {}
    for k, v in pairs(REF) do if k ~= name then t[k] = v end end
    setTalents(t)
    return prof.weights(A.GetChar(prof), 0.03)
  end
  local wl = without("Living Spirit")
  ok(wl.spi < w0.spi and wl.int == w0.int, "Living Spirit: Spirit worth more with it, Intellect untouched")
  local wh = without("Heart of the Wild")
  within(w0.int / wh.int, 1.06, 1e-9, "Heart of the Wild 3/5: Intellect x 1.06")
  local wr = without("Reflection")
  ok(wr.spi < w0.spi, "Reflection: Spirit worth more with it")
  local _, _, xs = without("Swiftmend")
  ok(xs.shares["Swiftmend"] == nil and x0.shares["Swiftmend"], "Swiftmend only with the talent")
  local _, _, xn = without("Nature's Splendor")
  ok(xn.D > x0.D, "Nature's Splendor: longer heal-over-time, more of it from healing power, smaller D")
  setTalents(REF)
  c = A.GetChar(prof)
  c.cal = { ctx = "raid", b = 1, healShare = { ["Healing Touch"] = 1 } }
  local _, _, xr = prof.weights(c, 0.03)
  within(xr.D, 1920 + 917, 1e-6, "all Healing Touch (rank 10 in a raid): D = its base + healing power")
  -- a measured Wild Growth on a raid boss blends in, though the raid mix leaves it out
  c.cal = { ctx = "raid", b = 1, healShare = { ["Healing Touch"] = 0.5, ["Wild Growth"] = 0.3, Bloom = 0.2 } }
  local _, _, xw = prof.weights(c, 0.03)
  within(xw.shares["Wild Growth"] or 0, 0.375, 1e-9, "measured raid Wild Growth (0.3 of the 0.8 that isn't Bloom)")
  c.cal = { ctx = "raid", b = 1, healShare = { ["Healing Touch"] = 1 } }
  local D, own = prof.healParts(c)
  ok(D == xr.D and own >= 0 and own < D, "healParts returns D and the spells' own part")
end)

-- 8: items. A druid wears cloth and leather and uses staves, maces, daggers
local n = 700
local function gear(loc, sub, lines) n = n + 1; return item(n, loc, sub, lines) end
local function pct(link) local res, why = A.CompareItem(link, "restodruid"); ok(res, "CompareItem gave no result: " .. tostring(why)); return res.pct end
section("8 (items)", function()
  setup(60, REF)
  E[2] = gear("INVTYPE_NECK", "Miscellaneous", { "Neck" })
  A.Invalidate()
  local heal = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "+10 Spirit", "Equip: Increases healing done by up to 22." })
  local agi = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "+15 Agility", "+10 Stamina" })
  ok(pct(heal) > pct(agi), string.format("+22 healing +10 Spirit should beat +15 Agility +10 Stamina: %.3f vs %.3f", pct(heal), pct(agi)))
  E[1] = gear("INVTYPE_HEAD", "Leather", { "Head" })
  A.Invalidate()
  local leather = gear("INVTYPE_HEAD", "Leather", { "Head", "Equip: Increases healing done by up to 20." })
  ok(pct(leather) > 0, "a druid scores leather")
  local plate = gear("INVTYPE_HEAD", "Plate", { "Head", "Equip: Increases healing done by up to 20." })
  local res, why = A.CompareItem(plate, "restodruid")
  ok(res == nil and why == "your class can't wear Plate", "a druid can't wear plate (no score, a note), got: " .. tostring(why))
  E[16] = gear("INVTYPE_2HWEAPON", "Staves", { "Staff" })
  A.Invalidate()
  local staff = gear("INVTYPE_2HWEAPON", "Staves", { "Staff", "Equip: Increases healing done by up to 60." })
  ok(pct(staff) > 0, "a druid scores a staff")
end)

-- 9: a fresh level 10 druid; the Talents, Math and Character tabs build
section("9 (no talents, level 10; tabs)", function()
  local _, prof = setup(10, {}, 0, 5, 40)
  local errs0 = #A.Errs()
  local w, D, c = weigh()
  ok(D == 1000, "scale 1000")
  for k, v in pairs(w) do
    if type(v) == "number" then ok(finite(v) and v >= 0, "weight '" .. tostring(k) .. "' is not finite and >= 0: " .. tostring(v)) end
  end
  local _, _, x = prof.weights(c, 0.03)
  for k in pairs(x.shares) do ok(k == "Healing Touch" or k == "Rejuvenation", "level 10 heals only with Healing Touch and Rejuvenation, got " .. k) end
  ok(x.bloom == 0 and w.heal > 5, "level 10: no Bloom, a point of healing power is worth a lot (" .. tostring(w.heal) .. ")")
  setup(60, REF)
  local k60, p60 = A.ActiveProfile()
  local okT, eT = pcall(A.TabTalents, k60, p60)
  ok(okT, "Talents tab threw: " .. tostring(eT))
  local okM, eM = pcall(A.TabMath, k60, p60)
  ok(okM, "Math tab threw: " .. tostring(eM))
  local c60 = A.GetChar(p60)
  local _, D60 = A.Weights(k60, p60, c60)
  local hc, ec = A.Caps(k60, p60)
  local okC, tab = pcall(A.TabCharacter, k60, p60, false, c60, D60, hc, ec)
  ok(okC and type(tab) == "string", "Character tab threw: " .. tostring(tab))
  ok(tab:find("Healing Touch", 1, true) and not tab:find("Healing Wave", 1, true), "Character tab should explain druid heals, not Healing Wave")
  ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
end)

UnitStat = realUnitStat
DB.contexts = nil
if #failures > 0 then error("run232 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run232 ok")
