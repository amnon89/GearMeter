-- run85: Baganator corner widget "GearMeter: upgrade %" shows +N% on bag items at/above the
-- threshold, nothing below it, and fills in items whose data wasn't ready at first draw.
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E = H.items, H.equipped
local UI = H.uiMock()  -- frames that keep text, so corner:SetText can be read back
local function ok(c, msg) if not c then error("run85 FAIL: " .. msg, 0) end end
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc = loc; I[tostring(id)].sub = sub; return "|Hitem:" .. id .. ":0|h[" .. id .. "]|h" end

-- timers queue up; the test fires them
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function flush() local t = timers; timers = {}; for _, fn in ipairs(t) do fn() end end

-- Baganator mock with the real contract: onInit(button) returns the corner font string;
-- onUpdate(corner, details) returns true when it shows something. nil = not ready, and
-- Baganator only asks again when the addon calls RequestItemButtonsRefresh.
local widget, buttons, registered = nil, {}, 0
local function draw(b)
  local shown = widget.onUpdate(b.corner, { itemLink = b.link })
  b.shown = shown
end
Baganator = { API = {
  RegisterUpgradePlugin = function() end,
  RegisterCornerWidget = function(label, id, onUpdate, onInit)
    registered = registered + 1
    widget = { label = label, id = id, onUpdate = onUpdate, onInit = onInit }
  end,
  RequestItemButtonsRefresh = function() for _, b in ipairs(buttons) do draw(b) end end,
} }

local A = __EC_ALL()
H.fire("PLAYER_LOGIN")
ok(widget and widget.label == "GearMeter: upgrade %", "setup: corner widget not registered")
GearMeterDB.bags = true
GearMeterDB.bagThreshold = 1
H.set("SHAMAN", "Orc", 60, 2, 0)
A.HandleSlash("profile enhancement")

local worn = item(101, "INVTYPE_CHEST", "Leather", { "10 Armor", "Equip: +10 Attack Power." })
E[5] = worn
local big = item(102, "INVTYPE_CHEST", "Leather", { "10 Armor", "Equip: +80 Attack Power." })
local same = item(103, "INVTYPE_CHEST", "Leather", { "10 Armor", "Equip: +10 Attack Power." })
local late = item(104, "INVTYPE_CHEST", "Leather", { "10 Armor", "Equip: +90 Attack Power." })
A.Invalidate()

local function button(link)
  local holder = CreateFrame("Frame")
  local b = { link = link, corner = widget.onInit(holder) }
  buttons[#buttons + 1] = b
  return b
end

-- the upgrade shows +N%
local bBig = button(big)
draw(bBig)
local pct = A.CompareItem(big).pct
ok(pct and pct >= 1, "setup: item should be an upgrade, pct=" .. tostring(pct))
ok(bBig.shown == true, "upgrade above the threshold: widget did not report shown")
ok(bBig.corner:GetText() == string.format("+%.0f%%", pct), "upgrade text is '" .. tostring(bBig.corner:GetText()) .. "', want +" .. string.format("%.0f", pct) .. "%")

-- below the threshold: no text
local bSame = button(same)
draw(bSame)
ok(bSame.shown == false and (bSame.corner:GetText() or "") == "", "item below the threshold shows '" .. tostring(bSame.corner:GetText()) .. "'")

-- an item whose tooltip data hasn't loaded at first draw: nothing yet, then +N% via refresh
local realTip = C_TooltipInfo.GetHyperlink
local loaded = false
C_TooltipInfo.GetHyperlink = function(key, ...)
  if key:find("item:104", 1, true) and not loaded then return nil end
  return realTip(key, ...)
end
A.Invalidate()
timers = {}
local bLate = button(late)
draw(bLate)
ok(bLate.shown == nil and (bLate.corner:GetText() or "") == "", "not-ready item should show nothing at first draw")
ok(#timers > 0, "not-ready item scheduled no refresh, so Baganator would never ask again")
loaded = true
flush()
local latePct = A.CompareItem(late).pct
ok(bLate.shown == true and bLate.corner:GetText() == string.format("+%.0f%%", latePct),
  "after scores are ready the late item shows '" .. tostring(bLate.corner:GetText()) .. "'")

-- one item never loads while scored items sit beside it: refreshes stay bounded
local never = item(105, "INVTYPE_CHEST", "Leather", { "10 Armor", "Equip: +95 Attack Power." })
local late2 = item(106, "INVTYPE_CHEST", "Leather", { "10 Armor", "Equip: +85 Attack Power." })
local loaded2 = false
local realTip2 = C_TooltipInfo.GetHyperlink
C_TooltipInfo.GetHyperlink = function(key, ...)
  if key:find("item:105", 1, true) then return nil end
  if key:find("item:106", 1, true) and not loaded2 then return nil end
  return realTip2(key, ...)
end
A.Invalidate()
timers = {}
local refreshes = 0
local realRefresh = Baganator.API.RequestItemButtonsRefresh
Baganator.API.RequestItemButtonsRefresh = function() refreshes = refreshes + 1; realRefresh() end
local bNever, bLate2 = button(never), button(late2)
bBig.corner:SetText("") ; bSame.corner:SetText("")
-- first draw of the bag view: scored items show, the two unloaded ones don't
draw(bBig); draw(bSame); draw(bNever); draw(bLate2)
ok(bBig.shown == true and bNever.shown == nil and bLate2.shown == nil, "first draw: unexpected shown states")
ok((bNever.corner:GetText() or "") == "" and (bLate2.corner:GetText() or "") == "", "unready items show text at first draw")
loaded2 = true
for _ = 1, 30 do flush() end
local late2Pct = A.CompareItem(late2).pct
ok(bLate2.shown == true and bLate2.corner:GetText() == string.format("+%.0f%%", late2Pct),
  "item scored after first draw shows '" .. tostring(bLate2.corner:GetText()) .. "'")
ok(bBig.corner:GetText() == string.format("+%.0f%%", pct), "scored item lost its text after refreshes")
ok((bNever.corner:GetText() or "") == "" and bNever.shown == nil, "never-loading item should stay blank")
ok(refreshes > 0 and refreshes <= 5, "refreshes must be bounded (<=5), got " .. refreshes)
ok(#timers == 0, "refresh timer still pending after the cap")
print("run85 ok")
