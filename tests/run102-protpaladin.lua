-- run102: Protection Paladin profile (#228). Numbers: docs/profile-drafts/protpaladin.md
-- §3 (reference character), §4 (SixtySim), §7 (acceptance).
--   1 automatic pick: most points in Protection; shield + Righteous Fury from any tree; a Holy
--     paladin with a shield and no Righteous Fury stays Holy (#119); a hidden buff keeps the last pick
--   2 manual pick and the list of choices
--   3 reference level 60 raid character (0/35/16): the draft's §3 numbers within 5%
--   4 SixtySim's threat weights per point of spell damage: crit, expertise, Agility within 25%;
--     the published order expertise > spell damage > crit > haste > Agility > Attack Power
--   5 mana over one bar: measured 180 s raid fight gives exactly 36 x manaW (no Shield
--     Specialization); Shield Specialization's block refunds lower it
--   6 encounters and caps: raid 8 / 6.5 / 440, dungeon 6 / 5.5 / 440, solo below 60 5 / 5 / 0;
--     hit past 8% keeps only the spells' share (softHit)
--   7 level 30 solo: sane, non-zero, ordered weights
--   8 every path finite; tabs open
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
local function rel(v, want, frac, what) within(v, want, frac * math.abs(want), what .. string.format(" (%g%%)", frac * 100)) end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

-- the shield and Righteous Fury, as the game would say them
local SHIELD, RF = true, false
GetItemInfoInstant = function(link)
  if link == "SHIELD" then return 1, "Armor", "Shields", "INVTYPE_SHIELD" end
  return 2, "Armor", "Plate", "INVTYPE_CHEST"
end
UnitExists = function() return true end
local HS = false   -- Holy Shield up
UnitBuff = function(_, i)
  local list = {}
  if RF then list[#list + 1] = "Righteous Fury" end
  if HS then list[#list + 1] = "Holy Shield" end
  return list[i]
end
local HIDDEN = false
C_Secrets = { ShouldSpellAuraBeSecret = function() return HIDDEN end }
local E = H.equipped
local function wearShield(on) E[17] = on and "SHIELD" or nil end

-- 0/35/16, the most common level 60 Protection build (ForeverDB armory, 55% of Protection paladins)
local REF = { Redoubt = 5, Precision = 3, ["Sacred Duty"] = 2, ["Templar's Bulwark"] = 1, ["Shield Specialization"] = 2,
  Toughness = 3, ["Swift Judgement"] = 1, ["Improved Righteous Fury"] = 3, Anticipation = 5, ["Holy Shield"] = 1,
  Reckoning = 5, ["Iron Creed"] = 3, Shieldsworn = 1,
  Deflection = 5, ["Improved Judgement"] = 2, Conviction = 3, ["Sanctified Judgement"] = 3, ["Pursuit of Justice"] = 2,
  ["Sacred Arbiter"] = 1 }
local HOLY = { ["Spiritual Focus"] = 5, ["Healing Light"] = 3, Reverence = 2, ["Divine Favor"] = 1, Illumination = 5,
  ["Holy Conduit"] = 3, ["Infusion of Light"] = 2, ["Oath of Light"] = 1, ["Holy Shock"] = 1, ["Boundless Light"] = 2,
  ["Holy Power"] = 5, ["Light's Vigil"] = 1, ["Divine Intellect"] = 5, Benediction = 5, Conviction = 3 }
local RET = { ["Divine Strength"] = 5, Benediction = 5, ["Improved Judgement"] = 2, Conviction = 5, ["Seal of Command"] = 1,
  Vindication = 3, ["Two-Handed Weapon Specialization"] = 3, Vengeance = 5, ["Sanctified Judgement"] = 3 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
UnitPowerMax = function() return nil end

-- the §3 reference sheet: AP 800, Holy spell damage 150, weapon 45 DPS, crit 15%, hit 8%,
-- block 25% (block value 120), dodge 10%, parry 8%, 7000 health, 7000 armor
local function refChar(prof, level)
  local c = A.GetChar(prof)
  c.wdps, c.crit, c.hitNow, c.expNow = 45, 15, 8, 0
  c.shield, c.blockTotal, c.block, c.dodge, c.parry, c.hp, c.armor = true, 120, 25, 10, 8, 7000, 7000
  if level and level < 60 then
    c.wdps, c.crit, c.hitNow, c.blockTotal, c.block, c.dodge, c.parry, c.hp, c.armor = 18, 8, 0, 40, 15, 7, 6, 1600, 2400
  end
  return c
end
local function setup(level, talents, ap, sp)
  setTalents(talents)
  for k in pairs(E) do E[k] = nil end
  wearShield(true)
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil; DB.tankSurvival = nil
  DB.manaAuto = true; DB.manaCare = 0.03
  H.set("PALADIN", "Human", level, ap or 800, sp or 150)
  A.HandleSlash("profile protpaladin")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "protpaladin" and prof, "setup: '/gm profile protpaladin' did not give the profile (got " .. tostring(key) .. ")")
  return key, prof
end
-- threat weights per point of spell damage (the draft's §3/§4 tables)
local function perSP(prof, c, manaW)
  local w, U, x = prof.threat(c, manaW or 0.015)
  local r = {}
  for k, v in pairs(w) do r[k] = v / w.sp end
  return r, x, w, U
end

-- 1: automatic choice
section("1 (automatic profile)", function()
  H.set("PALADIN", "Human", 60, 800, 150)
  wearShield(false); RF = false; HIDDEN = false
  setTalents(REF); auto()
  local key, prof, manual = A.ActiveProfile()
  ok(key == "protpaladin", "0/35/16: expected 'protpaladin', got " .. tostring(key))
  ok(prof.name == "Protection Paladin" and prof.class == "PALADIN" and prof.tree == 2 and prof.tank and prof.spSchool == 2,
    "protpaladin profile fields wrong")
  ok(manual == false, "an automatic pick must not be reported as manual")
  -- Holy with a shield: still healing without Righteous Fury, tanking with it
  setTalents(HOLY); wearShield(true); auto()
  ok(A.ActiveProfile() == "holypaladin", "Holy + shield, no Righteous Fury: expected 'holypaladin', got " .. tostring((A.ActiveProfile())))
  RF = true; A.Invalidate()
  -- the flip throws away cached scores (bag marks, pane numbers), once
  local realInv, invs = A.Cal.Invalidate, 0
  A.Cal.Invalidate = function() invs = invs + 1 end
  ok(A.ActiveProfile() == "protpaladin", "Holy + shield + Righteous Fury: expected 'protpaladin', got " .. tostring((A.ActiveProfile())))
  ok(invs == 1, "Righteous Fury going up should invalidate cached scores once, got " .. invs)
  A.ActiveProfile()
  ok(invs == 1, "no change, no invalidation: got " .. invs)
  A.Cal.Invalidate = realInv
  -- in combat the buff can be hidden: keep the last pick instead of flipping
  HIDDEN = true; RF = false; A.Invalidate()
  ok(A.ActiveProfile() == "protpaladin", "hidden buff: the last seen Righteous Fury should stand, got " .. tostring((A.ActiveProfile())))
  HIDDEN = false; A.Invalidate()
  ok(A.ActiveProfile() == "holypaladin", "Righteous Fury dropped: expected 'holypaladin', got " .. tostring((A.ActiveProfile())))
  -- Righteous Fury without a shield is not tanking
  RF = true; wearShield(false); A.Invalidate()
  ok(A.ActiveProfile() == "holypaladin", "Righteous Fury, no shield: expected 'holypaladin', got " .. tostring((A.ActiveProfile())))
  -- Retribution (#229), unless shield + Righteous Fury
  setTalents(RET); RF = false; auto()
  ok(A.ActiveProfile() == "retribution", "most points in Retribution: expected 'retribution', got " .. tostring((A.ActiveProfile())))
  RF = true; wearShield(true); A.Invalidate()
  ok(A.ActiveProfile() == "protpaladin", "Retribution + shield + Righteous Fury: expected 'protpaladin', got " .. tostring((A.ActiveProfile())))
  RF = false; A.Invalidate()
  -- a level 20 leveling Protection paladin
  H.set("PALADIN", "Human", 20, 200, 20)
  setTalents({ Redoubt = 5, Precision = 3, Toughness = 2 }); wearShield(false); auto()
  ok(A.ActiveProfile() == "protpaladin", "level 20, all Protection: expected 'protpaladin', got " .. tostring((A.ActiveProfile())))
end)

-- 2: manual choice and the list of choices
section("2 (manual choice)", function()
  H.set("PALADIN", "Human", 60, 800, 150)
  setTalents(HOLY); auto()
  UI.chat = {}
  A.HandleSlash("profile protpaladin")
  local key, _, manual = A.ActiveProfile()
  ok(key == "protpaladin" and manual == true, "/gm profile protpaladin: got " .. tostring(key) .. ", manual " .. tostring(manual))
  ok(UI.chatText():find("Protection Paladin", 1, true), "the reply should say 'Protection Paladin', got: " .. UI.chatText())
  local seen = {}
  for i, k in ipairs(A.ClassProfiles()) do seen[k] = i end
  ok(seen.protpaladin and seen.holypaladin, "the paladin's profiles should list holypaladin and protpaladin")
  A.HandleSlash("profile auto")
end)

-- 3: reference character, level 60 raid, 0/35/16 (§3)
section("3 (reference level 60 raid character)", function()
  local _, prof = setup(60, REF)
  local c = refChar(prof)
  ok(c.sp == 150 and c.ap == 800, "setup: sp " .. tostring(c.sp) .. ", ap " .. tostring(c.ap))
  local r, x, _, U = perSP(prof, c)
  ok(x.enc.ctx == "raid" and x.horizon == 180, "level 60 with no data: raid, 180 s, got " .. tostring(x.enc.ctx) .. " " .. tostring(x.horizon))
  rel(U, 572, 0.05, "threat per second")
  local want = { critr = 0.629, haster = 0.403, agi = 0.306, hitr = 1.860, str = 0.604, ap = 0.302, expr = 1.781, wdps = 4.227 }
  for k, v in pairs(want) do rel(r[k], v, 0.05, "per spell damage, " .. k) end
  -- where the threat comes from: Holy Shield the biggest part, then white hits and Holy Strike
  local p = x.parts
  ok(p.shield > p.white and p.white > p.strike and p.strike > p.cons and p.cons > p.judge and p.judge > p.seal,
    "threat parts out of order")
  rel(p.shield / U, 0.33, 0.1, "Holy Shield share of threat")
  -- the score: 45% survival, 55% threat, x 1000
  local w = prof.weights(c, 0.015)
  rel(w.sp, 0.55 * 1000 * (prof.threat(c, 0.015)).sp / U, 1e-9, "score per spell damage")
  ok(w.sta > w.sp and w.sp > w.critr and w.critr > w.armor, "score order: Stamina > spell damage > crit rating > armor")
  rel(w.defcap, 15 * w.sta, 0.05, "defense below 440 = 15 Stamina")
  ok(w.def < w.defcap / 10, "defense past the cap is only avoidance")
  -- more survival share: Stamina up, spell damage down
  DB.tankSurvival = 80
  local w8 = prof.weights(c, 0.015)
  ok(w8.sta > w.sta and w8.sp < w.sp, "/gm tank 80 should raise Stamina and lower spell damage")
  DB.tankSurvival = nil
end)

-- 4: SixtySim (28 Nov 2026, 1 boss, 1 min) per point of spell damage. Their build is a
-- 25/1/25 threat hybrid, so the gaps the draft explains (§4) are wider for Strength and haste.
section("4 (SixtySim stat order)", function()
  local _, prof = setup(60, REF)
  local c = refChar(prof)
  local r = perSP(prof, c)
  local six = { expr = 5.21 / 3.34, critr = 2.41 / 3.34, agi = 1.29 / 3.34 }
  for k, v in pairs(six) do rel(r[k], v, 0.25, "vs SixtySim, " .. k) end
  -- the published per-point order (hit left out: it depends on where you are against the cap)
  local order = { "expr", "sp", "critr", "haster", "agi", "ap" }
  r.sp = 1
  for i = 2, #order do
    ok(r[order[i - 1]] > r[order[i]], string.format("order: %s (%.3f) should beat %s (%.3f)", order[i - 1], r[order[i - 1]], order[i], r[order[i]]))
  end
  ok(r.int < 0.1, "Intellect per point should be small next to spell damage, got " .. tostring(r.int))
  -- the Holy part: Righteous Fury doubles spell damage's worth against Attack Power
  local rNo = perSP(prof, setmetatable({ level = 15 }, { __index = c }))
  ok(rNo.ap > r.ap * 1.5, "without Righteous Fury (level 15) Attack Power should count for more")
end)

-- 5: mana over one full bar
section("5 (mana priced over one bar)", function()
  local noSS = {}
  for k, v in pairs(REF) do noSS[k] = v end
  noSS["Shield Specialization"] = nil
  local _, prof = setup(60, noSS)
  DB.contexts = true
  DB.cal = { ["Tester-PvE"] = { protpaladin = { raid = {
    time = 1800, fights = 10, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    src = { Melee = { d = 5000, kind = "me", school = "Physical" }, ["Holy Shield"] = { d = 4000, kind = "me", school = "Holy" } },
  } } } }
  A.Invalidate()
  local c = refChar(prof)
  ok(c.cal and c.cal.ctx == "raid" and math.abs(c.cal.fightLen - 180) < 1e-9, "setup: measured 180 s raid fights not picked up")
  local mw = 0.015
  local w, _, x = prof.weights(c, mw)
  within(x.need, 1, 1e-9, "no Shield Specialization: all mana spending is yours")
  within(w.mp5 / w.sp, 36 * mw, 1e-9, "measured 180 s raid: mp5 = 36 x manaW (in spell damage)")
  -- 2/2 Shield Specialization: blocks give back most of what you spend
  setTalents(REF)
  local w2, _, x2 = prof.weights(c, mw)
  ok(x2.need < 0.5 and x2.refund > 0, "2/2 Shield Specialization should cover most of the spending, need " .. tostring(x2.need))
  within(w2.mp5 / w2.sp, 36 * mw * x2.need, 1e-9, "with Shield Specialization: mp5 = 36 x manaW x need")
  -- a 90 s gap is a drink: the bar only has to last one fight
  c.cal = { ctx = "dungeon", fightLen = 55, gap = 90, b = 1 }
  local _, _, x3 = prof.weights(c, mw)
  within(x3.horizon, 55, 1e-9, "long gaps: horizon = one fight")
  DB.contexts = nil; DB.cal = {}
end)

-- 6: encounters and caps
section("6 (encounters and caps)", function()
  local key, prof = setup(60, REF)
  local hit, exp, def = A.Caps(key, prof)
  ok(hit == 8 and exp == 6.5 and def == 440, string.format("raid caps: %s / %s / %s", tostring(hit), tostring(exp), tostring(def)))
  DB.contexts = true
  local c = refChar(prof)
  c.cal = { ctx = "dungeon", b = 0 }
  local _, xd = perSP(prof, c)
  ok(xd.enc.ctx == "dungeon" and xd.enc.targets == 3, "dungeon row not used")
  c.cal = nil
  local _, xr, _, Ur = perSP(prof, c)
  c.cal = { ctx = "dungeon", b = 0 }
  local _, _, _, Ud = perSP(prof, c)
  ok(xd.parts.cons / Ud > 1.5 * xr.parts.cons / Ur, "three mobs on you: Consecration counts for more in a dungeon")
  DB.contexts = nil
  -- softHit: past 8% hit only the spells' part counts, up to 17% (raid)
  c.cal = nil
  prof.threat(c, 0.015)
  local soft = prof.softHit(c)
  ok(soft and soft.extra == 9 and soft.factor > 0.2 and soft.factor < 0.8, "softHit past 8%: " .. tostring(soft and soft.factor))
  local st = { hitr = 10 }    -- 1% hit at level 60
  local w = A.Weights(key, prof, c)
  c.hitNow = 8
  local past = A.ItemValue(st, {}, c, w, prof, 1, hit, exp)
  c.hitNow = 4
  local under = A.ItemValue(st, {}, c, w, prof, 1, hit, exp)
  rel(past / under, soft.factor, 1e-6, "1% hit past the melee cap keeps the spells' share")
  -- below 60, solo: 5% / 5%, no defense cap
  H.set("PALADIN", "Human", 40, 400, 60); A.Invalidate()
  local h2, e2, d2 = A.Caps(key, prof)
  ok(h2 == 5 and e2 == 5 and d2 == 0, string.format("level 40 solo caps: %s / %s / %s", tostring(h2), tostring(e2), tostring(d2)))
end)

-- 7: level 30 solo (§3 last row): sane, non-zero, ordered
section("7 (level 30 solo)", function()
  local _, prof = setup(30, { Redoubt = 5, Precision = 3, ["Sacred Duty"] = 2, ["Templar's Bulwark"] = 1,
    ["Shield Specialization"] = 2, Toughness = 5, ["Swift Judgement"] = 1, ["Improved Righteous Fury"] = 1, ["Holy Shield"] = 1 }, 300, 30)
  local c = refChar(prof, 30)
  local w, _, x = prof.weights(c, 0.03)
  ok(x.enc.ctx == "solo", "level 30 with no data: solo, got " .. tostring(x.enc.ctx))
  for _, k in ipairs({ "sta", "sp", "ap", "str", "critr", "hitr", "expr", "haster", "agi", "armor", "def", "blockv" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30: weight '" .. k .. "' should be > 0, got " .. tostring(w[k]))
  end
  ok(w.sta > w.sp and w.sp > w.ap and w.str > w.ap, "level 30 order: Stamina > spell damage > Attack Power, Strength > Attack Power")
  ok(x.parts.shield > 0 and x.parts.cons > 0, "level 30: Holy Shield and Consecration count")
  ok(w.defcap == nil or w.defcap >= w.def, "defense: no cap below 60, counted as avoidance")
end)

-- 8: every path finite, tabs open
section("8 (every path, tabs)", function()
  for _, L in ipairs({ 1, 12, 30, 60 }) do
    for _, ctx in ipairs({ "raid", "dungeon", "solo", "party" }) do
      local _, prof = setup(L, L >= 30 and REF or {}, 50 * L / 4, L)
      local c = refChar(prof, L)
      c.shield = (L ~= 12)
      DB.contexts = true
      c.cal = { ctx = ctx, fightLen = 30, gap = 10, b = 0.5, buffs = { ["Holy Shield"] = 0.5 } }
      local w = prof.weights(c, 0.015)
      for k, v in pairs(w) do ok(finite(v) and v >= 0, string.format("level %d %s: '%s' = %s", L, ctx, k, tostring(v))) end
      DB.contexts = nil
    end
  end
  for _, L in ipairs({ 60, 1 }) do
    setup(L, L == 60 and REF or {})
    local errs0 = #A.Errs()
    local key, p = A.ActiveProfile()
    local okT, eT = pcall(A.TabTalents, key, p)
    ok(okT, "Talents tab threw at " .. L .. ": " .. tostring(eT))
    local okM, eM = pcall(A.TabMath, key, p)
    ok(okM, "Math tab threw at " .. L .. ": " .. tostring(eM))
    ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
  end
end)

-- 9: review fixes: Holy Shield on the sheet, set block value, spell hit past its cap below 60
section("9 (sheet block, set block value, spell hit cap)", function()
  local _, prof = setup(60, REF)
  local c = refChar(prof)
  HS = false
  local _, _, x0 = prof.threat(c, 0.015)
  -- in combat with Holy Shield up the sheet reads 55%: the model must not add Holy Shield twice
  HS = true; c.block = 55
  local _, _, x1 = prof.threat(c, 0.015)
  within(x1.blocks, x0.blocks, 1e-9, "Holy Shield up on the sheet: same blocks a second")
  rel(prof.survival(c).blockv, (function() HS = false; c.block = 25; return prof.survival(c).blockv end)(), 1e-9,
    "Holy Shield up on the sheet: same block value worth")
  -- in combat the Holy Shield buff can be hidden: the last state seen stands (no double count)
  HS = true; c.block = 55; prof.threat(c, 0.015)
  HIDDEN = true
  local _, _, xh = prof.threat(c, 0.015)
  HIDDEN = false
  within(xh.blocks, x0.blocks, 1e-9, "hidden Holy Shield: last seen up, same blocks a second")
  HS = false; c.block = 25; prof.threat(c, 0.015)
  -- Opus review: the seal rides on a landed swing, so expertise and melee hit lift it too
  local e0 = select(3, prof.threat(c, 0.015)).parts.seal
  c.expNow = 3
  local e1 = select(3, prof.threat(c, 0.015)).parts.seal
  c.expNow = 0
  ok(e1 > e0, "expertise should raise Seal of Fury threat")
  -- a saved set: Strength adds block value for a paladin (20 Strength = 1)
  UnitStat = function() return 300, 300 end
  local gear = {}
  for s2 = 1, 18 do gear[s2] = false end
  H.items["950"] = { "1500 Armor", "30 Block", loc = "INVTYPE_SHIELD", sub = "Shields" }
  gear[17] = "|Hitem:950:0|h[950]|h"
  local cs = A.GetChar(prof, gear)
  ok(cs.shield and cs.blockTotal == 30 + 15, "set path: shield 30 + 300 Strength / 20 = 45 block value, got " .. tostring(cs.blockTotal))
  UnitStat = nil
  -- level 40 solo, 4.5% hit: spells (4% miss) can't miss any more, only the swings' part is left
  local _, p40 = setup(40, REF, 400, 60)
  local c40 = refChar(p40, 40)
  c40.hitNow = 3
  local wA = p40.threat(c40, 0.015)
  c40.hitNow = 4.5
  local wB = p40.threat(c40, 0.015)
  ok(c40.protHit.spell == 0 and wB.hitp < wA.hitp, "past the 4% spell cap the spells' part of hit should be gone")
end)

DB.contexts = nil
if #failures > 0 then error("run102 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run102 ok")
