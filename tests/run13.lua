local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
local LV = tonumber(os.getenv and "30")
for k,v in pairs({["Mental Dexterity"]=3,["Ancestral Knowledge"]=5,["Flurry"]=5,["Thundering Strikes"]=5,["Stormstrike"]=1,["Spirit Weapons"]=1,["Toughness"]=5,["Anticipation"]=3,["Mental Quickness"]=2,["Improved Lightning Shield"]=3,["Improved Stormstrike"]=2}) do T[k]=v end
C_Spell.GetSpellInfo = function(n) if n=="Earth Shock" or n=="Fire Nova" or n=="Lightning Shield" or n=="Rockbiter Weapon" then return {name=n, spellID=1} end end
GetSpellInfo = function(n) if n=="Earth Shock" or n=="Fire Nova" or n=="Lightning Shield" then return n end end
IsPlayerSpell = function() return true end
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
local function clean(x) return (x:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
for _, cfg in ipairs({ {30, 450, 30, 1500, 1900, 9, 5}, {60, 1500, 150, 4800, 4200, 14, 6} }) do
  H.set("SHAMAN","Dwarf",cfg[1],cfg[2],cfg[3])
  function UnitHealthMax() return cfg[4] end
  function UnitArmor() return cfg[5], cfg[5] end
  function GetDodgeChance() return cfg[6] end
  function GetParryChance() return cfg[7] end
  function GetBlockChance() return 5 end
  E[16] = item(1, "INVTYPE_WEAPON", "One-Handed Maces", {"One-Hand","20 - 38 Damage Speed 2.40","(12.1 damage per second)"})
  E[17] = item(2, "INVTYPE_SHIELD", "Shields", {"Shield","600 Armor","10 Block","+4 Stamina"})
  print("=== level", cfg[1])
  local key, prof, man = A.ActiveProfile(); local c = A.GetChar(prof); local w, D = A.Weights(key, prof, c); local hc, ec = A.Caps(key, prof)
  local t = clean(A.TabCharacter(key, prof, man, c, D, hc, ec)); print(t:match("Tank.-Settings"))
  A.PrintStatus()
end
local chest1 = item(20, "INVTYPE_CHEST", "Mail", {"Chest","Mail","400 Armor","+20 Stamina","+10 Agility"})
local chest2 = item(21, "INVTYPE_CHEST", "Mail", {"Chest","Mail","380 Armor","+15 Stamina","+15 Intellect","+12 Spell Power"})
local ring = item(22, "INVTYPE_FINGER", "Miscellaneous", {"Finger","+10 Stamina","+6 Defense Rating","+12 Dodge Rating"})
E[5] = item(23, "INVTYPE_CHEST", "Mail", {"Chest","Mail","390 Armor","+10 Stamina","+10 Strength"})
H.hover(chest1); H.hover(chest2); H.hover(ring); print(clean(A.ExplainItem(ring)))
