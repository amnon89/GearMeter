tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
function GetCritChance() return 12 end
GetSpellCritChance = function() return 12 end
function UnitHealthMax() return 2000 end
-- Headbasher reconstructed from the Enhancement breakdown in the screenshot
local head = item(910,"INVTYPE_2HWEAPON","Two-Handed Maces",{"Two-Hand","(23.7 damage per second)",
  "+9 Strength","+10 Intellect","+5 Stamina"})
local rod  = item(911,"INVTYPE_2HWEAPON","Staves",{"Two-Hand","(12.5 damage per second)","+4 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 18.",
  "Equip: Increases damage done by Frost spells and effects by up to 10."})
E[16] = head
print("--- what the parser read from the Icicle Rod")
local st = A.ParseItem(rod)
for _, k in ipairs({"sp","sp_Frost","int","sta","wdps","str"}) do
  if st[k] then print(string.format("    %-10s %s", k, tostring(st[k]))) end
end
for k, v in pairs(st) do if k:match("^sp_") and k ~= "sp_Frost" then print("    UNEXPECTED KEY:", k, v) end end
for _, v in pairs({40, 60}) do
  H.set("SHAMAN","Dwarf", v, 600, 30)
  local c = A.GetChar(A.PROFILES.elemental); local w, D = A.Weights("elemental", A.PROFILES.elemental, c)
  local r = A.CompareItem(rod, "elemental")
  print(string.format("--- level %d: spell power %d, damage base D=%.0f (1%% = %.1f score)", v, c.sp, D, D/100))
  print(string.format("    +18 spell damage  = %+.1f score  = %+.1f%%", 18 * (w.sp or 0), 18 * (w.sp or 0) / (D/100)))
  print(string.format("    +10 Frost only    = %+.1f score  = %+.1f%%", 10 * (w.sp_Frost or 0), 10 * (w.sp_Frost or 0) / (D/100)))
  print(string.format("    -11.2 weapon DPS  = %+.1f score  (weapon damage is worth %s to a caster)", -11.2 * (w.wdps or 0), (w.wdps or 0) == 0 and "nothing" or "something"))
  print(string.format("    -6 Intellect      = %+.1f score", -6 * (w.int or 0)))
  print(string.format("    -5 Stamina        = %+.1f score", -5 * (w.sta or 0)))
  print(string.format("    addon total: %+.1f%%", r and r.pct or 0))
end
print("errors", #A.Errs())
