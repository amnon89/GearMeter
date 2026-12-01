-- #119: a shield doesn't mean tanking. An Enhancement-top shaman healing with a shield
-- in healing gear is scored as a healer; the same shaman in melee gear still tanks.
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
H.set("SHAMAN","Dwarf",40,300,40)
for k,v in pairs({["Ancestral Knowledge"]=5,["Flurry"]=5,["Thundering Strikes"]=5,["Toughness"]=5,["Improved Healing Wave"]=5,["Tidal Focus"]=5}) do T[k]=v end
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local mace   = item(1, "INVTYPE_WEAPON", "One-Handed Maces", {"Main Hand","One-Handed Mace","20 - 38 Damage Speed 2.40","(12.1 damage per second)","+3 Strength"})
local shield = item(2, "INVTYPE_SHIELD", "Shields", {"Off Hand","Shield","600 Armor","10 Block","+4 Stamina"})
local healChest = item(3, "INVTYPE_CHEST", "Mail", {"Chest","Mail","250 Armor","+8 Intellect","+5 Stamina","Equip: Increases healing done by up to 22 by spells and effects."})
local healLegs  = item(4, "INVTYPE_LEGS", "Mail", {"Legs","Mail","200 Armor","+6 Intellect","Equip: Restores 3 mana per 5 sec."})
local tankChest = item(5, "INVTYPE_CHEST", "Mail", {"Chest","Mail","260 Armor","+12 Strength","+10 Stamina","+4 Agility"})
local tankLegs  = item(6, "INVTYPE_LEGS", "Mail", {"Legs","Mail","210 Armor","+9 Strength","+8 Stamina"})
local twoh = item(7, "INVTYPE_2HWEAPON", "Two-Handed Maces", {"Two-Hand","40 - 60 Damage Speed 3.10","(16.0 damage per second)"})
local A = __EC_ALL()
local fails = 0
local function expect(label, want)
  local got = A.ActiveProfile()
  print(label, got)
  if got ~= want then fails = fails + 1; print("  expected " .. tostring(want)) end
end

E[16], E[17], E[5], E[7] = mace, shield, healChest, healLegs
expect("enh-top + shield + healing gear:", "healing")
E[5], E[7] = tankChest, tankLegs
expect("enh-top + shield + melee gear:", "enhtank")
E[5], E[7] = healChest, healLegs; E[17] = nil; E[16] = twoh
expect("enh-top, no shield, healing gear:", "enhancement")
-- manual choice still wins
E[16], E[17] = mace, shield
GearMeterDB.profiles["Tester-PvE"] = "enhtank"
expect("manual enhtank + healing gear:", "enhtank")
GearMeterDB.profiles["Tester-PvE"] = nil

assert(fails == 0, fails .. " profile pick(s) wrong")
