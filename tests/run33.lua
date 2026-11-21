tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
do
  local base = CreateFrame
  local function obj() return setmetatable({}, { __index = function() return function() end end }) end
  CreateFrame = function(...) local f = base(...)
    rawset(f,"CreateFontString",function() return obj() end); rawset(f,"CreateTexture",function() return obj() end)
    rawset(f,"IsShown",function(self) return self.__shown==true end)
    rawset(f,"Show",function(self) self.__shown=true end); rawset(f,"Hide",function(self) self.__shown=false end)
    local sc={}; rawset(f,"SetScript",function(_,k,fn) sc[k]=fn end); rawset(f,"GetScript",function(_,k) return sc[k] end)
    rawset(f,"SetText",function(self,t) self.__text=t end); rawset(f,"GetText",function(self) return self.__text end)
    return f end
end
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
local function clean(x) return (tostring(x):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
IsShiftKeyDown = function() return true end
GetSpellBonusHealing = function() return 150 end
function GetCritChance() return 15 end
function UnitHealthMax() return 2500 end
-- worn: DPS gear.  saved set "Healing Gear": a caster ring and mace in those slots
local dpsRing  = item(30,"INVTYPE_FINGER","Miscellaneous",{"Finger","+12 Strength","+8 Agility"})
local healRing = item(31,"INVTYPE_FINGER","Miscellaneous",{"Finger","+10 Intellect","Equip: Increases healing done by up to 33."})
local healMace = item(32,"INVTYPE_WEAPONMAINHAND","One-Handed Maces",{"Main Hand","(14.0 damage per second)","Equip: Increases healing done by up to 60."})
local dpsMace  = item(33,"INVTYPE_WEAPONMAINHAND","One-Handed Maces",{"Main Hand","(28.0 damage per second)","+9 Strength"})
E[16] = dpsMace; E[11] = dpsRing
-- the game's equipment-set API
local SETS = { [1] = { name = "Healing Gear", items = { [16] = 32, [11] = 31 } }, [2] = { name = "DPS", items = {} } }
local byItem = { [32]=healMace, [31]=healRing }
C_EquipmentSet = {
  GetEquipmentSetIDs = function() return {1,2} end,
  GetEquipmentSetInfo = function(id) return SETS[id].name end,
  GetItemIDs = function(id) return SETS[id].items end,
}
GetItemInfo = function(id) return nil, byItem[id] end
for k,v in pairs({["Mental Quickness"]=2,["Ancestral Knowledge"]=5,["Thundering Strikes"]=5}) do T[k]=v end
H.set("SHAMAN","Dwarf",40,500,120)
A.HandleSlash("profile enhancement")
print("--- which set each profile picked"); A.HandleSlash("gearset")
local cand = item(40,"INVTYPE_FINGER","Miscellaneous",{"Finger","Equip: Increases healing done by up to 50."})
print("--- stats each profile is judged from")
for _, k in ipairs(A.ClassProfiles()) do
  local prof = A.PROFILES[k]
  local s = A.Sets.For(k)
  local gear = s and A.Sets.Gear(s.id)
  local c = A.GetChar(prof, gear)
  print(string.format("  %-18s set=%-14s heal=%-6s sp=%-5s ap=%-6s str-delta=%s",
    prof.name, s and s.name or "-", tostring(c.heal), tostring(c.sp), tostring(c.ap),
    c.gearDelta and string.format("%+.0f", c.gearDelta.str or 0) or "n/a"))
end
print("errors", #A.Errs())
