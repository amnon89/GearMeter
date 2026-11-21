local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
C_Spell.GetSpellInfo = function(n) return {name=n, spellID=1} end
GetSpellInfo = function(n) return n end
IsPlayerSpell = function() return true end
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
A.HandleSlash("mana low")
local CRIT = 20
function GetCritChance() return CRIT end
local function run(label, cls, race, ap, sp, crit, tal, gear, ref, refKey, rows)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(tal) do T[k] = v end
  for k in pairs(E) do E[k] = nil end
  gear()
  CRIT = crit
  H.set(cls, race, 60, ap, sp)
  A.Invalidate(); A.ResetTalents()
  local key, prof = A.ActiveProfile(); local c = A.GetChar(prof); local w, D = A.Weights(key, prof, c)
  local hc, ec = A.Caps(key, prof)
  print(string.format("=== %s -> %s  D=%.0f  caps %s/%s  hitNow %.1f", label, tostring(key), D, hc, ec, c.hitNow))
  local base = w[refKey]
  for _, r in ipairs(rows) do
    local k, sim, mul = r[1], r[2], r[3] or 1
    print(string.format("  %-10s ours %6.2f   sim %6.2f", r[4] or k, (w[k] or 0) * mul / base, sim))
  end
end
local n = 100
local function wep(slot, loc, sub, dps) n = n + 1; E[slot] = item(n, loc, sub, {"x","100 - 200 Damage Speed 2.60","("..dps.." damage per second)"}) end
run("Fire Mage", "MAGE", "Gnome", 0, 720, 24, {Ignite=5,["Critical Mass"]=3,["Heating Up"]=1,["Master of Elements"]=3,Precision=3,["Arcane Blast"]=1,["Fire Power"]=3,Incineration=5,Accelerant=5,Pyroblast=1,["Improved Scorch"]=3,Combustion=1,["Blast Wave"]=1,["Arcane Subtlety"]=2,["Arcane Concentration"]=5,["Improved Fire Blast"]=2,["Burning Soul"]=3},
  function() wep(16,"INVTYPE_2HWEAPON","Staves","50.0") end, nil, "sp",
  {{"hitp",14.0},{"critp",11.0},{"haster",8.0,10,"haste 1%"},{"int",0.38},{"sp_Fire",0.92},{"pierce",2.16},{"mp5",0.25},{"spi",0.11}})
run("Elemental", "SHAMAN", "Troll", 0, 700, 20, {["Elemental Fury"]=5,["Call of Thunder"]=5,["Lightning Mastery"]=5,Concussion=5,Convection=5,["Elemental Focus"]=1,["Lightning Overload"]=5,["Tidal Focus"]=3,["Ancestral Knowledge"]=5},
  function() wep(16,"INVTYPE_WEAPONMAINHAND","One-Handed Maces","40.0") end, nil, "sp",
  {{"hitp",13.2},{"haster",9.6,10,"haste 1%"},{"critp",9.7},{"int",0.19},{"sp_Nature",0.88}})
run("Enhancement", "SHAMAN", "Orc", 1900, 250, 25, {["Mental Dexterity"]=3,["Ancestral Knowledge"]=5,["Mental Quickness"]=2,Flurry=5,["Elemental Devastation"]=3,["Maelstrom Weapon"]=5,Stormstrike=1,["Thundering Strikes"]=5,["Spirit Weapons"]=1,["Elemental Weapons"]=3,Convection=5,Concussion=5,["Elemental Focus"]=1},
  function() wep(16,"INVTYPE_2HWEAPON","Two-Handed Axes","62.0") end, nil, "ap",
  {{"expp",40.6},{"str",2.2},{"haster",21.5,10,"haste 1%"},{"hitp",61.4,1,"hit<8 (exp+spell)"},{"int",1.96},{"critp",37.2},{"agi",1.43},{"sp",1.37},{"sp_Nature",0.63}})
run("Affliction", "WARLOCK", "Human", 0, 700, 15, {Pandemic=3,Suppression=5,["Shadow Mastery"]=1,["Improved Corruption"]=5,Malevolence=5,Nightfall=2,["Siphon Life"]=1,Wrack=1,["Soul Siphon"]=2,["Improved Life Tap"]=2,["Amplify Curse"]=1,["Fel Concentration"]=5},
  function() wep(16,"INVTYPE_2HWEAPON","Staves","50.0") end, nil, "sp",
  {{"critp",9.7},{"hitp",5.2},{"haster",2.2,10,"haste 1%"},{"int",0.17},{"sp_Shadow",1.0},{"pierce",2.59}})
run("Destruction SB", "WARLOCK", "Human", 0, 700, 22, {Ruin=5,["Improved Shadow Bolt"]=5,Bane=5,Cataclysm=5,Shadowburn=1,Intensity=2,Conflagrate=1,["Shadow and Flame"]=5,Pyroclasm=2, ["Improved Life Tap"]=2},
  function() wep(16,"INVTYPE_2HWEAPON","Staves","50.0") end, nil, "sp",
  {{"hitp",11.4},{"critp",11.8},{"haster",7.9,10,"haste 1%"},{"int",0.50},{"sp_Shadow",0.77},{"sp_Fire",0.21},{"pierce",2.52}})
run("Feral", "DRUID", "Tauren", 2000, 0, 30, {["Natural Instinct"]=2,["Heart of the Wild"]=5,Ferocity=5,["Sharpened Claws"]=3,["Predatory Strikes"]=3,["Savage Fury"]=2,["Leader of the Pack"]=1,["Blood Frenzy"]=2,["Shredding Attacks"]=2,["Feral Instinct"]=5,["Thick Hide"]=2},
  function() wep(16,"INVTYPE_2HWEAPON","Staves","45.0") end, nil, "agi",
  {{"str",0.89},{"critp",10.9},{"hitp",6.9},{"expp",6.7},{"haster",5.5,10,"haste 1%"},{"ap",0.36}})
run("Combat", "ROGUE", "Human", 1700, 0, 30, {["Dual Wield Specialization"]=2,Lethality=2,Precision=3,["Weapon Expertise"]=2,["Blade Flurry"]=1,["Adrenaline Rush"]=1,Aggression=3,["Improved Sinister Strike"]=2,["Lightning Reflexes"]=5,Malice=5,Ruthlessness=3,["Improved Eviscerate"]=3,["Relentless Strikes"]=1,Murder=2,["Sword Specialization"]=5,["Improved Slice and Dice"]=3},
  function() wep(16,"INVTYPE_WEAPON","One-Handed Maces","55.0"); wep(17,"INVTYPE_WEAPON","One-Handed Maces","55.0") end, nil, "ap",
  {{"expp",28.0},{"hitp",22.8},{"agi",1.81},{"haster",16.0,10,"haste 1%"},{"critp",18.8},{"str",1.10}})
print("errors", #A.Errs()); for _, e in ipairs(A.Errs()) do print(e) end
