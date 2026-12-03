-- run270: section headings in the /gm window's text tabs (Character, Measurements) get extra room above
-- them, so sections don't run into each other.
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local function ok(c, msg) if not c then error("run270 FAIL: " .. msg, 0) end end

UI.slash("")
ok(GearMeterFrame and GearMeterFrame:IsShown(), "/gm did not open the window")

local function rows()
  -- the tab text lives on the scroll child: the parent of the anchored gold headings
  local child
  for _, fs in ipairs(UI.fontstrings) do
    local t = fs.__text or ""
    if fs.__points and fs.__points[1] and t:find("^|cffe6c36a") then child = fs.__parent; break end
  end
  local r = {}
  for _, fs in ipairs(UI.fontstrings) do
    local p = fs.__points and fs.__points[1]
    if fs.__parent == child and fs.__shown ~= false and p and p.point == "TOPLEFT" and type(p.y) == "number" and (fs.__text or "") ~= "" then
      r[#r + 1] = { y = p.y, text = fs.__text }
    end
  end
  table.sort(r, function(a, b) return a.y > b.y end)
  return r
end
local function isHead(t) return t:find("^|cffe6c36a") and t:find("|r$") end

for _, tab in ipairs({ 2, 3 }) do
  A.SetTab(tab); A.RefreshWindow()
  local r = rows()
  local heads, minGap = 0, math.huge
  for i = 2, #r do
    if isHead(r[i].text) and r[i - 1].y > r[i].y then
      heads = heads + 1
      minGap = math.min(minGap, r[i - 1].y - r[i].y)
    end
  end
  ok(heads > 0 or tab ~= 2, "tab " .. tab .. ": no section headings found")
  -- a plain line advances by its height + 3, a blank line adds 6; a heading adds 10 more on top
  ok(heads == 0 or minGap >= 31, string.format("tab %d: a section heading is only %.0f below the line above it", tab, minGap))
end
print("run270 OK")
