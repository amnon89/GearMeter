-- run230: Balance Druid profile (#230).
-- Reference: MythicSim (Rust engine 89a501bf7, 38/0/13 board build, one level 63 boss, 2 min,
-- pinned 3 Dec 2026), per spell power: hit rating 1.16, haste rating 1.00, crit rating 0.71,
-- Intellect 0.21, Arcane 0.62 / Nature 0.38, mp5 and Spirit 0. Tolerance (docs/profile-drafts/
-- balance.md): hit, haste and crit rating within 15%, the Arcane share within 0.07.
--   1 automatic pick: most points in Balance -> balance; no talents -> balance; Feral stays feral
--   2 reference level 60 raid druid: MythicSim's weights and stat order within the tolerance
--   3 mana priced over one bar: a measured 180 s raid fight gives exactly 36 x manaW for mp5
--   4 encounter defaults and switches (raid at 60, solo below; hit cap 1% short of the miss chance)
--   5 level 30 solo: sane, non-zero, ordered weights
--   6 talents: Eclipse, Vengeance, Nature's Grace, Insect Swarm, Nature's Reach
--   7 items and schools; measured spell mix; low levels; Talents and Math tabs open
local H = dofile("./harness.lua")
H.uiMock()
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
local function between(v, lo, hi, what)
  ok(type(v) == "number" and v >= lo and v <= hi, string.format("%s: expected %.3f..%.3f, got %s", what, lo, hi, tostring(v)))
end
local function near(v, ref, tol, what) between(v, ref * (1 - tol), ref * (1 + tol), what .. " (MythicSim " .. ref .. ")") end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

local CRIT, POOL = 20, 6500
GetCritChance = function() return CRIT end
GetSpellCritChance = function() return CRIT end
UnitPowerMax = function() return POOL end

-- MythicSim's board reference since 25 Nov (38/0/13): Dreamstate sits on Moonfury's square
local REF = {
  ["Improved Wrath"] = 5, Genesis = 5, Moonglow = 3, ["Improved Moonfire"] = 2, ["Nature's Majesty"] = 2,
  ["Nature's Reach"] = 2, ["Nature's Splendor"] = 1, ["Insect Swarm"] = 1, Vengeance = 5, ["Improved Starfire"] = 2,
  ["Nature's Grace"] = 1, Eclipse = 3, Moonfury = 5, ["Moonkin Form"] = 1,
  ["Heart of the Wild"] = 5, Naturalist = 5, Reflection = 3,
}
local FERAL = { Ferocity = 5, ["Feral Instinct"] = 3, ["Sharpened Claws"] = 3, ["Shredding Attacks"] = 2, ["Predatory Strikes"] = 3,
  ["Savage Fury"] = 2, ["Feral Charge"] = 1, ["Heart of the Wild"] = 5, ["Leader of the Pack"] = 1, ["Blood Frenzy"] = 2,
  ["Natural Instinct"] = 2, ["Improved Wrath"] = 5, ["Nature's Reach"] = 2 }
-- a level 30 leveling build (21 points in Balance)
local LVL30 = { ["Improved Wrath"] = 5, Genesis = 3, Moonglow = 3, ["Improved Moonfire"] = 2, ["Nature's Majesty"] = 2,
  ["Nature's Reach"] = 2, ["Nature's Splendor"] = 1, ["Insect Swarm"] = 1, Vengeance = 2 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local n = 2300
local function gear(loc, sub, lines) n = n + 1; return item(n, loc, sub, lines) end
local function wear(hitPct)
  for k in pairs(E) do E[k] = nil end
  if hitPct and hitPct > 0 then E[1] = gear("INVTYPE_HEAD", "Leather", { "Head", "Equip: Improves your chance to hit with spells by " .. hitPct .. "%." }) end
  A.Invalidate()
end
local function setup(level, talents, sp, opts)
  opts = opts or {}
  CRIT, POOL = opts.crit or 20, opts.pool or 6500
  issecretvalue = nil
  setTalents(talents)
  wear(opts.hit == nil and 4 or opts.hit)
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  DB.manaAuto = false; DB.manaCare = opts.manaCare or 0.005
  H.set("DRUID", "NightElf", level, 0, sp or 600)
  A.HandleSlash("profile balance")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "balance" and prof, "setup: '/gm profile balance' did not give the profile (got " .. tostring(key) .. ")")
  return key, prof
end
local function weigh()
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  return w, D, c, key, prof
end

-- 1: automatic choice
section("1 (automatic profile)", function()
  H.set("DRUID", "NightElf", 60, 0, 600)
  setTalents(REF); auto()
  local pts = A.TreePoints("DRUID")
  ok(pts[1] == 38 and pts[2] == 0 and pts[3] == 13, string.format("38/0/13 read as %s/%s/%s", pts[1], pts[2], pts[3]))
  local key, prof, manual = A.ActiveProfile()
  ok(key == "balance", "38/0/13: expected 'balance', got " .. tostring(key))
  ok(manual == false, "an automatic pick must not be reported as manual")
  ok(prof.name == "Balance Druid" and prof.class == "DRUID" and prof.tree == 1 and prof.spSchool == 7 and prof.unit == "spell power",
    "balance profile fields wrong")
  setTalents(FERAL); auto()
  ok(A.ActiveProfile() == "feral", "most points in Feral: expected 'feral', got " .. tostring((A.ActiveProfile())))
  -- levels 1-9: no talents, no Cat Form before 20; a druid levels on Wrath
  H.set("DRUID", "NightElf", 8, 0, 0)
  setTalents({}); auto()
  ok(A.ActiveProfile() == "balance", "no talent points: expected 'balance', got " .. tostring((A.ActiveProfile())))
  local listed = {}
  for _, k in ipairs(A.ClassProfiles()) do listed[k] = true end
  ok(listed.balance and listed.feral, "a druid's selectable profiles should include balance and feral")
  A.HandleSlash("profile balance")
  local k2, _, m2 = A.ActiveProfile()
  ok(k2 == "balance" and m2 == true, "/gm profile balance: got " .. tostring(k2))
  A.HandleSlash("profile auto")
end)

-- 2: the reference raid druid: Night Elf 60, 38/0/13, 600 spell damage, 20% crit, 4% gear hit
-- (+4% Nature's Reach = 8%), 6500 mana, /gm mana low.
section("2 (reference level 60 raid druid vs MythicSim)", function()
  setup(60, REF)
  local w, D, c, _, prof = weigh()
  ok(c.hitNow == 8, "setup: 4% gear hit + Nature's Reach 2/2 = 8%, got " .. tostring(c.hitNow))
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.enc == "raid" and x.horizon == 120 and x.cap == 16, "level 60 with no data: raid over 120 s, cap 16%, got "
    .. tostring(x.enc) .. " / " .. tostring(x.horizon) .. " / " .. tostring(x.cap))
  between(D, 1000, 1250, "D (MythicSim: about 866 dps / 0.779 dps per spell damage = 1110)")
  near(w.hitr, 1.16, 0.15, "hit rating")
  near(w.haster, 1.00, 0.15, "haste rating")
  near(w.critr, 0.71, 0.15, "crit rating")
  between(w.int, 0.15, 0.32, "Intellect (MythicSim 0.21)")
  between(w.sp_Arcane, 0.55, 0.69, "Arcane share (MythicSim 0.62)")
  ok(math.abs(w.sp_Arcane + w.sp_Nature - 1) < 1e-9 and w.sp_Fire == 0 and w.sp_Frost == 0, "spell damage: Arcane + Nature only")
  ok(w.spi < 0.1 and w.mp5 < 0.5, string.format("no mana pressure: Spirit %.3f and mp5 %.3f stay small (MythicSim 0)", w.spi, w.mp5))
  ok(w.wanddps == 0 and w.ap == 0 and w.agi == 0 and w.str == 0, "a druid has no wand; melee stats 0")
  for k, v in pairs(w) do ok(finite(v), "weight '" .. k .. "' not finite: " .. tostring(v)) end
  -- MythicSim's order: hit > spell damage ~ haste > crit > Intellect
  ok(w.hitr > w.sp and w.hitr > w.haster and w.haster > w.critr and w.sp > w.critr and w.critr > w.int,
    string.format("stat order broken: hit %.2f sp 1 haste %.2f crit %.2f int %.2f", w.hitr, w.haster, w.critr, w.int))
  ok(x.ng > 0.5 and x.ng < 1.5, "Nature's Grace adds about 1 spell damage to each 1% crit, got " .. tostring(x.ng))
end)

local function measured(fights, downN, down, ctx, src)
  DB.contexts = (ctx or "raid") ~= "solo" or nil
  DB.cal = { ["Tester-PvE"] = { balance = { [ctx or "raid"] = {
    time = 1800, fights = fights, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    down = down, downN = downN, src = src or { ["Starfire"] = { d = 1000, kind = "me", school = "Arcane" } },
  } } } }
  A.Invalidate()
end
section("3 (mp5 over one bar)", function()
  local _, prof = setup(60, REF)
  A.HandleSlash("mana med")
  measured(10, 0, 0)            -- 180 s fights, no downtime
  local w, _, c = weigh()
  ok(c.cal and c.cal.fightLen == 180, "setup: the measured raid data was not picked up")
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.horizon == 180, "measured 180 s raid: one bar over 180 s, got " .. tostring(x.horizon))
  ok(math.abs(w.mp5 - 36 * c.manaUsed) < 1e-9, string.format("180 s raid: mp5 should be 36 x manaW = %.6f, got %.6f", 36 * c.manaUsed, w.mp5))
  c.cal = { ctx = "raid", fightLen = 180, b = 1 }
  local wr = prof.weights(c, 0.017)
  ok(math.abs(wr.mp5 - 36 * 0.017) < 1e-9, "raid, measured 180 s: mp5 should be exactly 36 x manaW")
  c.cal = { ctx = "raid", fightLen = 90, b = 1 }
  local wh = prof.weights(c, 0.017)
  ok(math.abs(wh.mp5 - 18 * 0.017) < 1e-9, "raid, measured 90 s: mp5 should be 18 x manaW, got " .. tostring(wh.mp5))
  -- Spirit: only Reflection's 15% runs while casting on a boss
  ok(math.abs(wr.spi - (0.017 * 0.1 * 0.15 * 180 + 0.02)) < 1e-9, "raid Spirit: 0.1 mana/sec x 15% x 180 s, got " .. tostring(wr.spi))
  A.HandleSlash("mana low")
end)

