-- run76: equip diff engine (card 54). A gear change is scored against a silent per-slot
-- snapshot, events within the window coalesce into one record, and the record's pct is
-- the one the tooltip quoted before the swap.
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E = H.items, H.equipped
local A = __EC_ALL()
local Q = A.Equip
local function fail(msg) error("run76 FAIL: " .. msg, 0) end
local function ok(c, msg) if not c then fail(msg) end end

-- flushable timer: nothing runs until the test says the window has passed
local queue = {}
C_Timer = { After = function(d, fn) queue[#queue + 1] = { d = d, fn = fn } end }
local function flush() local run = queue; queue = {}; for _, t in ipairs(run) do t.fn() end; return #run end

local function item(id, loc, sub, lines)
  I[tostring(id)] = lines; lines.loc = loc; lines.sub = sub
  return "|Hitem:" .. id .. ":0|h[" .. id .. "]|h"
end
-- the character sheet follows the gear, as the client's does, so the post-swap sheet
-- differs from the pre-swap one and the engine has to reconstruct the "before"
function UnitAttackPower()
  local ap = 192
  for _, l in pairs(E) do local st = A.ParseItem(l); ap = ap + (st and st.ap or 0) end
  return ap, 0, 0
end
H.set("SHAMAN", "Dwarf", 30, 192, 0)

local helmA = item(7601, "INVTYPE_HEAD", "Leather", { "+10 Attack Power", "+4 Stamina" })
local helmB = item(7602, "INVTYPE_HEAD", "Leather", { "+24 Attack Power", "+6 Agility" })
local shA = item(7603, "INVTYPE_SHOULDER", "Leather", { "+8 Attack Power" })
local shB = item(7604, "INVTYPE_SHOULDER", "Leather", { "+16 Attack Power", "+3 Stamina" })
local chA = item(7605, "INVTYPE_CHEST", "Leather", { "+12 Attack Power" })
local chB = item(7606, "INVTYPE_CHEST", "Leather", { "+20 Attack Power", "+5 Agility" })
local lgA = item(7607, "INVTYPE_LEGS", "Leather", { "+6 Agility" })
local lgB = item(7608, "INVTYPE_LEGS", "Leather", { "+18 Attack Power" })
local ftA = item(7609, "INVTYPE_FEET", "Leather", { "+4 Stamina" })
local ftB = item(7610, "INVTYPE_FEET", "Leather", { "+10 Attack Power" })
local hdA = item(7611, "INVTYPE_HAND", "Leather", { "+8 Attack Power" })
local hdB = item(7612, "INVTYPE_HAND", "Leather", { "+6 Attack Power" })
local ring1 = item(7613, "INVTYPE_FINGER", "Miscellaneous", { "+10 Attack Power" })
local ring2 = item(7614, "INVTYPE_FINGER", "Miscellaneous", { "+4 Agility" })
local belt = item(7615, "INVTYPE_WAIST", "Leather", { "+8 Attack Power" })
local neck = item(7616, "INVTYPE_NECK", "Miscellaneous", { "+5 Stamina" })
local neck2 = item(7617, "INVTYPE_NECK", "Miscellaneous", { "+12 Attack Power" })
local twoH = item(7618, "INVTYPE_2HWEAPON", "Two-Handed Maces", { "Two-Hand", "(20.0 damage per second)", "+10 Strength" })
local mace = item(7619, "INVTYPE_WEAPON", "One-Handed Maces", { "One-Hand", "(14.0 damage per second)", "+6 Attack Power" })
local shield = item(7620, "INVTYPE_SHIELD", "Shields", { "Shield", "400 Armor", "+5 Stamina" })
local shirt = item(7621, "INVTYPE_BODY", "Miscellaneous", { "+1 Stamina" })

E[1], E[3], E[5], E[7], E[8], E[10] = helmA, shA, chA, lgA, ftA, hdA
E[2], E[6], E[11], E[12], E[16] = neck, belt, ring1, ring2, twoH

local function changed(...) for _, s in ipairs({ ... }) do H.fire("PLAYER_EQUIPMENT_CHANGED", s, true) end end
local count = function() return #Q.history end

-- login: the snapshot is silent, and so are the equipment events the world load fires
H.fire("PLAYER_ENTERING_WORLD")
changed(16, 1)
flush()
ok(count() == 0, "login recorded a diff")
ok(Q.snap and Q.snap[1] == helmA and Q.snap[16] == twoH, "login snapshot missing")

-- single swap: the pct is the one the tooltip quoted before the swap
local tip = A.CompareItem(helmB)
ok(tip and tip.pct, "no pre-swap tooltip result")
E[1] = helmB
changed(1)
ok(count() == 0, "recorded before the coalesce window passed")
ok(flush() == 1, "no flush was scheduled")
ok(count() == 1, "single swap: expected one diff, got " .. count())
local r = Q.last
ok(#r.entries == 1, "single swap: expected one entry, got " .. #r.entries)
local e = r.entries[1]
ok(e.slot == 1 and e.oldLink == helmA and e.newLink == helmB and e.enchantOnly == false, "single swap: entry fields wrong")
ok(type(e.parts) == "table" and type(e.oldParts) == "table", "single swap: no stat parts")
ok(r.profKey == "enhancement" and r.D and r.D > 0 and type(r.alt) == "table", "single swap: record fields wrong")
ok(math.abs(e.pct - tip.pct) < 0.05, string.format("single swap pct %.3f vs tooltip %.3f", e.pct, tip.pct))
ok(math.abs(r.pct - tip.pct) < 0.05, "record pct is not the entry's")
ok(#r.alt >= 1, "no other-profile lines")
for _, a in ipairs(r.alt) do ok(a.profKey ~= r.profKey and type(a.pct) == "number", "bad alt line") end

-- ring swap 11 <-> 12: nothing changed
E[11], E[12] = ring2, ring1
changed(11, 12)
flush()
ok(count() == 1, "ring swap recorded a diff")

-- shirt and tabard are ignored
E[4] = shirt
changed(4, 19)
ok(flush() == 0, "shirt/tabard scheduled a flush")
ok(count() == 1, "shirt/tabard recorded a diff")

-- 6-slot set swap: one diff, six entries, summed delta
local olds = { [1] = helmB, [3] = shA, [5] = chA, [7] = lgA, [8] = ftA, [10] = hdA }
E[1], E[3], E[5], E[7], E[8], E[10] = helmA, shB, chB, lgB, ftB, hdB
changed(1, 3, 5, 7, 8, 10)
ok(flush() == 1, "set swap scheduled more than one flush")
ok(count() == 2, "set swap: expected one diff, got " .. (count() - 1))
r = Q.last
ok(#r.entries == 6, "set swap: expected 6 entries, got " .. #r.entries)
local sum = 0
for _, x in ipairs(r.entries) do
  ok(olds[x.slot] == x.oldLink and E[x.slot] == x.newLink, "set swap: wrong links in slot " .. x.slot)
  sum = sum + x.pct
end
ok(math.abs(sum - r.pct) < 1e-9, "set swap pct is not the sum of its entries")
ok(math.abs(r.pct) > 0.05, "set swap scored nothing")

-- 2H -> main hand + shield: one layout diff
E[16], E[17] = mace, shield
changed(16, 17)
flush()
ok(count() == 3, "layout swap: expected one diff")
r = Q.last
ok(#r.entries == 1 and r.entries[1].layout and r.entries[1].oldLink == twoH and r.entries[1].newLink == mace
  and r.entries[1].newLink2 == shield, "layout swap: expected one layout entry")
ok(r.profKey == "enhancement", "layout swap scored on the post-swap profile: " .. tostring(r.profKey))

-- enchant-only change is flagged
local belt2 = belt:gsub("item:7615:0", "item:7615:250")
E[6] = belt2
changed(6)
flush()
ok(count() == 4 and Q.last.entries[1].enchantOnly == true, "enchant-only change not flagged")

-- zoning: silent
H.fire("PLAYER_ENTERING_WORLD")
E[2] = neck2
changed(2)
flush()
ok(count() == 4, "zoning recorded a diff")
ok(Q.snap[2] == neck2, "zoning did not refresh the snapshot")

Q.grace = nil   -- the login grace (#159) is not what this section tests; the mock clock never advances
-- uncached item: retried once, then dropped
local unk = "|Hitem:7699:0|h[7699]|h"
E[6] = unk
changed(6)
ok(flush() == 1, "no flush for the uncached item")
ok(#queue == 1 and queue[1].d == Q.retryDelay, "uncached item was not retried")
ok(count() == 4, "uncached item recorded before the retry")
flush()
ok(count() == 4, "uncached item recorded after the retry")
ok(#queue == 0, "uncached item retried more than once")
ok(Q.snap[6] == unk, "dropped change left the snapshot stale")
-- ...and one that loads in time for the retry is recorded
local late = "|Hitem:7698:0|h[7698]|h"
E[9] = late
changed(9)
flush()
ok(count() == 4 and #queue == 1, "late item was not retried")
item(7698, "INVTYPE_WRIST", "Leather", { "+14 Attack Power" })
flush()
ok(count() == 5 and Q.last.entries[1].newLink == late, "late item not recorded on retry")

ok(#A.Errs() == 0, "errors: " .. table.concat(A.Errs(), " | "))
print("run76 OK")
