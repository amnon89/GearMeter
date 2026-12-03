-- run226: Fury Warrior profile (#226).
-- Reference character and tolerances: docs/profile-drafts/fury.md §5 and §11.
--   1 automatic pick: most points in Fury -> fury; no talents -> fury; a shield -> protection
--   2 reference level 60 raid warrior (18/31/2, pre-raid BiS): the draft's ranges and MythicSim's numbers
--   3 the crit cliff: at 37% sheet crit the order is MythicSim's (expertise > hit > crit)
--   4 white-swing hit past the cap (soft band) and ItemValue pricing it
--   5 encounter defaults and switches (raid at 60, solo below; measured context and fight length)
--   6 level 30 solo: sane, non-zero, ordered weights
--   7 other layouts and levels: two-hander, no talents, level 1, Bloodthirst missing
--   8 Talents and Math tabs open; set-name hints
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

-- the character sheet: crit, weapon speeds, the spells a warrior has trained
local CRIT, SPEED_MH, SPEED_OH = 30, 2.7, 2.6
local KNOWN = { Whirlwind = 901, Charge = 902 }
GetCritChance = function() return CRIT end
UnitAttackSpeed = function() return SPEED_MH, SPEED_OH end
C_Spell = { GetSpellInfo = function(name) local id = KNOWN[name]; return id and { spellID = id } or nil end }

-- §5: MythicSim's 18/31/2
local REF = {
  ["Improved Heroic Strike"] = 3, ["Improved Rend"] = 3, ["Improved Tactical Mastery"] = 3, ["Improved Overpower"] = 2,
  ["Anger Management"] = 1, ["Deep Wounds"] = 3, ["Spearing Strike"] = 1, Impale = 2,
  Cruelty = 5, ["Unbridled Wrath"] = 5, ["Furious Precision"] = 3, Enrage = 3, ["Dual Wield Specialization"] = 5,
  ["Reckless Swings"] = 1, ["Improved Execute"] = 2, ["Death Wish"] = 1, ["Improved Whirlwind"] = 2, Flurry = 3, Bloodthirst = 1,
  ["Improved Bloodrage"] = 2,
}
-- 0/5/46: a Protection warrior
local PROT = { Cruelty = 5, ["Improved Bloodrage"] = 2, ["Shield Specialization"] = 5, ["Iron Will"] = 3, Anticipation = 5,
  ["Improved Revenge"] = 3, ["Last Stand"] = 1, Defiance = 3, ["Improved Sunder Armor"] = 3, Vanguard = 2,
  ["Concussion Blow"] = 1, ["Focused Rage"] = 3, Bastion = 5, ["Shield Slam"] = 1, ["Improved Shield Wall"] = 2, ["Master of Defense"] = 3 }
-- a level 30 leveling build (21 points in Fury, no Bloodthirst yet)
local LVL30 = { Cruelty = 5, ["Unbridled Wrath"] = 5, ["Furious Precision"] = 3, Enrage = 5, ["Dual Wield Specialization"] = 3 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local n = 2260
local function gear(loc, sub, lines) n = n + 1; return item(n, loc, sub, lines) end
-- gear hit on the head; a main hand and (optionally) an off hand, a two-hander or a shield
local function wear(hitPct, mh, oh, kind)
  for k in pairs(E) do E[k] = nil end
  if hitPct and hitPct > 0 then E[1] = gear("INVTYPE_HEAD", "Plate", { "Head", "Equip: Improves your chance to hit by " .. hitPct .. "%." }) end
  if kind == "2h" then
    E[16] = gear("INVTYPE_2HWEAPON", "Two-Handed Axes", { "Axe", "(" .. mh .. " damage per second)" })
  elseif mh then
    E[16] = gear("INVTYPE_WEAPONMAINHAND", "One-Handed Axes", { "Axe", "(" .. mh .. " damage per second)" })
  end
  if kind == "shield" then
    E[17] = gear("INVTYPE_SHIELD", "Shields", { "Shield", "2500 Armor", "45 Block" })
  elseif oh then
    E[17] = gear("INVTYPE_WEAPON", "One-Handed Swords", { "Sword", "(" .. oh .. " damage per second)" })
  end
  A.Invalidate()
end
-- §5 R: Human 60, AP 1700, main hand 47 DPS 2.7 s, off hand 44 DPS 2.6 s, 6.8% hit, 30% crit
local function setup(level, talents, ap, opts)
  opts = opts or {}
  CRIT, SPEED_MH, SPEED_OH = opts.crit or 30, opts.smh or 2.7, opts.soh or 2.6
  KNOWN.Whirlwind = (opts.ww ~= false) and 901 or nil
  setTalents(talents)
  wear(opts.hit == nil and 6.8 or opts.hit, opts.mh == nil and 47 or opts.mh, opts.oh == nil and 44 or opts.oh, opts.kind)
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  H.set("WARRIOR", opts.race or "Human", level, ap or 1700, 0)
  A.HandleSlash("profile fury")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "fury" and prof, "setup: '/gm profile fury' did not give the profile (got " .. tostring(key) .. ")")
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
  wear(6.8, 47, 44)
  setTalents(REF); auto()
  local pts = A.TreePoints("WARRIOR")
  ok(pts[1] == 18 and pts[2] == 31 and pts[3] == 2, string.format("18/31/2 read as %s/%s/%s", pts[1], pts[2], pts[3]))
  local key, prof, manual = A.ActiveProfile()
  ok(key == "fury", "18/31/2: expected 'fury', got " .. tostring(key))
  ok(manual == false, "an automatic pick must not be reported as manual")
  ok(prof.name == "Fury Warrior" and prof.class == "WARRIOR" and prof.tree == 2 and prof.unit == "Attack Power" and not prof.tank,
    "fury profile fields wrong")
  -- a shield on: tanking, whatever the talents
  wear(6.8, 47, nil, "shield")
  ok(A.ActiveProfile() == "protection", "Fury talents with a shield: expected 'protection', got " .. tostring((A.ActiveProfile())))
  wear(6.8, 47, 44)
  setTalents(PROT); auto()
  ok(A.ActiveProfile() == "protection", "0/5/46: expected 'protection', got " .. tostring((A.ActiveProfile())))
  -- levels 1-9: no talent points yet; a warrior levels by dealing damage
  H.set("WARRIOR", "Human", 8, 60, 0)
  setTalents({}); auto()
  ok(A.ActiveProfile() == "fury", "no talent points: expected 'fury', got " .. tostring((A.ActiveProfile())))
  local listed = {}
  for _, k in ipairs(A.ClassProfiles()) do listed[k] = true end
  ok(listed.fury and listed.protection, "a warrior's selectable profiles should include fury and protection")
  UI.chat = {}
  A.HandleSlash("profile fury")
  local k2, _, m2 = A.ActiveProfile()
  ok(k2 == "fury" and m2 == true and UI.chatText():find("Fury Warrior", 1, true), "/gm profile fury: got " .. tostring(k2))
  A.HandleSlash("profile auto")
end)