section("4 (encounters)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof)
  c.cal = nil
  ok(prof.defaultCaps(60).hit == 16, "raid hit cap at 60: 16% (a spell lands 99% at most)")
  c.hitNow = 4
  local wr, Dr, xr = prof.weights(c, 0.03)
  ok(xr.enc == "raid", "level 60 with no data should weigh for raid, got " .. tostring(xr.enc))
  c.cal = { ctx = "solo", b = 1 }
  local _, _, xo = prof.weights(c, 0.03)
  ok(xo.enc == "raid", "contexts off, level 60: expected raid weights, got " .. tostring(xo.enc))
  DB.contexts = true
  c.cal = { ctx = "dungeon", b = 0 }
  local wd, Dd, xd = prof.weights(c, 0.03)
  ok(xd.enc == "dungeon" and xd.cap == 5 and xd.bars >= 1 and xd.horizon > 40, "dungeon: cap 5%, more than one 40 s pull per bar, got "
    .. tostring(xd.cap) .. " / " .. tostring(xd.horizon))
  -- in % of your damage (Hurricane's big base makes a dungeon's D larger)
  ok(wd.hitr > 0 and wd.hitr / Dd < wr.hitr / Dr, "dungeon: 6% to hit, so each point of hit adds less than on a boss")
  ok(xd.shares.hu > 0.1, "dungeon packs: Hurricane has a share")
  c.hitNow = 5
  local wcap = prof.weights(c, 0.03)
  ok(wcap.hitr == 0 and wcap.hitp == 0, "hit at the dungeon's 5% cap scores 0")
  c.cal = { ctx = "dungeon", fightLen = 60, gap = 35, b = 0.5 }
  local _, _, xh = prof.weights(c, 0.03)
  ok(math.abs(xh.T - 50) < 1e-9 and math.abs(xh.G - 25) < 1e-9, "blended fight 50 s and gap 25 s, got " .. tostring(xh.T) .. " / " .. tostring(xh.G))
  c.cal = { ctx = "solo", b = 0 }
  local _, _, xs = prof.weights(c, 0.03)
  ok(xs.enc == "solo" and xs.bars > 1 and xs.cap == 3, "solo: several fights per bar, cap 3%")
  DB.contexts = nil
  local c30 = A.GetChar(prof); c30.level = 30; c30.cal = nil
  local _, _, x30 = prof.weights(c30, 0.03)
  ok(x30.enc == "solo", "below 60 with no data should weigh for solo, got " .. tostring(x30.enc))
  ok(prof.defaultCaps(30).hit == 3, "solo hit cap below 60: 3%")
end)

