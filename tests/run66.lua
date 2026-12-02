-- Secret values in combat. The client hands addons "secret" numbers during combat: any
-- arithmetic or comparison on one raises, and type() still reports "number". Emulated here
-- with a sentinel whose metatable raises on every operator, plus a type() that lies the way
-- the client does. Wrapped BEFORE the harness loads so the addon's own captures see it.
local SECRET = setmetatable({}, {})
local function boom(op) return function() error("attempt to " .. op .. " a secret number value", 2) end end
local mt = getmetatable(SECRET)
for _, k in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__pow", "__unm", "__lt", "__le", "__concat", "__len" }) do
  mt[k] = boom("perform arithmetic on")
end
mt.__tostring = boom("convert")
local realType = type
type = function(v) if rawequal(v, SECRET) then return "number" end return realType(v) end
issecretvalue = function(v) return rawequal(v, SECRET) end

local H = dofile("./harness.lua")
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
CreateFrame = function() return Proxy() end
C_Timer = { After = function() end }
GetTime = function() return 1 end
IsInInstance = function() return false, "none" end
UnitGUID = function() return "P" end; UnitExists = function(u) return u ~= "pet" end -- solo, no pet: own hits are counted

H.set("SHAMAN", "Dwarf", 30, 300, 40, 150)
local secret = false
local function S(real) return function(...) if secret then return SECRET, SECRET, SECRET end return real, ... end end
-- real (out of combat) answers: ap 100+50+20, rap 80+10+5
UnitAttackPower = function() if secret then return SECRET, SECRET, SECRET end return 100, 50, 20 end
UnitRangedAttackPower = function() if secret then return SECRET, SECRET, SECRET end return 80, 10, 5 end
GetSpellBonusHealing = function() if secret then return SECRET end return 33 end
GetSpellBonusDamage = function() if secret then return SECRET end return 44 end
UnitHealthMax = function() if secret then return SECRET end return 1400 end
UnitArmor = function() if secret then return SECRET, SECRET end return 1800, 1800 end
UnitDefense = function() if secret then return SECRET, SECRET end return 60, 5 end
GetShieldBlock = function() if secret then return SECRET end return 70 end
GetDodgeChance = function() if secret then return SECRET end return 9 end
GetParryChance = function() if secret then return SECRET end return 5 end
GetBlockChance = function() if secret then return SECRET end return 6 end
GetCritChance = function() if secret then return SECRET end return 7 end
GetSpellCritChance = function() if secret then return SECRET end return 8 end
UnitHPPerStamina = function() if secret then return SECRET end return 10 end
UnitStat = function() if secret then return SECRET, SECRET, SECRET, SECRET end return 50, 50, 0, 0 end
InCombatLockdown = function() return secret end

local I, E = H.items, H.equipped
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
E[5] = item(3, "INVTYPE_CHEST", "Mail", {"Chest","Mail","250 Armor","+5 Strength","+5 Stamina"})
local chest = item(10, "INVTYPE_CHEST", "Mail", {"Chest","Mail","260 Armor","+12 Stamina","+3 Agility"})

local A = __EC_ALL()
local key, prof = A.ActiveProfile()
assert(prof, "no active profile")
local errs0 = #A.Errs()
local function newErrs(from)
  local out = {}
  for i = from + 1, #A.Errs() do out[#out + 1] = tostring(A.Errs()[i]) end
  return table.concat(out, " | ")
end

