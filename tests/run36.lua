tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
GetSpellBonusHealing = function() return 150 end
function UnitHealthMax() return 2500 end
-- worn gear, and a "DPS2" set that is deliberately very different in crit
local wornR = item(60,"INVTYPE_FINGER","Miscellaneous",{"Finger","+10 Agility"})
local setR  = item(61,"INVTYPE_FINGER","Miscellaneous",{"Finger","+20 Agility","Equip: Improves critical strike rating by 56."})
local wornW = item(62,"INVTYPE_WEAPONMAINHAND","One-Handed Axes",{"Main Hand","(30.0 damage per second)","+10 Strength"})
local setW  = item(63,"INVTYPE_WEAPONMAINHAND","One-Handed Axes",{"Main Hand","(30.0 damage per second)","+10 Strength","Equip: Improves critical strike rating by 56."})
E[11] = wornR; E[16] = wornW
local SETS = { [1] = { name = "DPS2", items = { [11] = 61, [16] = 63 } } }
local byItem = { [61]=setR, [63]=setW }
C_EquipmentSet = { GetEquipmentSetIDs=function() return {1} end,
  GetEquipmentSetInfo=function(id) return SETS[id].name end, GetItemIDs=function(id) return SETS[id].items end }
GetItemInfo = function(id) return nil, byItem[id] end
for k,v in pairs({["Thundering Strikes"]=5,["Mental Quickness"]=2}) do T[k]=v end
-- 8% crit worn; the set adds 56+56 crit rating = +8% at 60, so ~16% in the set
function GetCritChance() return 8 end
H.set("SHAMAN","Dwarf",60,900,200)
A.HandleSlash("profile enhancement")
local s = A.Sets.For("enhancement")
-- residual: the set has +10 Agility over worn. For a shaman that is 20 Agi per 1% crit,
-- so 0.5% of crit is still taken from the sheet. Price that gap.
local base = A.GetChar(A.PROFILES.enhancement, gear)
local w1 = A.Weights("enhancement", A.PROFILES.enhancement, base)
local c2 = A.GetChar(A.PROFILES.enhancement, gear); c2.crit = c2.crit + 0.5
local w2 = A.Weights("enhancement", A.PROFILES.enhancement, c2)
print(string.format("crit %.1f%% vs %.1f%% (the undiscounted Agility)", base.crit, c2.crit))
for _, k in ipairs({"critr","critp","agi","ap","wdps"}) do
  local a, b = w1[k] or 0, w2[k] or 0
  print(string.format("  %-7s %9.4f -> %9.4f   %+.2f%%", k, a, b, a ~= 0 and (b-a)/a*100 or 0))
end
print("errors", #A.Errs())
