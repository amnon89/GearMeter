local scripts = {}
local function Proxy()
  local o = {}
  return setmetatable(o, {__index=function(t,k)
    if k=="SetScript" then return function(self, ev, fn) scripts[ev]=fn end end
    if k:match("^Get") then return function() return 12 end end
    if k:match("^Is") then return function() return false end end
    if k:match("^Create") then return function() return Proxy() end end
    return function() return t end
  end})
end
local H = dofile("./harness.lua")
CreateFrame = function() return Proxy() end
local now = 0
GetTime = function() return now end
IsInInstance = function() return false, "none" end
UnitGUID = function(u) return u == "player" and "P" or (u == "pet" and "PET" or (u == "target" and "MOB1" or nil)) end
UnitExists = function() return true end
local mana = 800
UnitPower = function() return mana end; UnitPowerMax = function() return 1000 end
local buffs = { Flurry = true }
AuraUtil = { FindAuraByName = function(n) return buffs[n] and n or nil end }
local cur
CombatLogGetCurrentEventInfo = function() return table.unpack(cur) end
local function ev(e, src, flags, dest, ...) cur = { 0, e, false, src, "x", flags, 0, dest, "mob", 0, 0, ... }; scripts.OnEvent(nil, "COMBAT_LOG_EVENT_UNFILTERED") end
local A = __EC_ALL()
local function clean(x) return (x:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
local function run(class, race, level, known)
  H.set(class, race, level, 300, 100)
  UnitLevel = function(u) return u == "target" and level + 1 or level end
  C_Spell.GetSpellInfo = function(n) if known[n] then return {name=n, spellID=1} end end
  IsPlayerSpell = function() return true end
  A.Cal.frame = nil; A.Cal.Hook()
end
-- Enhancement: 20 fights
run("SHAMAN","Dwarf",30,{["Stormstrike"]=true,["Earth Shock"]=true,["Lightning Shield"]=true})
math.randomseed(1)
for fight = 1, 20 do
  scripts.OnEvent(nil, "PLAYER_REGEN_DISABLED")
  for i = 1, 12 do
    now = now + 2.5
    local r = math.random()
    if r < 0.05 then ev("SWING_MISSED","P",0x511,"MOB1","MISS") elseif r < 0.10 then ev("SWING_MISSED","P",0x511,"MOB1","DODGE")
    else ev("SWING_DAMAGE","P",0x511,"MOB1", 100, 0, 1, nil, nil, nil, r > 0.8, false, false) end
    if i % 4 == 0 then ev("SPELL_DAMAGE","P",0x511,"MOB1", 1, "Stormstrike", 1, 150, 0, 1, nil, nil, nil, false) end
    if i % 3 == 0 then ev("SPELL_CAST_SUCCESS","P",0x511,"MOB1", 1, "Earth Shock", 8); ev("SPELL_DAMAGE","P",0x511,"MOB1", 1, "Earth Shock", 8, 130, 0, 8, nil, nil, nil, i == 6) end
    if i % 5 == 0 then ev("SPELL_DAMAGE","P",0x511,"MOB1", 1, "Firebolt", 4, 42, 0, 4, nil, nil, nil, false) end
    if i % 6 == 0 then ev("SPELL_DAMAGE","TOTEM",0x2111,"MOB1", 1, "Searing Totem", 4, 20, 0, 4, nil, nil, nil, false) end
    ev("SWING_DAMAGE","OTHER",0x512,"MOB1", 999, 0, 1, nil, nil, nil, false)  -- someone else's: ignored
    mana = 800 - i * 50
    for k = 1, 5 do scripts.OnUpdate(nil, 0.5) end
  end
  scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED")
end
A.ToggleWindow = nil
local key, prof = A.ActiveProfile(); local c = A.GetChar(prof)
print(clean(A.Cal.Tab(key, prof, c)))
-- Hunter
run("HUNTER","Orc",25,{["Arcane Shot"]=true,["Serpent Sting"]=true})
for fight = 1, 5 do
  scripts.OnEvent(nil, "PLAYER_REGEN_DISABLED")
  for i = 1, 10 do now = now + 2
    ev("RANGE_DAMAGE","P",0x511,"MOB1", 75, "Auto Shot", 1, 80, 0, 1, nil, nil, nil, false)
    ev("SWING_DAMAGE","PET",0x1111,"MOB1", 40, 0, 1, nil, nil, nil, false, false, false)
    ev("SPELL_PERIODIC_DAMAGE","P",0x511,"MOB1", 1, "Serpent Sting", 8, 15, 0, 8, nil, nil, nil, false)
    scripts.OnUpdate(nil, 0.5) end
  scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED")
end
key, prof = A.ActiveProfile(); c = A.GetChar(prof)
print("=================== HUNTER"); print(clean(A.Cal.Tab(key, prof, c)):sub(1, 900))
-- Warlock
run("WARLOCK","Human",40,{["Corruption"]=true,["Immolate"]=true,["Shadow Bolt"]=true})
scripts.OnEvent(nil, "PLAYER_REGEN_DISABLED")
for i = 1, 40 do now = now + 2
  ev("SPELL_PERIODIC_DAMAGE","P",0x511,"MOB1", 1, "Corruption", 32, 60, 0, 32, nil, nil, nil, false)
  ev("SPELL_PERIODIC_DAMAGE","P",0x511,"MOB1", 1, "Immolate", 4, 25, 0, 4, nil, nil, nil, false)
  ev("SPELL_DAMAGE","P",0x511,"MOB1", 1, "Shadow Bolt", 32, 200, 0, 32, nil, nil, nil, false)
  ev("SPELL_DAMAGE","PET",0x1111,"MOB1", 1, "Firebolt", 4, 30, 0, 4, nil, nil, nil, false) end
scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED")
key, prof = A.ActiveProfile(); c = A.GetChar(prof)
print("=================== WARLOCK"); print(clean(A.Cal.Tab(key, prof, c)):sub(1, 1100))
A.HandleSlash("log dungeon"); A.HandleSlash("log auto"); A.HandleSlash("log off"); A.HandleSlash("log on"); A.HandleSlash("log reset")
print("errors:", #A.Errs()); for _, e in ipairs(A.Errs()) do print(e) end
