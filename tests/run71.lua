local scripts, registered = {}, {}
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
local now = 0; GetTime = function() return now end
IsInInstance = function() return false, "none" end
UnitGUID = function() return "P" end; UnitExists = function() return true end
UnitPower = function() return 300 end; UnitPowerMax = function() return 1000 end
issecretvalue = function() return false end
AuraUtil = { FindAuraByName = function() error("GetAuraDataBySpellName missing") end }
C_UnitAuras = { GetAuraDataBySpellName = function() return nil end }
UnitBuff = function() return nil end
C_Secrets = { ShouldSpellAuraBeSecret = function() return false end }
H.set("SHAMAN","Dwarf",40,300,100)
local NAMES = { [403]="Lightning Bolt", [529]="Lightning Bolt", [548]="Lightning Bolt", [17364]="Stormstrike" }
C_Spell.GetSpellName = function(id) return NAMES[id] end
local A = __EC_ALL(); A.Cal.Hook()

local function tab()
  local key, prof = A.ActiveProfile()
  assert(key == "enhancement", "active profile should be enhancement, got " .. tostring(key))
  return (A.Cal.Tab(key, prof, A.GetChar(prof)):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))
end
local combatSecs = 0
local function fight(ticks, lb, other)
  scripts.OnEvent(nil, "PLAYER_REGEN_DISABLED")
  for k = 1, ticks do
    now = now + 0.5; combatSecs = combatSecs + 0.5
    scripts.OnUpdate(nil, 0.5)
    if k <= lb then scripts.OnEvent(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "cg" .. k, ({403,529,548})[k % 3 + 1]) end
    if k <= other then scripts.OnEvent(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "cs" .. k, 17364) end
  end
  scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED")
end

fight(60, 6, 5)
local t = tab()
local line = t:match("[^\n]*Lightning Bolt=6 casts[^\n]*")
assert(line, "criterion 1: no 'Lightning Bolt=6 casts' line on Combat tab")
local pm = line:match("per minute=(%d+%.%d)")
assert(pm, "criterion 1: no 'per minute=X.X' on the same line: " .. line)
local expect = string.format("%.1f", 6 / (combatSecs / 60))
assert(pm == expect, "criterion 1: per minute=" .. pm .. " expected " .. expect)

fight(60, 4, 3)
t = tab()
line = t:match("[^\n]*Lightning Bolt=10 casts[^\n]*")
assert(line, "criterion 2: no 'Lightning Bolt=10 casts' line after 4 more casts")
local pm2 = line:match("per minute=(%d+%.%d)")
assert(pm2 == string.format("%.1f", 10 / (combatSecs / 60)), "criterion 2: per minute wrong: " .. line)

local found = false
for k, v in pairs(A.Cal.Store(false)) do if v == 10 then found = true end end
assert(found, "criterion 3: no numeric field equal to 10 in the saved store")
assert(tab():find("Lightning Bolt=10 casts", 1, true), "criterion 3: count did not survive a second Tab call")
assert(#A.Errs() == 0, "criterion 4: errors: " .. tostring(A.Errs()[1]))
print("run71 ok")