-- out of combat: read the sheet once so there is something to remember
local calm = A.GetChar(prof)
assert(calm.ap == 170, "out of combat ap should be 100+50+20, got " .. tostring(calm.ap))
assert(calm.rap == 95, "out of combat rap should be 95, got " .. tostring(calm.rap))
assert(#A.Errs() == errs0, "errors out of combat: " .. newErrs(errs0))
-- the hover path out of combat must also be clean
local hoverOk, hoverErr = pcall(H.hover, chest)
assert(hoverOk, "hover out of combat raised: " .. tostring(hoverErr))
errs0 = #A.Errs()

-- Criterion 1: in combat, every sheet API secret
local failures = {}
local function check(name, fn) local ok, e = pcall(fn); if not ok then failures[#failures + 1] = name .. ": " .. tostring(e) end end
secret = true
check("CRITERION 1", function()
  local ok, c = pcall(A.GetChar, prof)
  assert(ok, "GetChar in combat raised: " .. tostring(c))
  for _, f in ipairs({ "ap", "rap", "sp", "heal", "hp", "armor", "defense", "dodge", "parry", "block", "crit" }) do
    assert(not rawequal(c[f], SECRET), "GetChar in combat leaked a secret into c." .. f)
    assert(c[f] == calm[f], "c." .. f .. " in combat should be the out-of-combat " .. tostring(calm[f]) .. ", got " .. tostring(c[f]))
  end
  assert(c.ap == 170, "ap in combat should be the last out-of-combat 170, got " .. tostring(c.ap))
  local hok, herr = pcall(H.hover, chest)
  assert(hok, "hovering an item in combat raised: " .. tostring(herr))
  assert(#A.Errs() == errs0, "hover in combat logged errors: " .. newErrs(errs0))
end)
-- Criteria 2 and 3: your own hits on your target in combat, secret damage amount
local function fire(...) H.fire(...) end
local ev = scripts.OnEvent
if not ev then A.Cal.Hook(); ev = scripts.OnEvent end
assert(ev, "no UNIT_COMBAT handler registered")
local function swing(descriptor)
  local ok2, err = pcall(ev, nil, "UNIT_COMBAT", "target", "WOUND", descriptor, SECRET)
  assert(ok2, "CRITERION 3: the swing handler raised: " .. tostring(err))
end
A.Cal.TraceSet(true)
local s = A.Cal.Store(true)
local hit0, crit0 = (s.out and s.out.hit) or 0, (s.out and s.out.crit) or 0
local max0, maxCrit0 = s.out and s.out.max, s.out and s.out.maxCrit
errs0 = #A.Errs()
check("CRITERION 2/3", function()
swing("")
swing("CRITICAL")
assert(#A.Errs() == errs0, "CRITERION 2: avoidance logged errors: " .. newErrs(errs0))
s = A.Cal.Store(false)
assert(s.out and s.out.hit == hit0 + 1, "CRITERION 2: the plain hit should still be counted (hit " .. tostring(s.out and s.out.hit) .. ", wanted " .. (hit0 + 1) .. ")")
assert(s.out.crit == crit0 + 1, "CRITERION 2: the crit should still be counted (crit " .. tostring(s.out.crit) .. ", wanted " .. (crit0 + 1) .. ")")
assert(s.out.max == max0, "CRITERION 2: biggest hit must be left alone, was " .. tostring(max0) .. ", now " .. tostring(s.out.max))
assert(s.out.maxCrit == maxCrit0, "CRITERION 2: biggest crit must be left alone")
local dok, lines = pcall(A.Cal.TraceDump)
assert(dok, "CRITERION 3: TraceDump raised: " .. tostring(lines))
assert(realType(lines) == "table" and #lines > 0, "CRITERION 3: TraceDump returned no lines")
assert(#A.Errs() == errs0, "CRITERION 3: trace logged errors: " .. newErrs(errs0))
end)
A.Cal.TraceSet(false)

errs0 = #A.Errs()
-- Criterion 4: out of combat nothing changes
secret = false
local before = s.out.max
assert(pcall(ev, nil, "UNIT_COMBAT", "target", "WOUND", "", 500))
s = A.Cal.Store(false)
assert(s.out.max == 500, "CRITERION 4: a normal 500 hit should set out.max to 500, got " .. tostring(s.out.max))
assert(pcall(ev, nil, "UNIT_COMBAT", "target", "WOUND", "CRITICAL", 900))
s = A.Cal.Store(false)
assert(s.out.maxCrit == 900, "CRITERION 4: a 900 crit should set out.maxCrit to 900, got " .. tostring(s.out.maxCrit))
assert(A.GetChar(prof).ap == 170, "CRITERION 4: out of combat ap should read live (170)")
assert(#failures == 0, table.concat(failures, "\n"))
print("run66: secret values in combat - all criteria met")
