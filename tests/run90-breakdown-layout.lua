-- run90: issues #146 and #147, the Shift breakdown panel.
-- #146: since #136 the panel is as wide as the tooltip, but the value column (+279.5,
--   +12.4% overall...) was left where the game put it for the panel's natural width, far
--   outside the panel. Each value must sit against the panel's right edge, minus padding.
-- #147: the item's special lines the score doesn't count (Chance on hit:, Use:, Equip:
--   lines no pattern reads) are listed greyed; lines that are scored are not repeated.
-- Repro: Brain Hacker (verbatim tooltip text) vs Mograine's Might, Enhancement shaman.
local H = dofile("./harness.lua")
local I = H.items
local A = __EC_ALL()
local function ok(c, msg) if not c then error("run90 FAIL: " .. msg, 0) end end

local function item(id, loc, sub, lines)
  I[tostring(id)] = lines; lines.loc = loc; lines.sub = sub
  return "|Hitem:" .. id .. ":0|h[" .. id .. "]|h"
end
H.set("SHAMAN", "Orc", 55, 1000, 0)
local CRIT = "Equip: Improves your chance to get a critical strike by 1.0%."
local PROC = "Chance on hit: Wounds the target's head, dealing 200 to 300 Physical damage, and increasing the casting time of all spells by 30% for 30 sec."
local brain = item(9220, "INVTYPE_2HWEAPON", "Two-Handed Axes", {
  "Binds when equipped", "Two-Hand", "158 - 238 Damage", "(56.6 damage per second)",
  "+16 Stamina", CRIT, PROC, "Requires Level 55",
})
local trinket = item(9221, "INVTYPE_TRINKET", "Miscellaneous", {
  "Equip: Increases your movement speed slightly.", "Equip: +20 Attack Power.",
  "Use: Increases your attack speed by 10% for 20 sec. (2 Min Cooldown)",
  "Equip: +30 Attack Power against Undead.",
  "(2) Set: Improves your chance to hit by 1%.",
})

-- #147, parse side: what the score didn't read is kept, what it did read is not
local st = A.ParseItem(brain)
local un = st._unscored or {}
local function has(list, s) for _, x in ipairs(list) do if x == s then return true end end end
ok(has(un, PROC), "chance-on-hit line not kept as unscored")
ok(not has(un, CRIT), "scored crit line listed as unscored")
ok(#un == 1, "Brain Hacker should have exactly 1 unscored line, has " .. #un)
local tu = A.ParseItem(trinket)._unscored or {}
ok(has(tu, "Use: Increases your attack speed by 10% for 20 sec. (2 Min Cooldown)"), "Use: line missing")
ok(has(tu, "Equip: Increases your movement speed slightly."), "unread Equip: line missing")
ok(not has(tu, "Equip: +20 Attack Power."), "scored Equip: line listed")
ok(not has(tu, "Equip: +30 Attack Power against Undead."), "conditional line (already disclosed) listed")
ok(#tu == 2, "trinket should have 2 unscored lines, has " .. #tu)

-- the panel, with fake FontStrings that record their anchors
local bd, Build, Set = A.BDPanel()
local W = 300
local width
bd.SetWidth = function(_, w) width = w end
bd.GetWidth = function() return width end
bd.SetHeight = function() end
local added = {}
bd.AddLine = function(_, s) added[#added + 1] = { l = s } end
bd.AddDoubleLine = function(_, a, b) added[#added + 1] = { l = a, r = b } end
bd.NumLines = function() return #added end
bd.Show = function() end
local fsl = {}
local function fs(i, side)
  local f = { pts = {} }
  f.IsShown = function() local a = added[i]; return a and (side == "l" or a.r ~= nil) end
  f.GetText = function() local a = added[i]; return a and a[side] end
  f.GetStringWidth = function() return side == "r" and 60 or 500 end
  f.GetStringHeight = function() return 12 end
  f.SetWidth = function(self, w) self.w = w end
  f.SetWordWrap = function() end
  f.SetJustifyH = function(self, j) self.just = j end
  f.ClearAllPoints = function(self) self.pts = {} end
  f.SetPoint = function(self, p, rel, rp, x, y) self.pts[#self.pts + 1] = { p, rel, rp, x or 0, y or 0 } end
  return f
end
for i = 1, 40 do
  _G["GearMeterBreakdownTipTextLeft" .. i] = fs(i, "l")
  _G["GearMeterBreakdownTipTextRight" .. i] = fs(i, "r")
end
local owner = { IsShown = function() return true end, GetWidth = function() return W end,
  GetLeft = function() return 10 end, GetBottom = function() return 500 end,
  GetFrameLevel = function() return 1 end }
local rows = { { "wdps", 279.5, "+17.8 weapon DPS" }, { "int", -26.8, "-16 Intellect (-18 AP, -240 mana)" },
  { "critp", 11.4, "+1.0% crit" }, { "sta", 0.3, "+2 Stamina" } }
Set(owner, rows, A.PROFILES.enhancement, brain)
Build()

-- #146: every value FontString is pinned to the panel's right edge, inside it
local nRight = 0
for i = 1, #added do
  if added[i].r then
    nRight = nRight + 1
    local r, l = _G["GearMeterBreakdownTipTextRight" .. i], _G["GearMeterBreakdownTipTextLeft" .. i]
    local horiz
    for _, p in ipairs(r.pts) do if p[1]:find("RIGHT") then horiz = p end end
    ok(horiz and horiz[2] == bd and horiz[3]:find("RIGHT") and horiz[4] < 0 and horiz[4] >= -20,
      "row " .. i .. " value not anchored inside the panel's right edge")
    ok(l.w and 10 + l.w + 60 <= W, "row " .. i .. " left text overlaps the value column")
  end
end
ok(nRight >= #rows, "expected a value on every stat row, got " .. nRight)

-- #147, panel side: the chance-on-hit line is listed once, greyed; the crit line is not
local procN, critN = 0, 0
for _, a in ipairs(added) do
  local plain = (a.l or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  if plain == PROC then procN = procN + 1; ok(a.l:find("|cff999999", 1, true), "unscored line not greyed") end
  if plain:find("critical strike", 1, true) then critN = critN + 1 end
end
ok(procN == 1, "chance-on-hit line shown " .. procN .. " times, want 1")
ok(critN == 0, "scored crit line repeated as text")
print("run90 ok")
