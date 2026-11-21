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
AuraUtil = { FindAuraByName = function(n) return n == "Flurry" and n or nil end }
H.set("SHAMAN","Dwarf",30,300,100)
local A = __EC_ALL(); A.Cal.Hook()
assert(not registered.COMBAT_LOG_EVENT_UNFILTERED, "combat log registered!")
for i = 1, 3 do scripts.OnEvent(nil, "PLAYER_REGEN_DISABLED"); for k = 1, 40 do now = now + 0.5; scripts.OnUpdate(nil, 0.5) end; scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED") end
local key, prof = A.ActiveProfile()
print((A.Cal.Tab(key, prof, A.GetChar(prof)):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")))
print("errors", #A.Errs())
