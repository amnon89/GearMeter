-- Improved Stormstrike dodge pricing saturates on Stormstrike's 8 sec cooldown.
-- Player report: -19 Agility cost -131.7 on an Enhancement item (Agility ~6.9/pt, crit ~0.8/pt)
-- because 3.7 swings/s of measured avoidance was priced as that many free Stormstrikes.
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
H.set("SHAMAN","Dwarf",60,900,20)
local prof = A.PROFILES.enhancement
local c = A.GetChar(prof)
-- the reporter's solo store: 22547 swings, 389 fights, 6135 s, 2283 dodged/parried
c.cal = { b = 1, fightLen = 6135 / 389,
  avoid = { swings = 22547, perFight = 22547 / 389, avoidPct = (1495 + 788) / 22547 * 100 } }
local w = A.Weights("enhancement", prof, c)
print("ap", c.ap, "wdps", c.wdps, "avoidPct", c.cal.avoid.avoidPct)
local crit = w.critp
print(string.format("agi %.3f  dodge %.2f  crit %.2f", w.agi, w.dodgep or 0, crit))
assert(w.dodgep and w.dodgep < 2 * crit, "dodge per % must stay near crit per %, got " .. tostring(w.dodgep))
assert(w.agi < 2.5, "agility weight must not blow up, got " .. w.agi)
-- fewer swings still price higher than none (monotone)
c.cal.avoid = { swings = 400, perFight = 1.5, avoidPct = 10 }
local w2 = A.Weights("enhancement", prof, c)
assert(w2.dodgep > 0, "light exposure still worth something")
print("ok")
