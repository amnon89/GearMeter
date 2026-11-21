tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
GetSpellBonusHealing = function() return 150 end
function UnitHealthMax() return 2500 end
function GetCritChance() return 10 end
GetSpellCritChance = function() return 10 end
-- worn ring is plain; the set ring carries +40 Agility and +60 Intellect
local wornR = item(80,"INVTYPE_FINGER","Miscellaneous",{"Finger","+1 Stamina"})
local setR  = item(81,"INVTYPE_FINGER","Miscellaneous",{"Finger","+40 Agility","+60 Intellect"})
E[11] = wornR
local SETS = { [1] = { name = "Test Set", items = { [11] = 81 } } }
C_EquipmentSet = { GetEquipmentSetIDs=function() return {1} end,
  GetEquipmentSetInfo=function(id) return SETS[id].name end, GetItemIDs=function(id) return SETS[id].items end }
GetItemInfo = function(id) if id == 81 then return nil, setR end end
A.HandleSlash("gearset")
print(string.format("%-12s %-18s %-8s %6s -> %-6s  %s", "class", "profile", "reads", "worn", "set", "expected"))
for _, t in ipairs({
    {"SHAMAN","enhancement",  "Agility",   40/20},
    {"SHAMAN","elemental",    "Intellect", 60/59.2},
    {"SHAMAN","healing",      "Intellect", 60/59.2},
    {"ROGUE", "combat",       "Agility",   40/29},
    {"HUNTER","beastmastery", "Agility",   40/53},
    {"DRUID", "feral",        "Agility",   40/20},
    {"WARLOCK","affliction",  "Intellect", 60/60.6},
    {"MAGE",  "fire",         "Intellect", 60/59.5},
    {"WARRIOR","protection",  "Agility",   40/20} }) do
  local cls, key, reads, want = t[1], t[2], t[3], t[4]
  H.set(cls, "Dwarf", 60, 500, 200)
  local prof = A.PROFILES[key]
  local g = A.Sets.Gear(1)
  local cW, cS = A.GetChar(prof), A.GetChar(prof, g)
  local got = cS.crit - cW.crit
  print(string.format("%-12s %-18s %-9s %5.1f%% -> %5.2f%%  %+.3f%% (want %+.3f%%) %s",
    cls, prof.name, reads, cW.crit, cS.crit, got, want, math.abs(got-want) < 0.02 and "ok" or "MISMATCH"))
end
print("errors", #A.Errs()); for _,e in ipairs(A.Errs()) do print(e) end
