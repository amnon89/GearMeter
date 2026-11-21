local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Weapon", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
H.set("WARLOCK","Human",24,0,60)
E[16] = item(1,"INVTYPE_2HWEAPON","Staves",{"Two-Hand","(11.9 damage per second)","Equip: Increases damage and healing done by magical spells and effects by up to 18."})
local fire = item(2,"INVTYPE_2HWEAPON","Staves",{"Two-Hand","(11.9 damage per second)","Equip: Increases damage done by Fire spells and effects by up to 40."})
local function st(t, src) return { time=t, fights=5, src=src, samples=1, manaLow=0, manaEnd=0, manaEndN=0, buffs={} } end
UpgradeScoutDB.cal = { ["Tester-PvE"] = { affliction = {
  solo = st(4000, { Immolate={d=700,school="Fire",kind="me"}, Corruption={d=300,school="Shadow",kind="me"} }),
  raid = st(1900, { Corruption={d=1000,school="Shadow",kind="me"} }) } } }
H.hover(fire); A.HandleSlash("gear raid"); H.hover(fire)
print("errors", #A.Errs())
