-- run75: on WoW Forever the window has Questie's background (the template's Bg as dark brown, 85%) and Questie's
-- scroll bar (the client's MinimalScrollBar driving a plain ScrollFrame) instead of the classic scroll template.
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local function fail(msg) error("run75 FAIL: " .. msg, 0) end
local function ok(c, msg) if not c then fail(msg) end end

local KNOWN = { PortraitFrameTemplate = true, LargeSideTabButtonTemplate = true, MinimalScrollBar = true }
C_XMLUtil = { GetTemplateInfo = function(name) if KNOWN[name] then return { type = "Frame" } end end }
local inited
ScrollUtil = { InitScrollFrameWithScrollBar = function(sf, bar) inited = { sf, bar } end }

local made, bg = {}, nil
local base = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local f = base(kind, name, parent, template)
  rawset(f, "__template", template or false)
  made[#made + 1] = f
  if template == "PortraitFrameTemplate" then
    f.CloseButton = base("Button", nil, f)
    f.Bg = base("Texture", nil, f)
    f.Bg.SetColorTexture = function(self, r, g, b, a) bg = { r, g, b, a } end
  elseif template == "LargeSideTabButtonTemplate" then
    f.Icon = base("Texture", nil, f)
    f.SetCustomOnMouseUpHandler = function() end
  end
  return f
end

UI.slash("")
local win = GearMeterFrame
ok(win and win:IsShown(), "/gm did not open the window")

-- background
ok(bg, "the window background was not recoloured")
ok(math.abs(bg[1] - 30 / 255) < 1e-6 and math.abs(bg[2] - 23 / 255) < 1e-6 and math.abs(bg[3] - 18 / 255) < 1e-6
  and math.abs(bg[4] - 0.85) < 1e-6, "background is not Questie's dark brown at 85%")

-- scroll bar
local sf = win.scroll
ok(sf and sf:GetObjectType() == "ScrollFrame", "window has no scroll frame")
ok(rawget(sf, "__template") == false, "scroll frame still uses a template: " .. tostring(rawget(sf, "__template")))
for _, f in ipairs(made) do ok(rawget(f, "__template") ~= "UIPanelScrollFrameTemplate", "classic scroll template still built") end
local bar = sf.usBar
ok(bar and rawget(bar, "__template") == "MinimalScrollBar" and bar:GetObjectType() == "EventFrame", "no MinimalScrollBar")
ok(inited and inited[1] == sf and inited[2] == bar, "the bar is not wired to the scroll frame")
local p = UI.points(bar)[1]
ok(p and p.rel == sf and p.relPoint == "TOPRIGHT", "the bar is not right of the text")

-- the wheel scrolls, within the range
local pos = 0
sf.GetVerticalScrollRange = function() return 100 end
sf.GetVerticalScroll = function() return pos end
sf.SetVerticalScroll = function(_, v) pos = v end
local wheel = sf:GetScript("OnMouseWheel")
ok(wheel, "the mouse wheel does not scroll the text")
wheel(sf, -1); ok(pos == 40, "wheel down did not scroll 40: " .. pos)
wheel(sf, -1); wheel(sf, -1); ok(pos == 100, "wheel scrolled past the end: " .. pos)
wheel(sf, 5); ok(pos == 0, "wheel scrolled above the top: " .. pos)

-- the text still shows in it
A.SetTab(1); A.RefreshWindow()
ok(UI.text():find("Settings"), "Overview text no longer shows")

-- the bar shows only when the content is taller than the scroll area (Settings and Measurements fit)
sf.GetHeight = function() return 5000 end
A.SetTab(1); A.RefreshWindow()
ok(not bar:IsShown(), "scroll bar shown although the Settings tab fits")
sf.GetHeight = function() return 10 end
A.SetTab(1); A.RefreshWindow()
ok(bar:IsShown(), "scroll bar hidden although the content is taller than the window")

print("run75 OK")
