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
-- WoW Forever client: AuraUtil throws, C_UnitAuras works, buffs may be hidden in combat
AuraUtil = { FindAuraByName = function() error("GetAuraDataBySpellName missing") end }
local flurryUp, secret = false, false
C_UnitAuras = { GetAuraDataBySpellName = function(unit, name, filter)
  if name == "Flurry" and flurryUp and not secret then return { name = name } end
  return nil
end }
UnitBuff = function(unit, i)
  if i == 1 and flurryUp and not secret then return "Flurry" end
  return nil
end
C_Secrets = { ShouldSpellAuraBeSecret = function(n) if n == "Flurry" then return secret end return false end }
H.set("SHAMAN","Dwarf",40,300,100)
local A = __EC_ALL(); A.Cal.Hook()

local function fights(n, ticks, toggle)
  for i = 1, n do
    scripts.OnEvent(nil, "PLAYER_REGEN_DISABLED")
    for k = 1, ticks do
      now = now + 0.5
      if toggle then flurryUp = not flurryUp end
      scripts.OnUpdate(nil, 0.5)
    end
    scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED")
  end
end
local function tab()
  local key, prof = A.ActiveProfile()
  assert(key == "enhancement", "active profile should be enhancement, got " .. tostring(key))
  return (A.Cal.Tab(key, prof, A.GetChar(prof)):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))
end

-- The Measurements tab no longer shows Flurry (issue: trimmed tab); uptime is still
-- recorded because the weights read it. Checked on the stored numbers.
local function flurry()
  local st = A.Cal.Store(false)
  local n = st.buffN and st.buffN.Flurry or 0
  return n, st.buffs.Flurry
end
-- Scenario 1: readable, up half the ticks
secret = false
fights(4, 60, true)
local n, b = flurry()
assert(n > 0, "criterion 1: no Flurry samples recorded")
assert(type(b) == "number" and b > 0, "criterion 1: stored buffs.Flurry should be a number > 0, got " .. tostring(b))
local f = b / n
assert(f > 0.4 and f < 0.6, "criterion 2: Flurry uptime " .. f .. " expected about 0.5")
assert(not tab():find("Flurry", 1, true), "Measurements tab should not show Flurry any more")
assert(#A.Errs() == 0, "criterion 4: errors after scenario 1: " .. tostring(A.Errs()[1]))

-- Scenario 3: hidden in combat, never visible: no samples, never a false 0%
A.Cal.Reset()
secret, flurryUp = true, false
fights(4, 60, false)
n, b = flurry()
assert(n == 0, "criterion 3: hidden Flurry must not be sampled as down, got " .. n .. " samples")
assert(b == nil, "criterion 3: buffs.Flurry should stay nil, got " .. tostring(b))
assert(#A.Errs() == 0, "criterion 4: errors after scenario 3: " .. tostring(A.Errs()[1]))
print("run70 ok")
