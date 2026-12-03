-- run87: Settings tab spacing. A wrapped row label (the equipment-set one, two lines in game)
-- must not run into the Profile heading below it, each section has a gap above it, and the
-- profile buttons are wide enough for "Enhancement Tank"
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local function ok(c, msg) if not c then error("run87 FAIL: " .. msg, 0) end end

UI.slash("")
ok(GearMeterFrame and GearMeterFrame:IsShown(), "setup: /gm did not open the window")
A.SetTab(1); A.RefreshWindow()

local function fsWith(prefix)
  for _, fs in ipairs(UI.fontstrings) do
    if UI.visible(fs) and (fs.__text or ""):find(prefix, 1, true) == 1 then return fs end
  end
end
local function top(w) local p = UI.lastPoint(w); return p and p.y end

-- the equipment-set label wraps to two lines (26 px) at this width in game
local set = fsWith("Equipment set for")
ok(set, "setup: no equipment-set label")
set.GetStringHeight = function() return 26 end
A.RefreshWindow()
local prof = fsWith("Profile (which spec")
ok(prof, "setup: no Profile heading")
local setBottom = top(set) - 26
ok(top(prof) <= setBottom - 10, string.format(
  "Profile heading (y=%s) is less than 10 px below the wrapped equipment-set label (bottom y=%s)", top(prof), setBottom))

-- section gap: the mana heading sits at least 10 px below the last profile button row
local mana = fsWith("How much mana matters")
local lowest = 0
for _, b in ipairs(UI.buttons) do
  local n = rawget(b, "__name") or ""
  if n == "GearMeterOptProfile" and UI.visible(b) then lowest = math.min(lowest, top(b) - 24) end
end
ok(top(mana) <= lowest - 10, string.format("mana heading (y=%s) crowds the profile buttons (bottom y=%s)", top(mana), lowest))

-- the gap between the checkbox block and the first number box is at least 10 px beyond a check row
local firstBox = GearMeterOptThreshold
local lastCheck = 0
for _, b in ipairs(UI.buttons) do
  local n = rawget(b, "__name") or ""
  if n ~= "GearMeterOptDanger" and (rawget(b, "__kind") == "CheckButton" or n:find("^GearMeterOpt") and b.get) then
    if UI.visible(b) and top(b) then lastCheck = math.min(lastCheck, top(b)) end
  end
end
ok(top(firstBox) <= lastCheck - 24 - 10, string.format("first box (y=%s) crowds the last checkbox row (y=%s)", top(firstBox), lastCheck))
print("run87 OK")

-- footer: a short pointer to /gm help, not the diagnostics list
local txt = UI.text()
ok(txt:find("Type /gm help for all commands.", 1, true), "Settings footer does not say 'Type /gm help for all commands.'")
ok(not txt:find("Diagnostics (debug", 1, true), "Settings footer still lists the diagnostics")
