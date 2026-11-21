-- minimal WoW API mocks
local items = {}       -- itemString -> lines
local equipped = {}    -- slot -> link
local talents = {}
local CLASS, RACE, LEVEL, AP, SP = "SHAMAN", "Dwarf", 19, 192, 0
function CreateFrame() local f = {} ; setmetatable(f,{__index=function(t,k) return function() end end}); return f end
WorldFrame, UIParent = {}, {}
function wipe(t) for k in pairs(t) do t[k]=nil end end
GameTooltip = CreateFrame(); ItemRefTooltip = CreateFrame()
-- look the full item string up first so a random suffix can carry its own stats,
-- then fall back to the bare id, which is how most tests key their items
local function entry(key)
  local full = key:match("item:([%d:%-]*)")
  if full then
    full = full:gsub(":*$", "")
    if items[full] then return items[full] end
  end
  return items[key:match("item:(%d+)")]
end
_G = _G or {}
ShoppingTooltip1 = nil   -- tests set these to fake comparison tooltips
C_TooltipInfo = { GetHyperlink = function(key) local l = {{leftText="name"}}; for _,t in ipairs(entry(key) or {}) do l[#l+1]={leftText=t} end; return {lines=l} end }
C_Item = { GetItemInfo = function(link) local it = entry(link) or items[link:match("item:(%d+)")]; return "n",link,1,1,1,"Armor",it.sub,1,it.loc end }
function GetInventoryItemLink(_, s) return equipped[s] end
function GetSpellBonusDamage() return 0 end
function UnitLevel() return LEVEL end
function UnitAttackPower() return AP, 0, 0 end
RAP = 0
function UnitRangedAttackPower() return RAP, 0, 0 end
function GetSpellBonusDamage() return SP end
function UnitRace() return RACE, RACE end
function UnitClass() return CLASS, CLASS end
function UnitName() return "Tester" end
function GetRealmName() return "PvE" end
function GetTalentInfo() end
GetNumTalents = nil
C_Spell = { GetSpellInfo = function() return nil end }
function IsShiftKeyDown() return false end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) print((m:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))) end }
SlashCmdList = {}
-- trait API mock
C_ClassTalents = { GetActiveConfigID = function() return 1 end }
C_Traits = {
  GetConfigInfo = function() return { treeIDs = {1} } end,
  GetTreeNodes = function() local t = {}; for n in pairs(talents) do t[#t+1]=n end; return t end,
  GetNodeInfo = function(_, n) return { ranksPurchased = talents[n], activeEntry = { entryID = n } } end,
  GetEntryInfo = function(_, n) return { definitionID = n } end,
  GetDefinitionInfo = function(n) return { overrideName = n } end,
}
local addon = loadfile("./ec_test.lua")
local evHandler
local realCF = CreateFrame
CreateFrame = function(...) local f = realCF(); f.SetScript = function(self, what, fn) if what == "OnEvent" then evHandler = fn end end; f.RegisterEvent = function() end; return f end
addon("UpgradeScout")
evHandler(CreateFrame(), "ADDON_LOADED", "UpgradeScout")

unpack = unpack or table.unpack
local lines
local tt = { AddLine = function(_, s) lines[#lines+1] = (s:gsub("|T.-|t",""):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end, Show=function() end, GetItem=function(self) return nil, self.link end }
local captured
TooltipDataProcessor = nil
-- grab AddCompare via the hook path: re-run hook with our tt
local function hover(link)
  lines = {}
  -- call the OnTooltipSetItem hook installed on GameTooltip: our mock frames ignore HookScript, so call slash-less path:
  _G.__EC_TEST(tt, link)
  print(table.concat(lines, "\n"))
end
return { items=items, equipped=equipped, talents=talents, hover=hover,
  set=function(cls, race, lvl, ap, sp, rap) CLASS, RACE, LEVEL, AP, SP = cls, race, lvl, ap, sp; RAP = rap or 0 end }
