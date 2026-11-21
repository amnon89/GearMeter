tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I = H.items
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, lines) I[tostring(id)] = lines; I[tostring(id)].loc="INVTYPE_WEAPONMAINHAND"; I[tostring(id)].sub="Wands"; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
local cases = {
  { 920, "Increases damage done by Frost spells and effects by up to 10.",            "sp_Frost", 10 },
  { 921, "Increases damage done by magical spells and effects by up to 20.",          "sp",       20 },
  { 922, "Increases damage and healing done by magical spells and effects by up to 18.","sp",     18 },
  { 923, "Increases damage done by Shadow spells and effects by up to 15.",           "sp_Shadow",15 },
}
for _, t in ipairs(cases) do
  local l = item(t[1], {"Main Hand", "Equip: " .. t[2]})
  local st = A.ParseItem(l)
  local strays = {}
  for k in pairs(st) do if k:match("^sp_") and k ~= t[3] then strays[#strays+1] = k end end
  print(string.format("%-62s -> %-10s %-4s %s%s", t[2]:sub(1,60), t[3], tostring(st[t[3]]),
    st[t[3]] == t[4] and "ok" or "WRONG", #strays > 0 and (" stray:" .. table.concat(strays, ",")) or ""))
end
print("errors", #A.Errs())
