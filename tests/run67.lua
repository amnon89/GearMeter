-- Equipment-set item sitting in BAGS must keep its random suffix. Enhancement shaman judged
-- against set "DPS"; the set Back slot is Pillager's Cloak of the Tiger (+4 Str +4 Agi) in bags,
-- while the player wears Imperial Cloak. The Vanilla/Era client has no EquipmentManager_UnpackLocation;
-- GetItemLocations returns packed numbers (PLAYER 0x100000, BAGS 0x200000, bag*256+slot / worn slot).
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(key, loc, sub, lines) I[key] = lines; I[key].loc = loc; I[key].sub = sub end
local A = __EC_ALL()
function GetCritChance() return 10 end
function UnitHealthMax() return 2500 end

item("700", "INVTYPE_CLOAK", "Cloth", { "22 Armor" })                                   -- base cloak, no stats
item("700s", "INVTYPE_CLOAK", "Cloth", { "22 Armor", "+4 Strength", "+4 Agility" })     -- of the Tiger
item("701", "INVTYPE_CLOAK", "Cloth", { "27 Armor", "+8 Agility", "+3 Stamina" })       -- Imperial Cloak
item("702", "INVTYPE_CLOAK", "Cloth", { "22 Armor", "+4 Strength", "+4 Agility" })      -- other cloak, same stats as the set's
local baseLink = "|Hitem:700:0|h[Pillager's Cloak]|h"
local suffLink = "|Hitem:700:0:0:0:0:0:1133|h[Pillager's Cloak of the Tiger]|h"
local wornLink = "|Hitem:701:0|h[Imperial Cloak]|h"
local otherLink = "|Hitem:702:0|h[Twin Stat Cloak]|h"
I["700::0:0:0:0:1133"] = I["700s"]       -- item string of the suffixed link (as in run40)

local WORN_SET_LINK = "|Hitem:703:0:0:0:0:0:1133|h[Worn Tiger Cloak of the Tiger]|h"
item("703", "INVTYPE_CLOAK", "Cloth", { "22 Armor" })
item("703s", "INVTYPE_CLOAK", "Cloth", { "22 Armor", "+4 Strength", "+4 Agility" })
I["703::0:0:0:0:1133"] = I["703s"]

local SETS = { [1] = { name = "DPS", items = { [15] = 700 } } }
local LOCS = { [15] = 4242 }
C_EquipmentSet = { GetEquipmentSetIDs = function() return { 1 } end,
  GetEquipmentSetInfo = function(id) return SETS[id].name end,
  GetItemIDs = function(id) return SETS[id].items end,
  GetItemLocations = function(id) return LOCS end }
GetItemInfo = function(id) if id == 700 then return nil, baseLink end if id == 703 then return nil, WORN_SET_LINK end end
local BAGS = { [1] = { [3] = suffLink } }
C_Container = { GetContainerNumSlots = function(b) return BAGS[b] and 3 or 0 end,
  GetContainerItemLink = function(b, s) return BAGS[b] and BAGS[b][s] end }
GetContainerItemLink = C_Container.GetContainerItemLink
E[15] = wornLink

-- the Vanilla/Era client has no EquipmentManager_UnpackLocation at all
EquipmentManager_UnpackLocation = nil
local PLAYER, BAGSF = 0x00100000, 0x00200000
local BAG1_SLOT3 = PLAYER + BAGSF + 1 * 256 + 3   -- bag 1, slot 3 of your bags
local WORN_BACK = PLAYER + 15
LOCS[15] = BAG1_SLOT3
for k, v in pairs({ ["Dual Wield"] = 1 }) do T[k] = v end
H.set("SHAMAN", "Dwarf", 40, 500, 120)
A.HandleSlash("profile enhancement"); A.HandleSlash("gearset enhancement DPS")

local fails = {}
local function check(ok, msg) if not ok then fails[#fails + 1] = msg; print("FAIL: " .. msg) end end
local function name(l) return l and (l:match("%[(.-)%]") or l) or "nothing" end
local function reset() if A.Invalidate then A.Invalidate() end end

-- 1, 2, 3: real packed location for bag 1 slot 3
LOCS[15] = BAG1_SLOT3; reset()
local g = A.Sets.Gear(1)
local got = g and g[15]
print("set back resolved to:", name(got))
check(got == suffLink, "1. set cloak in bags should resolve to [Pillager's Cloak of the Tiger], got [" .. name(got) .. "]")
local r = A.CompareItem(suffLink, "enhancement")
print(string.format("hover suffixed cloak vs set: %s%.1f%% / %s (vs %s)", (r and (r.pct or 0) >= 0) and "+" or "",
  r and r.pct or 0, tostring(r and r.score), name(r and r.wornLink)))
-- since #182 the set's own item in your bags is judged against what you wear, not itself
check(r and r.wornLink and name(r.wornLink) == "Imperial Cloak" and r.onYou,
  "1. hovering the set's own cloak should compare vs the worn [Imperial Cloak], got [" .. name(r and r.wornLink) .. "]")
check(r and r.pct and math.abs(r.pct) > 0.1, "2. the set's cloak vs the worn one should not read ~0 (itself), got " .. tostring(r and r.pct))
local r3 = A.CompareItem(otherLink, "enhancement")
print("other cloak with identical stats vs set:", r3 and r3.pct)
check(r3 and math.abs(r3.pct or 0) < 1, "3. a cloak with the set cloak's stats should be ~0 (Str+Agi in baseline), got " .. tostring(r3 and r3.pct))

-- 4: no usable locations from the client: the suffixed cloak in bag 1 slot 3 must be found by scanning bags
LOCS[15] = nil; reset()
g = A.Sets.Gear(1)
check(g and g[15] == suffLink, "4. no locations: set cloak should be found in the bags with its suffix, got [" .. name(g and g[15]) .. "]")
C_EquipmentSet.GetItemLocations = nil; reset()
g = A.Sets.Gear(1)
check(g and g[15] == suffLink, "4b. no GetItemLocations at all: set cloak should be found in the bags with its suffix, got [" .. name(g and g[15]) .. "]")
C_EquipmentSet.GetItemLocations = function(id) return LOCS end

-- 5: worn set item via packed worn location
LOCS[15] = WORN_BACK; BAGS[1][3] = nil; E[15] = suffLink; reset()
g = A.Sets.Gear(1)
check(g and g[15] == suffLink, "5. worn set item should resolve to the worn suffixed link, got [" .. name(g and g[15]) .. "]")

-- 6
check(#A.Errs() == 0, "6. Lua errors: " .. #A.Errs())

if #fails > 0 then error("run67: " .. #fails .. " criteria failed") end
print("run67: set item in bags keeps suffix - all criteria met")
