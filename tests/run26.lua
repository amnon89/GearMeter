local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Weapon", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
local function clean(x) return (x:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
T["Suppression"]=2
H.set("WARLOCK","Human",24,0,60)
E[16] = item(1,"INVTYPE_2HWEAPON","Staves",{"Two-Hand","(11.9 damage per second)","Equip: Increases damage and healing done by magical spells and effects by up to 18."})
local fire = item(2,"INVTYPE_2HWEAPON","Staves",{"Two-Hand","(11.9 damage per second)","Equip: Increases damage done by Fire spells and effects by up to 30.","Equip: Increases damage done by Shadow spells and effects by up to 9."})
print("-- no data"); H.hover(fire)
local function src() return { ["Bane of Agony"]={d=220,school="Other",kind="me"}, Corruption={d=190,school="Shadow",kind="me"}, Immolate={d=170,school="Fire",kind="me"},
  ["Pet Firebolt"]={d=140,school="Fire",kind="pet"}, ["Shadow Bolt"]={d=100,school="Shadow",kind="me"}, ["Melee (white hits)"]={d=70,school="Physical",kind="me"}, ["Fire Shield"]={d=60,school="Fire",kind="me"} } end
UpgradeScoutDB.cal = { ["Tester-PvE"] = { affliction = { solo = { time=900, fights=30, src=src(), samples=1, manaLow=0, manaEnd=0, manaEndN=0, buffs={} } } } }
A.Invalidate(); print("-- solo 15 min (half weight)"); H.hover(fire)
UpgradeScoutDB.cal["Tester-PvE"].affliction.solo.time = 3600
-- raid data: all shadow
UpgradeScoutDB.cal["Tester-PvE"].affliction.raid = { time=1900, fights=5, src={ Corruption={d=500,school="Shadow",kind="me"}, ["Shadow Bolt"]={d=500,school="Shadow",kind="me"} }, samples=1, manaLow=0, manaEnd=0, manaEndN=0, buffs={} }
A.Invalidate(); print("-- solo 60 min + raid data"); H.hover(fire)
A.HandleSlash("gear raid"); H.hover(fire)
local key, prof, man = A.ActiveProfile(); local c = A.GetChar(prof); local w, D = A.Weights(key, prof, c); local hc, ec = A.Caps(key, prof)
print(clean(A.TabWeights(key, prof, c, w, hc, ec)):sub(1, 900))
A.HandleSlash("gear auto"); A.HandleSlash("log apply off"); H.hover(fire); A.HandleSlash("log apply on")
print(clean(A.Cal.Tab(key, prof, c)):sub(1, 1100))
print("errors", #A.Errs()); for _, e in ipairs(A.Errs()) do print(e) end
