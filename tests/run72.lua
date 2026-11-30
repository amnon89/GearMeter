-- run72: on WoW Forever the window uses the client's own Forever look (PortraitFrameTemplate + top tabs),
-- like ForeverGold and Questie; a client without those templates keeps the classic frame.
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local function fail(msg) error("run72 FAIL: " .. msg, 0) end
local function ok(c, msg) if not c then fail(msg) end end

-- a client that knows the Mainline templates
local KNOWN = { PortraitFrameTemplate = true, PanelTopTabButtonTemplate = true }
C_XMLUtil = { GetTemplateInfo = function(name) if KNOWN[name] then return { type = "Frame" } end end }
local selected, resized = {}, 0
PanelTemplates_TabResize = function() resized = resized + 1 end
PanelTemplates_SelectTab = function(b) selected[b] = true end
PanelTemplates_DeselectTab = function(b) selected[b] = false end

local templates, frames = {}, {}
local base = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local f = base(kind, name, parent, template)
  rawset(f, "__template", template)
  templates[#templates + 1] = template
  frames[#frames + 1] = f
  if template == "PortraitFrameTemplate" then
    local title, portrait, tint
    f.SetTitle = function(self, s) title = s end
    f.SetPortraitToAsset = function(self, p) portrait = p end
    f.NineSlice = { SetBorderColor = function(self, r, g, b) tint = { r, g, b } end }
    f.CloseButton = base("Button", nil, f)
    f.__probe = function() return title, portrait, tint end
  end
  return f
end

UI.slash("")
local win = UpgradeScoutFrame
ok(win and win:IsShown(), "/us did not open the window")
ok(rawget(win, "__template") == "PortraitFrameTemplate", "window is not built on PortraitFrameTemplate: " .. tostring(rawget(win, "__template")))
local title, portrait, tint = win.__probe()
ok(title == "UpgradeScout", "window title is not UpgradeScout: " .. tostring(title))
ok(portrait and portrait:find("UpgradeScout-icon", 1, true), "portrait does not show the addon icon")
ok(tint and tint[1] == 1 and math.abs(tint[2] - 0.84) < 1e-6, "border is not tinted gold")

-- the seven tabs are Forever top tabs
local tabs = {}
for _, f in ipairs(frames) do if rawget(f, "__template") == "PanelTopTabButtonTemplate" then tabs[#tabs + 1] = f end end
ok(#tabs == 7, "expected 7 top tabs, got " .. #tabs)
ok(resized >= 7, "top tabs were not sized to their labels")
for _, t in ipairs(templates) do ok(t ~= "BasicFrameTemplateWithInset", "classic frame template still used") end

-- the open tab is the selected one; switching tabs moves the selection
A.SetTab(3); A.RefreshWindow()
ok(selected[tabs[3]] == true and selected[tabs[1]] == false, "tab 3 is not the only selected tab")
UI.click(tabs[5])
ok(selected[tabs[5]] == true and selected[tabs[3]] == false, "clicking tab 5 did not select it")

-- the template's close button hides the window
UI.click(win.CloseButton)
ok(not win:IsShown(), "close button did not hide the window")

print("run72 OK")
