tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
-- the stub frames answer every unknown call with a no-op returning nil; font strings
-- and textures have to come back as objects or the menu can't lay itself out
do
  local base = CreateFrame
  local function obj() return setmetatable({}, { __index = function() return function() end end }) end
  CreateFrame = function(...)
    local f = base(...)
    rawset(f, "CreateFontString", function() return obj() end)
    rawset(f, "CreateTexture", function() return obj() end)
    rawset(f, "IsShown", function(self) return self.__shown == true end)
    rawset(f, "Show", function(self) self.__shown = true end)
    rawset(f, "Hide", function(self) self.__shown = false end)
    local scripts = {}
    rawset(f, "SetScript", function(self, k, fn) scripts[k] = fn end)
    rawset(f, "GetScript", function(self, k) return scripts[k] end)
    rawset(f, "SetText", function(self, t) self.__text = t end)
    rawset(f, "GetText", function(self) return self.__text end)
    return f
  end
end
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
IsShiftKeyDown = function() return __SHIFT end
local function clean(x) return (tostring(x):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
GetSpellBonusHealing = function() return 150 end
function GetCritChance() return 15 end
function UnitHealthMax() return 2500 end
for k,v in pairs({["Mental Quickness"]=2,["Ancestral Knowledge"]=5,["Thundering Strikes"]=5,Flurry=5,Stormstrike=1,["Tidal Focus"]=5}) do T[k]=v end
H.set("SHAMAN","Dwarf",40,500,120)
E[16] = item(1,"INVTYPE_WEAPONMAINHAND","One-Handed Maces",{"Main Hand","(22.0 damage per second)","Equip: Increases damage and healing done by magical spells and effects by up to 15."})
E[17] = item(2,"INVTYPE_SHIELD","Shields",{"Shield","900 Armor","+6 Stamina"})
print("profiles for this class:", table.concat(A.ClassProfiles(), ", "))
-- a caster/healer ring vs a melee ring: the verdict should differ by profile
local ring = item(20,"INVTYPE_FINGER","Miscellaneous",{"Finger","+8 Intellect","Equip: Increases healing done by up to 44 and damage done by up to 15."})
E[11] = item(21,"INVTYPE_FINGER","Miscellaneous",{"Finger","+10 Strength","+6 Agility"})
A.HandleSlash("profile enhancement")
local key, prof = A.ActiveProfile()
for _, k in ipairs(A.ClassProfiles()) do
  local r = A.CompareItem(ring, k)
  print(string.format("  %-18s %s", A.PROFILES[k].name, r and r.best and string.format("%+.1f%% (%+.1f score)", r.pct, r.best) or "not usable"))
end
__SHIFT = true
print("--- tooltip with Shift"); H.hover(ring)
print("--- breakdown frame, other profiles"); print(clean(A.BDCapture(ring, prof)))
print("--- minimap tooltip"); print(clean(A.MinimapTip()))
print("--- shift-click the icon"); A.MinimapClick("LeftButton")
print("menu shown:", tostring(A.ProfMenuShown()), "buttons:", A.ProfMenuLabels())
A.ProfMenuClick(3)
local key2 = select(1, A.ActiveProfile()); print("after clicking entry 3, profile =", key2)
A.MinimapClick("LeftButton"); print("shift-click reopens:", tostring(A.ProfMenuShown()))
A.MinimapClick("LeftButton"); print("shift-click again closes:", tostring(A.ProfMenuShown()))
__SHIFT = false
print("errors", #A.Errs()); for _, e in ipairs(A.Errs()) do print(e) end
