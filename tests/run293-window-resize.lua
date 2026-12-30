-- run293: the /gm window resizes by its corner handle, within bounds, the content follows the width,
-- and the size is saved and restored after a reload.
local function ok(c, msg) if not c then error("run293 FAIL: " .. msg, 0) end end

local H, UI, A
local function load() -- a fresh load of the addon; GearMeterDB carries over, as saved variables do
  GearMeterFrame, GearMeterResize = nil, nil
  H = dofile("./harness.lua")
  UI = H.uiMock()
  A = __EC_ALL()
  H.set("SHAMAN", "Dwarf", 40, 300, 100)
  UI.slash("")
  return GearMeterFrame
end
local function size(f) return rawget(f, "__sizew"), rawget(f, "__sizeh") end
local function fireSize(f, w, h)
  for _, fn in ipairs(rawget(f, "__hooks").OnSizeChanged or {}) do fn(f, w, h) end
end
-- drag the handle until the client reports the window at w x h
local function drag(f, w, h)
  local grip = GearMeterResize
  grip:GetScript("OnMouseDown")(grip, "LeftButton")
  ok(rawget(f, "__sizing") == "BOTTOMRIGHT", "mouse down on the handle did not start sizing")
  UI.geom.GearMeterFrame = { left = 100, right = 100 + w, top = 900, bottom = 900 - h }
  f:SetSize(w, h) -- the client resizes the frame itself
  fireSize(f, w, h)
  grip:GetScript("OnMouseUp")(grip, "LeftButton")
  ok(rawget(f, "__sizing") == nil, "mouse up did not stop sizing")
end
-- nothing on the tab may stick out of the scroll child
local function fits(f, what)
  local child = f.settings:GetParent()
  local cw = rawget(child, "__sizew")
  ok(cw <= (rawget(f, "__sizew") - 46), what .. ": content " .. cw .. " is wider than the scroll area of a " .. rawget(f, "__sizew") .. " window")
  for _, o in ipairs(UI.fontstrings) do
    local p = o.__points and o.__points[1]
    if o.__parent == child and o.__shown and p and p.point == "TOPLEFT" then
      local right = p.x + (rawget(o, "__sizew") or 0)
      ok(right <= cw + 0.5, what .. ": '" .. tostring(o.__text) .. "' ends at " .. right .. ", past " .. cw)
    end
  end
end

GearMeterDB = nil
local f = load()
ok(GearMeterResize, "no resize handle")
local w, h = size(f)
ok(w == 640 and h == 680, "default size changed: " .. w .. "x" .. h)
local b = rawget(f, "__bounds")
ok(b and b[1] == 600 and b[2] == 360 and b[3] == 1000 and b[4] == 993, "resize bounds: " .. (b and table.concat(b, ",") or "none"))
ok(GearMeterDB.windowSize == nil, "a size was saved without the player resizing")

-- every tab, at the smallest and largest size
for _, s in ipairs({ { 600, 360 }, { 1000, 993 } }) do
  for tab = 1, 3 do
    A.SetTab(tab); A.RefreshWindow()
    drag(f, s[1], s[2])
    fits(f, "tab " .. tab .. " at " .. s[1])
  end
end
ok(rawget(f.settings:GetParent(), "__sizew") == 910, "content did not widen with the window")
ok(rawget(f.settings, "__sizew") == 900, "settings block did not widen")

-- while dragging (no release yet) the text already follows the width
A.SetTab(2); A.RefreshWindow()
local grip = GearMeterResize
grip:GetScript("OnMouseDown")(grip, "LeftButton")
f:SetSize(600, 500)
fireSize(f, 600, 500)
ok(rawget(f.settings:GetParent(), "__sizew") == 550, "content did not follow the drag")
fits(f, "mid-drag")
UI.geom.GearMeterFrame = { left = 100, right = 900, top = 900, bottom = 400 }
f:Hide() -- Escape mid-drag
ok(rawget(f, "__sizing") == nil, "closing the window left it sizing")

-- out-of-range sizes are saved clamped
f:Show()
drag(f, 100, 100)
ok(GearMeterDB.windowSize.w == 600 and GearMeterDB.windowSize.h == 360, "size below the minimum was saved")
drag(f, 3000, 3000)
ok(GearMeterDB.windowSize.w == 1000 and GearMeterDB.windowSize.h == 993, "size above the maximum was saved")

-- reload: the saved size comes back
drag(f, 820, 500)
f = load()
w, h = size(f)
ok(w == 820 and h == 500, "saved size not restored: " .. tostring(w) .. "x" .. tostring(h))
ok(rawget(f.settings, "__sizew") == 720, "content width not restored")

-- a bad or oversized saved value is clamped on load
GearMeterDB.windowSize = { w = 5000, h = "junk" }
f = load()
w, h = size(f)
ok(w == 1000 and h == 680, "bad saved size gave " .. tostring(w) .. "x" .. tostring(h))
ok(f.__clamped == true, "the window can be dragged off screen")
print("run293 OK")
