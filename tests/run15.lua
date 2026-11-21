-- generic UI proxy so the window can be built
local log = {}
local function Proxy(name)
  local o = {}
  return setmetatable(o, {__index=function(t,k)
    if k:match("^Get") then return function(self) return 12 end end
    if k:match("^Is") then return function() return false end end
    if k=="SetText" then return function(self, txt) log[#log+1]=txt end end
    if k=="SetColorTexture" then return function(self,r,g,b,a) log[#log+1]=string.format("TEX %.2f %.2f %.2f",r,g,b) end end
    if k:match("^Create") then return function() return Proxy(k) end end
    return function() return t end
  end})
end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
CreateFrame = function() return Proxy("frame") end
UISpecialFrames = {}; tinsert = table.insert
GameFontHighlight, GameFontHighlightLarge, GameFontDisableSmall = {}, {}, {}
for k,v in pairs({["Spirit Weapons"]=1,["Toughness"]=5,["Stormstrike"]=1,["Improved Stormstrike"]=2,["Flurry"]=5,["Mental Dexterity"]=3}) do T[k]=v end
C_Spell.GetSpellInfo = function(n) return {name=n, spellID=1} end
IsPlayerSpell = function() return true end
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
function UnitHealthMax() return 1500 end; function UnitArmor() return 1900,1900 end
function GetDodgeChance() return 9 end; function GetParryChance() return 5 end; function GetBlockChance() return 5 end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
H.set("SHAMAN","Dwarf",30,450,30)
E[16] = item(1, "INVTYPE_WEAPON", "One-Handed Maces", {"20 - 38 Damage Speed 2.40","(12.1 damage per second)","+5 Hit Rating"})
E[17] = item(2, "INVTYPE_SHIELD", "Shields", {"600 Armor","10 Block"})
local A = __EC_ALL()
A.ToggleWindow(); A.SetTab(2); log = {}; A.RefreshWindow()
local f, tx = A.Stats()
print("fontstrings", f, "textures", tx)
for i, l in ipairs(log) do if l and not l:match("^TEX") then print((tostring(l):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("\226\150\160","#"))) end end
-- non-tank
E[17] = nil; E[16] = item(3, "INVTYPE_2HWEAPON", "Two-Handed Maces", {"40 - 60 Damage Speed 3.10","(16.0 damage per second)"})
log = {}; A.RefreshWindow(); print("---- enh"); for i, l in ipairs(log) do if l and not l:match("^TEX") and i < 30 then print((tostring(l):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("\226\150\160","#"))) end end
