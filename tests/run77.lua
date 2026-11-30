-- run77: equip diff stat-delta lines (card 55). Equip.StatLines(entry, 5) gives tooltip
-- stat names ordered by score contribution, zero deltas omitted, conditional (_cond)
-- stats never shown, and an enchant-only change is a single Enchant line.
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E = H.items, H.equipped
local A = __EC_ALL()
local Q = A.Equip
local function fail(msg) error("run77 FAIL: " .. msg, 0) end
local function ok(c, msg) if not c then fail(msg) end end
local function item(id, loc, sub, lines)
  I[tostring(id)] = lines; lines.loc = loc; lines.sub = sub
  return "|Hitem:" .. id .. ":0|h[" .. id .. "]|h"
end
H.set("SHAMAN", "Dwarf", 30, 192, 0)

-- the run50 Dog Training Gloves (flat +20 AP, separate +30 AP against Beasts) against
-- plain gloves
local dog = item(7756, "INVTYPE_HAND", "Leather", { "71 Armor", "Equip: +20 Attack Power.", "Equip: +30 Attack Power against Beasts." })
local plain = item(7757, "INVTYPE_HAND", "Leather", { "Equip: +6 Attack Power.", "+4 Stamina", "+6 Agility" })

local function lines(old, new)
  local rec = Q.Diff({ [10] = old }, { [10] = new })
  ok(rec and rec.entries[1], "no diff record")
  return Q.StatLines(rec.entries[1], 5), rec.entries[1]
end

local got, e = lines(plain, dog)
local want = { "+14 Attack Power", "+71 Armor", "-6 Agility", "-4 Stamina" }
for i = 1, math.max(#got, #want) do
  ok(got[i] == want[i], "line " .. i .. ": got " .. tostring(got[i]) .. ", want " .. tostring(want[i]))
end
for _, l in ipairs(got) do ok(not l:find("30") and not l:find("Beast"), "conditional stat shown: " .. l) end

-- same item both sides is not a change; the reverse swap flips every sign
got = lines(dog, plain)
want = { "-14 Attack Power", "-71 Armor", "+6 Agility", "+4 Stamina" }
for i = 1, math.max(#got, #want) do
  ok(got[i] == want[i], "reverse line " .. i .. ": got " .. tostring(got[i]) .. ", want " .. tostring(want[i]))
end

-- the cap: six differing stats give five lines
local big = item(7758, "INVTYPE_HAND", "Leather", { "+10 Attack Power", "+5 Agility", "+5 Stamina", "+5 Intellect", "+5 Spirit", "+5 Strength" })
got = lines(plain, big)
ok(#got == 5, "expected 5 lines, got " .. #got)

-- enchant-only: one Enchant line
local ench = "|Hitem:7757:2564|h[7757]|h"
got = lines(plain, ench)
ok(#got == 1 and got[1] == "Enchant", "enchant-only: got " .. table.concat(got, "|"))

-- card 87: the shift breakdown panel is exactly as wide as the item tooltip it sits under,
-- even with a very long row; lines wrap instead of widening it
do
  local placed = {}
  local owner = setmetatable({ IsShown = function() return true end, GetWidth = function() return 287 end },
    { __index = function() return function() end end })
  local longRow = { "x", 1.5, "Equip: +20 Attack Power while standing in the middle of a very long and winding label that would never fit" }
  local text = A.BDCapture(dog, A.PROFILES.enhancement, owner, placed, { longRow })
  ok(text:find("very long and winding"), "long row missing from breakdown")
  ok(placed.width == 287, "breakdown width " .. tostring(placed.width) .. " ~= owner width 287")
  ok(placed.minWidth == 287, "breakdown min width " .. tostring(placed.minWidth) .. " ~= owner width 287")
  ok(not placed.unwrapped, "single-column breakdown lines are not set to wrap")
  -- two-column rows: left text wraps in the room the right text leaves (owner 287 - right 80 - 24)
  local nfs = 0
  for i, L in pairs(placed.fs) do
    nfs = nfs + 1
    ok(L.wrap == true, "double row " .. i .. " left text not word-wrapped")
    ok(L.width and L.width <= 287 - 80 - 24, "double row " .. i .. " left width " .. tostring(L.width) .. " too wide")
  end
  ok(nfs >= 1, "no two-column rows captured")
  ok(placed.fs[2] and placed.fs[2].text:find("very long and winding"), "long row not the first double row")
  ok(nfs >= 2, "no other-profile double rows captured")
  -- the final width pin comes after Show and every left-text SetWidth
  local seq = placed.seq
  ok(seq[#seq] == "W", "last call is not the final SetWidth: " .. table.concat(seq, ","))
  local showAt
  for i, s in ipairs(seq) do if s == "show" then showAt = i end end
  ok(showAt and showAt < #seq, "Show missing or not before final SetWidth")
  for i, s in ipairs(seq) do
    if s:sub(1, 1) == "L" then ok(i > showAt, "left SetWidth before Show") end
  end
end

-- a client tooltip without SetMinimumWidth must not error on Shift hover
do
  local placed = {}
  local owner = setmetatable({ IsShown = function() return true end, GetWidth = function() return 287 end },
    { __index = function() return function() end end })
  local ok2, err = pcall(function()
    A.BDCapture(dog, A.PROFILES.enhancement, owner, placed, { { "x", 1.5, "row" } }, true)
  end)
  ok(ok2, "BuildBreakdown errors without SetMinimumWidth: " .. tostring(err))
  ok(placed.width == 287 and placed.minWidth == nil, "width not set, or min width set, without SetMinimumWidth")
end

print("run77 ok")