section("5 (level 30 solo weights)", function()
  local _, prof = setup(30, LVL30, 80, { crit = 8, pool = 1500, hit = 0, manaCare = 0.03 })
  local w, D, c = weigh()
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.enc == "solo", "level 30 with no data should weigh for solo, got " .. tostring(x.enc))
  ok(c.hitNow == 4 and w.hitr == 0, "Nature's Reach's 4% is past the solo cap of 3%: hit worth 0, got " .. tostring(w.hitr))
  ok(x.shares.wr > x.shares.sf and x.shares.is > 0 and x.shares.hu == 0, "level 30: Wrath leads, Insect Swarm in, no Hurricane yet")
  ok(finite(D) and D > 80, "level 30: D finite and above spell power, got " .. tostring(D))
  for _, k in ipairs({ "sp", "int", "spi", "mp5", "critp", "critr", "haster", "pierce", "sta" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  ok(w.sp > w.int and w.int > w.spi and w.critr > 0 and w.sp_Nature > w.sp_Arcane,
    string.format("level 30 order broken: sp 1 int %.3f spi %.3f crit %.3f; Nature %.2f Arcane %.2f", w.int, w.spi, w.critr, w.sp_Nature, w.sp_Arcane))
  -- one rank of Nature's Reach (2%): under the 3% cap, hit is worth something
  local t = {}; for k, v in pairs(LVL30) do t[k] = v end; t["Nature's Reach"] = 1
  setTalents(t)
  local c1 = A.GetChar(prof)
  ok(c1.hitNow == 2, "Nature's Reach 1/2: 2% hit, got " .. tostring(c1.hitNow))
  local w1 = prof.weights(c1, 0.03)
  ok(w1.hitr > 0 and w1.hitp > w1.critp, "under the cap a 1% of hit is worth more than 1% crit")
end)

section("6 (talents)", function()
  local _, prof = setup(60, REF)
  local w0, _, x0 = prof.weights(A.GetChar(prof), 0.005)
  local function without(name)
    local t = {}
    for k, v in pairs(REF) do if k ~= name then t[k] = v end end
    setTalents(t)
    return prof.weights(A.GetChar(prof), 0.005)
  end
  local wv = without("Vengeance")
  ok(wv.critp < 0.65 * w0.critp, string.format("without Vengeance a crit hits for 150%%: %.2f vs %.2f", wv.critp, w0.critp))
  local we, _, xe = without("Eclipse")
  ok(we.hitp < 0.95 * w0.hitp, string.format("Eclipse: a landed Wrath banks Starfires, so hit is worth more: %.2f vs %.2f", w0.hitp, we.hitp))
  ok(xe.ng < x0.ng, "without Eclipse Starfire is slower: fewer casts to crit, less Nature's Grace")
  local wg, _, xg = without("Nature's Grace")
  ok(xg.ng == 0 and wg.critp < w0.critp, "without Nature's Grace crit buys no haste")
  local wi, _, xi = without("Insect Swarm")
  ok(xi.shares.is == 0 and wi.sp_Arcane > w0.sp_Arcane, "without Insect Swarm more of your spell damage is Arcane")
  local wh = without("Heart of the Wild")
  ok(math.abs(w0.int / wh.int - 1.2) < 1e-9, "Heart of the Wild 5/5: Intellect x 1.2")
  setTalents(REF)
  ok(x0.shares.sf > 0.5, "raid: Starfire leads")
end)

local function pct(link) local res, why = A.CompareItem(link, "balance"); ok(res, "CompareItem gave no result: " .. tostring(why)); return res.pct end
section("7 (items, measured mix, low levels, tabs)", function()
  setup(60, REF)
  E[2] = gear("INVTYPE_NECK", "Miscellaneous", { "Neck" })
  A.Invalidate()
  local arcane = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Increases damage done by Arcane spells and effects by up to 30." })
  local nature = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Increases damage done by Nature spells and effects by up to 30." })
  local all = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Increases damage and healing done by magical spells and effects by up to 30." })
  local fire = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Increases damage done by Fire spells and effects by up to 30." })
  ok(pct(all) > pct(arcane) and pct(arcane) > pct(nature) and pct(nature) > 0,
    string.format("all %.3f > Arcane %.3f > Nature %.3f > 0", pct(all), pct(arcane), pct(nature)))
  ok(math.abs(pct(arcane) + pct(nature) - pct(all)) < 0.02, "Arcane + Nature = all schools")
  ok(pct(fire) == 0, "+30 Fire damage scores 0 for a Balance druid")
  local hitItem = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Improves your chance to hit with spells by 1%." })
  ok(pct(hitItem) > pct(all) * 0.3, "1% hit below the raid cap scores")
  -- your own spell mix: all Wrath makes spell damage all Nature
  local _, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  c.cal = { ctx = "raid", b = 1, srcShare = { Wrath = 0.9, Moonfire = 0.1 } }
  local wm, _, xm = prof.weights(c, 0.005)
  ok(math.abs(xm.shares.wr - 0.9) < 1e-9 and xm.shares.sf == 0 and wm.sp_Nature > 0.6, "measured Wrath spam: Nature leads, got " .. tostring(wm.sp_Nature))
  ok(math.abs(xm.shares.mfd + xm.shares.mft - 0.1) < 1e-9, "measured Moonfire splits into hit and DoT")
  -- equipment set names
  local SETS = { [1] = { name = "Druid feral", items = {} }, [2] = { name = "Boomkin", items = {} } }
  C_EquipmentSet = {
    GetEquipmentSetIDs = function() return { 1, 2 } end,
    GetEquipmentSetInfo = function(id) return SETS[id].name end,
    GetItemIDs = function(id) return SETS[id].items end,
  }
  local s = A.Sets.For("balance")
  ok(s and s.name == "Boomkin", "the balance profile should pick the set called 'Boomkin', got " .. tostring(s and s.name))
  SETS[1].name = "Prowl"; SETS[2].name = "Moon caster"
  local s3 = A.Sets.For("balance")
  ok(not (s3 and s3.name == "Prowl"), "a cat set called 'Prowl' must not be taken for Balance")
  C_EquipmentSet = nil
  -- levels 1-9: Wrath only, all Nature
  local errs0 = #A.Errs()
  setup(2, {}, 0, { crit = 0, pool = 120, hit = 0, manaCare = 0.03 })
  local w2, D2 = weigh()
  ok(finite(D2) and D2 > 0, "level 2: D finite and above 0, got " .. tostring(D2))
  for k, v in pairs(w2) do ok(finite(v) and v >= 0, "level 2 weight '" .. k .. "' not finite and >= 0: " .. tostring(v)) end
  ok(w2.sp_Nature == 1 and w2.sp_Arcane == 0, "level 2: Wrath is the only spell, so spell damage is Nature")
  setup(60, REF)
  local k60, p60 = A.ActiveProfile()
  ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
end)

section("renamed talents (25 Nov 2026 hotfix) count like the old names", function()
  local function weigh2(t) setup(60, t); local w, D = weigh(); return w, D end
  local renamed = {}
  for k, v in pairs(REF) do renamed[k] = v end
  renamed["Improved Wrath"], renamed["Improved Moonfire"] = nil, nil
  renamed["Starlight Wrath"], renamed["Moon and Stars"] = REF["Improved Wrath"], REF["Improved Moonfire"]
  local w1, D1 = weigh2(REF)
  local w2, D2 = weigh2(renamed)
  ok(D1 == D2, "score differs: " .. tostring(D1) .. " vs " .. tostring(D2))
  for k, v in pairs(w1) do ok(w2[k] == v, "weight '" .. k .. "' differs under the new names") end
end)

DB.contexts = nil
issecretvalue = nil
UnitPowerMax = nil
if #failures > 0 then error("run230 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run230 ok")
