local function Proxy()
  local o = {}
  return setmetatable(o, {__index=function(t,k)
    if k=="IsVisible" or k=="IsShown" then return function() return true end end
    if k:match("^Get") then return function(self) return 12 end end
    if k:match("^Is") then return function() return false end end
    if k:match("^Create") then return function() return Proxy() end end
    return function() return t end
  end})
end
local H = dofile("./harness.lua")
CreateFrame = function() return Proxy() end
UISpecialFrames = {}; tinsert = table.insert
GameFontHighlight, GameFontHighlightLarge, GameFontDisableSmall, GameFontNormal, GameFontHighlightSmall = {}, {}, {}, {}, {}
local A = __EC_ALL()
for _, cfg in ipairs({{"SHAMAN","Dwarf",30},{"HUNTER","Orc",25},{"WARLOCK","Human",40},{"ROGUE","Human",35},{"DRUID","Tauren",30},{"WARRIOR","Human",60},{"WARRIOR","Orc",8},{"MAGE","Gnome",60},{"MAGE","Troll",12}}) do
  H.set(cfg[1], cfg[2], cfg[3], 300, 100, 200)
  A.ToggleWindow()
  for tab = 1, 3 do A.SetTab(tab); A.RefreshWindow() end
  A.ToggleWindow()
  print(cfg[1], "ok")
end
for _, cmd in ipairs({"doll off","doll on","doll raw","doll adjusted","status","talents","bags off","bags on"}) do A.HandleSlash(cmd) end
print("commands ok")
