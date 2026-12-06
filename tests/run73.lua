-- run73: on WoW Forever the window's tabs are side tabs down its right edge (LargeSideTabButtonTemplate, as
-- ForeverGold has them): one icon tab per tab, the name on hover, the open tab checked and named as the page heading.
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local function fail(msg) error("run73 FAIL: " .. msg, 0) end
local function ok(c, msg) if not c then fail(msg) end end

local KNOWN = { PortraitFrameTemplate = true, PanelTopTabButtonTemplate = true, LargeSideTabButtonTemplate = true }
C_XMLUtil = { GetTemplateInfo = function(name) if KNOWN[name] then return { type = "Frame" } end end }
PanelTemplates_TabResize = function() end
PanelTemplates_SelectTab = function() end
PanelTemplates_DeselectTab = function() end
local tips = {}
GameTooltip = GameTooltip or {}
GameTooltip.SetOwner = function() end
GameTooltip.SetText = function(_, s) tips[#tips + 1] = s end
GameTooltip.Show = function() end
GameTooltip.Hide = function() end

local frames = {}
local base = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local f = base(kind, name, parent, template)
  rawset(f, "__template", template)
  frames[#frames + 1] = f
  if template == "PortraitFrameTemplate" then
    f.CloseButton = base("Button", nil, f)
  elseif template == "LargeSideTabButtonTemplate" then
    f.Icon = base("Texture", nil, f)
    local icon = f.Icon
    icon.SetTexture = function(self, p) rawset(self, "__tex", p) end
    f.SetCustomOnMouseUpHandler = function(self, fn) rawset(self, "__up", fn) end
  end
  return f
end

UI.slash("")
local win = GearMeterFrame
ok(win and win:IsShown(), "/gm did not open the window")

local tabs, top = {}, 0
for _, f in ipairs(frames) do
  local t = rawget(f, "__template")
  if t == "LargeSideTabButtonTemplate" then tabs[#tabs + 1] = f end
  if t == "PanelTopTabButtonTemplate" then top = top + 1 end
end
ok(#tabs == 3, "expected 3 side tabs, got " .. #tabs)
ok(top == 0, "top tabs were also built")

-- down the right edge: the first hangs off the window's top-right, each next one under the one before
local p1 = UI.points(tabs[1])[1]
ok(p1 and p1.point == "TOPLEFT" and p1.rel == win and p1.relPoint == "TOPRIGHT", "first side tab is not on the window's right edge")
for i = 2, 3 do
  local p = UI.points(tabs[i])[1]
  ok(p and p.rel == tabs[i - 1] and p.relPoint == "BOTTOMLEFT", "side tab " .. i .. " is not under tab " .. (i - 1))
end
for i, t in ipairs(tabs) do ok(rawget(t.Icon, "__tex"), "side tab " .. i .. " has no icon") end

-- hovering names the tab
tabs[2]:GetScript("OnEnter")
local hook = rawget(tabs[2], "__hooks") and rawget(tabs[2], "__hooks").OnEnter
ok(hook and hook[1], "side tab has no hover hint")
hook[1](tabs[2])
ok(tips[#tips] == "Character", "hovering tab 2 did not show 'Character': " .. tostring(tips[#tips]))

-- the open tab is checked and is the page heading; clicking another moves both
A.SetTab(2); A.RefreshWindow()
ok(tabs[2]:GetChecked() == true and tabs[1]:GetChecked() == false, "tab 2 is not the only checked tab")
ok(win.pageTitle and win.pageTitle:GetText() == "Character", "page heading is not 'Character'")
rawget(tabs[3], "__up")(tabs[3], "LeftButton", true)
ok(tabs[3]:GetChecked() == true and tabs[2]:GetChecked() == false, "clicking tab 3 did not check it")
ok(win.pageTitle:GetText() == "Measurements", "page heading did not follow the click")
rawget(tabs[1], "__up")(tabs[1], "RightButton", true)
ok(tabs[3]:GetChecked() == true, "a right click switched tabs")

print("run73 OK")
