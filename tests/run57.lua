-- run57: danger-zone buttons only ask; the action runs only when the confirmation is accepted
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local DB = UpgradeScoutDB
local function fail(msg) error("run57 FAIL: " .. msg, 0) end
local function ok(c, msg) if not c then fail(msg) end end
local KEY = A.ActiveProfile()
local CK = "Tester-PvE"

UI.slash("")
ok(UpgradeScoutFrame and UpgradeScoutFrame:IsShown(), "/us did not open the window")
A.SetTab(1); A.RefreshWindow()
ok(UpgradeScoutOptDangerToggle, "criterion 9: no danger zone toggle on the Overview")
UI.click(UpgradeScoutOptDangerToggle)

-- the dialog exists and cancelling does nothing
ok(StaticPopupDialogs["UPGRADESCOUT_CONFIRM"] and type(StaticPopupDialogs["UPGRADESCOUT_CONFIRM"].OnAccept) == "function",
  "criterion 9: no UPGRADESCOUT_CONFIRM dialog with an OnAccept")

local function empty(t) return t == nil or next(t) == nil end
-- ask, check nothing happened and a popup with text appeared; return the popup
local function ask(btn, name, stillThere)
  local n = #UI.popups
  UI.click(btn)
  ok(#UI.popups == n + 1, "criterion 9: " .. name .. " did not show a confirmation popup")
  local p = UI.lastPopup()
  ok(p.which == "UPGRADESCOUT_CONFIRM", "criterion 9: " .. name .. " popup was " .. tostring(p.which))
  ok(type(p.text) == "string" and p.text ~= "", "criterion 9: " .. name .. " popup has no text to read")
  ok(stillThere(), "criterion 9: " .. name .. " acted before the player confirmed")
  UI.cancel(p)
  ok(stillThere(), "criterion 9: " .. name .. " acted when the popup was cancelled")
  return p
end

-- all characters' combat measurements
DB.cal = { [CK] = { x = 1 }, ["Other-PvE"] = { y = 2 } }
local p = ask(UpgradeScoutOptDangerCalAll, "clear all measurements", function() return not empty(DB.cal) end)
UI.accept(p)
ok(empty(DB.cal), "criterion 9: accepting did not clear all combat measurements")

-- this character's measurements only
DB.cal = { [CK] = { x = 1 }, ["Other-PvE"] = { y = 2 } }
p = ask(UpgradeScoutOptDangerCalChar, "clear this character's measurements", function() return DB.cal[CK] ~= nil end)
UI.accept(p)
ok(DB.cal[CK] == nil, "criterion 9: accepting did not clear this character's measurements")
ok(DB.cal["Other-PvE"] ~= nil, "criterion 9: clearing this character's measurements also wiped another character's")

-- weight overrides of the active profile
DB.overrides[KEY] = { sta = 3 }
DB.overrides["other_profile"] = { sta = 4 }
p = ask(UpgradeScoutOptDangerOverrides, "clear weight overrides", function() return DB.overrides[KEY] and DB.overrides[KEY].sta == 3 end)
UI.accept(p)
ok(empty(DB.overrides[KEY]), "criterion 9: accepting did not clear the profile's overrides")
ok(DB.overrides["other_profile"] and DB.overrides["other_profile"].sta == 4, "criterion 9: clearing overrides touched another profile")
DB.overrides["other_profile"] = nil

-- character-pane panel position
DB.dollPanelX, DB.dollPanelY = 120, -40
p = ask(UpgradeScoutOptDangerDollPos, "reset panel position", function() return DB.dollPanelX == 120 and DB.dollPanelY == -40 end)
UI.accept(p)
ok(DB.dollPanelX == nil and DB.dollPanelY == nil, "criterion 9: accepting did not reset the panel position")

print("run57 ok")
