-- run95: issue #174. WoW Forever has no global MouseIsOver; the profile menu's close-on-leave
-- OnUpdate called it and threw "attempt to call a nil value" every tick after Shift-click.
local H = dofile("./harness.lua")
local UI = H.uiMock()
local function ok(c, msg) if not c then error("run95 FAIL: " .. msg, 0) end end
H.set("SHAMAN", "Orc", 55, 1000, 0)
IsShiftKeyDown = function() return true end
MouseIsOver = nil   -- the real client's state
local A = __EC_ALL()
A.CreateMinimapButton()
A.MinimapClick("LeftButton")
ok(A.ProfMenuShown(), "menu did not open")
local menu = GearMeterProfileMenu
local fine, err = pcall(menu.__scripts.OnUpdate, menu, 1)
ok(fine, "OnUpdate errored: " .. tostring(err))
ok(menu:IsShown(), "menu closed while pointer state unknown")
A.ProfMenuClick(3)
ok(A.ActiveProfile() == "enhtank", "pick did not apply")
ok(#A.Errs() == 0, "error logged")
print("run95 ok")
