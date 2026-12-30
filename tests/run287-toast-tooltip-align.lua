-- run287: the tooltip and the gear-swap toast agree. With an equipment set bound to the
-- profile, the tooltip's headline is against the SET's item while the toast is against what
-- you wore; the tooltip now also prints the worn-item number, and it is the toast's.
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local UI = H.uiMock()
local I, E = H.items, H.equipped
local A = __EC_ALL()
local Q = A.Equip
local function ok(c, msg) if not c then error("run287 FAIL: " .. msg, 0) end end
C_Timer = { After = function() end }
local function item(id, loc, sub, lines)
  I[tostring(id)] = lines; lines.loc = loc; lines.sub = sub
  return "|Hitem:" .. id .. ":0|h[" .. id .. "]|h"
end
H.set("SHAMAN", "Dwarf", 60, 192, 100)
local grot = item(8701, "INVTYPE_HAND", "Mail", { "186 Armor", "+12 Agility", "+12 Intellect" })
local sky = item(8702, "INVTYPE_HAND", "Mail", { "205 Armor", "+9 Stamina", "+9 Intellect", "+6 Spirit",
  "Equip: Increases damage and healing done by magical spells and effects by up to 16." })
local grips = item(8703, "INVTYPE_HAND", "Mail", { "200 Armor", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 18." })
local oldInfo = GetItemInfo
C_EquipmentSet = {
  GetEquipmentSetIDs = function() return { 1 } end,
  GetEquipmentSetInfo = function() return "Healing" end,
  GetItemIDs = function() return { [10] = 8703 } end,
  GetItemLocations = function() return { [10] = 0x200000 + 1 } end,  -- backpack slot 1
}
C_Container = { GetContainerItemLink = function(b, s) if b == 0 and s == 1 then return grips end end,
  GetContainerNumSlots = function(b) return b == 0 and 1 or 0 end }
A.HandleSlash("profile healing")
E[10] = grot
local r = A.CompareItem(sky)
ok(r and r.set and r.wornLink == grips, "tooltip headline is not against the Healing set")

local lines = {}
local tt = { AddLine = function(_, t) lines[#lines + 1] = t end, AddDoubleLine = function() end, Show = function() end }
A.AddCompare(tt, sky)
local shown
for _, l in ipairs(lines) do if l:find("you have on now", 1, true) then shown = l end end
ok(shown and shown:find("[8701]", 1, true), "no worn-item line:\n" .. table.concat(lines, "\n"))

Q.Snapshot()
E[10] = sky
local rec = Q.Flush()
ok(rec and rec.profKey == "healing", "no healing diff")
ok(math.abs(rec.pct - r.pct) > 0.1, "fixture: the two baselines should differ")
ok(shown:find(string.format("%+.1f%%", rec.pct), 1, true), "tooltip '" .. shown .. "' vs toast " .. rec.pct)
ok(GearMeterEquipDiff.who:GetText():find("on your Healing profile", 1, true), "toast does not name its profile")

-- one hand of a pair while a two-hander is on: no number for the item alone
local two = item(8704, "INVTYPE_2HWEAPON", "Two-Handed Maces", { "Two-Hand", "(50.0 damage per second)" })
local mace = item(8705, "INVTYPE_WEAPON", "One-Handed Maces", { "One-Hand", "(40.0 damage per second)" })
local sh = item(8706, "INVTYPE_SHIELD", "Shields", { "Shield", "400 Armor" })
E[16] = two
ok(A.Sets.VsWorn(mace, 16, A.PROFILES.healing) == nil, "one-hander got a number against a two-hander")
-- a two-hander replaces both hands, as in the toast
E[16], E[17] = mace, sh
local want = A.Sets.VsWorn(two, 16, A.PROFILES.healing)
Q.Snapshot(); E[16], E[17] = two, nil
rec = Q.Flush()
ok(want and math.abs(want - rec.pct) < 0.05, "two-hander: tooltip " .. tostring(want) .. " vs toast " .. tostring(rec and rec.pct))
print("run287 ok: " .. shown .. " / toast " .. string.format("%+.1f%%", rec.pct))
