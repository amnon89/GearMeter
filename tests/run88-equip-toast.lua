-- run88: equip diff toast (card 56). After a gear swap GearMeterEquipDiff shows "new replaces old",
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
local function ok(c, msg) if not c then error("run88 FAIL: " .. msg, 0) end end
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
ok(f.repl:GetText() == "replaces", "middle line lacks 'replaces': " .. tostring(f.repl:GetText()))
Q.Anim(f, 1)   -- finish the count-up (#210)
ok(f.delta:GetText():find("%%"), "delta has no percent: " .. f.delta:GetText())
ok(f.stats:GetText():find("Attack Power", 1, true), "stat lines missing: " .. f.stats:GetText())
ok(rec.pct > 0.1 and f.delta:GetText():find("4fbf5f", 1, true), "upgrade not green: " .. f.delta:GetText())
ok(f.delta:GetText():find("% upgrade|r", 1, true), "upgrade lacks '+N% upgrade' wording: " .. f.delta:GetText())

-- a downgrade is red; a change under 0.1% is grey
Q.ShowToast({ pct = -2.5, alt = {}, entries = rec.entries }); Q.Anim(f, 1)
ok(f.delta:GetText():find("e3725f", 1, true), "downgrade not red")
ok(f.delta:GetText():find("-2.5%", 1, true) and not f.delta:GetText():find("upgrade", 1, true), "downgrade text: " .. f.delta:GetText())
Q.ShowToast({ pct = 0.04, alt = {}, entries = rec.entries }); Q.Anim(f, 1)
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

-- saved position loads, clamps and is placed top-centre (Equip.Place with out-of-range values)
GearMeterDB.equipDiffPos = { x = 99999, y = 99999 }
Q.Place()
local pt2 = UI.lastPoint(f)
ok(pt2 and pt2.point == "TOP", "Place: not anchored top-centre")
ok(pt2.x <= 960 and pt2.x >= -960, "Place: saved x not clamped on load: " .. tostring(pt2.x))
ok(pt2.y <= 0, "Place: saved y not clamped on load: " .. tostring(pt2.y))
GearMeterDB.equipDiffPos = { x = -99999, y = -99999 }
Q.Place()
pt2 = UI.lastPoint(f)
ok(pt2.x >= -960 and pt2.y >= -1080, "Place: negative saved values not clamped: " .. tostring(pt2.x) .. "," .. tostring(pt2.y))
GearMeterDB.equipDiffPos = { x = 40, y = -200 }
Q.Place()
pt2 = UI.lastPoint(f)
ok(pt2.x == 40 and pt2.y == -200, "Place: in-range saved position altered")

-- /gm toast through the real slash handler (Equip must be in scope there)
local function gm(m) SlashCmdList.GEARMETER(m) end
GearMeterDB.equipDiffLock = true
gm("toast unlock")
ok(GearMeterDB.equipDiffLock == false, "/gm toast unlock did not unlock")
ok(f:IsShown(), "/gm toast unlock should show the toast for placing")
gm("toast lock")
ok(GearMeterDB.equipDiffLock == true and not f:IsShown(), "/gm toast lock did not lock and hide")
gm("toast off")
ok(GearMeterDB.equipDiff == false, "/gm toast off did not turn it off")
gm("toast on")
ok(GearMeterDB.equipDiff == true, "/gm toast on did not turn it on")
GearMeterDB.equipDiffPos = { x = 300, y = -300 }
gm("toast reset")
local rp = GearMeterDB.equipDiffPos
ok(rp and rp.x == nil and rp.y == nil, "/gm toast reset did not clear the position")
pt2 = UI.lastPoint(f)
ok(pt2.x == 0 and pt2.y == Q.DEFY, "/gm toast reset did not return to default: " .. tostring(pt2.x) .. "," .. tostring(pt2.y))
gm("toast")   -- usage line; must not error

-- stat lines come from #55 StatLines: biggest contribution first, no conditional stats
GearMeterDB.equipDiff = true
GearMeterDB.equipDiffLock = true
local rec2 = swap(plain, dog)
local want = Q.StatLines(rec2.entries[1], 5)
ok(#want > 0, "StatLines returned nothing for plain->dog")
ok(f.stats:GetText() == table.concat(want, "\n"), "toast stats differ from StatLines: " .. f.stats:GetText())
ok(not f.stats:GetText():find("Beasts", 1, true) and not f.stats:GetText():find("+30", 1, true), "conditional stat shown: " .. f.stats:GetText())
ok(not f.stats:GetText():find("[+-]0 "), "zero stat line shown: " .. f.stats:GetText())
ok(f.stats:GetText():find("+14 Attack Power", 1, true), "expected +14 Attack Power line: " .. f.stats:GetText())
local nl = select(2, f.stats:GetText():gsub("\n", "\n")) + 1
ok(nl <= 5, "more than 5 stat lines: " .. nl)

-- enchant-only swap shows one Enchant line
local plainEnch = plain:gsub("item:7757:0", "item:7757:250")
I["7757"] = I["7757"]
swap(plain, plainEnch)
ok(f.stats:GetText() == "Enchant", "enchant-only toast stats: " .. tostring(f.stats:GetText()))

-- a toast replacing one mid-fade cancels the running fade (UIFrameFadeOut keeps animating alpha)
local faded, removed = {}, {}
UIFrameFadeOut = function(fr) faded[fr] = true end
UIFrameFadeRemoveFrame = function(fr) removed[fr] = true; faded[fr] = nil end
GearMeterDB.equipDiffLock = true
GearMeterDB.equipDiffDur = 8
timers = {}
swap(plain, big)
runTimers(8)            -- first toast starts its fade-out
ok(faded[f], "fade-out did not start")
swap(big, plain)        -- replacement during the fade
ok(removed[f] and not faded[f], "replacement toast left the old fade running")
ok(f:IsShown(), "replacement toast not shown")

-- /gm toast unlock with the toast off turns it on so there is something to drag
GearMeterDB.equipDiff = false
gm("toast unlock")
ok(GearMeterDB.equipDiff == true and f:IsShown(), "/gm toast unlock with toast off left nothing to drag")
gm("toast lock")
print("run88 OK")
