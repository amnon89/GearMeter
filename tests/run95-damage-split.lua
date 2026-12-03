-- "Where your damage really comes from" was dropped with the Combat tab trim (run85).
-- It is back, in the Character tab: the measured split, then what the math assumes.
local H = dofile("./harness.lua")
H.set("SHAMAN","Dwarf",40,300,100)
local A = __EC_ALL()

local function clean(s) return (s:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
local function charTab()
  local key, prof, manual = A.ActiveProfile()
  local c = A.GetChar(prof); local _, D = A.Weights(key, prof, c); local hc, ec = A.Caps(key, prof)
  return clean(A.TabCharacter(key, prof, manual, c, D, hc, ec, A.Cal.DamageSplit(key, prof, c)))
end

-- nothing measured yet: the heading stays, with a note
local t = charTab()
assert(t:find("Where your damage really comes from", 1, true), "missing heading with no data:\n" .. t)
assert(t:find("No damage measured yet", 1, true), "missing no-data note")

-- measured damage
local s = A.Cal.Store(true)
s.time = 600
s.src = {
  ["Melee (white hits)"] = { d = 5000, school = "Physical", kind = "me" },
  ["Stormstrike"] = { d = 2000, school = "Physical", kind = "me" },
  ["Earth Shock"] = { d = 2000, school = "Nature", kind = "me" },
  ["Mystery Bolt"] = { d = 1000, school = "Other", kind = "me" },
}
t = charTab()
local at = t:find("Where your damage really comes from", 1, true)
assert(at, "missing heading:\n" .. t)
assert(not t:find("Caps", 1, true), "Caps section is gone from the Character tab (#268)")
local stack = t:match("@@stack~(White hits:[^\n]*)", at)
assert(stack, "measured stack should lead with the biggest group:\n" .. t:sub(at))
assert(stack:find("White hits:0.5000", 1, true) and stack:find("Nature spells:0.2000", 1, true), "wrong shares: " .. stack)
assert(t:find("Spells and totems are 20%", 1, true), "missing spell share line")
assert(t:find("\"Other\" = sources", 1, true), "missing Other note")

-- callers that end with Caps(...) pass its third return (a number) as the 8th arg
local key, prof, manual = A.ActiveProfile()
local c = A.GetChar(prof); local _, D = A.Weights(key, prof, c)
assert(A.TabCharacter(key, prof, manual, c, D, A.Caps(key, prof)), "TabCharacter must ignore a non-table 8th arg")

-- still gone from the Measurements tab
assert(not A.Cal.Tab(key, prof, A.GetChar(prof)):find("Where your damage", 1, true), "should not be back in Measurements")
assert(#A.Errs() == 0, "errors: " .. tostring(A.Errs()[1]))
print("run95 ok")
