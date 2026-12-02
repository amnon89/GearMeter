-- run60: with Baganator installed, Settings tells the player where to enable the marks
local H = dofile("./harness.lua")
local UI = H.uiMock()
local function fail(msg) error("run60 FAIL: " .. msg, 0) end
local function ok(c, msg) if not c then fail(msg) end end

local registered = {}
Baganator = { API = {
  RegisterUpgradePlugin = function(...) registered.plugin = true end,
  RegisterCornerWidget = function(...) registered.corner = true end,
  RequestItemButtonsRefresh = function() end,
} }
local A = __EC_ALL()
H.fire("PLAYER_LOGIN")
ok(registered.plugin and registered.corner, "setup: addon did not register with Baganator at login")

UI.slash("")
ok(GearMeterFrame and GearMeterFrame:IsShown(), "/gm did not open the window")
A.SetTab(1); A.RefreshWindow()
local txt = UI.text()
ok(GearMeterOptBags and UI.visible(GearMeterOptBags), "setup: Settings section missing")
local line
for l in (txt .. "\n"):gmatch("(.-)\n") do if l:lower():find("baganator", 1, true) then line = l end end
ok(line, "criterion 3: Overview Settings has no line mentioning Baganator")
ok(line:lower():find("enable", 1, true) or line:lower():find("settings", 1, true),
  "criterion 3: Baganator line does not tell the player to enable it in Baganator's settings: " .. line)
print("run60 ok")
