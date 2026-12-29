-- A set bonus reading "Chance on hit" (Savage Gladiator 4-piece) flagged the chest itself
-- as having an uncounted chance-on-hit effect.
local H = dofile("./harness.lua")
H.set("SHAMAN","Dwarf",56,300,40)
H.items["1"] = {"Chest","Mail","369 Armor","(4) Set: Chance on hit to gain 5% attack speed for 10 sec."}
local st = __EC_ALL().ParseItem("|Hitem:1:0|h[1]|h")
assert(not st._proc, "set bonus flagged as the item's proc")
assert(#st._unscored == 0, "set bonus listed as an uncounted line")
print("ok")
