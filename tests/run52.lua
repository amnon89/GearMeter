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
CreateFrame = function(_, name, parent) local p = Proxy(parent and rawget(parent, "__tag") or "panel"); if name == "UpgradeScoutDollPanel" then panel = p end; return p end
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
local function dump(slot, tip) print("slot", slot, "tier", tostring(d.rows[slot].tier), "ups", tostring(d.ups[slot] ~= nil)); for _, l in ipairs(tip.lines) do print("   |", (l:gsub("|", "||"))) end end
local function pick(tier, wantUp)
  for s = 1, 19 do local r = d.rows[s]
    if r and not r.empty and not r.weapon and s ~= 16 and s ~= 17 and r.link and r.tier == tier and ((d.ups[s] ~= nil) == wantUp) then return s end end
end
local function hov(s) local t = newtip(); A.AddCompare(t, d.rows[s].link); dump(s, t); return t end
local function idx(tip, s) for i, l in ipairs(tip.lines) do if l:find(s, 1, true) then return i end end end
local function req(tip, s, what) local i = idx(tip, s); assert(i, what .. ": no line containing '" .. s .. "'"); return i end

-- criteria 1 and 2: slots with a bag upgrade
local ups = {}
for s = 1, 19 do local r = d.rows[s]; if r and r.link and not r.empty and d.ups[s] ~= nil then ups[#ups+1] = s end end
local sawNonWeapon, sawMH = false, false
for _, s in ipairs(ups) do
  if s == 16 or not d.rows[s].weapon then
    local t = hov(s)
    local bag, badge, worth = req(t, "a bag item beats it", "slot "..s), req(t, "! Upgrade", "slot "..s), req(t, "Worth", "slot "..s)
    assert(badge == bag - 1, "slot "..s..": '! Upgrade' (line "..badge..") must come immediately before 'a bag item beats it' (line "..bag..")")
    assert(worth < badge, "slot "..s..": 'Worth' (line "..worth..") must come before the badge (line "..badge..")")
    if s ~= 16 then
      sawNonWeapon = true
      local rank = req(t, "Rank in your gear", "slot "..s); local adj = req(t, "adjusted for slot type", "slot "..s)
      assert(rank < badge and adj < badge, "slot "..s..": Rank lines (" .. rank .. "," .. adj .. ") must come before the badge (line "..badge..")")
    else sawMH = true end
  end
end
assert(sawNonWeapon, "no non-weapon slot with a bag upgrade in test gear")
assert(sawMH, "main hand has no bag upgrade in test gear")

-- criterion 3: Keep is the last line
for _, tier in ipairs({2, 3}) do
  local s = pick(tier, false)
  assert(s, "no non-weapon slot with tier "..tier.." and no bag upgrade")
  local t = hov(s)
  local keep, worth = req(t, "Keep", "tier "..tier), req(t, "Worth", "tier "..tier)
  local rank, adj = req(t, "Rank in your gear", "tier "..tier), req(t, "adjusted for slot type", "tier "..tier)
  assert(keep == #t.lines, "tier "..tier.." slot "..s..": 'Keep' is line "..keep.." of "..#t.lines..", must be the last line")
  assert(worth < keep and rank < keep and adj < keep, "tier "..tier.." slot "..s..": Worth/Rank lines must come before Keep")
end

-- criterion 4: weak tier, "! Upgrade" is last
do
  local s = pick(1, false)
  assert(s, "no non-weapon slot with tier 1 and no bag upgrade")
  local t = hov(s)
  local badge, worth = req(t, "! Upgrade", "tier 1"), req(t, "Worth", "tier 1")
  local rank, adj = req(t, "Rank in your gear", "tier 1"), req(t, "adjusted for slot type", "tier 1")
  assert(badge == #t.lines, "tier 1 slot "..s..": '! Upgrade' is line "..badge.." of "..#t.lines..", must be the last line")
  assert(worth < badge and rank < badge and adj < badge, "tier 1 slot "..s..": Worth/Rank lines must come before the badge")
end

assert(#A.Errs() == 0, "addon errors: " .. #A.Errs())
print("errors", #A.Errs())