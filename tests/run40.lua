tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
-- keys include the suffix so base and suffixed versions parse differently
local function item(key, loc, sub, lines) I[key] = lines; I[key].loc=loc; I[key].sub=sub end
local A = __EC_ALL()
GetSpellBonusHealing = function() return 150 end
function GetCritChance() return 10 end
function UnitHealthMax() return 2500 end
-- the screenshot: a random-suffix staff, worn, and part of the Healing set
item("900",    "INVTYPE_2HWEAPON","Staves",{"Two-Hand","(13.6 damage per second)"})                        -- base
I["900s_unused"] = nil; item("900s",   "INVTYPE_2HWEAPON","Staves",{"Two-Hand","(13.6 damage per second)","+8 Stamina","+5 Spirit",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20."})                   -- of the Channeler
item("901",    "INVTYPE_2HWEAPON","Staves",{"Two-Hand","(12.5 damage per second)","+4 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 18."})                   -- Icicle Rod
local baseLink  = "|Hitem:900:0|h[Dwarven Magestaff]|h"
local suffLink  = "|Hitem:900:0:0:0:0:0:1133|h[Dwarven Magestaff of the Channeler]|h"
local cand      = "|Hitem:901:0|h[Icicle Rod]|h"
I["900::0:0:0:0:1133"] = I["900s"]   -- the no-enchant item string of the suffixed link
E[16] = suffLink                       -- you are WEARING the suffixed staff
local SETS = { [1] = { name = "Healing", items = { [16] = 900 } } }
C_EquipmentSet = { GetEquipmentSetIDs=function() return {1} end,
  GetEquipmentSetInfo=function(id) return SETS[id].name end, GetItemIDs=function(id) return SETS[id].items end }
GetItemInfo = function(id) if id == 900 then return nil, baseLink end end
for k,v in pairs({["Mental Quickness"]=2}) do T[k]=v end
H.set("SHAMAN","Dwarf",40,500,120)
A.HandleSlash("profile healing")
local g = A.Sets.Gear(1)
local got = g and g[16] or "(none)"
print("set weapon resolved to:", got:match("%[(.-)%]") or got)
print("keeps the suffix?", got == suffLink and "yes" or "NO - base item, suffix lost")
local r = A.CompareItem(cand, "healing")
print(string.format("Icicle Rod for Healing: %s%.1f%% (vs %s)",
  r and r.pct and r.pct >= 0 and "+" or "", r and r.pct or 0,
  r and r.wornLink and (r.wornLink:match("%[(.-)%]") or "?") or "nothing"))
print("verdict:", r and r.best and (r.pct > 0 and "UPGRADE" or "downgrade") or "not usable")
print("errors", #A.Errs())
-- what the old code produced: the set slot resolved from the bare item ID, suffix lost
E[16] = baseLink
if A.Invalidate then A.Invalidate() end
GetItemInfo = function(id) if id == 900 then return nil, baseLink end end
C_EquipmentSet.GetItemLocations = nil          -- force the old ID-only path
local rOld = A.CompareItem(cand, "healing")
print(string.format("suffix lost (the bug): %s%.1f%%", (rOld and rOld.pct or 0) >= 0 and "+" or "", rOld and rOld.pct or 0))
