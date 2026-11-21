local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Weapon", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
T["Suppression"]=2
H.set("WARLOCK","Human",24,0,60)
E[16] = item(1,"INVTYPE_2HWEAPON","Staves",{"Two-Hand","30 - 46 Damage Speed 3.20","(11.9 damage per second)","+9 Fire Resistance","Equip: Increases damage and healing done by magical spells and effects by up to 18."})
H.hover(item(2,"INVTYPE_2HWEAPON","Staves",{"Two-Hand","36 - 55 Damage Speed 3.00","(15.2 damage per second)","+5 Intellect","+6 Spirit","Equip: Increases healing done by up to 48 and damage done by up to 16 for all magical spells and effects.","Equip: Movement speed increased by 2% in Elwynn Forest, Westfall, Redridge Mountains, and the Deadmines."}))
