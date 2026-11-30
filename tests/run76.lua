-- run76: rename migration. A player upgrading from UpgradeScout has only UpgradeScoutDB
-- (deploy copied SavedVariables/UpgradeScout.lua to GearMeter.lua; the .toc lists
-- UpgradeScoutDB so the client loads it). Their settings must come across into GearMeterDB.
UpgradeScoutDB = {
  enabled = true, bags = false, bagThreshold = 3, doll = false, minimap = false,
  overrides = { enhancement = { agi = 2.5 } },
}
local legacy = UpgradeScoutDB
GearMeterDB = nil
dofile("./harness.lua")
local function ok(c, msg) if not c then error("run76 FAIL: " .. msg, 0) end end
ok(type(GearMeterDB) == "table", "GearMeterDB was not created")
ok(GearMeterDB == legacy, "GearMeterDB is not the adopted UpgradeScoutDB table")
ok(GearMeterDB.bags == false, "bags setting lost: " .. tostring(GearMeterDB.bags))
ok(GearMeterDB.bagThreshold == 3, "bagThreshold lost: " .. tostring(GearMeterDB.bagThreshold))
ok(GearMeterDB.doll == false and GearMeterDB.minimap == false, "doll/minimap settings lost")
ok(GearMeterDB.overrides.enhancement and GearMeterDB.overrides.enhancement.agi == 2.5, "manual weight override lost")
ok(GearMeterDB.calOn == true, "defaults were not filled in for keys the old table lacked")
ok(UpgradeScoutDB == nil, "UpgradeScoutDB still set after adoption (would be saved again)")
print("run76 OK")
