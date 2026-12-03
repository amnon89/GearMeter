-- run171: character screen (#171).
--  #181 the item-icon % on the character pane reads "12.3%", not "+12.3%"; a negative keeps its "-".
--  #182 hovering a bag item that IS the equipment set's item for that slot, while something else
--       is worn there, compares it against what is worn, not against itself (which read 0%).
--  #183 an item the character can't use says so instead of showing nothing (armor type, weapon
--       type) or a silent score (class-restricted items, "Classes: Paladin").
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines)
  I[tostring(id)] = lines; I[tostring(id)].loc = loc; I[tostring(id)].sub = sub
  return "|Hitem:" .. id .. ":0|h[Item" .. id .. "]|h"
end
local A = __EC_ALL()
function GetCritChance() return 10 end
function UnitHealthMax() return 2500 end

local fails = {}
local function check(ok, msg) if not ok then fails[#fails + 1] = msg; print("FAIL: " .. msg) end end
local function name(l) return l and (l:match("%[(.-)%]") or l) or "nothing" end
local function hoverLines(link)
  local out, old = {}, print
  print = function(s) for l in tostring(s):gmatch("[^\n]+") do out[#out + 1] = l end end
  H.hover(link)
  print = old
  return out
end
local function has(lines, pat)
  for _, l in ipairs(lines) do if l:find(pat) then return l end end
end

------------------------------------------------------------------------
-- #181: the overlay on each item icon
------------------------------------------------------------------------
do
  local function Proxy()
    return setmetatable({}, { __index = function(t, k)
      if k == "IsVisible" or k == "IsShown" then return function() return true end end
      if k == "GetFrameLevel" or k == "GetWidth" or k == "GetHeight" then return function() return 37 end end
      if k == "SetText" then return function(self, s) rawset(self, "text", s) end end
      if k:match("^Get") then return function() return 12 end end
      if k:match("^Is") then return function() return false end end
      if k:match("^Create") then return function() return Proxy() end end
      return function() return t end
    end })
  end
  for _, n in ipairs({ "CharacterHeadSlot", "CharacterNeckSlot", "CharacterShoulderSlot", "CharacterBackSlot",
    "CharacterChestSlot", "CharacterWristSlot", "CharacterHandsSlot", "CharacterWaistSlot", "CharacterLegsSlot",
    "CharacterFeetSlot", "CharacterFinger0Slot", "CharacterFinger1Slot", "CharacterTrinket0Slot",
    "CharacterTrinket1Slot", "CharacterMainHandSlot", "CharacterSecondaryHandSlot", "CharacterRangedSlot" }) do
    _G[n] = Proxy()
  end
  local realCF = CreateFrame
  CreateFrame = function() return Proxy() end
  PaperDollFrame = Proxy(); CharacterFrame = Proxy()
  GameFontNormal, GameFontDisableSmall, GameFontHighlightSmall = {}, {}, {}
  C_Timer = { After = function(_, fn) fn() end }
  for k, v in pairs({ ["Mental Dexterity"] = 3, ["Flurry"] = 2, ["Thundering Strikes"] = 5 }) do T[k] = v end
  H.set("SHAMAN", "Dwarf", 40, 400, 20)
  E[5] = item(104, "INVTYPE_CHEST", "Mail", { "Chest", "Mail", "200 Armor", "+9 Strength", "+6 Intellect" })
  E[2] = item(102, "INVTYPE_NECK", "Miscellaneous", { "Neck", "-5 Strength" })   -- worth less than nothing
  E[16] = item(113, "INVTYPE_2HWEAPON", "Two-Handed Maces", { "Two-Hand", "50 - 75 Damage Speed 3.50", "(17.9 damage per second)", "+10 Strength" })
  local BAG = { item(201, "INVTYPE_CHEST", "Mail", { "Chest", "Mail", "210 Armor", "+40 Strength", "+8 Intellect" }) }
  C_Container = { GetContainerNumSlots = function(b) return b == 0 and #BAG or 0 end, GetContainerItemLink = function(b, i) return BAG[i] end }
  A.HookDoll(); A.Invalidate()
  local d = A.DollData()
  A.RefreshDoll()
  local F = A.Frames()
  local chest = F[5] and rawget(F[5].pct, "text")
  check(chest == string.format("%.1f%%", d.rows[5].pct), "181. chest icon should read " .. string.format("%.1f%%", d.rows[5].pct) .. ", got " .. tostring(chest))
  check(chest and not chest:find("+", 1, true), "181. chest icon % must not carry a '+': " .. tostring(chest))
  local neck = F[2] and rawget(F[2].pct, "text")
  check(d.rows[2].pct < 0, "181. setup: the -5 Strength neck should be worth less than nothing, got " .. tostring(d.rows[2].pct))
  check(neck and neck:sub(1, 1) == "-", "181. a negative % keeps its '-': " .. tostring(neck))
  -- the green bag-upgrade badge is a gain, so it keeps its "+"
  local badge = F[5] and rawget(F[5].up, "text")
  check(badge and badge:sub(1, 1) == "+", "181. bag-upgrade badge keeps its '+': " .. tostring(badge))
  CreateFrame = realCF
  for k in pairs(E) do E[k] = nil end
  C_Container = nil
end

------------------------------------------------------------------------
-- #182: a set item in your bags while something else is worn in that slot
------------------------------------------------------------------------
do
  -- Enhancement shaman judged on set "DPS". The set's cloak (+10 Agility, +1% hit) is in bag 1
  -- slot 3; the shaman wears a +2 Agility cloak.
  local setCloak = item(700, "INVTYPE_CLOAK", "Cloth", { "22 Armor", "+10 Agility", "Equip: Improves your chance to hit by 1%." })
  local wornCloak = item(701, "INVTYPE_CLOAK", "Cloth", { "27 Armor", "+2 Agility" })
  local otherCloak = item(702, "INVTYPE_CLOAK", "Cloth", { "22 Armor", "+10 Agility", "Equip: Improves your chance to hit by 1%." })
  local SETS = { [1] = { name = "DPS", items = { [15] = 700 } } }
  local BAG1_SLOT3 = 0x00100000 + 0x00200000 + 1 * 256 + 3
  C_EquipmentSet = { GetEquipmentSetIDs = function() return { 1 } end,
    GetEquipmentSetInfo = function(id) return SETS[id].name end,
    GetItemIDs = function(id) return SETS[id].items end,
    GetItemLocations = function() return { [15] = BAG1_SLOT3 } end }
  local BAGS = { [1] = { [3] = setCloak } }
  C_Container = { GetContainerNumSlots = function(b) return BAGS[b] and 3 or 0 end,
    GetContainerItemLink = function(b, s) return BAGS[b] and BAGS[b][s] end }
  GetContainerItemLink = C_Container.GetContainerItemLink
  E[15] = wornCloak
  for k, v in pairs({ ["Dual Wield"] = 1 }) do T[k] = v end
  H.set("SHAMAN", "Dwarf", 40, 500, 120)
  A.HandleSlash("profile enhancement"); A.HandleSlash("gearset enhancement DPS"); A.Invalidate()

  local r = A.CompareItem(setCloak, "enhancement")
  check(r and name(r.wornLink) == "Item701", "182. set cloak in bags should be compared vs the worn [Item701], got [" .. name(r and r.wornLink) .. "]")
  check(r and r.pct and r.pct > 0.5, "182. +10 Agi +1% hit vs +2 Agi should be an upgrade, got " .. tostring(r and r.pct))
  check(r and r.onYou, "182. result should mark the baseline as what you have on")
  -- the breakdown's hit text reads r.c: it must be the set with the worn cloak, not with this one
  local setC = r and r.c and getmetatable(r.c) and getmetatable(r.c).__index
  check(setC and math.abs((setC.hitNow - r.c.hitNow) - 1) < 1e-6,
    "182. r.c should drop the candidate's 1% hit from the set's, got " .. tostring(setC and setC.hitNow) .. " -> " .. tostring(r and r.c and r.c.hitNow))
  -- the same gain as an identical cloak judged against what you wear with no set at all
  A.HandleSlash("gearset enhancement none"); A.Invalidate()
  local plain = A.CompareItem(otherCloak, "enhancement")
  check(r and plain and math.abs(r.pct - plain.pct) < 0.05,
    string.format("182. set cloak vs worn (%.2f%%) should match the same cloak with no set (%.2f%%): hit cap rebased", r and r.pct or -99, plain and plain.pct or -99))
  A.HandleSlash("gearset enhancement DPS"); A.Invalidate()
  -- tooltip: "vs" the worn cloak, without claiming it is the set's
  local lines = hoverLines(setCloak)
  local vs = has(lines, "^%s*vs ")
  check(vs and vs:find("Item701", 1, true), "182. tooltip 'vs' line should name [Item701]: " .. tostring(vs))
  check(vs and not vs:find("DPS set", 1, true), "182. worn cloak is not the set's, 'vs' line must not say 'your DPS set': " .. tostring(vs))
  check(has(lines, "what you have on"), "182. tooltip should say the baseline is what you have on")
  -- a different cloak is still judged against the set's cloak, as before
  local r2 = A.CompareItem(otherCloak, "enhancement")
  check(r2 and name(r2.wornLink) == "Item700" and not r2.onYou, "182. another cloak is still judged vs the set's cloak, got [" .. name(r2 and r2.wornLink) .. "]")
  -- nothing worn in that slot: compared against the empty slot
  E[15] = nil; A.Invalidate()
  local r3 = A.CompareItem(setCloak, "enhancement")
  check(r3 and r3.wornLink == nil and r3.pct > 0, "182. nothing worn: set cloak vs empty slot, got [" .. name(r3 and r3.wornLink) .. "] " .. tostring(r3 and r3.pct))
  -- a ring: the set's ring 1 (in bags) only replaces what is worn in ring slot 1, never the
  -- set's weak ring 2, where the set already counts it
  E[15] = wornCloak
  local ringA = item(710, "INVTYPE_FINGER", "Miscellaneous", { "Finger", "+12 Agility" })
  local ringB = item(711, "INVTYPE_FINGER", "Miscellaneous", { "Finger", "+1 Stamina" })
  local ringC = item(712, "INVTYPE_FINGER", "Miscellaneous", { "Finger", "+8 Agility" })
  SETS[1].items = { [15] = 700, [11] = 710, [12] = 711 }
  local BAG1_SLOT2 = 0x00100000 + 0x00200000 + 1 * 256 + 2
  C_EquipmentSet.GetItemLocations = function() return { [15] = BAG1_SLOT3, [11] = BAG1_SLOT2, [12] = 0x00100000 + 12 } end
  BAGS[1][2] = ringA
  E[11], E[12] = ringC, ringB
  A.Invalidate()
  local rr = A.CompareItem(ringA, "enhancement")
  check(rr and name(rr.wornLink) == "Item712" and rr.onYou and rr.slot == 11,
    "182. set ring 1 should be judged vs the worn ring 1 [Item712], got [" .. name(rr and rr.wornLink) .. "] slot " .. tostring(rr and rr.slot))
  A.HandleSlash("gearset enhancement none")
  C_EquipmentSet = nil; C_Container = nil; GetContainerItemLink = nil
  for k in pairs(E) do E[k] = nil end
  A.Invalidate()
end

------------------------------------------------------------------------
-- #183: items you can't use
------------------------------------------------------------------------
do
  H.set("MAGE", "Human", 40, 50, 200)
  A.HandleSlash("profile fire"); A.Invalidate()
  local plate = item(800, "INVTYPE_CHEST", "Plate", { "Chest", "Plate", "500 Armor", "+20 Intellect" })
  local lines = hoverLines(plate)
  check(has(lines, "your class can't wear Plate"), "183. mage hovering plate should say 'your class can't wear Plate': " .. table.concat(lines, " | "))
  local axe = item(801, "INVTYPE_2HWEAPON", "Two-Handed Axes", { "Two-Hand", "50 - 75 Damage Speed 3.50", "(17.9 damage per second)", "+20 Intellect" })
  lines = hoverLines(axe)
  check(has(lines, "your class can't use Two%-Handed Axes"), "183. mage hovering a 2H axe should say so: " .. table.concat(lines, " | "))
  -- class-restricted: "Classes: Paladin" on a cloth item a mage could otherwise wear
  local token = item(802, "INVTYPE_CHEST", "Cloth", { "Chest", "Cloth", "80 Armor", "+20 Intellect", "Classes: Paladin, Priest" })
  local r, why = A.CompareItem(token)
  check(not r, "183. a Paladin/Priest-only item should not be scored for a mage")
  check(why == "your class can't use this item", "183. reason should be 'your class can't use this item', got " .. tostring(why))
  lines = hoverLines(token)
  check(has(lines, "your class can't use this item"), "183. tooltip should say 'your class can't use this item': " .. table.concat(lines, " | "))
  check(not has(lines, "of your score"), "183. a class-restricted item must not show a score")
  -- listed class: scored as usual (harness UnitClass gives "MAGE"; match ignores case)
  local robe = item(803, "INVTYPE_CHEST", "Cloth", { "Chest", "Cloth", "80 Armor", "+20 Intellect", "Classes: Mage" })
  local r4 = A.CompareItem(robe)
  check(r4 and r4.pct and r4.pct > 0, "183. a Mage-only robe should still be scored for a mage, got " .. tostring(r4 and r4.pct))
end

check(#A.Errs() == 0, "Lua errors: " .. #A.Errs())
if #fails > 0 then error("run171: " .. #fails .. " criteria failed") end
print("run171: character screen - all criteria met")
