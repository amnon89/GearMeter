-- "Improves your chance to hit with ranged weapons" scored as melee hit: an Enhancement
-- Shaman lost 32 score for swapping off Sash of the Grand Hunt. Only Hunters use it.
local H = dofile("./harness.lua")
local I, E = H.items, H.equipped
H.set("SHAMAN","Dwarf",56,300,40)
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, lines) I[tostring(id)] = lines; I[tostring(id)].loc="INVTYPE_WAIST"; I[tostring(id)].sub="Mail"; return "|Hitem:"..id..":0|h["..id.."]|h" end
local sash = item(1, {"Waist","Mail","199 Armor","+15 Agility","Equip: Improves your chance to hit with ranged weapons by 1.0%."})
local plain = item(2, {"Waist","Mail","199 Armor","+15 Agility"})
local A = __EC_ALL()

E[6] = sash
local res = assert(A.CompareItem(plain, "enhancement"))
assert(math.abs(res.pct) < 1e-9, "ranged hit scored for a Shaman: " .. res.pct)
print("ok")
