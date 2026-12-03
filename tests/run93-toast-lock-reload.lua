-- run93: the toast's Unlock is a move-it-now mode (#163). After /reload no toast is up to drag,
-- yet the saved DB.equipDiffLock = false left the Settings checkbox ticked. Login locks it again.
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local UI = H.uiMock()
C_Timer = { After = function() end }
local function ok(c, msg) if not c then error("run93 FAIL: " .. msg, 0) end end
H.set("SHAMAN", "Dwarf", 30, 192, 0)
GearMeterDB.equipDiff = true
GearMeterDB.equipDiffLock = false   -- saved unlocked before the /reload
H.fire("PLAYER_LOGIN")
ok(GearMeterDB.equipDiffLock ~= false, "toast still unlocked after /reload")
ok(GearMeterDB.equipDiff == true, "login turned the toast off")
print("run93 ok")
