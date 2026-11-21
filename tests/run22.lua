local scripts, registered, timers = {}, {}, {}
local function Proxy()
  local o = {}
  return setmetatable(o, {__index=function(t,k)
    if k=="SetScript" then return function(self, ev, fn) scripts[ev]=fn end end
    if k=="RegisterEvent" then return function(self, e) registered[e]=true end end
    if k:match("^Get") then return function() return 12 end end
    if k:match("^Is") then return function() return false end end
    if k:match("^Create") then return function() return Proxy() end end
    return function() return t end
  end})
end
local H = dofile("./harness.lua")
CreateFrame = function() return Proxy() end
C_Timer = { After = function(_, fn) timers[#timers+1] = fn end }
local function runTimers() local t = timers; timers = {}; for _, fn in ipairs(t) do fn() end end
local now = 0; GetTime = function() return now end
IsInInstance = function() return false, "none" end
UnitGUID = function() return "P" end; UnitExists = function() return true end
UnitName = function(u) return u == "pet" and "Fang" or "Me" end
UnitPower = function() return 500 end; UnitPowerMax = function() return 1000 end
AuraUtil = { FindAuraByName = function(n) return n == "Flurry" and n or nil end }
local NAMES = { [1]="Auto Attack", [2]="Stormstrike", [3]="Earth Shock", [4]="Firebolt", [5]="Attack", [6]="Windfury Attack", [7]="Mystery Zap", [8]="Claw" }
local known = { Stormstrike=true, ["Earth Shock"]=true }
local SECRET = {}
issecretvalue = function(v) return v == SECRET end
local totals, hidden = {}, false
emptyOnce = false
C_DamageMeter = {
  IsDamageMeterAvailable = function() return true end,
  GetCombatSessionSourceFromType = function(st, mt, guid)
    assert(st == 0 and mt == 0 and guid == "P")
    if hidden then return SECRET end
    if emptyOnce then emptyOnce = false; return { combatSpells = {} } end
    local spells = {}
    for k, v in pairs(totals) do local id, cn = k:match("^(%d+)/(.*)$"); spells[#spells+1] = { spellID = tonumber(id), totalAmount = v, creatureName = cn } end
    return { combatSpells = spells, totalAmount = 0 }
  end }
H.set("SHAMAN","Dwarf",30,300,100)
C_Spell.GetSpellName = function(id) return NAMES[id] end
C_Spell.GetSpellInfo = function(n) if known[n] then return {name=n, spellID=1} end end
IsPlayerSpell = function() return true end
local A = __EC_ALL()
totals = { ["1/"]=5000, ["3/"]=900 }   -- damage from before login: must not be counted
A.Cal.Hook(); runTimers()
assert(not registered.COMBAT_LOG_EVENT_UNFILTERED)
local function fight(add, stillHidden)
  scripts.OnEvent(nil, "PLAYER_REGEN_DISABLED"); hidden = true
  for k = 1, 60 do now = now + 0.5; scripts.OnUpdate(nil, 0.5) end
  for k, v in pairs(add) do totals[k] = (totals[k] or 0) + v end
  scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED")
  if stillHidden then runTimers(); hidden = false; runTimers() else hidden = false; runTimers() end
end
for i = 1, 10 do if i == 6 then emptyOnce = true end fight({ ["1/"]=1000, ["2/"]=400, ["3/"]=450, ["4/"]=80, ["5/Searing Totem"]=60, ["6/"]=300, ["7/"]=30 }, i == 3) end
-- meter reset by the user, then another fight
totals = {}; fight({ ["1/"]=1000, ["2/"]=400 })
local key, prof = A.ActiveProfile()
local s = A.Cal.Store(false)
print("white total", s.src["Melee (white hits)"].d, "(expect 10000: fight 6 read was empty, caught up at fight 7; reset fight +1000 = 11000)", "ES", s.src["Earth Shock"].d, "(expect 4500)")
print((A.Cal.Tab(key, prof, A.GetChar(prof)):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")))
-- hunter with pet
H.set("HUNTER","Orc",25,200,100); totals = {}; A.Cal.state.snap = {}
fight({ ["1/"]=100, ["8/Fang"]=600, ["5/Fang"]=900 })
key, prof = A.ActiveProfile(); s = A.Cal.Store(false)
for n, e in pairs(s.src) do print(n, e.d, e.kind, e.school) end
print("errors", #A.Errs()); for _, e in ipairs(A.Errs()) do print(e) end
