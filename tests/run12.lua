local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
H.set("SHAMAN","Dwarf",30,300,40)
for k,v in pairs({["Mental Dexterity"]=3,["Ancestral Knowledge"]=5,["Flurry"]=5,["Thundering Strikes"]=5,["Stormstrike"]=1,["Spirit Weapons"]=1,["Toughness"]=3,["Anticipation"]=3}) do T[k]=v end
function UnitHealthMax() return 1400 end
function UnitArmor() return 1800, 1800 end
function GetDodgeChance() return 9 end
function GetParryChance() return 5 end
function GetBlockChance() return 5 end
local LOC = {}
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
E[16] = item(1, "INVTYPE_WEAPON", "One-Handed Maces", {"Main Hand","One-Handed Mace","20 - 38 Damage Speed 2.40","(12.1 damage per second)","+3 Strength"})
E[17] = item(2, "INVTYPE_SHIELD", "Shields", {"Off Hand","Shield","600 Armor","10 Block","+4 Stamina"})
E[5]  = item(3, "INVTYPE_CHEST", "Mail", {"Chest","Mail","250 Armor","+5 Strength","+5 Stamina"})
local chestSta = item(10, "INVTYPE_CHEST", "Mail", {"Chest","Mail","260 Armor","+12 Stamina","+3 Agility"})
local chestStr = item(11, "INVTYPE_CHEST", "Mail", {"Chest","Mail","240 Armor","+12 Strength","+2 Stamina"})
local shield2 = item(12, "INVTYPE_SHIELD", "Shields", {"Off Hand","Shield","700 Armor","14 Block","+3 Stamina","Equip: Increases your chance to dodge an attack by 1%."})
local twoh = item(13, "INVTYPE_2HWEAPON", "Two-Handed Maces", {"Two-Hand","40 - 60 Damage Speed 3.10","(16.0 damage per second)"})
local ring = item(14, "INVTYPE_FINGER", "Miscellaneous", {"Finger","Equip: Increased Defense +5.","+3 Stamina"})
local A = __EC_ALL()
print(A.ActiveProfile())
for _, l in ipairs({chestSta, chestStr, shield2, twoh, ring}) do H.hover(l); print("--") end
local function clean(x) return (x:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
local key, prof, man = A.ActiveProfile(); local c = A.GetChar(prof); local w, D = A.Weights(key, prof, c); local hc, ec = A.Caps(key, prof)
print(clean(A.TabCharacter(key, prof, man, c, D, hc, ec)))
print(clean(A.TabMath(key, prof)):sub(1,400))
print(clean(A.ExplainItem(chestSta)))
A.HandleSlash("tank 80"); H.hover(chestSta); H.hover(chestStr)
A.PrintStatus()
-- no shield -> enhancement
E[17] = nil; E[16] = twoh; print(A.ActiveProfile()); H.hover(chestStr)
