-- run82: the first tab is "Settings" and shows only the settings controls: the TL;DR /
-- "Click to read more" explainer text moved to the CurseForge page
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local function ok(c, msg) if not c then error("run82 FAIL: " .. msg, 0) end end

UI.slash("")
ok(GearMeterFrame and GearMeterFrame:IsShown(), "setup: /gm did not open the window")
A.SetTab(1); A.RefreshWindow()

ok(UI.buttonWithText("Settings"), "no tab named 'Settings'")
ok(UI.buttonWithText("Overview") == nil, "a tab is still named 'Overview'")
local txt = UI.text()
ok(not txt:find("Overview", 1, true), "the window still says 'Overview'")
for _, s in ipairs({ "TL;DR", "Hover any item", "What GearMeter does", "Reading the tooltip",
  "How the profile is chosen", "What is NOT counted", "How much to trust it" }) do
  ok(not txt:find(s, 1, true), "Settings tab still shows explainer text '" .. s .. "'")
end
ok(UI.buttonWithText("Click to read more") == nil, "Settings tab still has a 'Click to read more' button")
ok(GearMeterOptEnabled and UI.visible(GearMeterOptEnabled), "Settings controls are not shown on the first tab")
print("run82 OK")
