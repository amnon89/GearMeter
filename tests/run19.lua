local scripts = {}
local function Proxy(name)
  local o = {}
  return setmetatable(o, {__index=function(t,k)
    if k=="IsVisible" or k=="IsShown" then return function() return true end end
    if k=="GetWidth" then return function() return 140 end end
    if k=="GetCenter" then return function() return 500, 500 end end
    if k=="GetEffectiveScale" then return function() return 1 end end
    if k:match("^Get") then return function(self) return 12 end end
    if k:match("^Is") then return function() return false end end
    if k=="SetScript" then return function(self, ev, fn) scripts[ev]=fn end end
    if k=="SetPoint" then return function(self, a, rel, b, x, y) if x then print("SetPoint", a, b, string.format("%.1f %.1f", x, y)) end end end
    if k:match("^Create") then return function() return Proxy() end end
    return function() return t end
  end})
end
local H = dofile("./harness.lua")
CreateFrame = function() return Proxy() end
Minimap = Proxy("Minimap")
UISpecialFrames = {}; tinsert = table.insert
GameFontHighlight, GameFontHighlightLarge, GameFontDisableSmall, GameFontNormal, GameFontHighlightSmall = {}, {}, {}, {}, {}
GetCursorPosition = function() return 500, 600 end
H.set("SHAMAN","Dwarf",20,191,20)
local A = __EC_ALL()
A.CreateMinimapButton()
local lines = {}
local tt = { AddLine = function(_, l) lines[#lines+1] = l end }
A.MinimapTooltip(tt); for _, l in ipairs(lines) do print((l:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))) end
local me = Proxy(); scripts.OnDragStart(me); scripts.OnUpdate()
A.MinimapClick("RightButton"); A.MinimapClick("RightButton"); A.MinimapClick("LeftButton")
A.HandleSlash("minimap off"); A.HandleSlash("minimap on")
-- library route
local registered
LibStub = function(name) if name == "LibDataBroker-1.1" then return { NewDataObject = function(_, n, o) return o end } end return { Register = function(_, n, o, db) registered = o; print("LibDBIcon registered", n) end, Show = function() end, Hide = function() print("lib hide") end } end
A.CreateMinimapButton(); registered.OnClick(nil, "RightButton"); A.HandleSlash("minimap off")
print("done")
