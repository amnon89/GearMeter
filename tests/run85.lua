-- Measurements tab (was Combat): trimmed to the kept sections, a swing count on your own
-- hits, and your own hits counted only solo. Reported bug: in a dungeon the crit rate on
-- your target included everyone else's crits, because UNIT_COMBAT on "target" doesn't say
-- whose hit it was.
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
local now = 0; GetTime = function() return now end
local inInst, grouped, pet = false, false, false
IsInInstance = function() if inInst then return true, "party" end return false, "none" end
IsInGroup = function() return grouped end
GetNumGroupMembers = function() return grouped and 5 or 0 end
UnitGUID = function() return "P" end
UnitExists = function(u) if u == "pet" then return pet end return true end
UnitPower = function() return 300 end; UnitPowerMax = function() return 1000 end
issecretvalue = function() return false end
C_UnitAuras = { GetAuraDataBySpellName = function() return nil end }
UnitBuff = function() return nil end
H.set("SHAMAN","Dwarf",40,300,100)
local A = __EC_ALL(); A.Cal.Hook()
local ev = scripts.OnEvent
assert(ev, "no event handler registered")

local function tab()
  local key, prof = A.ActiveProfile()
  return (A.Cal.Tab(key, prof, A.GetChar(prof)):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))
end
local function hit(action, desc) ev(nil, "UNIT_COMBAT", "target", action, desc or "", 100) end
local function out() local s = A.Cal.Store(false); return s and s.out or {} end

-- one fight so there is combat time to show
ev(nil, "PLAYER_REGEN_DISABLED")
for _ = 1, 40 do now = now + 0.5; scripts.OnUpdate(nil, 0.5) end
for _ = 1, 10 do ev(nil, "UNIT_COMBAT", "player", "WOUND", "", 20) end
ev(nil, "PLAYER_REGEN_ENABLED")

-- old counts (before the solo rule) may hold other players' hits: never shown, dropped
local s = A.Cal.Store(true)
s.out = { hit = 50, crit = 50 }
assert(not tab():find("crit=50.0%", 1, true), "pre-fix own-hit counts must not be shown")

-- Bug: in a dungeon a party member's crits land on your target
inInst = true
for _ = 1, 20 do hit("WOUND", "CRITICAL") end
inInst = false
-- grouped in the open world: same problem
grouped = true
for _ = 1, 20 do hit("WOUND", "CRITICAL") end
grouped = false
-- a pet's hits land on your target too
pet = true
for _ = 1, 20 do hit("WOUND", "CRITICAL") end
pet = false
-- a Searing Totem's bolts land on your target too
GetTotemInfo = function(slot) if slot == 1 then return true, "Searing Totem" end return false end
for _ = 1, 20 do hit("WOUND", "CRITICAL") end
GetTotemInfo = function() return false end
assert(out().crit == 50, "crits in a dungeon, in a group or with a pet out must not count as yours, crit=" .. tostring(out().crit))

-- solo: 8 hits, 2 crits, 1 dodged, 1 missed = 10 swings
for _ = 1, 6 do hit("WOUND") end
for _ = 1, 2 do hit("WOUND", "CRITICAL") end
hit("DODGE"); hit("MISS")
local o = out()
assert(o.hit == 6 and o.crit == 2 and o.dodged == 1 and o.missed == 1,
  string.format("solo counts wrong: hit=%s crit=%s dodged=%s missed=%s", tostring(o.hit), tostring(o.crit), tostring(o.dodged), tostring(o.missed)))
assert(A.Cal.Store(false).outV == A.Cal.OUT_V, "store not marked as counted under the solo rule")

local t = tab()
-- swing count comes first, before the outcomes
local chips = t:match("@@chips~(swings=[^\n]*)")
assert(chips, "no swing count on the own-hits line:\n" .. t)
assert(chips:find("^swings=10;crit=25.0%%;"), "swing count must lead the outcomes: " .. chips)
assert(chips:find("missed/dodged/parried=2", 1, true), "avoided count wrong: " .. chips)

-- kept sections
assert(t:find("Measurements (", 1, true), "heading should say Measurements")
assert(t:find("What actually hit you", 1, true), "missing: What actually hit you")
assert(t:find("Your own hits", 1, true), "missing: Your own hits")
assert(t:find("Measurements applied:", 1, true), "missing: item scores adjusted line")
assert(t:find("Combat time=", 1, true) and t:find("Fights=", 1, true) and t:find("Avg fight=", 1, true), "missing: combat time / fights / time per fight")
assert(t:find("Confidence:", 1, true), "missing: Confidence")
assert(t:find("Not measurable in WoW Forever", 1, true), "missing: Not measurable disclaimer")
-- removed sections
for _, gone in ipairs({ "Where your damage", "Top damage sources", "Procs and weapon imbues", "Buff uptime",
  "Healing you did", "@@bar~Time under 20%", "Damage meter:", "Average fight:", "Flurry and Lightning Bolt",
  "Damage is read from the game's own damage meter" }) do
  assert(not t:find(gone, 1, true), "should be removed from the tab: " .. gone)
end
assert(#A.Errs() == 0, "errors: " .. tostring(A.Errs()[1]))
print("run85 ok")
