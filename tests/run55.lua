-- run55: an empty equipment slot never shows a coloured border, even while hovering
local function Proxy(tag)
  local o = {}
  local hooks = {}
  return setmetatable(o, {__index=function(t,k)
    if k=="Show" then return function() rawset(t,"shown",true) end end
    if k=="Hide" then return function() rawset(t,"shown",false) end end
    if k=="SetShown" then return function(_, v) rawset(t,"shown",v and true or false) end end
    if k=="IsShown" then return function() return rawget(t,"shown") ~= false end end
    if k=="IsVisible" then return function() return true end end
    if k=="HookScript" then return function(_, ev, fn) hooks[ev] = hooks[ev] or {}; table.insert(hooks[ev], fn) end end
    if k=="Fire" then return function(_, ev) for _, fn in ipairs(hooks[ev] or {}) do fn(t) end end end
    if k=="IsMouseOver" then return function() return rawget(t,"mouse") == true end end
    if k=="GetFrameLevel" or k=="GetWidth" or k=="GetHeight" then return function() return 37 end end
    if k:match("^Get") then return function() return 12 end end
    if k:match("^Is") then return function() return false end end
    if k=="SetColorTexture" then return function(self,r,g,b) rawset(self,"col",string.format("%02x%02x%02x",math.floor(r*255+.5),math.floor(g*255+.5),math.floor(b*255+.5))) end end
    if k:match("^Create") then return function() return Proxy(tag) end end
    return function() return t end
  end})
end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
for k,v in pairs({["Mental Dexterity"]=3,["Flurry"]=2,["Thundering Strikes"]=5}) do T[k]=v end
local slotNames = {[1]="CharacterHeadSlot",[2]="CharacterNeckSlot",[3]="CharacterShoulderSlot",[15]="CharacterBackSlot",[5]="CharacterChestSlot",[9]="CharacterWristSlot",[10]="CharacterHandsSlot",[6]="CharacterWaistSlot",[7]="CharacterLegsSlot",[8]="CharacterFeetSlot",[11]="CharacterFinger0Slot",[12]="CharacterFinger1Slot",[13]="CharacterTrinket0Slot",[14]="CharacterTrinket1Slot",[16]="CharacterMainHandSlot",[17]="CharacterSecondaryHandSlot",[18]="CharacterRangedSlot"}
for _, n in pairs(slotNames) do _G[n] = Proxy(n) end
CreateFrame = function() return Proxy("panel") end
PaperDollFrame = Proxy("pdf"); CharacterFrame = Proxy("cf")
GameFontNormal, GameFontDisableSmall, GameFontHighlightSmall = {}, {}, {}
C_Timer = { After = function(_, fn) fn() end }
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h[Item"..id.."]|h" end
H.set("SHAMAN","Dwarf",30,400,20)
-- Shoulder (3), trinket 2 (14), off-hand (17), ranged (18) are left empty.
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
-- bag: chest upgrade, main-hand upgrade, and a shoulder piece that would fill the empty shoulder slot
local BAG = { item(201,"INVTYPE_CHEST","Mail",{"Chest","Mail","210 Armor","+12 Strength","+8 Intellect"}),
              item(202,"INVTYPE_2HWEAPON","Two-Handed Maces",{"Two-Hand","60 - 90 Damage Speed 3.40","(22.1 damage per second)","+8 Strength"}),
              item(204,"INVTYPE_SHOULDER","Mail",{"Shoulder","Mail","140 Armor","+9 Strength","+6 Stamina"}) }
C_Container = { GetContainerNumSlots = function(b) return b == 0 and #BAG or 0 end, GetContainerItemLink = function(b, i) return BAG[i] end }
local A = __EC_ALL()
A.HookDoll()
A.Invalidate()

local CHEST, HEAD, SHOULDER, UPG = 5, 1, 3, 16
local function fail(msg) error("run55 FAIL: " .. msg, 0) end
local function edgesShown(slot)
  local f = A.Frames()[slot]
  if not f then return false end
  for i = 1, 4 do if f.edges[i]:IsShown() then return true end end
  return false
end
local function setMouse(slot) for s, n in pairs(slotNames) do _G[n].mouse = (s == slot) end end

local d = A.DollData()
local empties, filled = {}, {}
for slot, r in pairs(d.rows) do
  if r.empty then empties[#empties+1] = slot else filled[#filled+1] = slot end
end
table.sort(empties); table.sort(filled)
if #empties < 2 then fail("setup: expected several empty slots, got "..#empties) end
if not d.rows[SHOULDER] or not d.rows[SHOULDER].empty then fail("setup: shoulder slot should be empty") end
local shoulderUpgrade = d.ups[SHOULDER] and true or false  -- bag shoulder would fill it (informational for criterion 4)

local function checkEmptyDark(where)
  for _, slot in ipairs(empties) do
    if edgesShown(slot) then fail(where..": empty slot "..slot.." shows a border") end
    local f = A.Frames()[slot]
    if f then
      for i = 1, 4 do
        if f.edges[i]:IsShown() then fail(where..": empty slot "..slot.." edge "..i.." shown, color "..tostring(f.edges[i].col)) end
      end
    end
  end
end

-- 3. mouse off every slot: nothing lit
setMouse(nil); A.RefreshDoll()
for slot in pairs(A.Frames()) do
  if edgesShown(slot) then fail("criterion 3: slot "..slot.." lit with no mouseover") end
end

-- 1. hover a filled slot: empty slots (including the one with a bag upgrade) stay dark
setMouse(CHEST); _G[slotNames[CHEST]]:Fire("OnEnter")
checkEmptyDark("criterion 1 (hover chest)")
-- 2. filled slots keep their borders
if not edgesShown(CHEST) then fail("criterion 2: chest lost its border on hover") end
if not edgesShown(HEAD) then fail("criterion 2: head lost its border on hover") end
if not edgesShown(UPG) then fail("criterion 2: upgraded main hand lost its border on hover") end
for i = 1, 4 do
  if A.Frames()[UPG].edges[i].col ~= "4fbf5f" then fail("criterion 2: main-hand upgrade edge "..i.." should be green, got "..tostring(A.Frames()[UPG].edges[i].col)) end
end

-- 1. hover an empty slot itself (with and without a bag upgrade)
for _, slot in ipairs(empties) do
  setMouse(slot); _G[slotNames[slot]]:Fire("OnEnter")
  checkEmptyDark("criterion 1 (hover empty slot "..slot..")")
  if not edgesShown(CHEST) then fail("criterion 2: chest should still be lit while hovering empty slot "..slot) end
end
setMouse(SHOULDER); A.RefreshDoll()
checkEmptyDark("criterion 1 (refresh while hovering shoulder)")

-- 3. leave: all off
setMouse(nil); _G[slotNames[SHOULDER]]:Fire("OnLeave"); A.RefreshDoll()
for slot in pairs(A.Frames()) do
  if edgesShown(slot) then fail("criterion 3: slot "..slot.." still lit after leaving") end
end

-- 4. glow unchanged: main-hand upgrade glow shown, chest too (bag chest is an upgrade? only assert what d.ups says)
for slot in pairs(d.ups) do
  local f = A.Frames()[slot]
  if f and not f.glow:IsShown() then fail("criterion 4: slot "..slot.." has an upgrade but its glow is hidden") end
end
if not A.Frames()[UPG].glow:IsShown() then fail("criterion 4: main-hand upgrade glow hidden") end

print("run55 ok")
