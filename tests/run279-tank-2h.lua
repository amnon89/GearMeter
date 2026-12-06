-- A shield tank profile doesn't score two-handers or held off-hands: they take the shield
-- off and leave the profile. Enhancement Tank read a 2H mace as +4.7% because its weapon
-- DPS doubled melee threat while the profile still assumed a shield.
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
H.set("SHAMAN","Dwarf",43,300,40)
for k,v in pairs({["Ancestral Knowledge"]=5,["Flurry"]=5,["Toughness"]=5}) do T[k]=v end
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local mace   = item(1, "INVTYPE_WEAPON", "One-Handed Maces", {"Main Hand","One-Handed Mace","32 - 60 Damage Speed 2.50","(18.4 damage per second)","+6 Strength","+2 Spirit"})
local shield = item(2, "INVTYPE_SHIELD", "Shields", {"Off Hand","Shield","661 Armor","14 Block","+2 Strength","+7 Stamina"})
local twoh   = item(3, "INVTYPE_2HWEAPON", "Two-Handed Maces", {"Two-Hand","105 - 159 Damage Speed 3.40","(38.8 damage per second)","+8 Strength","+14 Stamina","+16 Intellect"})
local orb    = item(4, "INVTYPE_HOLDABLE", "Miscellaneous", {"Held In Off-hand","+8 Intellect","+6 Stamina"})
local shield2 = item(5, "INVTYPE_SHIELD", "Shields", {"Off Hand","Shield","700 Armor","15 Block","+4 Strength","+9 Stamina"})
local A = __EC_ALL()
local fails = 0
local function ok(c, msg) if not c then fails = fails + 1; print("FAIL: " .. msg) end end

E[16], E[17] = mace, shield
for _, p in ipairs({ "enhtank", "protection", "protpaladin" }) do
  local res, why = A.CompareItem(twoh, p)
  ok(res == nil and why, p .. ": two-hander was scored")
  res = A.CompareItem(orb, p)
  ok(res == nil, p .. ": held off-hand was scored")
end
local res, why = A.CompareItem(shield2, "enhtank")
ok(res, "enhtank: shield not scored: " .. tostring(why))
-- the DPS profile still weighs the 2H against main hand + shield
res, why = A.CompareItem(twoh, "enhancement")
ok(res, "enhancement: two-hander not scored: " .. tostring(why))

assert(fails == 0, fails .. " failure(s)")
print("ok")
