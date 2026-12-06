-- run81-migration: combat measurement is always on (card #101). A player upgrading from a version
-- where they unticked "Record combat measurements" has calOn=false saved; recording must
-- still happen, the Settings checkbox must be gone, and /gm log off must not stop it.
GearMeterDB = { calOn = false }
UpgradeScoutDB = { bags = false }  -- leftover pre-0.29 table: InitDB must neither read nor clear it
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local function ok(c, msg) if not c then error("run81 FAIL: " .. msg, 0) end end
ok(GearMeterDB.calOn == nil, "a saved calOn=false survived load: " .. tostring(GearMeterDB.calOn))
ok(type(UpgradeScoutDB) == "table" and UpgradeScoutDB.bags == false, "InitDB touched UpgradeScoutDB")
ok(GearMeterDB.bags == true, "InitDB adopted UpgradeScoutDB settings")

-- Settings (Overview tab): no "Record combat measurements" checkbox
UI.slash("")
A.SetTab(1); A.RefreshWindow()
ok(_G.GearMeterOptEnabled, "Settings tab did not build (no GearMeterOptEnabled)")
ok(_G.GearMeterOptCalOn == nil, "Settings tab still has GearMeterOptCalOn")
ok(not UI.text():find("Record combat measurements", 1, true), "Settings tab still shows 'Record combat measurements'")

-- a fight is recorded, even after /gm log off
local scripts, timers = {}, {}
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
CreateFrame = function() return Proxy() end
C_Timer = { After = function(_, fn) timers[#timers+1] = fn end }
local function runTimers() local t = timers; timers = {}; for _, fn in ipairs(t) do fn() end end
local now = 0; GetTime = function() return now end
IsInInstance = function() return false, "none" end
UnitGUID = function() return "P" end; UnitExists = function() return true end
UnitPower = function() return 500 end; UnitPowerMax = function() return 1000 end
local NAMES = { [1]="Auto Attack", [3]="Earth Shock" }
C_Spell.GetSpellName = function(id) return NAMES[id] end
C_Spell.GetSpellInfo = function(n) if n == "Earth Shock" then return {name=n, spellID=3} end end
IsPlayerSpell = function() return true end
local totals = { ["1/"]=5000 }
C_DamageMeter = {
  IsDamageMeterAvailable = function() return true end,
  GetCombatSessionSourceFromType = function()
    local spells = {}
    for k, v in pairs(totals) do local id = k:match("^(%d+)/"); spells[#spells+1] = { spellID = tonumber(id), totalAmount = v } end
    return { combatSpells = spells, totalAmount = 0 }
  end }
A.Cal.frame = nil; A.Cal.Hook(); runTimers()
GearMeterDB.calOn = false          -- even if something sets the old flag again
A.HandleSlash("log off")           -- no longer a subcommand: must not stop recording
local function fight(add)
  scripts.OnEvent(nil, "PLAYER_REGEN_DISABLED")
  for _ = 1, 60 do now = now + 0.5; scripts.OnUpdate(nil, 0.5) end
  for k, v in pairs(add) do totals[k] = (totals[k] or 0) + v end
  scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED")
  runTimers()
end
fight({ ["1/"]=1000, ["3/"]=450 })
fight({ ["1/"]=1000, ["3/"]=450 })
local s = A.Cal.Store(false)
ok(s and s.src, "no combat measurements were stored")
local es = s.src["Earth Shock"]
ok(es and es.d == 900, "Earth Shock damage not recorded: " .. tostring(es and es.d))
ok(#A.Errs() == 0, "errors: " .. table.concat(A.Errs(), "; "))
print("run81 OK")