-- 2: the reference raid warrior (§5 R). Draft §11 test 2-3 ranges, and MythicSim (S1, per 1% vs
-- Strength): expertise 15.3, hit 13.3, haste 8.7, Attack Power 0.45. The draft lands within 5% on
-- hit, expertise and haste; the test allows 10%. Crit is +32% at 30% sheet crit (§6, the white
-- crit cap), so crit is checked against the draft's own range.
section("2 (reference level 60 raid warrior)", function()
  local _, prof = setup(60, REF)
  local w, D, c = weigh()
  ok(math.abs(c.hitNow - 6.8) < 1e-9 and c.dualWield and c.wdps == 47 and c.ohdps == 44 and c.crit == 30,
    "setup: sheet read wrong (hit " .. tostring(c.hitNow) .. ", crit " .. tostring(c.crit) .. ")")
  local _, _, x = prof.weights(c, 0)
  ok(x.enc == "raid" and x.T == 180, "level 60 with no data: raid over 180 s, got " .. tostring(x.enc) .. " / " .. tostring(x.T))
  for k, v in pairs(w) do ok(finite(v), "weight '" .. k .. "' not finite: " .. tostring(v)) end
  for _, k in ipairs({ "str", "ap", "agi", "wdps", "ohdps", "critp", "critr", "hitp", "hitr", "expp", "expr", "haster", "sta", "armor" }) do
    ok(finite(w[k]) and w[k] > 0, "weight '" .. k .. "' should be positive, got " .. tostring(w[k]))
  end
  ok(w.int == 0 and w.mp5 == 0 and w.sp == 0, "Rage, not mana: Intellect, mp5 and spell power are worth 0")
  local s = w.str
  local hasteP = w.haster * (w.hitp / w.hitr)       -- haste per 1% (10 rating per 1% at 60, like hit)
  ok(math.abs(w.ap / s - 0.5) < 1e-9, "1 Strength = 2 Attack Power")
  between(D, 2200, 2500, "D (draft: 2352)")
  between(w.critp / s, 17, 21, "crit per 1% / Str (draft 18.9)")
  between(w.expp / s, 13.5, 16.5, "expertise per 1% / Str (draft 14.9)")
  between(w.hitp / s, 12.5, 15.5, "hit per 1% / Str (draft 13.8)")
  between(hasteP / s, 7.5, 9.5, "haste per 1% / Str (draft 8.5)")
  between(w.wdps, 6.5, 8.0, "main-hand DPS in AP (draft 7.25)")
  between(w.ohdps, 4.3, 5.5, "off-hand DPS in AP (draft 4.9)")
  -- MythicSim (S1) within 10%
  between(w.hitp / s, 13.3 * 0.9, 13.3 * 1.1, "hit vs MythicSim 13.3")
  between(w.expp / s, 15.3 * 0.9, 15.3 * 1.1, "expertise vs MythicSim 15.3")
  between(hasteP / s, 8.7 * 0.9, 8.7 * 1.1, "haste vs MythicSim 8.7")
  between(w.ap / s, 0.45 * 0.9, 0.45 * 1.15, "Attack Power vs MythicSim 0.45 (+11%: Blessing of Kings, §6)")
  -- §5's order at R: crit > expertise > hit > haste > MH DPS > OH DPS > Str > Agi > AP
  ok(w.critp > w.expp and w.expp > w.hitp and w.hitp > hasteP and hasteP > w.wdps and w.wdps > w.ohdps
    and w.ohdps > w.str and w.str > w.agi and w.agi > w.ap,
    string.format("order broken: crit %.2f exp %.2f hit %.2f haste %.2f mh %.2f oh %.2f str %.2f agi %.2f ap %.2f",
      w.critp, w.expp, w.hitp, hasteP, w.wdps, w.ohdps, w.str, w.agi, w.ap))
  -- 10 points = 1% of your score
  local hit1 = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Improves your chance to hit by 1%." })
  local p1 = pct(hit1)
  between(p1, w.hitp / D * 100 * 0.999, w.hitp / D * 100 * 1.001, "+1% hit below the cap = hitp / D of your score")
end)

