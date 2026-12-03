-- run234: Assassination Rogue profile (#234). Research and tolerances: docs/profile-drafts/assassination.md.
--   1 automatic pick: most points in Assassination -> assassination; Combat -> combat; no talents -> combat
--   2 reference level 60 raid rogue (31/19/1 "Asn Muti"): WoWSims' Forever weights within 15%
--   3 white-swing hit past the cap (soft band)
--   4 encounter defaults and switches (raid at 60, solo below; measured context and fight length)
--   5 level 30 solo: sane, non-zero, ordered weights (no Mutilate yet: Sinister Strike)
--   6 other layouts and levels: no dagger, one weapon, level 1
--   7 Talents, Math, Weights and Character tabs open; Strength reads as 1 AP; set-name hints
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

local CRIT, SPEED_MH, SPEED_OH = 28, 1.7, 1.3
GetCritChance = function() return CRIT end
UnitAttackSpeed = function() return SPEED_MH, SPEED_OH end

-- WoWSims' "Asn Muti" preset, 31/19/1 (wowforeverbislist.com, S1 in assassination.md)
local REF = {
  Malice = 5, Ruthlessness = 3, ["Improved Slice and Dice"] = 3, Vigor = 1, ["Blood Splatter"] = 1, Lethality = 2,
  ["Vile Poisons"] = 3, ["Cold Blood"] = 1, ["Improved Poisons"] = 2, ["Relentless Strikes"] = 5, Venom = 1,
  ["Seal Fate"] = 3, Mutilate = 1,
  ["Coup de Grace"] = 3, ["Efficient Strikes"] = 2, ["Puncturing Wounds"] = 3, Precision = 3, Endurance = 2,
  Composure = 2, ["Flawless Execution"] = 1, Aggression = 3,
  Opportunity = 1,
}
-- a Combat build (19/32/0 shape): stays combat
local COMBAT = { Malice = 5, Ruthlessness = 3, Lethality = 2, ["Improved Slice and Dice"] = 3,
  Precision = 3, ["Weapon Expertise"] = 2, ["Dual Wield Specialization"] = 2, Aggression = 3, ["Lightning Reflexes"] = 5,
  ["Blade Flurry"] = 1, ["Adrenaline Rush"] = 1, ["Hack and Slash"] = 5, ["Flash of Steel"] = 5 }
-- level 30 leveling build: 21 points in Assassination, no Mutilate or Venom yet
local LVL30 = { Malice = 5, Ruthlessness = 3, ["Improved Slice and Dice"] = 3, Lethality = 2, ["Vile Poisons"] = 5, ["Improved Poisons"] = 3 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local n = 2340
local function gear(loc, sub, lines) n = n + 1; return item(n, loc, sub, lines) end
-- gear hit on the head; a main hand and (optionally) an off hand
local function wear(hitPct, mh, oh, mhSub)
  for k in pairs(E) do E[k] = nil end
  if hitPct and hitPct > 0 then E[1] = gear("INVTYPE_HEAD", "Leather", { "Head", "Equip: Improves your chance to hit by " .. hitPct .. "%." }) end
  if mh then
    local sub = mhSub or "Daggers"
    E[16] = gear("INVTYPE_WEAPONMAINHAND", sub, { sub, "(" .. mh .. " damage per second)" })
  end
  if oh then E[17] = gear("INVTYPE_WEAPON", "Daggers", { "Dagger", "(" .. oh .. " damage per second)" }) end
  A.Invalidate()
end
-- §5 R: Human 60, AP 1400 (raid-buffed pre-raid), main hand 45.6 DPS 1.7 s dagger (Felstriker),
-- off hand 40.8 DPS 1.3 s dagger, 3% hit from gear + 3% Precision, 28% crit
local function setup(level, talents, ap, opts)
  opts = opts or {}
  CRIT, SPEED_MH, SPEED_OH = opts.crit or 28, opts.smh or 1.7, opts.soh or 1.3
  setTalents(talents)
  wear(opts.hit == nil and 3 or opts.hit, opts.mh == nil and 45.6 or opts.mh, opts.oh == nil and 40.8 or (opts.oh or nil), opts.mhSub)
  if opts.oh == false then E[17] = nil; A.Invalidate() end
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  H.set("ROGUE", opts.race or "Human", level, ap or 1400, 0)
  A.HandleSlash("profile assassination")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "assassination" and prof, "setup: '/gm profile assassination' did not give the profile (got " .. tostring(key) .. ")")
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
  H.set("ROGUE", "Human", 60, 1400, 0)
  wear(3, 45.6, 40.8)
  setTalents(REF); auto()
  local pts = A.TreePoints("ROGUE")
  ok(pts[1] == 31 and pts[2] == 19 and pts[3] == 1, string.format("31/19/1 read as %s/%s/%s", pts[1], pts[2], pts[3]))
  local key, prof, manual = A.ActiveProfile()
  ok(key == "assassination", "31/19/1: expected 'assassination', got " .. tostring(key))
  ok(manual == false, "an automatic pick must not be reported as manual")
  ok(prof.name == "Assassination Rogue" and prof.class == "ROGUE" and prof.tree == 1 and prof.unit == "Attack Power",
    "assassination profile fields wrong")
  setTalents(COMBAT); auto()
  ok(A.ActiveProfile() == "combat", "a Combat build: expected 'combat', got " .. tostring((A.ActiveProfile())))
  H.set("ROGUE", "Human", 8, 60, 0)
  setTalents({}); auto()
  ok(A.ActiveProfile() == "combat", "no talent points: expected 'combat', got " .. tostring((A.ActiveProfile())))
  local listed = {}
  for _, k in ipairs(A.ClassProfiles()) do listed[k] = true end
  ok(listed.assassination and listed.combat, "a rogue's selectable profiles should include assassination and combat")
  UI.chat = {}
  A.HandleSlash("profile assassination")
  local k2, _, m2 = A.ActiveProfile()
  ok(k2 == "assassination" and m2 == true and UI.chatText():find("Assassination Rogue", 1, true), "/gm profile assassination: got " .. tostring(k2))
  A.HandleSlash("profile auto")
end)

