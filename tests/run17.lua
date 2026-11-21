local log = {}
local function Proxy(tag)
  local o = {}
  local st = {shown=true}
  return setmetatable(o, {__index=function(t,k)
    if k=="IsVisible" or k=="IsShown" then return function() return true end end
    if k=="GetFrameLevel" or k=="GetWidth" or k=="GetHeight" then return function() return 37 end end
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
CreateFrame = function(_, name, parent) return Proxy(parent and rawget(parent, "__tag") or "panel") end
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
local BAG = { item(201,"INVTYPE_CHEST","Mail",{"Chest","Mail","210 Armor","+12 Strength","+8 Intellect"}), item(202,"INVTYPE_2HWEAPON","Two-Handed Maces",{"Two-Hand","60 - 90 Damage Speed 3.40","(22.1 damage per second)","+8 Strength"}), item(203,"INVTYPE_WRIST","Leather",{"Wrist","Leather","40 Armor","+1 Spirit"}) }
C_Container = { GetContainerNumSlots = function(b) return b == 0 and #BAG or 0 end, GetContainerItemLink = function(b, i) return BAG[i] end }
local A = __EC_ALL()
A.HookDoll()
A.Invalidate()
local d = A.DollData()
print("mode", d.mode, "D", d.D)
for _, s in ipairs({1,2,3,15,5,9,10,6,7,8,11,12,13,14,16,17,18}) do local r = d.rows[s]; if r then print(s, r.empty and "EMPTY" or string.format("%.2f%% score %.1f adj %.2f tier %s rank %s%s", r.pct, r.score, r.adj or 0, tostring(r.tier), tostring(r.rank), r.weapon and " WEAPON" or "")) end end
for _, u in ipairs(d.upList) do print("UP", u.slot, u.link, string.format("%.2f", u.pct)) end
log = {}; A.RefreshDoll()
for _, l in ipairs(log) do print(l) end
for slot, f in pairs(A.Frames()) do if type(rawget(f.edges[1],"col"))=="string" then io.write(slot, "=", rawget(f.edges[1],"col"), " ") end end print()
print("---- raw mode"); A.HandleSlash("doll raw"); local d2 = A.DollData(); for _, r in ipairs(d2.ranked) do io.write(r.slot, " ") end print()
print("---- tooltip on equipped legs"); A.HandleSlash("doll adjusted"); H.hover(E[7]); H.hover(E[16]); H.hover(E[5])
print("---- bag chest (normal compare)"); H.hover(BAG[1])
A.HandleSlash("doll reset"); print("reset ok")
