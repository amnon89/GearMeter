-- run59: typed commands refresh the open window; equipment-set box is pre-filled; track row is explained;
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
local DB = UpgradeScoutDB
local KEY = A.ActiveProfile()
local CK = "Tester-PvE"
H.fire("PLAYER_LOGIN")   -- no Baganator in this run

UI.slash("")
ok(UpgradeScoutFrame and UpgradeScoutFrame:IsShown(), "/us did not open the window")
A.SetTab(1); A.RefreshWindow()

-- criterion 1: a typed command updates the open window by itself
section(function()
  ok(UpgradeScoutOptBags, "criterion 1: no bags checkbox on the Overview")
  DB.bags = true; A.RefreshWindow()
  ok(UpgradeScoutOptBags:GetChecked() == true, "criterion 1 setup: box should be ticked")
  UI.chat = {}
  UI.slash("bags off")
  ok(UpgradeScoutOptBags:GetChecked() == false, "criterion 1: after '/us bags off' the open window still shows the box ticked")
  ok(UI.chatText():find("bag upgrade marks off", 1, true), "criterion 1: '/us bags off' lost its chat confirmation")
  UI.slash("bags on")
  ok(UpgradeScoutOptBags:GetChecked() == true, "criterion 1: after '/us bags on' the open window still shows the box unticked")
  ok(UpgradeScoutOptThreshold, "criterion 1: no threshold box")
  UI.chat = {}
  UI.slash("threshold 4")
  ok(UpgradeScoutOptThreshold:GetText() == "4", "criterion 1: after '/us threshold 4' the box shows '" .. tostring(UpgradeScoutOptThreshold:GetText()) .. "'")
  ok(UI.chatText():find("at least +4%", 1, true), "criterion 1: '/us threshold 4' lost its chat confirmation")
end)

-- criterion 2: the equipment set box shows the set the addon is using
section(function()
  ok(UpgradeScoutOptGearSet, "criterion 2: no equipment set box")
  -- no sets at all: empty
  sets = {}; A.Invalidate(); A.RefreshWindow()
  ok(UpgradeScoutOptGearSet:GetText() == "", "criterion 2: with no sets the box shows '" .. UpgradeScoutOptGearSet:GetText() .. "'")
  sets = { "Fishing", "Enh DPS" }
  DB.sets = {}; A.Invalidate(); A.RefreshWindow()
  ok(UpgradeScoutOptGearSet:GetText() == "Enh DPS", "criterion 2: box shows '" .. UpgradeScoutOptGearSet:GetText() .. "', want the matched set 'Enh DPS'")
  -- committing the pre-filled name must not turn it into a manual choice
  UI.commitOnBlur(UpgradeScoutOptGearSet, "Enh DPS")
  ok(not (DB.sets[CK] and DB.sets[CK][KEY]), "criterion 2: leaving the pre-filled box stored a manual choice: " .. tostring(DB.sets[CK] and DB.sets[CK][KEY]))
  UI.commit(UpgradeScoutOptGearSet, "Enh DPS")
  ok(not (DB.sets[CK] and DB.sets[CK][KEY]), "criterion 2: pressing Enter on the pre-filled box stored a manual choice")
  -- a real choice sticks
  UI.commit(UpgradeScoutOptGearSet, "Fishing")
  ok(DB.sets[CK] and DB.sets[CK][KEY] == "Fishing", "criterion 2: typing Fishing did not store it (" .. tostring(DB.sets[CK] and DB.sets[CK][KEY]) .. ")")
  A.RefreshWindow()
  ok(UpgradeScoutOptGearSet:GetText() == "Fishing", "criterion 2: box shows '" .. UpgradeScoutOptGearSet:GetText() .. "' after choosing Fishing")
  -- blanking goes back to automatic and shows the matched name again
  UI.commit(UpgradeScoutOptGearSet, "")
  ok(not (DB.sets[CK] and DB.sets[CK][KEY]), "criterion 2: blanking the box did not clear the manual choice")
  A.RefreshWindow()
  ok(UpgradeScoutOptGearSet:GetText() == "Enh DPS", "criterion 2: after blanking, the box shows '" .. UpgradeScoutOptGearSet:GetText() .. "', want 'Enh DPS' again")
end)

-- criterion 4: the track row says what it is
section(function()
  A.SetTab(1); A.RefreshWindow()
  ok(UI.text():lower():find("on-screen", 1, true), "criterion 4: no 'on-screen' explanation next to the track box")
end)

-- criterion 3 (negative half): no Baganator, no Baganator line
section(function()
  ok(UpgradeScoutOptBags and UI.text():find("Settings", 1, true), "criterion 3 setup: Settings section missing")
  ok(not UI.text():lower():find("baganator", 1, true), "criterion 3: Baganator line shown although Baganator is absent")
end)

if #failures > 0 then error(table.concat(failures, "\n"), 0) end
print("run59 ok")
