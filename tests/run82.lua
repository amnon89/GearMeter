-- run82: equip diff toast (card 56). After a gear swap GearMeterEquipDiff shows "new replaces old",
-- a coloured delta and the stat lines; it replaces rather than stacks, hides after
-- equipDiffDur, is a plain (non-secure) frame, never shows when equipDiff=false, and its
-- saved position is clamped.
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local UI = H.uiMock()
local timers = {}
C_Timer = { After = function(d, fn) timers[#timers + 1] = { d = d, fn = fn } end }
local function runTimers(upto)
  local i = 1
  while i <= #timers do
    local t = timers[i]
    if t.d <= upto then table.remove(timers, i); t.fn() else i = i + 1 end
  end
end
local I, E = H.items, H.equipped
local A = __EC_ALL()
local Q = A.Equip
local function ok(c, msg) if not c then error("run82 FAIL: " .. msg, 0) end end
local function item(id, loc, sub, lines)
  I[tostring(id)] = lines; lines.loc = loc; lines.sub = sub
  return "|Hitem:" .. id .. ":0|h[" .. id .. "]|h"
end
H.set("SHAMAN", "Dwarf", 30, 192, 0)
local plain = item(7757, "INVTYPE_HAND", "Leather", { "Equip: +6 Attack Power.", "+4 Stamina", "+6 Agility" })
local big = item(7758, "INVTYPE_HAND", "Leather", { "+10 Attack Power", "+5 Agility", "+5 Stamina" })
local dog = item(7756, "INVTYPE_HAND", "Leather", { "71 Armor", "Equip: +20 Attack Power.", "Equip: +30 Attack Power against Beasts." })

local function swap(old, new)
  E[10] = old
  Q.Snapshot()
  E[10] = new
  local rec = Q.Flush()
  ok(rec, "no diff record")
  return rec
end

-- never shown when equipDiff is off
GearMeterDB.equipDiff = false
swap(plain, big)
ok(not GearMeterEquipDiff or not GearMeterEquipDiff:IsShown(), "toast shown with equipDiff=false")

-- shown after an equip, with delta text, in combat (InCombatLockdown true)
GearMeterDB.equipDiff = true
InCombatLockdown = function() return true end
local rec = swap(plain, big)
local f = GearMeterEquipDiff
ok(f and f:IsShown(), "toast not shown after equip")
ok(f.__kind == "Frame", "toast is not a plain Frame: " .. tostring(f.__kind))
ok(f.title:GetText():find("replaces", 1, true), "title lacks 'replaces': " .. f.title:GetText())
ok(f.delta:GetText():find("%%"), "delta has no percent: " .. f.delta:GetText())
ok(f.stats:GetText():find("Attack Power", 1, true), "stat lines missing: " .. f.stats:GetText())
ok(rec.pct > 0.1 and f.delta:GetText():find("4fbf5f", 1, true), "upgrade not green: " .. f.delta:GetText())

-- a downgrade is red; a change under 0.1% is grey
Q.ShowToast({ pct = -2.5, alt = {}, entries = rec.entries })
ok(f.delta:GetText():find("e3725f", 1, true), "downgrade not red")
Q.ShowToast({ pct = 0.04, alt = {}, entries = rec.entries })
ok(f.delta:GetText():find("9d9d9d", 1, true), "tiny delta not grey")

-- replaces rather than stacks: one frame, the first toast's timer must not hide the second
local frames = 0
for _, fr in ipairs(UI.frames) do if fr.__name == "GearMeterEquipDiff" then frames = frames + 1 end end
ok(frames == 1, "toast frames created: " .. frames)
GearMeterDB.equipDiffDur = 8
timers = {}
swap(plain, big)
runTimers(0.5)
swap(big, plain)
local n = #timers
ok(n >= 1, "no hide timer scheduled")
timers[1].fn()   -- the stale (first) toast's timer
ok(f:IsShown(), "stale timer hid the newer toast")
runTimers(100)
ok(not f:IsShown(), "toast still shown after equipDiffDur")

-- draggable only when unlocked
ok(GearMeterDB.equipDiffLock == true, "toast should default to locked")
f:SetScript("OnDragStart", f:GetScript("OnDragStart"))
local moved = false
f.StartMoving = function() moved = true end
f:GetScript("OnDragStart")(f)
ok(not moved, "dragged while locked")
GearMeterDB.equipDiffLock = false
f:GetScript("OnDragStart")(f)
ok(moved, "not draggable when unlocked")

-- saved position is clamped to the screen
UI.geom["GearMeterEquipDiff"] = { left = 5000, right = 5320, top = 300, bottom = 180 }
f:GetScript("OnDragStop")(f)
local p = GearMeterDB.equipDiffPos
ok(p and math.abs(p.x) <= 960, "x not clamped: " .. tostring(p and p.x))
ok(p.y <= 0 and p.y >= -1080, "y not clamped: " .. tostring(p.y))
local pt = UI.lastPoint(f)
ok(pt and pt.point == "TOP", "toast not anchored top-centre")
ok(f:IsClampedToScreen(), "toast not clamped to screen")
print("run82 OK")
