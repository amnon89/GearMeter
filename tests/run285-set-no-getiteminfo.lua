-- WoW Forever has no global GetItemInfo, only C_Item.GetItemInfo. A saved set holding an
-- item that is neither worn nor in the bags must still resolve, not throw.
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local E = H.equipped
assert(GetItemInfo == nil, "the harness must not provide a global the client lacks")
local A = __EC_ALL()
local function link(id, suffix) return "|Hitem:" .. id .. ":0:0:0:0:0:" .. (suffix or 0) .. "|h[" .. id .. "]|h" end
-- 501: only the client's item data knows it. 502: no data at all. 503: worn, with a suffix.
H.byID(function(id) if id == 501 then return "Stored Helm", link(501) end end)
local asked = {}
C_Item.RequestLoadItemDataByID = function(id) asked[id] = true end
E[16] = link(503, 77)
C_EquipmentSet = {
  GetItemIDs = function() return { [1] = 501, [11] = 502, [16] = 503 } end,
  GetItemLocations = function() return { [1] = -1, [11] = -1, [16] = -1 } end,
}
local gear, missing = A.Sets.Gear(3)
assert(gear[1] == link(501), "set item we don't hold comes from C_Item: " .. tostring(gear[1]))
assert(gear[16] == link(503, 77), "the worn copy keeps its suffix")
assert(gear[11] == nil, "an item with no data is left out")
assert(missing == 1, "one unread slot, got " .. tostring(missing))
assert(asked[502] and not asked[501] and not asked[503], "only the unread item is requested")
assert(A.Sets.Awaited(502), "the unread item is awaited")
print("set gear resolves without a global GetItemInfo")
