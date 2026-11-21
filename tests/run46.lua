tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
function GetCritChance() return 12 end
function UnitHealthMax() return 1835 end
GetSpellBonusHealing = function() return 100 end
-- exactly the screenshot
local head  = item(960,"INVTYPE_2HWEAPON","Two-Handed Maces",{"Two-Hand","(23.7 damage per second)","+9 Strength","+5 Stamina","+10 Intellect"})
local gobl  = item(961,"INVTYPE_WEAPONMAINHAND","One-Handed Maces",{"Main Hand","(15.3 damage per second)","+4 Stamina","+20 Armor"})
local paleth= item(962,"INVTYPE_HOLDABLE","Miscellaneous",{"Held In Off-hand",
  "Equip: Increases healing done by up to 13 and damage done by up to 4 for all magical spells and effects."})
E[16] = head
local bags = { [0] = { gobl } }
C_Container = { GetContainerNumSlots=function(b) return bags[b] and #bags[b] or 0 end,
  GetContainerItemLink=function(b,sl) return bags[b] and bags[b][sl] end }
C_EquipmentSet = { GetEquipmentSetIDs=function() return {} end }
for k,v in pairs({["Mental Quickness"]=2,["Ancestral Knowledge"]=5,["Thundering Strikes"]=5}) do T[k]=v end
H.set("SHAMAN","Dwarf",30,302,20)
A.HandleSlash("profile enhancement")
local tip = { lines = {} }
function tip:AddLine(t) self.lines[#self.lines+1] = t end
function tip:AddDoubleLine(a,b) self.lines[#self.lines+1] = a .. "   " .. b end
function tip:Show() end
function tip:NumLines() return #self.lines end
IsShiftKeyDown = function() return true end
A.AddCompare(tip, paleth)
local function clean(x) return (tostring(x):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t",""):gsub("|H.-|h%[(.-)%]|h","[%1]")) end
print("--- tooltip")
for _, l in ipairs(tip.lines) do print("   " .. clean(l)) end
print("--- breakdown rows (must agree with the headline)")
local rows, tot = A.BDRows() or {}, 0
for _, r in ipairs(rows) do
  tot = tot + r[2]
  print(string.format("   %-42s %+8.1f", clean(r[3]), r[2]))
end
print(string.format("   %-42s %+8.1f  <- must match the headline", "TOTAL", tot))
print("errors", #A.Errs())
