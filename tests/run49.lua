tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E = H.items, H.equipped
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
function GetCritChance() return 12 end
function UnitHealthMax() return 1835 end
C_EquipmentSet = { GetEquipmentSetIDs=function() return {} end }
E[11] = item(990,"INVTYPE_FINGER","Miscellaneous",{"Finger","+4 Strength","+5 Stamina"})
E[12] = item(991,"INVTYPE_FINGER","Miscellaneous",{"Finger","+3 Strength","+3 Agility","+4 Stamina"})
local ring = item(992,"INVTYPE_FINGER","Miscellaneous",{"Finger","+4 Strength","+6 Agility"})
H.set("SHAMAN","Dwarf",30,302,20)
A.HandleSlash("profile enhancement")
-- the item tooltip sits at x=10, bottom y=600; the game's two comparison tooltips hang
-- lower, to y=430 and y=380, exactly as in the screenshot
local function frame(left, bottom, shown)
  return { GetLeft=function() return left end, GetBottom=function() return bottom end,
           IsShown=function() return shown end, GetFrameLevel=function() return 3 end,
           SetOwner=function() end, ClearAllPoints=function() end, Hide=function() end,
           AddLine=function() end, AddDoubleLine=function() end, Show=function() end,
           NumLines=function() return 1 end }
end
ShoppingTooltip1 = frame(340, 430, true)
ShoppingTooltip2 = frame(620, 380, true)
local owner = frame(10, 600, true)
local placed = {}
A.BDCapture(ring, A.PROFILES.enhancement, owner, placed)
print("anchored at y =", placed.y, " (want 378 = below the LOWEST comparison tooltip, not 598)")
print("strata:", placed.strata, " level:", placed.level)
ShoppingTooltip1, ShoppingTooltip2 = nil, nil
local p2 = {}
A.BDCapture(ring, A.PROFILES.enhancement, owner, p2)
print("no comparison tooltips -> y =", p2.y, " (want 598, just under the item)")
print("errors", #A.Errs())
