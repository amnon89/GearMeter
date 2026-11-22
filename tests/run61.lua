-- run61: the on-screen spell counter opens beside the UpgradeScout window until the player has placed it
local H = dofile("./harness.lua")
local UI = H.uiMock()
-- the spell being tracked must be one the player knows (track-name validation)
C_Spell = { GetSpellInfo = function(x)
  if x == 403 or tostring(x):lower() == "lightning bolt" then return { spellID = 403, name = "Lightning Bolt" } end
end, GetSpellName = function(id) if id == 403 then return "Lightning Bolt" end end }
IsPlayerSpell = function(id) return id == 403 end
local A = __EC_ALL()
local DB = UpgradeScoutDB
local failures = {}
local function section(fn) local s, e = pcall(fn); if not s then failures[#failures + 1] = tostring(e) end end
local function ok(c, msg) if not c then error("run61 FAIL: " .. msg, 0) end end

UI.slash("")
local win = UpgradeScoutFrame
ok(win and win:IsShown(), "/us did not open the window")

local function describe(p)
  if not p then return "no anchor set" end
  return string.format("%s of %s at %s (%s, %s)", tostring(p.point),
    p.rel == UIParent and "UIParent" or p.rel == UpgradeScoutFrame and "UpgradeScoutFrame" or tostring(p.rel),
    tostring(p.relPoint), tostring(p.x), tostring(p.y))
end
-- start tracking from scratch with the window open or closed and the window's right/left edge at given x
local function start(opts)
  UI.slash("track off")
  DB.trackX, DB.trackY = opts.x, opts.y
  UI.geom.UpgradeScoutFrame = { left = opts.left or 360, right = opts.right or 1000, top = 800, bottom = 300 }
  if opts.open then win:Show() else win:Hide() end
  UI.slash("track Lightning Bolt")
  local f = UpgradeScoutTrack
  ok(f, "tracking did not create UpgradeScoutTrack")
  return f, UI.lastPoint(f)
end

-- criterion 1: beside the window, never dragged
section(function()
  local f, p = start({ open = true, left = 960, right = 1600 })
  ok(p and p.point == "TOPLEFT" and p.rel == UpgradeScoutFrame and p.relPoint == "TOPRIGHT",
    "criterion 1: with room on the right the counter is anchored " .. describe(p) .. ", want TOPLEFT of UpgradeScoutFrame's TOPRIGHT")
  ok(p.x > 0 and p.x <= 40, "criterion 1: gap to the window is " .. tostring(p.x) .. ", want a small positive number")
end)
section(function()
  local f, p = start({ open = true, left = 1100, right = 1750 })   -- 1750 + gap + 190 is past 1920
  ok(p and p.point == "TOPRIGHT" and p.rel == UpgradeScoutFrame and p.relPoint == "TOPLEFT",
    "criterion 1: with no room on the right the counter is anchored " .. describe(p) .. ", want TOPRIGHT of UpgradeScoutFrame's TOPLEFT")
  ok(p.x < 0 and p.x >= -40, "criterion 1: gap to the window is " .. tostring(p.x) .. ", want a small negative number")
end)

-- criterion 2: a saved position wins, window open or not
section(function()
  for _, open in ipairs({ true, false }) do
    local f, p = start({ open = open, x = 55, y = -70 })
    ok(p and p.point == "CENTER" and p.rel == UIParent and p.relPoint == "CENTER" and p.x == 55 and p.y == -70,
      "criterion 2: with a saved position (window " .. (open and "open" or "closed") .. ") the counter is at " .. describe(p) .. ", want CENTER of UIParent at (55, -70)")
  end
end)

-- criterion 3: no saved position, window closed: the old default
section(function()
  local f, p = start({ open = false })
  ok(p and p.point == "CENTER" and p.rel == UIParent and p.relPoint == "CENTER" and p.x == 260 and p.y == 160,
    "criterion 3: with the window closed the counter is at " .. describe(p) .. ", want CENTER of UIParent at (260, 160)")
end)

-- criterion 4: clamped to the screen
section(function()
  local f = start({ open = true })
  ok(f:IsClampedToScreen(), "criterion 4: the counter is not clamped to the screen")
end)

-- criterion 5: dragging saves the position, and the next start uses it
section(function()
  local f = start({ open = true })
  local drag = f:GetScript("OnDragStop")
  ok(drag, "criterion 5: the counter has no OnDragStop")
  UI.geom.UpgradeScoutTrack = { left = 905, right = 1095, top = 620, bottom = 580 }   -- centre (1000, 600); screen centre (960, 540)
  drag(f)
  ok(type(DB.trackX) == "number" and type(DB.trackY) == "number",
    "criterion 5: dragging saved " .. tostring(DB.trackX) .. ", " .. tostring(DB.trackY))
  local sx, sy = DB.trackX, DB.trackY
  UI.slash("track off")
  UI.slash("track Lightning Bolt")
  local p = UI.lastPoint(UpgradeScoutTrack)
  ok(p and p.point == "CENTER" and p.rel == UIParent and p.x == sx and p.y == sy,
    "criterion 5: after dragging, the next start is at " .. describe(p) .. ", want CENTER of UIParent at the saved (" .. sx .. ", " .. sy .. ")")
end)

if #failures > 0 then error(table.concat(failures, "\n"), 0) end
print("run61 ok")