-- 2: the reference raid rogue. WoWSims (S1, per 1 Attack Power): Agility 2.06, crit 28.28, hit 28,
-- expertise 27.7, haste 19.3 per 1%, Strength 1.1 (Blessing of Kings: the model has 1). Draft
-- tolerance: 15% on each (assassination.md §6).
section("2 (reference level 60 raid rogue)", function()
  local _, prof = setup(60, REF)
  local w, D, c = weigh()
  ok(math.abs(c.hitNow - 6) < 1e-9 and c.dualWield and c.wdps == 45.6 and c.ohdps == 40.8 and c.crit == 28,
    "setup: sheet read wrong (hit " .. tostring(c.hitNow) .. ", crit " .. tostring(c.crit) .. ")")
  local _, _, x = prof.weights(c, 0)
  ok(x.enc == "raid" and x.T == 180 and x.mutilate, "level 60 with no data: raid over 180 s with Mutilate, got " .. tostring(x.enc) .. " / " .. tostring(x.T))
  for k, v in pairs(w) do ok(finite(v), "weight '" .. k .. "' not finite: " .. tostring(v)) end
  for _, k in ipairs({ "str", "ap", "agi", "wdps", "ohdps", "critp", "critr", "hitp", "hitr", "expp", "expr", "haster", "sta", "armor" }) do
    ok(finite(w[k]) and w[k] > 0, "weight '" .. k .. "' should be positive, got " .. tostring(w[k]))
  end
  ok(w.int == 0 and w.mp5 == 0 and w.sp == 0, "Energy, not mana: Intellect, mp5 and spell power are worth 0")
  ok(w.ap == 1 and w.str == 1, "1 Strength = 1 Attack Power for a rogue")
  local hasteP = w.haster * (w.hitp / w.hitr)
  local function near(v, ref, what) between(v, ref * 0.85, ref * 1.15, what .. " vs WoWSims " .. ref) end
  near(w.agi, 2.06, "Agility")
  near(w.critp, 28.28, "crit per 1%")
  near(w.hitp, 28, "hit per 1%")
  near(w.expp, 27.7, "expertise per 1%")
  near(hasteP, 19.3, "haste per 1%")
  between(D, 2400, 3000, "D (draft: 2700)")
  between(x.parts.poison, 0.3, 0.55, "poisons' share of damage")
  -- WoWSims' order: hit, expertise and crit (all ~28 per 1%) > haste > Agility > Strength = Attack Power
  local top = math.min(w.hitp, w.expp, w.critp)
  ok(top > hasteP and hasteP > w.agi and w.agi > w.str and w.str >= w.ap,
    string.format("order broken: hit %.2f exp %.2f crit %.2f haste %.2f agi %.2f str %.2f ap %.2f", w.hitp, w.expp, w.critp, hasteP, w.agi, w.str, w.ap))
  -- poisons don't use the weapon: a point of weapon DPS is worth well under 14 Attack Power
  ok(w.wdps > w.ohdps and w.wdps < 9 and w.ohdps > 1, string.format("weapon DPS: main %.2f, off %.2f", w.wdps, w.ohdps))
  -- 10 points = 1% of your score
  local hit1 = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Improves your chance to hit by 1%." })
  local p1 = pct(hit1)
  between(p1, w.hitp / D * 100 * 0.999, w.hitp / D * 100 * 1.001, "+1% hit below the cap = hitp / D of your score")
  -- without Venom, poisons are worth less: Attack Power gains on crit less, weapon damage gains
  local nv = {}
  for k, r in pairs(REF) do nv[k] = r end
  nv.Venom, nv.Mutilate = nil, nil
  setup(60, nv)
  local _, _, cn = weigh()
  local _, _, xn = prof.weights(cn, 0)
  ok(not xn.mutilate and xn.parts.poison < x.parts.poison, "no Venom: smaller poison share, Sinister Strike builder")
end)

