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

-- record button textures (the mock ignores them otherwise)
local Frame = getmetatable(CreateFrame("Frame"))
Frame.SetNormalTexture = function(self, t) rawset(self, "__normal", t) end
UI.slash("")
ok(GearMeterFrame and GearMeterFrame:IsShown(), "/gm did not open the window")
A.SetTab(1); A.RefreshWindow()
local txt = UI.text()
ok(GearMeterOptBags and UI.visible(GearMeterOptBags), "setup: Settings section missing")
-- the Baganator hint is a "?" beside the bag-marks box, not a line of text
ok(not txt:lower():find("baganator", 1, true), "the Baganator note is still a text line in Settings")
local help = GearMeterOptBagsHelp
ok(help and UI.visible(help), "no visible '?' beside the bag-marks setting")
ok(rawget(help, "__normal") == "Interface\\FriendsFrame\\InformationIcon",
  "the help button is not the client's info icon: " .. tostring(rawget(help, "__normal")))
local said = {}
GameTooltip.SetText = function(_, t) said[#said + 1] = t end
GameTooltip.AddLine = function(_, t) said[#said + 1] = t end
help:GetScript("OnEnter")(help)
local tip = table.concat(said, " "):lower()
ok(tip:find("baganator", 1, true) and tip:find("enable", 1, true) and tip:find("upgrade %", 1, true),
  "the '?' tooltip does not tell the player to enable GearMeter in Baganator: " .. tip)
print("run60 ok")
