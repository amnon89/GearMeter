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
E[16] = item(970,"INVTYPE_2HWEAPON","Two-Handed Maces",{"Two-Hand","(23.7 damage per second)","+9 Strength"})
C_EquipmentSet = { GetEquipmentSetIDs=function() return {} end }
for k,v in pairs({["Stormstrike"]=1,["Improved Stormstrike"]=2,["Mental Quickness"]=1}) do T[k]=v end
H.set("SHAMAN","Dwarf",30,302,20)
A.HandleSlash("profile enhancement")
A.HandleSlash("log on")
local Cal = A.Cal
print("--- feeding 400 incoming swings: 18 dodged (4.5%), rest landed")
IsInInstance = function() return false end
for i = 1, 400 do
  Cal.Avoid("player", (i % 22 == 0) and "DODGE" or "WOUND", "", 50)
end
print("--- and your own hits on target: 300 swings, 36 crits, 12 dodged by the mob")
for i = 1, 300 do Cal.Avoid("target", "WOUND", (i % 9 == 0) and "CRITICAL" or "", 40 + i) end
for i = 1, 12 do Cal.Avoid("target", "DODGE", "", 0) end
local a = Cal.Avoidance()
print(string.format("   measured: %d swings, %d dodged = %.1f%%  (sheet says 4.5%%)", a.swings, a.dodge, a.dodgePct))
print(string.format("   your hits: %d crit of %d = %.1f%% crit, biggest %d, biggest crit %d, %d avoided by the mob",
  a.out.crit, a.out.crit + a.out.hit, a.out.crit/(a.out.crit+a.out.hit)*100, a.out.max, a.out.maxCrit, a.out.dodged))
print("--- the spell readout total")
print("   Windfury so far:", tostring(Cal.TrackTotal("windfury")))
print("errors", #A.Errs()); for _,e in ipairs(A.Errs()) do print(e) end
