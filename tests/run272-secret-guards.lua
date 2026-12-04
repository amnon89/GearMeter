-- Every live stat read that goes through pcall and is then compared must check issecretvalue
-- (or go through the clean()/num() helpers that do): in combat the client hands back secret
-- numbers and a bare `v > 0` throws ("attempt to compare local 'v' (a secret number value)").
-- Player report: GearMeter.lua:767, UnitAttackSpeed in the Improved Stormstrike branch.
local f = assert(io.open("../GearMeter.lua", "r"))
local lines = {}
for l in f:lines() do lines[#lines + 1] = l end
f:close()
local bad = {}
for i, l in ipairs(lines) do
  if l:find("pcall%(Unit%u") or l:find("pcall%(Get%u%a*Chance") or l:find("pcall%(GetSpellBonus") then
    local nxt = (lines[i + 1] or "") .. (lines[i + 2] or "")
    if not (nxt:find("issecretvalue") or nxt:find("num%(") or nxt:find("clean%(")
      or l:find("UnitExists") or l:find("UnitCreatureFamily") or l:find("UnitClass") or l:find("UnitRace")
      or l:find("UnitName") or l:find("UnitLevel") or l:find("UnitGUID")) then
      bad[#bad + 1] = i .. ": " .. l:gsub("^%s+", "")
    end
  end
end
-- Player report: GearMeter.lua:9062, GetTotemInfo's `have` is a secret boolean in combat and
-- `if have` throws ("attempt to perform boolean test on local 'have'").
for i, l in ipairs(lines) do
  if l:find("pcall%(GetTotemInfo") and not (lines[i + 1] .. (lines[i + 2] or "")):find("not secret%(have%)") then
    bad[#bad + 1] = i .. ": " .. l:gsub("^%s+", "") .. "  (test secret(have) before `have`)"
  end
end
if #bad > 0 then
  error("run272 FAIL: unguarded live reads (secret in combat):\n  " .. table.concat(bad, "\n  "))
end
print("run272 OK")
