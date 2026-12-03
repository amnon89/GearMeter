-- run233: Arms Warrior profile (#233).
-- Reference character and tolerances: docs/profile-drafts/arms.md Â§4 and Â§6.
--   1 automatic pick: most points in Arms -> arms; Fury stays fury; a shield -> protection
--   2 reference level 60 raid warrior (32/18/1, two-handed axe): MythicSim's order and numbers
--   3 encounter defaults and switches (raid at 60, solo below; measured context and fight length)
--   4 level 30 solo: sane, non-zero, ordered weights
--   5 other layouts: sword Weaponmaster, no Improved Slam, Rage starvation, level 1
--   6 Talents and Math tabs open; set-name hint
local H = dofile("./harness.lua")
local UI = H.uiMock()
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Weapon", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc = loc; I[tostring(id)].sub = sub; return "|Hitem:" .. id .. ":0|h[" .. id .. "]|h" end
local A = __EC_ALL()
local DB = GearMeterDB
local failures = {}
local function section(name, fn)
  local s, e = pcall(fn)
  if not s then failures[#failures + 1] = name .. ": " .. tostring(e) end
end
local function ok(c, msg) if not c then error(msg, 0) end end
local function between(v, lo, hi, what)
  ok(type(v) == "number" and v >= lo and v <= hi, string.format("%s: expected %.3f..%.3f, got %s", what, lo, hi, tostring(v)))
end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

local CRIT, SPEED_MH = 30, 3.6
local KNOWN = { Whirlwind = 901, Charge = 902 }
GetCritChance = function() return CRIT end
UnitAttackSpeed = function() return SPEED_MH, nil end
C_Spell = { GetSpellInfo = function(name) local id = KNOWN[name]; return id and { spellID = id } or nil end }

-- MythicSim's 32/18/1 (arms.md Â§3)
local REF = {
  ["Improved Heroic Strike"] = 3, ["Improved Rend"] = 3, ["Improved Tactical Mastery"] = 3, ["Improved Overpower"] = 2,
  ["Anger Management"] = 1, ["Deep Wounds"] = 3, ["Spearing Strike"] = 1, ["Two-Handed Weapon Specialization"] = 3,
  Impale = 2, Bloodthrill = 2, ["Sweeping Strikes"] = 1, Weaponmaster = 5, ["Improved Slam"] = 2, ["Mortal Strike"] = 1,
  Cruelty = 5, ["Unbridled Wrath"] = 5, Enrage = 5, ["Reckless Swings"] = 1, ["Improved Execute"] = 2,
  ["Improved Bloodrage"] = 1,
}
-- level 30 leveling: 21 points in Arms (no Mortal Strike yet)
local LVL30 = { ["Improved Heroic Strike"] = 3, ["Improved Rend"] = 3, ["Improved Charge"] = 2, ["Improved Overpower"] = 2,
  ["Anger Management"] = 1, ["Deep Wounds"] = 3, ["Two-Handed Weapon Specialization"] = 3, Impale = 2, Bloodthrill = 2 }
local FURY = { Cruelty = 5, ["Unbridled Wrath"] = 5, ["Furious Precision"] = 3, Enrage = 5, ["Dual Wield Specialization"] = 5,
  Flurry = 3, Bloodthirst = 1, ["Improved Heroic Strike"] = 3, ["Deep Wounds"] = 3, Impale = 2 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local n = 2330
local function gear(loc, sub, lines) n = n + 1; return item(n, loc, sub, lines) end
local function wear(hitPct, mh, sub, kind)
  for k in pairs(E) do E[k] = nil end
  if hitPct and hitPct > 0 then E[1] = gear("INVTYPE_HEAD", "Plate", { "Head", "Equip: Improves your chance to hit by " .. hitPct .. "%." }) end
  if mh and mh > 0 then E[16] = gear("INVTYPE_2HWEAPON", sub or "Two-Handed Axes", { "Weapon", "(" .. mh .. " damage per second)" }) end
  if kind == "shield" then
    E[16] = gear("INVTYPE_WEAPONMAINHAND", "One-Handed Axes", { "Axe", "(40 damage per second)" })
    E[17] = gear("INVTYPE_SHIELD", "Shields", { "Shield", "2500 Armor", "45 Block" })
  end
  A.Invalidate()
end
-- Â§4 R: Human 60, 1700 AP, two-handed axe 66 DPS 3.6 s, 8% hit (MythicSim: at the cap), 30% crit
local function setup(level, talents, ap, opts)
  opts = opts or {}
  CRIT, SPEED_MH = opts.crit or 30, opts.smh or 3.6
  KNOWN.Whirlwind = (opts.ww ~= false) and 901 or nil
  setTalents(talents)
  wear(opts.hit == nil and 8 or opts.hit, opts.mh == nil and 66 or opts.mh, opts.sub)
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  H.set("WARRIOR", opts.race or "Human", level, ap or 1700, 0)
  A.HandleSlash("profile arms")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "arms" and prof, "setup: '/gm profile arms' did not give the profile (got " .. tostring(key) .. ")")
  return key, prof
end
local function weigh()
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  return w, D, c, key, prof
end
local function pct(link)
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  local hc, ec = A.Caps(key, prof)
  local v = A.ItemValue(A.ParseItem(link), {}, c, w, prof, 2, hc, ec)
  return v / D * 100, v
end

-- 1: automatic choice
section("1 (automatic profile)", function()
  H.set("WARRIOR", "Human", 60, 1700, 0)
  wear(8, 66)
  setTalents(REF); auto()
  local pts = A.TreePoints("WARRIOR")
  ok(pts[1] == 32 and pts[2] == 18 and pts[3] == 1, string.format("32/18/1 read as %s/%s/%s", pts[1], pts[2], pts[3]))
  local key, prof, manual = A.ActiveProfile()
  ok(key == "arms" and manual == false, "32/18/1: expected an automatic 'arms', got " .. tostring(key))
  ok(prof.name == "Arms Warrior" and prof.class == "WARRIOR" and prof.tree == 1 and prof.unit == "Attack Power" and not prof.tank,
    "arms profile fields wrong")
  wear(8, 66, nil, "shield")
  ok(A.ActiveProfile() == "protection", "Arms talents with a shield: expected 'protection', got " .. tostring((A.ActiveProfile())))
  wear(8, 66)
  setTalents(FURY); auto()
  ok(A.ActiveProfile() == "fury", "most points in Fury stays 'fury', got " .. tostring((A.ActiveProfile())))
  H.set("WARRIOR", "Human", 8, 60, 0)
  setTalents({}); auto()
  ok(A.ActiveProfile() == "fury", "no talent points: still 'fury', got " .. tostring((A.ActiveProfile())))
  local listed = {}
  for _, k in ipairs(A.ClassProfiles()) do listed[k] = true end
  ok(listed.arms and listed.fury and listed.protection, "a warrior's selectable profiles should include arms")
  UI.chat = {}
  A.HandleSlash("profile arms")
  local k2, _, m2 = A.ActiveProfile()
  ok(k2 == "arms" and m2 == true and UI.chatText():find("Arms Warrior", 1, true), "/gm profile arms: got " .. tostring(k2))
  A.HandleSlash("profile auto")
end)

-- 2: the reference raid warrior (arms.md §4). MythicSim (per rating point, Strength = 1, with
-- Blessing of Kings: Strength = 2.2 AP): crit 1.15, expertise 1.10, Agility 0.87, haste 0.85,
-- AP 0.45, per 1%: crit 16.1, expertise 11.0, haste 8.5. The model has no Kings (Strength = 2 AP),
-- so its values per Strength are compared after x 2 / 2.2. Tolerance (§6): 20% on crit and haste,
-- 15% on Agility and AP. Expertise is a known gap (§6: each dodge offers an Overpower), checked
-- against the model's own range only.
section("2 (reference level 60 raid warrior)", function()
  local _, prof = setup(60, REF)
  local w, D, c = weigh()
  ok(math.abs(c.hitNow - 8) < 1e-9 and not c.dualWield and c.wdps == 66 and c.crit == 30, "setup: sheet read wrong")
  local _, _, x = prof.weights(c, 0)
  ok(x.enc == "raid" and x.T == 180 and x.miss == 8 and x.dodge == 6.5, "level 60 with no data: raid boss over 180 s")
  for k, v in pairs(w) do ok(finite(v), "weight '" .. k .. "' not finite: " .. tostring(v)) end
  for _, k in ipairs({ "str", "ap", "agi", "wdps", "critp", "critr", "hitp", "hitr", "expp", "expr", "haster", "sta", "armor" }) do
    ok(finite(w[k]) and w[k] > 0, "weight '" .. k .. "' should be positive, got " .. tostring(w[k]))
  end
  ok(w.int == 0 and w.mp5 == 0 and w.sp == 0 and w.spi < 0.1, "Rage, not mana: Intellect, mp5 and spell power are worth 0")
  local k = 2 / 2.2                                  -- Blessing of Kings in MythicSim's Strength
  local s = w.str
  local hasteP = w.haster * (w.hitp / w.hitr)
  between(D, 3200, 3700, "D (arms.md: about 3450)")
  between(w.critp / s * k, 16.1 * 0.8, 16.1 * 1.2, "crit per 1% vs MythicSim 16.1")
  between(hasteP / s * k, 8.5 * 0.8, 8.5 * 1.2, "haste per 1% vs MythicSim 8.5")
  between(w.agi / s * k, 0.87 * 0.85, 0.87 * 1.15, "Agility vs MythicSim 0.87")
  between(w.ap / s, 0.45 * 0.85, 0.45 * 1.15, "Attack Power vs MythicSim 0.45")
  between(w.expp / s, 5.5, 9.5, "expertise per 1% (model; MythicSim 11.0, the Overpower gap)")
  -- SixtySim: one point of main-hand DPS = 7.61 Strength (15.2 AP) at 1 min; the model at 3 min
  between(w.wdps, 15.2 * 0.85, 15.2 * 1.25, "main-hand DPS in AP vs SixtySim 15.2")
  -- MythicSim's order where the model agrees: crit > Strength > Agility > AP per point; crit is first
  local critR, hasteR, expR = w.critr, w.haster, w.expr
  ok(critR > hasteR and critR > expR and critR > s and s > w.agi and w.agi > w.ap and hasteR > w.ap and expR > w.ap,
    string.format("order broken (per point): crit %.2f haste %.2f exp %.2f str %.2f agi %.2f ap %.2f", critR, hasteR, expR, s, w.agi, w.ap))
  -- the rotation at the reference: everything paid for, spare Rage to Heroic Strike (SixtySim:
  -- 891 Rage gained a minute, 752 spent)
  local p = x.parts
  ok(p.ms > 0 and p.slam > 0 and p.op > 0 and p.rend > 0 and p.spear > 0 and p.ex > 0 and p.dw > 0, "every ability in the rotation")
  ok(p.ww == 0 and p.sweep == 0, "one boss: no Whirlwind, no Sweeping Strikes")
  ok(p.rage >= 0, "the reference isn't short of Rage, got " .. tostring(p.rage))
  -- 10 points = 1% of your score
  local crit1 = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Improves your chance to get a critical strike by 1%." })
  local p1 = pct(crit1)
  between(p1, w.critp / D * 100 * 0.999, w.critp / D * 100 * 1.001, "+1% crit = critp / D of your score")
  ok(prof.softHit(c) == nil, "a two-hander: no dual-wield soft band")
end)

-- 3: encounter defaults and switches
section("3 (encounters)", function()
  local _, prof = setup(60, REF, 1700, { hit = 4 })
  local c = A.GetChar(prof)
  c.cal = nil
  local wr, _, xr = prof.weights(c, 0)
  ok(xr.enc == "raid", "level 60 with no data: raid, got " .. tostring(xr.enc))
  local cap = prof.defaultCaps(60)
  ok(cap.hit == 8 and cap.exp == 6.5, "raid caps at 60: 8% hit, 6.5% expertise")
  c.cal = { ctx = "solo", b = 1 }
  local _, _, xo = prof.weights(c, 0)
  ok(xo.enc == "raid", "contexts off, level 60: raid weights, got " .. tostring(xo.enc))
  DB.contexts = true
  c.cal = { ctx = "dungeon", b = 0 }
  local wd, _, xd = prof.weights(c, 0)
  ok(xd.enc == "dungeon" and xd.T == 40 and xd.miss == 6 and xd.tgt == 2, "dungeon: 40 s pulls of level 62 mobs, two in reach")
  ok(wd.hitp > 0 and wd.hitp < wr.hitp, "dungeon: 6% miss, so 1% hit is worth less than on a boss")
  ok(xd.parts.sweep > 0 and xr.parts.sweep == 0, "dungeon: Sweeping Strikes counts (two in reach)")
  c.cal = { ctx = "solo", fightLen = 45, gap = 10, b = 0.5 }
  local _, _, xh = prof.weights(c, 0)
  ok(xh.enc == "solo" and math.abs(xh.T - 35) < 1e-9, "blended solo fight 25 -> 45 at b 0.5 = 35 s, got " .. tostring(xh.T))
  c.cal = { ctx = "solo", b = 0 }
  local _, _, xs = prof.weights(c, 0)
  ok(xs.miss == 5 and xs.dodge == 5 and xs.T == 25, "solo at 60: 5% / 5%, 25 s")
  ok(xs.parts.gen > xd.parts.gen + 0.9, "solo: Rage from being hit (1/s) on top of a dungeon's, got " .. xs.parts.gen .. " vs " .. xd.parts.gen)
  local cl = A.GetChar(prof); cl.level = 50; cl.cal = { ctx = "raid", b = 0 }
  local _, _, xl = prof.weights(cl, 0)
  ok(xl.miss == 6 and xl.T == 40, "level 50 raid: dungeon table and 40 s pulls")
  DB.contexts = nil
  local cap30 = prof.defaultCaps(30)
  ok(cap30.hit == 5 and cap30.exp == 5, "solo caps below 60: 5% / 5%")
end)

-- 4: level 30 solo (21 points in Arms, no Mortal Strike yet, 400 AP, 30 DPS two-hander, 12% crit)
section("4 (level 30 solo weights)", function()
  local _, prof = setup(30, LVL30, 400, { crit = 12, hit = 0, mh = 30, ww = false, smh = 3.4 })
  local w, D, c = weigh()
  local _, _, x = prof.weights(c, 0)
  ok(x.enc == "solo" and x.miss == 5, "level 30 with no data: solo, got " .. tostring(x.enc))
  ok(finite(D) and D > 400, "level 30: D finite and above Attack Power, got " .. tostring(D))
  for _, k in ipairs({ "str", "ap", "agi", "wdps", "critp", "critr", "hitp", "hitr", "expp", "expr", "haster" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  ok(x.parts.ms == 0 and x.parts.slam == 0 and x.parts.op > 0 and x.parts.rend > 0, "level 30: no Mortal Strike or Slam yet; Overpower and Rend")
  ok(w.hitp > w.critp * 0.5 and w.critp > w.str and w.wdps > w.str and w.str > w.agi and w.str > w.ap,
    string.format("level 30 order: hit %.2f crit %.2f mh %.2f str %.2f agi %.2f ap %.2f", w.hitp, w.critp, w.wdps, w.str, w.agi, w.ap))
end)

-- 5: other layouts
section("5 (layouts)", function()
  local _, p0 = setup(60, REF)
  local w0, _, c0 = weigh()
  local _, _, x0 = p0.weights(c0, 0)
  -- a sword: Weaponmaster's extra swings, more white damage and Rage
  setup(60, REF, 1700, { sub = "Two-Handed Swords" })
  local ws, Ds, cs, _, ps = weigh()
  local _, _, xs = ps.weights(cs, 0)
  ok(xs.dmg > x0.dmg * 1.02, string.format("a sword with Weaponmaster 5/5 adds damage (%.0f -> %.0f)", x0.dmg, xs.dmg))
  -- no Improved Slam: Slam isn't used, and that Rage goes elsewhere
  local noIS = {}
  for k, r in pairs(REF) do noIS[k] = r end
  noIS["Improved Slam"] = nil
  local _, pn = setup(60, noIS)
  local _, _, cn = weigh()
  local _, _, xn = pn.weights(cn, 0)
  ok(xn.parts.slam == 0 and xn.parts.hs > x0.parts.hs, "no Improved Slam: no Slam; its Rage goes to Heroic Strike")
  -- short of Rage (low hit, no Reckless Swings or Unbridled Wrath): Spearing Strike drops first, hit worth more
  local poor = {}
  for k, r in pairs(REF) do poor[k] = r end
  poor["Reckless Swings"], poor["Unbridled Wrath"] = nil, nil
  local _, pp = setup(60, poor, 1700, { hit = 3 })
  local wp, _, cp = weigh()
  local _, _, xp = pp.weights(cp, 0)
  ok(xp.parts.rage <= 0 and xp.parts.hs == 0, "no Rage talents at 3% hit: no spare Rage, got " .. tostring(xp.parts.rage))
  ok(xp.parts.spear < x0.parts.spear * 0.5 and xp.parts.ms > 0, "short of Rage: Spearing Strike drops first, Mortal Strike stays")
  ok(wp.hitp > w0.hitp, "short of Rage: hit worth more")
  -- level 1, nothing: still returns
  setup(1, {}, 0, { crit = 0, hit = 0, mh = 0, ww = false })
  local w1, D1 = weigh()
  ok(finite(D1) and D1 >= 50, "level 1: D >= 50, got " .. tostring(D1))
  for k, v in pairs(w1) do ok(finite(v) and v >= 0, "level 1 weight '" .. k .. "' not finite and >= 0: " .. tostring(v)) end
end)

-- 6: Talents, Math, Weights and Character tabs; set-name hint
section("6 (tabs, set names)", function()
  setup(60, REF)
  local errs0 = #A.Errs()
  local k60, p60 = A.ActiveProfile()
  local okT, eT = pcall(A.TabTalents, k60, p60)
  ok(okT, "Talents tab threw: " .. tostring(eT))
  local okM, eM = pcall(A.TabMath, k60, p60)
  ok(okM, "Math tab threw: " .. tostring(eM))
  local w, D, c = weigh()
  local hc, ec = A.Caps(k60, p60)
  local okW, eW = pcall(A.TabWeights, k60, p60, c, w, hc, ec)
  ok(okW, "Weights tab threw: " .. tostring(eW))
  local okC, eC = pcall(A.TabCharacter, k60, p60, false, c, D, hc, ec)
  ok(okC, "Character tab threw: " .. tostring(eC))
  ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
  ok(tostring(eC):find("Mortal Strike", 1, true) and tostring(eC):find("Overpower", 1, true), "where your damage comes from, by ability")
  ok(tostring(eM):find("10 points = 1% of your score", 1, true) and tostring(eM):find("Your score =", 1, true), "Math tab notes: score wording")
  ok(not tostring(eM):find("% damage", 1, true), "Math tab: score wording, not % damage")
  C_EquipmentSet = {
    GetEquipmentSetIDs = function() return { 1, 2 } end,
    GetEquipmentSetInfo = function(id) return id == 1 and "Warrior Tank" or "Warrior DPS", 0, id end,
    GetItemLocations = function() return {} end, GetItemIDs = function() return {} end,
  }
  local e = A.Sets.For("arms")
  ok(e and e.name == "Warrior DPS", "arms set hint: expected 'Warrior DPS', got " .. tostring(e and e.name))
  C_EquipmentSet = nil
end)

DB.contexts = nil
GetCritChance, UnitAttackSpeed = nil, nil
C_Spell = { GetSpellInfo = function() return nil end }
if #failures > 0 then error("run233 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run233 ok")
