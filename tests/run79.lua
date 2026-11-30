-- run79: rename migration when both tables exist (GearMeter already ran once, then an old
-- UpgradeScout SavedVariables copy shows up again, e.g. from a WTF sync). GearMeterDB wins.
UpgradeScoutDB = { bags = false, bagThreshold = 9 }
GearMeterDB = { bags = true, bagThreshold = 2 }
local mine = GearMeterDB
dofile("./harness.lua")
local function ok(c, msg) if not c then error("run79 FAIL: " .. msg, 0) end end
ok(GearMeterDB == mine, "GearMeterDB was replaced")
ok(GearMeterDB.bags == true and GearMeterDB.bagThreshold == 2, "GearMeterDB settings were overwritten by UpgradeScoutDB")
ok(UpgradeScoutDB == nil, "UpgradeScoutDB still set (would be saved again)")
print("run79 OK")
