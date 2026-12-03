local log = {}
local function Proxy()
  local o = {}
  return setmetatable(o, {__index=function(t,k)
    if k:match("^Get") then return function(self) return 12 end end
    if k:match("^Is") then return function() return false end end
    if k=="SetText" then return function(self, txt) log[#log+1]=txt end end
    if k:match("^Create") then return function() return Proxy() end end
    return function() return t end
  end})
end
local H = dofile("./harness.lua")
CreateFrame = function() return Proxy() end
UISpecialFrames = {}; tinsert = table.insert
GameFontHighlight, GameFontHighlightLarge, GameFontDisableSmall = {}, {}, {}
H.set("HUNTER","Human",3,36,0)
local A = __EC_ALL()
A.ToggleWindow()
for _, tab in ipairs({2, 3}) do
  A.SetTab(tab); log = {}; A.RefreshWindow(); print("---- tab", tab)
  for i, l in ipairs(log) do if i < 22 then print((tostring(l):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))) end end
end
local key, prof = A.ActiveProfile(); local c = A.GetChar(prof); print("petShare", prof.petShare(c))
