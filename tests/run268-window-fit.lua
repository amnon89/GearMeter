-- run268 (#268): the /gm window is tall enough for Settings and Measurements without scrolling,
-- the Character tab drops Caps / Racials / Settings / Score per point, and the equipped-item
-- tooltip says why slot %s don't add up to 100.
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local function ok(c, msg) if not c then error("run268 FAIL: " .. msg, 0) end end

H.set("SHAMAN", "Dwarf", 40, 300, 100)
UI.slash("")
local win = GearMeterFrame
ok(win and win:IsShown(), "setup: window did not open")

-- 1. window size: the scroll area (window height - 60 top - 32 bottom) holds the Settings block
A.SetTab(1); A.RefreshWindow()
local h = rawget(win, "__sizeh")
ok(h > 500, "window is still " .. tostring(h) .. " tall")
ok(h <= 800, "window is too tall for 1080p: " .. tostring(h))
ok(win.settingsH and win.settingsH + 20 <= h - 60 - 32, "Settings block (" .. tostring(win.settingsH) .. ") does not fit the scroll area of a " .. tostring(h) .. " window")

-- 2. Character tab: only the four sections are gone
A.SetTab(2); A.RefreshWindow()
local txt = UI.text()
for _, gone in ipairs({ "Caps", "Racials", "Includes gear, talents and racials", "Mana importance:", "Score per point", "Sorted from most to least valuable" }) do
  ok(not txt:find(gone, 1, true), "Character tab still shows '" .. gone .. "'")
end
ok(txt:find("Recommended stat priority right now", 1, true), "priority section was lost")
ok(UI.buttonWithText("Edit stat weights"), "weight editor toggle was lost")

