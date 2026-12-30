-- run298: Measurements shows no "biggest hit 0" / "biggest crit 0" / "blocked 0" boxes.
local H = dofile("./harness.lua")
H.uiMock()
local A = __EC_ALL()
H.set("SHAMAN", "Dwarf", 60, 192, 100)
local key, prof = A.ActiveProfile()
GearMeterDB.contexts = nil
local s = A.Cal.Store(true)
s.outV, s.out = A.Cal.OUT_V, { hit = 2, crit = 1 }
A.Cal.AvoidFrom = function() return { swings = 10, perFight = 5, dodge = 1, dodgePct = 10, parry = 0, parryPct = 0, block = 0, miss = 0, hit = 9, avoidPct = 10 } end
local function chips(word)
  local text = A.Cal.Tab(key, prof, A.GetChar(prof))
  for l in text:gmatch("[^\n]+") do if l:find(word, 1, true) then return l end end
  error("run298 FAIL: no '" .. word .. "' row:\n" .. text, 0)
end
local function ok(c, msg) if not c then error("run298 FAIL: " .. msg, 0) end end
ok(not chips("swings="):find("biggest", 1, true), "no amounts, but: " .. chips("swings="))
ok(chips("dodged="):find(";blocked=0;", 1, true), "a shaman keeps the blocked box: " .. chips("dodged="))
H.set("MAGE", "Human", 60, 0, 100)
ok(not chips("dodged="):find("blocked", 1, true), "a mage with nothing blocked: " .. chips("dodged="))
H.set("SHAMAN", "Dwarf", 60, 192, 100)
s.out.max = 123
ok(chips("swings="):find("biggest hit=123;avoided", 1, true), "biggest hit missing: " .. chips("swings="))
A.Cal.AvoidFrom = function() return { swings = 10, perFight = 5, dodge = 1, dodgePct = 10, parry = 0, parryPct = 0, block = 2, miss = 0, hit = 7, avoidPct = 10 } end
ok(chips("dodged="):find(";blocked=2;they missed", 1, true), "blocked missing: " .. chips("dodged="))
print("run298 ok")
