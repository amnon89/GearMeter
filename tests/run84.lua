-- run84: the solo/dungeon/raid split is a Settings toggle, off by default (every fight
-- pools in one bucket, no pickers); the character-pane position reset left the danger zone.
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local DB = GearMeterDB
local Cal = A.Cal
local function ok(c, msg) if not c then error("run84 FAIL: " .. msg, 0) end end
local KEY = A.ActiveProfile()
ok(KEY, "setup: no active profile")

-- default off
ok(DB.contexts == false, "contexts default is " .. tostring(DB.contexts) .. ", want false")

-- off: a dungeon fight records into the one pool, and scores ignore a saved pick
IsInInstance = function() return true, "party" end
ok(Cal.Context() == "solo", "split off: a dungeon fight went to " .. tostring(Cal.Context()))
IsInInstance = function() return true, "pvp" end
ok(Cal.Context() == nil, "split off: battlegrounds are recorded")
DB.gearFor = { [A.CharKey and A.CharKey() or "Tester-PvE"] = "raid" }
ok(Cal.GearCtx(KEY) == "solo", "split off: scores follow a saved raid pick")

-- off: no pickers in Settings or on the Combat tab, the toggle is there
UI.slash("")
A.SetTab(1); A.RefreshWindow()
ok(GearMeterOptContexts and UI.visible(GearMeterOptContexts), "no visible contexts checkbox")
ok(GearMeterOptContexts:GetChecked() == false, "contexts checkbox starts checked")
ok(not UI.visible(GearMeterOptGear_solo), "split off: Settings still shows Score items for")
A.SetTab(6); A.RefreshWindow()
ok(not GearMeterFrame.gearRow:IsShown(), "split off: Combat tab still shows Score items for")
ok(not UI.text():find("Solo, dungeon and raid are kept apart", 1, true), "split off: Combat tab says contexts are kept apart")

-- on: the checkbox turns the whole feature back
A.SetTab(1); A.RefreshWindow()
UI.check(GearMeterOptContexts, true)
ok(DB.contexts == true, "checking the box did not turn the split on")
A.RefreshWindow()
ok(UI.visible(GearMeterOptGear_solo), "split on: Settings hides Score items for")
IsInInstance = function() return true, "party" end
ok(Cal.Context() == "dungeon", "split on: a dungeon fight went to " .. tostring(Cal.Context()))
ok(Cal.GearCtx(KEY) == "raid", "split on: the saved raid pick is ignored")
A.SetTab(6); A.RefreshWindow()
ok(GearMeterFrame.gearRow:IsShown(), "split on: Combat tab hides Score items for")
A.HandleSlash("contexts off")
ok(DB.contexts == false, "/gm contexts off did not turn it off")
UI.chat = {}
UI.slash("log raid")
ok(DB.calView == nil and UI.chatText():find("contexts on", 1, true), "split off: /gm log raid claims a view change")
IsInInstance = function() return false, "none" end

-- the panel reset is a plain Settings button: visible with the danger zone closed, no popup
A.SetTab(1); A.RefreshWindow()
ok(_G.GearMeterOptDangerDollPos == nil, "the panel reset is still a danger-zone button")
ok(GearMeterOptDollReset and UI.visible(GearMeterOptDollReset), "no visible panel reset button")
ok(not UI.visible(GearMeterOptDangerCalAll), "setup: danger zone open")
DB.dollPanelX, DB.dollPanelY = 120, -40
local n = #UI.popups
UI.click(GearMeterOptDollReset)
ok(#UI.popups == n, "panel reset still asks for confirmation")
ok(DB.dollPanelX == nil and DB.dollPanelY == nil, "panel reset did not reset the position")

ok(#A.Errs() == 0, "addon errors: " .. table.concat(A.Errs(), " | "))
print("run84 OK")