-- 3: the crit cliff (§6, U1): past about 36% sheet crit white swings can't crit any more often
section("3 (crit cliff)", function()
  setup(60, REF, 1700, { crit = 37 })
  local w = weigh()
  ok(w.critp < w.hitp and w.hitp < w.expp, string.format("37%% crit: MythicSim's order expertise > hit > crit, got exp %.2f hit %.2f crit %.2f", w.expp, w.hitp, w.critp))
  ok(w.critp / w.str < 14, "37% crit: crit per 1% / Str under 14, got " .. tostring(w.critp / w.str))
end)

-- 4: soft hit: white swings keep missing past 8% (27% dual-wield, 17% off hand with Furious Precision 3/3)
section("4 (soft hit)", function()
  local _, prof = setup(60, REF, 1700, { hit = 7.5 })
  local w, _, c = weigh()
  local soft = prof.softHit(c)
  ok(soft and soft.extra == 9, "Furious Precision 3/3: white swings gain hit for 9% past the cap, got " .. tostring(soft and soft.extra))
  between(soft.factor, 0.4, 0.7, "soft band factor")
  -- +1% hit at 7.5%: half to the cap at full value, half past it at the soft factor
  local hit1 = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Improves your chance to hit by 1%." })
  local _, v = pct(hit1)
  local want = 0.5 * w.hitp + 0.5 * w.hitp * soft.factor
  between(v, want * 0.99, want * 1.01, "+1% hit at 7.5%")
  local fp = {}
  for k, r in pairs(REF) do fp[k] = r end
  fp["Furious Precision"] = nil
  setup(60, fp, 1700, { hit = 7.5 })
  local _, _, c2 = weigh()
  local s2 = A.PROFILES.fury.softHit(c2)
  ok(s2 and s2.extra == 19, "no Furious Precision: 19% past the cap, got " .. tostring(s2 and s2.extra))
  setup(60, REF, 1700, { hit = 7.5, oh = 0 })
  local _, _, c3 = weigh()
  ok(A.PROFILES.fury.softHit(c3) == nil, "one weapon: no dual-wield soft band")
end)

