local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
for k,v in pairs({["Shield Slam"]=1,["Improved Revenge"]=3,["Impale"]=2,["Anticipation"]=5,["Defiance"]=3,["Bastion"]=5,["Cruelty"]=5,["Shield Specialization"]=5,["Deflection"]=5}) do T[k]=v end
C_Spell.GetSpellInfo = function(n) return {name=n, spellID=1} end
GetSpellInfo = function(n) return n end
IsPlayerSpell = function() return true end
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
local function clean(x) return (x:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
for _, cfg in ipairs({ {25, 350, 20, 1300, 1500, 6, 6, 60, 0}, {60, 1400, 60, 6500, 8000, 12, 14, 150, 425} }) do
  H.set("WARRIOR","Dwarf",cfg[1],cfg[2],cfg[3])
  function UnitHealthMax() return cfg[4] end
  function UnitArmor() return cfg[5], cfg[5] end
  function GetDodgeChance() return cfg[6] end
  function GetParryChance() return cfg[7] end
  function GetBlockChance() return 20 end
  function GetShieldBlock() return cfg[8] end
  if cfg[9] > 0 then function UnitDefense() return cfg[9], 0 end else UnitDefense = nil end
  E[16] = item(1, "INVTYPE_WEAPON", "One-Handed Swords", {"One-Hand","80 - 150 Damage Speed 2.00","("..cfg[3]..".0 damage per second)"})
  E[17] = item(2, "INVTYPE_SHIELD", "Shields", {"Shield","2000 Armor","40 Block","+10 Stamina"})
  print("=== level", cfg[1])
  local key, prof, man = A.ActiveProfile(); print(key)
  local c = A.GetChar(prof); local w, D = A.Weights(key, prof, c); local hc, ec, dc = A.Caps(key, prof)
  print("caps", hc, ec, dc, "defense", c.defense, "bv", c.blockTotal)
  local sta = w.sta
  for _, k in ipairs({"sta","str","agi","blockv","ap","critp","hitp","expp","defcap","def","armor","dodgep","parryp","blockp","wdps","haster","critr","hitr","expr","dodger"}) do
    print(string.format("  %-7s %8.3f score  = %6.2f Stamina", k, w[k] or 0, (w[k] or 0)/sta)) end
  local a = 0.5
  print(clean(A.TabCharacter(key, prof, man, c, D, hc, ec)))
end
local ring1 = item(22, "INVTYPE_FINGER", "Miscellaneous", {"Finger","+10 Stamina","+10 Defense Rating"})
local ring2 = item(24, "INVTYPE_FINGER", "Miscellaneous", {"Finger","+10 Stamina","+30 Defense Rating"})
local two = item(25, "INVTYPE_2HWEAPON", "Two-Handed Axes", {"Two-Hand","200 - 300 Damage Speed 3.50","(71.4 damage per second)"})
local plate = item(26, "INVTYPE_CHEST", "Plate", {"Chest","Plate","700 Armor","+20 Stamina","+15 Strength","+1% Hit"})
H.hover(ring1); H.hover(ring2); H.hover(two); H.hover(plate); print(clean(A.ExplainItem(ring2)))
A.HandleSlash("defcap 435"); H.hover(ring2)

print("errors:", #A.Errs()); for _, e in ipairs(A.Errs()) do print(e) end
