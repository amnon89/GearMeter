-- run53: paper-doll slot borders only light up while the mouse is over that slot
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
local BAG = { item(201,"INVTYPE_CHEST","Mail",{"Chest","Mail","210 Armor","+12 Strength","+8 Intellect"}), item(202,"INVTYPE_2HWEAPON","Two-Handed Maces",{"Two-Hand","60 - 90 Damage Speed 3.40","(22.1 damage per second)","+8 Strength"}), item(203,"INVTYPE_WRIST","Leather",{"Wrist","Leather","40 Armor","+1 Spirit"}) }
C_Container = { GetContainerNumSlots = function(b) return b == 0 and #BAG or 0 end, GetContainerItemLink = function(b, i) return BAG[i] end }
local A = __EC_ALL()
A.HookDoll()
A.Invalidate()

local CHEST, HEAD, UPG = 5, 1, 16  -- UPG: main hand, has the bag upgrade (green)
local function fail(msg) error("run53 FAIL: " .. msg, 0) end
local function edgesShown(slot)
  local f = A.Frames()[slot]
  if not f then return false end
  for i = 1, 4 do if f.edges[i]:IsShown() then return true end end
  return false
end
local function litSet()
  local out = {}
  for slot in pairs(A.Frames()) do if edgesShown(slot) then out[#out+1] = slot end end
  table.sort(out)
  return table.concat(out, ",")
end
local function setMouse(slot) for s, n in pairs(slotNames) do _G[n].mouse = (s == slot) end end

-- which slots should have a color (player-visible rule): empty slot, bag upgrade, or tier-colored non-weapon
local d = A.DollData()
if not d.ups[UPG] then fail("setup: main-hand upgrade not detected") end
local want, expCol, tierCol = {}, {}, {}
for slot, r in pairs(d.rows) do
  if r.empty then expCol[slot] = "empty"  -- empty slots: no border at all
  elseif d.ups[slot] then want[#want+1] = slot; expCol[slot] = "4fbf5f"
  elseif not r.weapon and r.tier then want[#want+1] = slot; expCol[slot] = "tier" end
end
table.sort(want)
local WANT = table.concat(want, ",")
if #want < 8 then fail("setup: too few colored slots ("..WANT..")") end
if not expCol[CHEST] or not expCol[HEAD] then fail("setup: chest/head should be colored") end
local hasEmpty = false
for _, c in pairs(expCol) do if c == "empty" then hasEmpty = true end end
if not hasEmpty then fail("setup: no empty slot in this setup") end

local function checkColors(where)
  for slot, c in pairs(expCol) do
    if c == "empty" and edgesShown(slot) then fail(where..": empty slot "..slot.." shows a border") end
  end
  tierCol = {}
  for _, slot in ipairs(want) do
    local f = A.Frames()[slot]
    for i = 1, 4 do
      local c = f.edges[i].col
      if expCol[slot] == "tier" then
        if not tostring(c):match("^%x%x%x%x%x%x$") then fail(where..": slot "..slot.." edge "..i.." has no color: "..tostring(c)) end
        local tier = d.rows[slot].tier
        tierCol[tier] = tierCol[tier] or c
        if tierCol[tier] ~= c then fail(where..": slot "..slot.." tier "..tier.." color "..c.." differs from other slots of same tier ("..tierCol[tier]..")") end
      elseif c ~= expCol[slot] then
        fail(where..": slot "..slot.." edge "..i.." color "..tostring(c).." expected "..expCol[slot])
      end
    end
  end
end

-- 1. open character screen, mouse over nothing: nothing lit
setMouse(nil)
A.RefreshDoll()
if not A.Frames()[CHEST] then fail("setup: no chest overlay after refresh") end
if litSet() ~= "" then fail("criterion 1: borders lit with no mouseover, slots: " .. litSet()) end

-- 5. text and glow still visible without hovering
if not A.Frames()[UPG].glow:IsShown() then fail("criterion 5: upgrade glow hidden without hover") end
if A.Frames()[CHEST].glow:IsShown() then fail("criterion 5: glow shown on slot without upgrade") end

-- 2. hover chest: every colored slot lights in its own color; uncolored slots stay dark
setMouse(CHEST); _G[slotNames[CHEST]]:Fire("OnEnter")
if litSet() ~= WANT then fail("criterion 2: on hover expected lit slots ["..WANT.."], got ["..litSet().."]") end
checkColors("criterion 2")

-- 3. leave: everything off
setMouse(nil); _G[slotNames[CHEST]]:Fire("OnLeave")
if litSet() ~= "" then fail("criterion 3: after leaving, still lit: ["..litSet().."]") end
-- chest -> head directly: stays lit
setMouse(CHEST); _G[slotNames[CHEST]]:Fire("OnEnter")
setMouse(nil);   _G[slotNames[CHEST]]:Fire("OnLeave")
setMouse(HEAD);  _G[slotNames[HEAD]]:Fire("OnEnter")
if litSet() ~= WANT then fail("criterion 3: chest->head move, expected lit ["..WANT.."], got ["..litSet().."]") end
checkColors("criterion 3")

-- 4. refresh while mouse rests on a slot: all colored lit; with no mouse: all off
A.RefreshDoll()
if litSet() ~= WANT then fail("criterion 4: refresh with mouse on head, expected lit ["..WANT.."], got ["..litSet().."]") end
checkColors("criterion 4")
setMouse(nil); A.RefreshDoll()
if litSet() ~= "" then fail("criterion 4: refresh with no mouse, still lit: ["..litSet().."]") end

print("run53 ok")