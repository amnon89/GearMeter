tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
function GetCritChance() return 12 end
function UnitHealthMax() return 1835 end
GetSpellBonusHealing = function() return 100 end
local staff = item(940,"INVTYPE_2HWEAPON","Staves",{"Two-Hand","(13.6 damage per second)","+8 Stamina","+5 Spirit",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20."})
local oh    = item(941,"INVTYPE_HOLDABLE","Miscellaneous",{"Held In Off-hand","+6 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 11."})
local mace  = item(942,"INVTYPE_WEAPONMAINHAND","One-Handed Maces",{"Main Hand","(11.0 damage per second)","+4 Spirit",
  "Equip: Increases damage and healing done by magical spells and effects by up to 17."})
local weakMace = item(943,"INVTYPE_WEAPONMAINHAND","One-Handed Maces",{"Main Hand","(9.0 damage per second)","+1 Stamina"})
E[16] = staff                                  -- holding the staff, off-hand slot empty
local bags = { [0] = { mace, weakMace } }
C_Container = {
  GetContainerNumSlots = function(b) return bags[b] and #bags[b] or 0 end,
  GetContainerItemLink = function(b, sl) return bags[b] and bags[b][sl] end,
}
C_EquipmentSet = { GetEquipmentSetIDs=function() return {} end }
for k,v in pairs({["Mental Quickness"]=2,["Ancestral Knowledge"]=5}) do T[k]=v end
H.set("SHAMAN","Dwarf",30,302,20)
A.HandleSlash("profile healing")
local tip = { lines = {} }
function tip:AddLine(t) self.lines[#self.lines+1] = t end
function tip:Show() end
function tip:NumLines() return #self.lines end
print("--- hovering an off-hand while holding a two-handed staff")
A.AddCompare(tip, oh)
for _, l in ipairs(tip.lines) do
  print("   " .. (l:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t",""):gsub("|H.-|h%[(.-)%]|h","[%1]")))
end
local r = A.CompareItem(oh, "healing")
print("   pair chosen:", r and r.pair and (r.pair.link:match("%[(.-)%]") .. " from " .. r.pair.where) or "none")
print("errors", #A.Errs())
