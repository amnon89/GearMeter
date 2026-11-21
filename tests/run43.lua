tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
function GetCritChance() return 12 end
function UnitHealthMax() return 1835 end
GetSpellBonusHealing = function() return 100 end
-- the screenshot: wearing the HEALING set's staff, Enhancement profile judged on the DPS set
local staff = item(930,"INVTYPE_2HWEAPON","Staves",{"Two-Hand","(13.6 damage per second)","+8 Stamina","+5 Spirit",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20."})
local head  = item(931,"INVTYPE_2HWEAPON","Two-Handed Maces",{"Two-Hand","(23.7 damage per second)","+9 Strength","+10 Intellect","+5 Stamina"})
local rod   = item(932,"INVTYPE_2HWEAPON","Staves",{"Two-Hand","(12.5 damage per second)","+4 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 18.",
  "Equip: Increases damage done by Frost spells and effects by up to 10."})
E[16] = staff                                        -- you are WEARING the healing staff
local SETS = { [1]={name="DPS",items={[16]=931}}, [2]={name="Healing",items={[16]=930}} }
C_EquipmentSet = { GetEquipmentSetIDs=function() return {1,2} end,
  GetEquipmentSetInfo=function(id) return SETS[id].name end, GetItemIDs=function(id) return SETS[id].items end }
GetItemInfo = function(id) if id==931 then return nil,head elseif id==930 then return nil,staff end end
for k,v in pairs({["Mental Quickness"]=2,["Ancestral Knowledge"]=5}) do T[k]=v end
H.set("SHAMAN","Dwarf",30,302,20)
A.HandleSlash("profile enhancement")
local tip = { lines = {} }
function tip:AddLine(t) self.lines[#self.lines+1] = t end
function tip:Show() end
function tip:NumLines() return #self.lines end
A.AddCompare(tip, rod)
print("--- tooltip as it now reads")
for _, l in ipairs(tip.lines) do
  print("   " .. (l:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t",""):gsub("|H.-|h%[(.-)%]|h","[%1]")))
end
print("errors", #A.Errs())
