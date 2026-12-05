local log = {}
local function Proxy(tag)
  local o = {}
  local st = {shown=true}
  return setmetatable(o, {__index=function(t,k)
    if k=="IsVisible" or k=="IsShown" then return function() return true end end
    if k=="GetFrameLevel" or k=="GetWidth" or k=="GetHeight" then return function() return 37 end end
    if k=="SetHeight" then return function(self,h) rawset(self,"h",h) end end
    if k:match("^Get") then return function(self) return 12 end end
    if k:match("^Is") then return function() return false end end
    if k=="SetText" then return function(self, txt) log[#log+1]=(tag or "?")..": "..tostring(txt) end end
    if k=="SetColorTexture" then return function(self,r,g,b) rawset(self,"col",string.format("%02x%02x%02x",math.floor(r*255+.5),math.floor(g*255+.5),math.floor(b*255+.5))) end end
    if k:match("^Create") then return function(self, ...) return Proxy(tag) end end
    return function() return t end
  end})
end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
for k,v in pairs({["Mental Dexterity"]=3,["Flurry"]=2,["Thundering Strikes"]=5}) do T[k]=v end
local slotTags = {CharacterHeadSlot="Head",CharacterNeckSlot="Neck",CharacterShoulderSlot="Shoulder",CharacterBackSlot="Back",CharacterChestSlot="Chest",CharacterWristSlot="Wrist",CharacterHandsSlot="Hands",CharacterWaistSlot="Waist",CharacterLegsSlot="Legs",CharacterFeetSlot="Feet",CharacterFinger0Slot="Ring1",CharacterFinger1Slot="Ring2",CharacterTrinket0Slot="Trinket1",CharacterTrinket1Slot="Trinket2",CharacterMainHandSlot="MH",CharacterSecondaryHandSlot="OH",CharacterRangedSlot="Ranged"}
for n, tag in pairs(slotTags) do _G[n] = Proxy(tag) end
local panel
CreateFrame = function(_, name, parent) local p = Proxy(parent and rawget(parent, "__tag") or "panel"); if name == "GearMeterDollPanel" then panel = p end; return p end
PaperDollFrame = Proxy("pdf"); CharacterFrame = Proxy("cf")
GameFontNormal, GameFontDisableSmall, GameFontHighlightSmall = {}, {}, {}
C_Timer = { After = function(_, fn) fn() end }
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h[Item"..id.."]|h" end
H.set("SHAMAN","Dwarf",30,400,20)
E[1]  = item(101,"INVTYPE_HEAD","Mail",{"Head","Mail","150 Armor","+8 Strength","+6 Stamina","+5 Intellect"})
E[2]  = item(102,"INVTYPE_NECK","Miscellaneous",{"Neck","+5 Strength"})
E[15] = item(103,"INVTYPE_CLOAK","Cloth",{"Back","Cloth","30 Armor","+4 Agility"})
E[5]  = item(104,"INVTYPE_CHEST","Mail",{"Chest","Mail","200 Armor","+9 Strength","+6 Intellect"})
E[9]  = item(105,"INVTYPE_WRIST","Mail",{"Wrist","Mail","80 Armor","+2 Strength"})
E[10] = item(106,"INVTYPE_HAND","Mail",{"Hands","Mail","110 Armor","+6 Strength","+3 Stamina"})
E[6]  = item(107,"INVTYPE_WAIST","Mail",{"Waist","Mail","100 Armor","+5 Strength","+3 Intellect"})
E[7]  = item(108,"INVTYPE_LEGS","Mail",{"Legs","Mail","170 Armor","+5 Strength","+4 Stamina"})
E[8]  = item(109,"INVTYPE_FEET","Mail",{"Feet","Mail","120 Armor","+6 Agility","+4 Strength"})
E[11] = item(110,"INVTYPE_FINGER","Miscellaneous",{"Finger","+4 Strength","+3 Stamina"})
E[12] = item(111,"INVTYPE_FINGER","Miscellaneous",{"Finger","+2 Stamina"})
E[13] = item(112,"INVTYPE_TRINKET","Miscellaneous",{"Trinket","+20 Attack Power"})
E[16] = item(113,"INVTYPE_2HWEAPON","Two-Handed Maces",{"Two-Hand","50 - 75 Damage Speed 3.50","(17.9 damage per second)","+10 Strength"})
-- bags
-- run51: bag chest made a big upgrade (Leather: Mail needs level 40) so a non-weapon slot has d.ups set
local BAG = { item(201,"INVTYPE_CHEST","Leather",{"Chest","Leather","400 Armor","+40 Strength","+30 Intellect"}), item(202,"INVTYPE_2HWEAPON","Two-Handed Maces",{"Two-Hand","60 - 90 Damage Speed 3.40","(22.1 damage per second)","+8 Strength"}), item(203,"INVTYPE_WRIST","Leather",{"Wrist","Leather","40 Armor","+1 Spirit"}) }
C_Container = { GetContainerNumSlots = function(b) return b == 0 and #BAG or 0 end, GetContainerItemLink = function(b, i) return BAG[i] end }
local A = __EC_ALL()
log = {}  -- the legend is set when the panel is created, so log from before HookDoll
A.HookDoll()
A.Invalidate()
local d = A.DollData()
local function newtip() local t = { lines = {} }; function t:AddLine(x) self.lines[#self.lines+1] = x end; function t:Show() end; function t:NumLines() return #self.lines end; return t end
local function has(tip, s) for _, l in ipairs(tip.lines) do if l:find(s, 1, true) then return true end end return false end
local function hov(s) local t = newtip(); A.AddCompare(t, d.rows[s].link); return t end
local function idx(tip, s) for i, l in ipairs(tip.lines) do if l:find(s, 1, true) then return i end end end
local function req(tip, s, what) local i = idx(tip, s); assert(i, what .. ": no line containing '" .. s .. "'"); return i end

-- Removing ranking: no equipped-item tooltip may mention rank / ordinals, and
-- nothing replaces the two rank lines. After "Worth" comes the badge, then
-- (only with a bag upgrade) the "a bag item beats it" line, and nothing else.
local function dumpt(s, t) local o = {}; for i, x in ipairs(t.lines) do o[#o+1] = i..": "..x end; return "slot "..s.." lines:\n"..table.concat(o, "\n") end
-- #268: a gray explanation of why slot %s don't add up to 100 closes the tooltip; the layout rules below are about the lines before it
local function core(t) local o = { lines = {} }; for _, l in ipairs(t.lines) do if not l:find("^Item percentages") then o.lines[#o.lines + 1] = l end end; return o end
local function check(s, t, what)
  t = core(t)
  for i, l in ipairs(t.lines) do
    local msg = what.." slot "..s.." line "..i.." '"..l.."' mentions ranking\n"..dumpt(s, t)
    assert(not l:find("Rank in your gear", 1, true), msg)
    assert(not l:find("adjusted for slot type", 1, true), msg)
    assert(not l:find("%d+[snrt][tdh]%s+of%s"), msg)
    assert(not l:find("%f[%a]Rank%f[%A]"), msg)
  end
  local worth, badge = req(t, "Worth", what.." slot "..s), nil
  badge = idx(t, "GearMeter-upgrade") or idx(t, "Keep")
  assert(badge, what.." slot "..s..": no '! Upgrade' or 'Keep' badge\n"..dumpt(s, t))
  assert(badge == worth + 1, what.." slot "..s..": badge (line "..badge..") must directly follow Worth (line "..worth..")\n"..dumpt(s, t))
  local bag = idx(t, "a bag item beats it")
  if bag then
    assert(bag == badge + 1 and bag == #t.lines, what.." slot "..s..": bag line must directly follow badge and be last\n"..dumpt(s, t))
    assert(t.lines[badge]:find("GearMeter-upgrade", 1, true), what.." slot "..s..": bag line must follow '! Upgrade'")
  else
    assert(badge == #t.lines, what.." slot "..s..": badge must be the last line\n"..dumpt(s, t))
  end
end

local n, sawUp, sawNoUp, sawKeep, sawWeak, sawW = 0, false, false, false, false, false
for s = 1, 19 do
  local r = d.rows[s]
  if r and r.link and not r.empty then
    local t = hov(s)
    check(s, t, "equipped")
    -- #268: every equipped-item tooltip says why the slot %s don't add up to 100, as its last line
    assert(t.lines[#t.lines]:find("^Item percentages will not add up to 100"), "slot "..s..": no explanation of the slot % as the last line "..dumpt(s, t))
    assert(t.lines[#t.lines]:find("base stats", 1, true) and t.lines[#t.lines]:find("talents", 1, true), "slot "..s..": explanation does not name base stats and talents")
    n = n + 1
    if d.ups[s] ~= nil then sawUp = true else sawNoUp = true end
    if idx(t, "Keep") then sawKeep = true end
    if idx(t, "GearMeter-upgrade") and d.ups[s] == nil then sawWeak = true end
    if r.weapon or s == 16 then sawW = true end
  end
end
assert(n >= 10, "expected to hover most equipped slots, got "..n)
assert(sawUp and sawNoUp and sawKeep and sawWeak and sawW, "test gear must cover bag-upgrade, no-upgrade, Keep, weak tier and weapon")

assert(#A.Errs() == 0, "addon errors: " .. #A.Errs())
print("errors", #A.Errs())
