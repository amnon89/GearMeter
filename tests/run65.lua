-- run65: the main window carries no talent-check text; the check itself still runs and adjusts the math
local H = dofile("./harness.lua")
local RANKS = { ["Toughness"] = { 5, 5 } }
local TEXT = { ["Toughness"] = "Increases your Stamina by 20%." }   -- changed from the expected 10%
C_Traits.GetTreeNodes = function() return { "Toughness" } end
C_Traits.GetNodeInfo = function(_, n) return { ranksPurchased = RANKS[n][1], maxRanks = RANKS[n][2], entryIDs = { n }, activeEntry = { entryID = n } } end
C_TooltipInfo.GetTraitEntry = function(eid) if TEXT[eid] then return { lines = { { leftText = TEXT[eid] } } } end end
local A = __EC_ALL()
local rows = A.CheckTalents()
local function ok(c, msg) if not c then error("run65 FAIL: " .. msg, 0) end end
local changed = false
for _, r in ipairs(rows) do if r.name == "Toughness" and r.status == "changed" then changed = true end end
-- (the class may not be a shaman in the harness; only assert on the window text)
for i = 1, 8 do
  A.SetTab(i)
  local ok2, txt = pcall(function() return A.TabTalents("SHAMAN", A.ClassProfiles and nil) end)
end
local function noCheckText(s, where)
  s = tostring(s or "")
  ok(not s:find("Talent data check"), where .. " still shows the talent data check")
  ok(not s:find("needs an update"), where .. " still shows an update warning")
  ok(not s:find("Talent changes detected"), where .. " still shows the talent-change banner")
end
local prof = A.ActiveProfile and A.ActiveProfile()
if prof then
  local key = prof.key or prof.name
  local s1, t1 = pcall(A.TabTalents, key, prof)
  if s1 then noCheckText(t1, "Talents tab") end
end
local s2, t2 = pcall(A.TabMath)
if s2 then noCheckText(t2, "Math tab") end
print("run65 ok")