-- 3: soft hit: dual-wield white swings keep missing past 8% (up to 27%)
section("3 (soft hit)", function()
  local _, prof = setup(60, REF, 1400, { hit = 4.5 })
  local w, _, c = weigh()
  local soft = prof.softHit(c)
  ok(soft and soft.extra == 19, "dual-wield: white swings gain hit for 19% past the cap, got " .. tostring(soft and soft.extra))
  between(soft.factor, 0.15, 0.6, "soft band factor")
  -- +1% hit at 7.5%: half to the cap at full value, half past it at the soft factor
  local hit1 = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Improves your chance to hit by 1%." })
  local _, v = pct(hit1)
  local want = 0.5 * w.hitp + 0.5 * w.hitp * soft.factor
  between(v, want * 0.99, want * 1.01, "+1% hit at 7.5%")
  setup(60, REF, 1400, { hit = 4.5, oh = false })
  local _, _, c3 = weigh()
  ok(A.PROFILES.assassination.softHit(c3) == nil, "one weapon: no dual-wield soft band")
end)

-- 4: encounter defaults and switches, straight through prof.weights
section("4 (encounters)", function()
  local _, prof = setup(60, REF, 1400, { hit = 1 })
  local c = A.GetChar(prof)
  c.cal = nil
  local wr, _, xr = prof.weights(c, 0)
  ok(xr.enc == "raid", "level 60 with no data should weigh for raid, got " .. tostring(xr.enc))
  local cap = prof.defaultCaps(60)
  ok(cap.hit == 8 and cap.exp == 6.5, "raid caps at 60: 8% hit, 6.5% expertise")
  c.cal = { ctx = "solo", b = 1 }
  local _, _, xo = prof.weights(c, 0)
  ok(xo.enc == "raid", "contexts off, level 60: expected raid weights, got " .. tostring(xo.enc))
  DB.contexts = true
  c.cal = { ctx = "dungeon", b = 0 }
  local wd, _, xd = prof.weights(c, 0)
  ok(xd.enc == "dungeon" and xd.T == 40 and xd.miss == 6 and xd.dodge == 6, "dungeon default: 40 s pulls, 6% / 6%")
  ok(wd.hitp > 0 and wd.hitp < wr.hitp * 1.2, "dungeon: hit still priced")
  -- mobs' armor takes more of the weapon damage: poisons (Nature) are a bigger share
  ok(xd.parts.poison > xr.parts.poison, "dungeon: armor raises the poisons' share")
  c.cal = { ctx = "solo", fightLen = 45, gap = 10, b = 0.5 }
  local _, _, xh = prof.weights(c, 0)
  ok(xh.enc == "solo" and math.abs(xh.T - 35) < 1e-9, "blended solo fight 25 -> 45 at b 0.5 = 35 s, got " .. tostring(xh.T))
  c.cal = { ctx = "solo", b = 0 }
  local _, _, xs = prof.weights(c, 0)
  ok(xs.miss == 5 and xs.dodge == 5 and xs.T == 25, "solo at 60: 5% / 5%, 25 s")
  local cl = A.GetChar(prof); cl.level = 50; cl.cal = { ctx = "raid", b = 0 }
  local _, _, xl = prof.weights(cl, 0)
  ok(xl.miss == 6 and xl.T == 40, "level 50 raid: dungeon table and 40 s pulls, got " .. tostring(xl.miss) .. " / " .. tostring(xl.T))
  DB.contexts = nil
  local c30 = A.GetChar(prof); c30.level = 30; c30.cal = nil
  local _, _, x30 = prof.weights(c30, 0)
  ok(x30.enc == "solo", "below 60 with no data should weigh for solo, got " .. tostring(x30.enc))
  local cap30 = prof.defaultCaps(30)
  ok(cap30.hit == 5 and cap30.exp == 5, "solo caps below 60: 5% / 5%")
end)

