-- run59: typed commands refresh the open window; equipment-set box is pre-filled;
-- no Baganator line when Baganator is absent
local H = dofile("./harness.lua")
local UI = H.uiMock()
local failures = {}
local function section(fn) local s, e = pcall(fn); if not s then failures[#failures + 1] = tostring(e) end end
local function ok(c, msg) if not c then error("run59 FAIL: " .. msg, 0) end end

-- the player's equipment sets
local sets = {}
C_EquipmentSet = {
  GetEquipmentSetIDs = function() local ids = {}; for i = 1, #sets do ids[i] = i end; return ids end,
  GetEquipmentSetInfo = function(id) return sets[id], 134400, id end,
}
local A = __EC_ALL()
local DB = GearMeterDB
local KEY = A.ActiveProfile()
local CK = "Tester-PvE"
H.fire("PLAYER_LOGIN")   -- no Baganator in this run

UI.slash("")
ok(GearMeterFrame and GearMeterFrame:IsShown(), "/gm did not open the window")
A.SetTab(1); A.RefreshWindow()

-- criterion 1: a typed command updates the open window by itself
section(function()
  ok(GearMeterOptBags, "criterion 1: no bags checkbox on the Overview")
  DB.bags = true; A.RefreshWindow()
  ok(GearMeterOptBags:GetChecked() == true, "criterion 1 setup: box should be ticked")
  UI.chat = {}
  UI.slash("bags off")
  ok(GearMeterOptBags:GetChecked() == false, "criterion 1: after '/gm bags off' the open window still shows the box ticked")
  ok(UI.chatText():find("bag upgrade marks off", 1, true), "criterion 1: '/gm bags off' lost its chat confirmation")
  UI.slash("bags on")
  ok(GearMeterOptBags:GetChecked() == true, "criterion 1: after '/gm bags on' the open window still shows the box unticked")
  ok(GearMeterOptThreshold, "criterion 1: no threshold box")
  UI.chat = {}
  UI.slash("threshold 4")
  ok(GearMeterOptThreshold:GetText() == "4", "criterion 1: after '/gm threshold 4' the box shows '" .. tostring(GearMeterOptThreshold:GetText()) .. "'")
  ok(UI.chatText():find("at least +4%", 1, true), "criterion 1: '/gm threshold 4' lost its chat confirmation")
end)

-- criterion 2: the equipment set box shows the set the addon is using
section(function()
  ok(GearMeterOptGearSet, "criterion 2: no equipment set box")
  -- no sets at all: empty
  sets = {}; A.Invalidate(); A.RefreshWindow()
  ok(GearMeterOptGearSet:GetText() == "", "criterion 2: with no sets the box shows '" .. GearMeterOptGearSet:GetText() .. "'")
  sets = { "Fishing", "Enh DPS" }
  DB.sets = {}; A.Invalidate(); A.RefreshWindow()
  ok(GearMeterOptGearSet:GetText() == "Enh DPS", "criterion 2: box shows '" .. GearMeterOptGearSet:GetText() .. "', want the matched set 'Enh DPS'")
  -- committing the pre-filled name must not turn it into a manual choice
  UI.commitOnBlur(GearMeterOptGearSet, "Enh DPS")
  ok(not (DB.sets[CK] and DB.sets[CK][KEY]), "criterion 2: leaving the pre-filled box stored a manual choice: " .. tostring(DB.sets[CK] and DB.sets[CK][KEY]))
  UI.commit(GearMeterOptGearSet, "Enh DPS")
  ok(not (DB.sets[CK] and DB.sets[CK][KEY]), "criterion 2: pressing Enter on the pre-filled box stored a manual choice")
  -- a real choice sticks
  UI.commit(GearMeterOptGearSet, "Fishing")
  ok(DB.sets[CK] and DB.sets[CK][KEY] == "Fishing", "criterion 2: typing Fishing did not store it (" .. tostring(DB.sets[CK] and DB.sets[CK][KEY]) .. ")")
  A.RefreshWindow()
  ok(GearMeterOptGearSet:GetText() == "Fishing", "criterion 2: box shows '" .. GearMeterOptGearSet:GetText() .. "' after choosing Fishing")
  -- blanking goes back to automatic and shows the matched name again
  UI.commit(GearMeterOptGearSet, "")
  ok(not (DB.sets[CK] and DB.sets[CK][KEY]), "criterion 2: blanking the box did not clear the manual choice")
  A.RefreshWindow()
  ok(GearMeterOptGearSet:GetText() == "Enh DPS", "criterion 2: after blanking, the box shows '" .. GearMeterOptGearSet:GetText() .. "', want 'Enh DPS' again")
end)

-- criterion 3 (negative half): no Baganator, no Baganator line
section(function()
  ok(GearMeterOptBags and UI.visible(GearMeterOptBags), "criterion 3 setup: Settings section missing")
  ok(not UI.text():lower():find("baganator", 1, true), "criterion 3: Baganator line shown although Baganator is absent")
  ok(not (GearMeterOptBagsHelp and UI.visible(GearMeterOptBagsHelp)), "criterion 3: Baganator '?' shown although Baganator is absent")
end)

if #failures > 0 then error(table.concat(failures, "\n"), 0) end
print("run59 ok")
