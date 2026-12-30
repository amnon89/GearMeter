-- run92: issue #158. The Shift breakdown panel must never cover the item tooltip or the
-- game's comparison tooltips: below if it fits, else above, else beside.
local H = dofile("./harness.lua")
local A = __EC_ALL()
local function ok(c, msg) if not c then error("run92 FAIL: " .. msg, 0) end end
UIParent.GetHeight = function() return 1080 end
UIParent.GetWidth = function() return 1920 end
H.set("SHAMAN", "Orc", 55, 1000, 0)

local bd, Build, Set = A.BDPanel()
local PH, PW = 150, 300
bd.GetHeight = function() return PH end
bd.GetWidth = function() return PW end
bd.SetHeight = function() end
bd.SetWidth = function() end
bd.AddLine = function() end
bd.AddDoubleLine = function() end
bd.NumLines = function() return 0 end
bd.Show = function() end
local pts
bd.ClearAllPoints = function() pts = nil end
bd.SetPoint = function(_, p, _, _, x, y) pts = { p = p, x = x, y = y } end

local function frame(l, b, r, t)
  return { IsShown = function() return true end, GetLeft = function() return l end,
    GetBottom = function() return b end, GetRight = function() return r end,
    GetTop = function() return t end, GetWidth = function() return r - l end,
    GetFrameLevel = function() return 1 end }
end
-- panel rectangle from the recorded anchor
local function rect()
  local x, y = pts.x, pts.y
  if pts.p == "TOPLEFT" then return x, y - PH, x + PW, y end
  if pts.p == "BOTTOMLEFT" then return x, y, x + PW, y + PH end
  if pts.p == "TOPRIGHT" then return x - PW, y - PH, x, y end
end
local function overlap(a, b)
  local l1, b1, r1, t1 = a(); local l2, b2, r2, t2 = b()
  return l1 < r2 and l2 < r1 and b1 < t2 and b2 < t1
end
local function run(owner, shop)
  ShoppingTooltip1, ShoppingTooltip2, ShoppingTooltip3 = shop and shop[1], shop and shop[2], nil
  Set(owner, {}, A.PROFILES.enhancement, nil)
  Build()
  ok(pts, "no anchor set")
  for _, f in ipairs({ owner, shop and shop[1], shop and shop[2] }) do
    if f then
      ok(not overlap(rect, function() return f:GetLeft(), f:GetBottom(), f:GetRight(), f:GetTop() end),
        "panel overlaps a tooltip (anchor " .. pts.p .. " " .. pts.x .. "," .. pts.y .. ")")
    end
  end
end

-- normal case: room below -> just under the tooltip, as before
run(frame(100, 600, 400, 800))
ok(pts.p == "TOPLEFT" and pts.y == 598 and pts.x == 100, "mid-screen: not directly below")
-- tooltip near the screen bottom: no room below -> above, no overlap
run(frame(100, 40, 400, 240))
ok(pts.p == "BOTTOMLEFT" and pts.y == 242, "bottom of screen: not placed above the tooltip")
-- with comparison tooltips: above the highest of them
run(frame(100, 40, 400, 240), { frame(410, 20, 710, 500), frame(720, 30, 1020, 260) })
ok(pts.p == "BOTTOMLEFT" and pts.y == 502, "comparison tooltips: not above the highest")
-- tall tooltip, no room above or below -> beside (right of the rightmost)
run(frame(100, 40, 400, 1060))
ok(pts.p == "TOPLEFT" and pts.x == 402, "tall tooltip: not beside on the right")
-- ...and on the left when the right edge is too close to the screen edge
run(frame(1500, 40, 1850, 1060))
ok(pts.p == "TOPRIGHT" and pts.x == 1498, "tall tooltip at right edge: not beside on the left")
-- a tall equipped tooltip off to the side: stay right under the item, no gap
run(frame(310, 600, 720, 900), { frame(5, 300, 300, 900) })
ok(pts.p == "TOPLEFT" and pts.y == 598, "side tooltip pushed the panel down")
print("run92 ok")