-- 5: level 30 solo (21 points in Assassination, 350 AP, 20 / 17 DPS daggers, 12% crit, no gear hit)
section("5 (level 30 solo weights)", function()
  local _, prof = setup(30, LVL30, 350, { crit = 12, hit = 0, mh = 20, oh = 17, soh = 1.4 })
  local w, D, c = weigh()
  local _, _, x = prof.weights(c, 0)
  ok(x.enc == "solo" and not x.mutilate, "level 30: solo, Sinister Strike, got " .. tostring(x.enc))
  ok(finite(D) and D > 350, "level 30: D finite and above Attack Power, got " .. tostring(D))
  for _, k in ipairs({ "str", "ap", "agi", "wdps", "ohdps", "critp", "critr", "hitp", "hitr", "expp", "expr", "haster" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  local hasteP = w.haster * (w.hitp / w.hitr)
  ok(w.hitp > w.critp and w.critp > hasteP and w.critp > w.wdps and math.min(hasteP, w.wdps) > w.ohdps and w.ohdps > w.agi and w.agi > w.str,
    string.format("level 30 order: hit %.2f crit %.2f haste %.2f mh %.2f oh %.2f agi %.2f str %.2f", w.hitp, w.critp, hasteP, w.wdps, w.ohdps, w.agi, w.str))
  -- before Deadly Poison (30) and with few AP, the weapon carries more: main hand worth more than at 60
  between(w.wdps, 5, 14, "level 30 main-hand DPS in AP")
end)

-- 6: other layouts and levels
section("6 (layouts and levels)", function()
  -- a sword in the main hand: Mutilate needs a dagger, so Sinister Strike prices it
  local _, prof = setup(60, REF, 1400, { mhSub = "One-Handed Swords", smh = 2.6 })
  local w, D, c = weigh()
  local _, _, x = prof.weights(c, 0)
  ok(not x.mutilate and finite(D) and w.hitp > 0, "no dagger: no Mutilate")
  -- one weapon: no Shank, no Venom, no off hand
  setup(60, REF, 1400, { oh = false })
  local w1, D1, c1 = weigh()
  local _, _, x1 = prof.weights(c1, 0)
  ok(not c1.dualWield and finite(D1) and x1.parts.shank == 0 and w1.ohdps > 0, "one weapon: no Shank, an off hand still priced for Pair")
  -- one dagger and no off hand: Mutilate needs both weapons, so Sinister Strike
  ok(not x1.mutilate, "one weapon: no Mutilate")
  -- review: Slice and Dice up when the speed is read (1.7 / 1.3 shows as 1.42 / 1.08) must not count twice
  setup(60, REF)
  local w0, D0 = weigh()
  UnitExists = function() return true end
  UnitBuff = function(_, i) return ({ "Slice and Dice" })[i] end
  SPEED_MH, SPEED_OH = 1.7 / 1.2, 1.3 / 1.2
  A.Invalidate()
  local ws, Ds = weigh()
  ok(math.abs(Ds - D0) < 1e-6 and math.abs(ws.haster - w0.haster) < 1e-9, string.format("Slice and Dice up: D %.1f -> %.1f", D0, Ds))
  UnitBuff, UnitExists = nil, nil
  -- in combat the game's (hasted) speed is not read: the last clean reading stands
  InCombatLockdown = function() return true end
  SPEED_MH, SPEED_OH = 1.0, 1.0
  A.Invalidate()
  local _, Dc = weigh()
  ok(math.abs(Dc - D0) < 1e-6, string.format("in combat: speed kept, D %.1f -> %.1f", D0, Dc))
  InCombatLockdown = nil
  -- measured uptimes replace the defaults: little Venom means poisons worth less
  local _, _, cv = weigh()
  local _, _, xv0 = prof.weights(cv, 0)
  cv.cal = { b = 1, buffs = { Venom = 0.1, ["Slice and Dice"] = 0.5 } }
  local _, _, xv = prof.weights(cv, 0)
  ok(xv.parts.poison < xv0.parts.poison and xv.parts.white < xv0.parts.white, "measured Venom and Slice and Dice uptime used")
  -- level 1, no Attack Power, no weapon: still returns
  setup(1, {}, 0, { crit = 0, hit = 0, mh = false, oh = false })
  local wl, Dl = weigh()
  ok(finite(Dl) and Dl >= 50, "level 1: D >= 50, got " .. tostring(Dl))
  for k, v in pairs(wl) do ok(finite(v) and v >= 0, "level 1 weight '" .. k .. "' not finite and >= 0: " .. tostring(v)) end
end)

-- 7: tabs; Strength line; set-name hints
section("7 (tabs, Strength, set names)", function()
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
  ok(tostring(eC):find("Mutilate", 1, true) and tostring(eC):find("Deadly Poison", 1, true), "where your damage comes from, by ability")
  ok(tostring(eM):find("10 points = 1% of your score", 1, true) and tostring(eM):find("Your score =", 1, true), "Math tab notes: score wording")
  ok(not tostring(eM):find("% damage", 1, true), "Math tab: no '% damage' wording")
  C_EquipmentSet = {
    GetEquipmentSetIDs = function() return { 1, 2 } end,
    GetEquipmentSetInfo = function(id) return id == 1 and "Rogue PvP" or "Mutilate", 0, id end,
    GetItemLocations = function() return {} end, GetItemIDs = function() return {} end,
  }
  local e = A.Sets.For("assassination")
  ok(e and e.name == "Mutilate", "assassination set hint: expected 'Mutilate', got " .. tostring(e and e.name))
  C_EquipmentSet = nil
end)

DB.contexts = nil
GetCritChance, UnitAttackSpeed = nil, nil
if #failures > 0 then error("run234 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run234 ok")