-- 5: encounter defaults and switches, straight through prof.weights
section("5 (encounters)", function()
  local _, prof = setup(60, REF, 1700, { hit = 4 })
  local c = A.GetChar(prof)
  c.cal = nil
  local wr, _, xr = prof.weights(c, 0)
  ok(xr.enc == "raid", "level 60 with no data should weigh for raid, got " .. tostring(xr.enc))
  local cap = prof.defaultCaps(60)
  ok(cap.hit == 8 and cap.exp == 6.5, "raid caps at 60: 8% hit, 6.5% expertise")
  -- contexts off: measured data is filed as solo and must not turn a 60 into a solo warrior
  c.cal = { ctx = "solo", b = 1 }
  local _, _, xo = prof.weights(c, 0)
  ok(xo.enc == "raid", "contexts off, level 60: expected raid weights, got " .. tostring(xo.enc))
  DB.contexts = true
  c.cal = { ctx = "dungeon", b = 0 }
  local wd, _, xd = prof.weights(c, 0)
  ok(xd.enc == "dungeon" and xd.T == 40, "dungeon default: 40 s pulls, got " .. tostring(xd.enc) .. " / " .. tostring(xd.T))
  ok(wd.hitp > 0 and wd.hitp < wr.hitp, "dungeon: level 62 mobs miss 6%, so each 1% of hit is worth less than on a boss")
  ok(wd.wdps / wd.hitp > wr.wdps / wr.hitp, "dungeon: Whirlwind hits a pack, so weapon damage gains on hit")
  -- 7% hit is past the dungeon's 6% miss: ability hit worth nothing there, only the white band
  c.hitNow = 7
  local wcap, _, xcap = prof.weights(c, 0)
  ok(xcap.miss == 6 and xcap.dodge == 6, "dungeon hit table: 6% miss, 6% dodge, got " .. tostring(xcap.miss) .. " / " .. tostring(xcap.dodge))
  ok(wcap.hitp > 0, "hitp is priced just under the cap, so it stays positive")
  c.hitNow = 4
  -- measured fight length blends in by cal.b
  c.cal = { ctx = "solo", fightLen = 45, gap = 10, b = 0.5 }
  local _, _, xh = prof.weights(c, 0)
  ok(xh.enc == "solo" and math.abs(xh.T - 35) < 1e-9, "blended solo fight 25 -> 45 at b 0.5 = 35 s, got " .. tostring(xh.T))
  -- solo: one mob your level (5% / 5%), Charge's Rage spread over a short fight, Rage from being hit
  c.cal = { ctx = "solo", b = 0 }
  local _, _, xs = prof.weights(c, 0)
  ok(xs.miss == 5 and xs.dodge == 5 and xs.T == 25, "solo at 60: 5% / 5%, 25 s")
  ok(xs.parts.rage > xr.parts.rage, "solo: more spare Rage than a raid boss (Charge, being hit)")
  -- a "raid" below 60 is dungeon pulls: the dungeon's table and its fight
  local cl = A.GetChar(prof); cl.level = 50; cl.cal = { ctx = "raid", b = 0 }
  local _, _, xl = prof.weights(cl, 0)
  ok(xl.miss == 6 and xl.T == 40, "level 50 raid: dungeon table and 40 s pulls, got " .. tostring(xl.miss) .. " / " .. tostring(xl.T))
  -- the Flurry calibration note compares measured uptime with the model's own (it follows crit), not 0.6
  c.cal = { ctx = "raid", b = 0.5, time = 1800, buffs = { Flurry = 0.95 } }
  A.Weights("fury", prof, c)
  local _, _, xf = prof.weights(c, 0)
  local note
  for _, nt in ipairs(c.calNotes or {}) do if nt[1] == "Flurry up" then note = nt end end
  ok(note and math.abs(note[2] - xf.flurry) < 1e-9 and math.abs(note[2] - 0.6) > 0.01,
    "Flurry note: model uptime should be the profile's own, got " .. tostring(note and note[2]))
  DB.contexts = nil
  local c30 = A.GetChar(prof); c30.level = 30; c30.cal = nil
  local _, _, x30 = prof.weights(c30, 0)
  ok(x30.enc == "solo", "below 60 with no data should weigh for solo, got " .. tostring(x30.enc))
  local cap30 = prof.defaultCaps(30)
  ok(cap30.hit == 5 and cap30.exp == 5, "solo caps below 60: 5% / 5%")
end)

