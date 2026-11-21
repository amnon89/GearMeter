tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
local function clean(x) return (tostring(x):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
GetSpellBonusHealing = function() return 150 end
function GetCritChance() return 15 end
function UnitHealthMax() return 2500 end
local wornR = item(70,"INVTYPE_FINGER","Miscellaneous",{"Finger","+10 Strength"})
local setR  = item(71,"INVTYPE_FINGER","Miscellaneous",{"Finger","+20 Intellect","Equip: Increases healing done by up to 40."})
local setW  = item(72,"INVTYPE_WEAPONMAINHAND","One-Handed Maces",{"Main Hand","(14.0 damage per second)","Equip: Increases healing done by up to 60."})
E[11] = wornR; E[16] = item(73,"INVTYPE_WEAPONMAINHAND","One-Handed Axes",{"Main Hand","(30.0 damage per second)","+10 Strength"})
local SETS = { [1] = { name = "Healing Gear", items = { [11] = 71, [16] = 72 } } }
C_EquipmentSet = { GetEquipmentSetIDs=function() return {1} end,
  GetEquipmentSetInfo=function(id) return SETS[id].name end, GetItemIDs=function(id) return SETS[id].items end }
-- the set is in the bank: the client has no data for either item yet
local loaded, asked = {}, {}
local byItem = { [71]=setR, [72]=setW }
GetItemInfo = function(id) if loaded[id] then return nil, byItem[id] end return nil end
C_Item = { RequestLoadItemDataByID = function(id) asked[#asked+1] = id end }
for k,v in pairs({["Mental Quickness"]=2,["Ancestral Knowledge"]=5}) do T[k]=v end
H.set("SHAMAN","Dwarf",40,500,120)
A.HandleSlash("profile healing")
print("--- set in the bank, nothing loaded")
local g, miss = A.Sets.Gear(1)
print("  gear table:", tostring(g), " missing slots:", miss, " load requested for:", #asked, "items")
A.HandleSlash("gearset")
local key, prof = A.ActiveProfile()
local c = select(1, A.CharFor and A.CharFor(key, prof) or A.GetChar(prof))
print("--- the bank item arrives")
loaded[71] = true; loaded[72] = true
print("  awaited 71?", A.Sets.Awaited(71), " a random vendor item 999?", A.Sets.Awaited(999))
local g2, miss2 = A.Sets.Gear(1)
print("  now missing:", miss2, " slots read:", (g2 and (g2[11] and 1 or 0) + (g2[16] and 1 or 0)) or 0)
A.HandleSlash("gearset")
print("errors", #A.Errs()); for _,e in ipairs(A.Errs()) do print(e) end
