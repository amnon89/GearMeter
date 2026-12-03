-- run88: issue #87. The Shift breakdown panel must be exactly as wide as the tooltip above it,
-- with rows wrapped to fit, and follow the tooltip when it resizes.
local H = dofile("./harness.lua")
local A = __EC_ALL()
local function ok(c, msg) if not c then error("run88 FAIL: " .. msg, 0) end end
local bd, Build, Set, watcher = A.BDPanel()
local width, height = nil, nil
bd.SetWidth = function(_, w) width = w end
bd.SetHeight = function(_, h) height = h end
bd.NumLines = function() return 2 end
bd.AddLine = function() end
bd.AddDoubleLine = function() end
local function fs(txt, sw, sh)
  local f = { w = nil, wrap = false }
  f.IsShown = function() return true end
  f.GetText = function() return txt end
  f.GetStringWidth = function() return sw end
  f.GetStringHeight = function() return sh end
  f.SetWidth = function(self, w) self.w = w end
  f.SetWordWrap = function(self, v) self.wrap = v end
  return f
end
local l1, r1 = fs("long row", 400, 24), fs("+1.0", 30, 12)
GearMeterBreakdownTipTextLeft1, GearMeterBreakdownTipTextRight1 = l1, r1
GearMeterBreakdownTipTextLeft2, GearMeterBreakdownTipTextRight2 = fs("b", 20, 12), nil
local ownerW = 300
local owner = { IsShown = function() return true end, GetWidth = function() return ownerW end,
  GetLeft = function() return 10 end, GetBottom = function() return 500 end,
  GetFrameLevel = function() return 1 end }
Set(owner, {}, A.PROFILES.enhancement, nil)
Build()
ok(width == 300, "panel width is " .. tostring(width) .. ", owner is 300")
ok(l1.w and l1.w <= 300 - 20 - 30 and l1.wrap, "wide row not wrapped inside the panel")
ok(height and height >= 20 + 24 + 12, "height not taken from wrapped lines: " .. tostring(height))
ownerW = 250
bd.IsShown = function() return true end
-- re-sync when the owner resizes
local OnUpdate = bd.GMTick
-- IsShiftKeyDown is a game global
IsShiftKeyDown = function() return true end
OnUpdate()
ok(width == 250, "panel did not follow owner resize: " .. tostring(width))
-- owner drawn at 1.2x scale: the panel (scale 1) must take 1.2x the width
bd.GetEffectiveScale = function() return 1 end
owner.GetEffectiveScale = function() return 1.2 end
ownerW = 250; bd.gmWidth = nil
bd.GMSync()
ok(math.abs(width - 300) < 0.01, "scale not carried over: " .. tostring(width))
print("run88 ok")