-- 6: level 30 solo (21 points in Fury, 400 AP, 20 DPS main hand, 18 DPS off hand, 12% crit, no gear hit)
section("6 (level 30 solo weights)", function()
  local _, prof = setup(30, LVL30, 400, { crit = 12, hit = 0, mh = 20, oh = 18, ww = false, smh = 2.6, soh = 2.4 })
  local w, D, c = weigh()
  local _, _, x = prof.weights(c, 0)
  ok(x.enc == "solo", "level 30 with no data should weigh for solo, got " .. tostring(x.enc))
  ok(finite(D) and D > 400, "level 30: D finite and above Attack Power, got " .. tostring(D))
  for _, k in ipairs({ "str", "ap", "agi", "wdps", "ohdps", "critp", "critr", "hitp", "hitr", "expp", "expr", "haster" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  -- no Bloodthirst, no Whirlwind: nearly all white swings. Attack Power feeds both hands, a point of
  -- main-hand DPS only one, so main-hand DPS is 14 AP x the main hand's share of white damage
  between(w.wdps, 7.5, 11, "level 30 main-hand DPS in AP")
  ok(w.critp > w.wdps and w.hitp > w.wdps and w.wdps > w.ohdps and w.ohdps > w.str and w.str > w.ap,
    string.format("level 30 order: crit %.2f hit %.2f mh %.2f oh %.2f str %.2f ap %.2f", w.critp, w.hitp, w.wdps, w.ohdps, w.str, w.ap))
  ok(c, "char")
end)

-- 7: other layouts and levels
section("7 (layouts and levels)", function()
  -- level 40, a two-hander (3.5 s): Rage x4.5/3.46 a swing, no off hand
  local _, prof = setup(40, LVL30, 900, { crit = 15, hit = 2, mh = 40, oh = 0, kind = "2h", smh = 3.5 })
  local w, D, c = weigh()
  ok(not c.dualWield and finite(D), "two-hander: not dual-wielding")
  ok(w.wdps > 7 and w.ohdps > 0, "two-hander: main hand > 7 AP per DPS and an off hand still priced for Pair, got " .. tostring(w.wdps) .. " / " .. tostring(w.ohdps))
  ok(prof.softHit(c) == nil, "two-hander: no soft band")
  -- level 20, no talents, no Whirlwind: white swings and Heroic Strike only, about 14 AP per DPS
  setup(20, {}, 200, { crit = 8, hit = 0, mh = 12, oh = 0, ww = false, smh = 2.6 })
  local w20 = weigh()
  between(w20.wdps, 13, 15.5, "level 20, white swings only: main-hand DPS")
  -- level 1, no Attack Power, no weapon: still returns
  setup(1, {}, 0, { crit = 0, hit = 0, mh = 0, oh = 0, ww = false })
  local w1, D1 = weigh()
  ok(finite(D1) and D1 >= 50, "level 1: D >= 50, got " .. tostring(D1))
  for k, v in pairs(w1) do ok(finite(v) and v >= 0, "level 1 weight '" .. k .. "' not finite and >= 0: " .. tostring(v)) end
  -- the reference without Bloodthirst: less damage is Attack Power alone, so weapon damage is worth more
  setup(60, REF)
  local w0 = weigh()
  local noBT = {}
  for k, r in pairs(REF) do noBT[k] = r end
  noBT.Bloodthirst = nil
  setup(60, noBT)
  local wb = weigh()
  ok(wb.hitp > 0 and wb.wdps > w0.wdps, string.format("no Bloodthirst: weapon DPS rises (%.2f -> %.2f)", w0.wdps, wb.wdps))
end)

-- 8: Talents and Math tabs; set-name hints
section("8 (tabs, set names)", function()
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
  ok(tostring(eC):find("Bloodthirst", 1, true) and tostring(eC):find("Heroic Strike", 1, true), "where your damage comes from, by ability")
  ok(tostring(eM):find("10 points = 1% of your score", 1, true) and tostring(eM):find("Your score =", 1, true), "Math tab notes: score wording")
  -- 'Warrior Tank' must not win over 'Warrior DPS' for Fury
  C_EquipmentSet = {
    GetEquipmentSetIDs = function() return { 1, 2 } end,
    GetEquipmentSetInfo = function(id) return id == 1 and "Warrior Tank" or "Warrior DPS", 0, id end,
    GetItemLocations = function() return {} end, GetItemIDs = function() return {} end,
  }
  local e = A.Sets.For("fury")
  ok(e and e.name == "Warrior DPS", "fury set hint: expected 'Warrior DPS', got " .. tostring(e and e.name))
  C_EquipmentSet = nil
end)

DB.contexts = nil
GetCritChance, UnitAttackSpeed = nil, nil
C_Spell = { GetSpellInfo = function() return nil end }
if #failures > 0 then error("run226 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run226 ok")
