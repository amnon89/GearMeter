tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
function GetCritChance() return 12 end
function UnitHealthMax() return 1835 end
local big2h  = item(950,"INVTYPE_2HWEAPON","Two-Handed Maces",{"Two-Hand","(30.0 damage per second)","+12 Strength"})
local weak2h = item(951,"INVTYPE_2HWEAPON","Two-Handed Maces",{"Two-Hand","(12.0 damage per second)","+2 Strength"})
local goodMH = item(952,"INVTYPE_WEAPONMAINHAND","One-Handed Maces",{"Main Hand","(24.0 damage per second)","+10 Strength"})
local junkMH = item(953,"INVTYPE_WEAPONMAINHAND","One-Handed Maces",{"Main Hand","(6.0 damage per second)"})
local shield = item(954,"INVTYPE_SHIELD","Shields",{"Off Hand","+10 Strength","+8 Stamina"})
local bags = { [0] = { goodMH, junkMH, shield } }
C_Container = { GetContainerNumSlots=function(b) return bags[b] and #bags[b] or 0 end,
  GetContainerItemLink=function(b,sl) return bags[b] and bags[b][sl] end }
C_EquipmentSet = { GetEquipmentSetIDs=function() return {} end }
for k,v in pairs({["Mental Quickness"]=2,["Ancestral Knowledge"]=5,["Thundering Strikes"]=5}) do T[k]=v end
H.set("SHAMAN","Dwarf",30,302,20)
A.HandleSlash("profile enhancement")
local function show(label, link)
  local r = A.CompareItem(link, "enhancement")
  print(string.format("%-46s %+7.1f%%  pair: %s", label, r and r.pct or 0,
    r and r.pair and (r.pair.link:match("%[(.-)%]") .. " (" .. r.pair.where .. ")") or "none"))
end
print("--- wearing a WEAK two-hander (12.0 dps)")
E[16] = weak2h; A.Invalidate()
show("  hover shield -> should pair with goodMH", shield)
show("  hover goodMH -> should pair with shield", goodMH)
show("  hover junkMH -> worse, no pairing worth it", junkMH)
print("--- wearing a STRONG two-hander (30.0 dps)")
E[16] = big2h; A.Invalidate()
show("  hover shield -> pairing should not win", shield)
show("  hover junkMH -> clearly worse", junkMH)
print("errors", #A.Errs())
