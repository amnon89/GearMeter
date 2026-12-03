-- run91: toast unlock right after /reload (#159). Gear links load late after a reload: the quiet
-- login snapshot sees empty slots, then the links arrive and the diff read "X replaces (empty)",
-- which "toast unlock" then previewed. Late-arriving links within the login grace are not a swap.
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local UI = H.uiMock()
local timers = {}
C_Timer = { After = function(d, fn) timers[#timers + 1] = fn end }
local I, E = H.items, H.equipped
local A = __EC_ALL()
local Q = A.Equip
local function ok(c, msg) if not c then error("run91 FAIL: " .. msg, 0) end end
local function item(id, loc, lines)
  I[tostring(id)] = lines; lines.loc = loc; lines.sub = "Leather"
  return "|cff1eff00|Hitem:" .. id .. ":0|h[" .. id .. "]|h|r"
end
H.set("SHAMAN", "Dwarf", 30, 192, 0)
local a = item(7757, "INVTYPE_HAND", { "+4 Stamina" })
local b = item(7759, "INVTYPE_WAIST", { "+5 Stamina" })
local c = item(7760, "INVTYPE_FEET", { "+5 Agility" })
GearMeterDB.equipDiff = true
-- /reload: nothing readable yet
Q.Snapshot(true)
Q.Flush()                       -- quiet flush re-snapshots the still-empty gear
E[10] = a; E[6] = b; E[8] = c   -- links arrive late
local rec = Q.Flush()
ok(rec == nil, "late-loading gear produced a swap toast")
ok(Q.last == nil, "late-loading gear was recorded as a swap")
GearMeterDB.equipDiffLock = true
UI.slash("toast unlock")
local f = GearMeterEquipDiff
local t = f.title:GetText() .. f.delta:GetText()
ok(not t:find("(empty)", 1, true), "unlock shows (empty): " .. t)
ok(f.title:GetText():find("replaces", 1, true), "unlock preview lacks sample: " .. t)
-- a real swap after the grace is still reported
Q.grace = 0
E[10] = item(7758, "INVTYPE_HAND", { "+10 Agility" })
ok(Q.Flush(), "real swap was swallowed")
print("run91 ok")
