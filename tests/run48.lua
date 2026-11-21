tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
function GetCritChance() return 12 end
function UnitHealthMax() return 1835 end
function GetDodgeChance() return 4.5 end
function GetParryChance() return 0 end
E[16] = item(980,"INVTYPE_2HWEAPON","Two-Handed Maces",{"Two-Hand","(23.7 damage per second)","+9 Strength"})
C_EquipmentSet = { GetEquipmentSetIDs=function() return {} end }
for k,v in pairs({["Stormstrike"]=1,["Improved Stormstrike"]=2}) do T[k]=v end
H.set("SHAMAN","Dwarf",30,302,20)
local prof = A.PROFILES.enhancement
do local c0 = A.GetChar(prof)
   print("talent read: Stormstrike =", c0.t("Stormstrike"), " Improved Stormstrike =", c0.t("Improved Stormstrike"))
   print("dodge/parry on char:", c0.dodge, c0.parry) end
print(string.format("%-42s %10s %10s", "exposure", "dodge wt", "agi wt"))
for _, t in ipairs({
    {"model default (no measurement)",            nil,  nil},
    {"measured: 8 swings per 16s fight (melee)",   8.0, 16},
    {"measured: 1.5 swings per 16s fight (greens)",1.5, 16},
    {"measured: 0.2 swings per 16s fight (ranged)",0.2, 16} }) do
  local label, per, len = t[1], t[2], t[3]
  local c = A.GetChar(prof)
  if per then c.cal = { b = 1, fightLen = len, avoid = { swings = 400, perFight = per } } end
  local w = A.Weights("enhancement", prof, c)
  print(string.format("%-42s %10.2f %10.3f", label, w.dodgep or 0, w.agi or 0))
end
print("errors", #A.Errs())
