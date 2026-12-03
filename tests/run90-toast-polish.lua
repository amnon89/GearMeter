-- run90: toast polish (#149). The equip toast carries the addon icon, its item names are real
-- item links (hover = tooltip, click = SetItemRef, so shift-click inserts in chat), Options has
-- a toast on/off and a lock/unlock checkbox, and unlocking before any swap previews with two
-- equipped item links instead of "(empty) replaces (empty)".
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local UI = H.uiMock()
C_Timer = { After = function() end }
local tip = {}
GameTooltip = { SetOwner = function(_, o) tip.owner = o end, SetHyperlink = function(_, l) tip.link = l end,
  Show = function() tip.shown = true end, Hide = function() tip.shown = false end }
local clicked
SetItemRef = function(link, text, btn) clicked = { link = link, text = text, btn = btn } end
local I, E = H.items, H.equipped
local A = __EC_ALL()
local Q = A.Equip
local DB = GearMeterDB
local function ok(c, msg) if not c then error("run90 FAIL: " .. msg, 0) end end
local function item(id, loc, lines)
  I[tostring(id)] = lines; lines.loc = loc; lines.sub = "Leather"
  return "|cff1eff00|Hitem:" .. id .. ":0|h[" .. id .. "]|h|r"
end
H.set("SHAMAN", "Dwarf", 30, 192, 0)
local plain = item(7757, "INVTYPE_HAND", { "+4 Stamina", "+6 Agility" })
local big = item(7758, "INVTYPE_HAND", { "+10 Attack Power", "+5 Agility" })
local belt = item(7759, "INVTYPE_WAIST", { "+5 Stamina" })

-- unlock with nothing equipped: plain "Drag to move", no "(empty)"
DB.equipDiffLock = true
UI.slash("toast unlock")
local f = GearMeterEquipDiff
ok(f and f:IsShown(), "unlock showed no toast")
ok(not (f.title:GetText() .. f.delta:GetText()):find("(empty)", 1, true), "empty preview shows (empty)")
ok((f.title:GetText() .. f.delta:GetText()):find("Drag to move", 1, true), "no 'Drag to move' fallback: " .. f.title:GetText() .. "/" .. f.delta:GetText())
UI.slash("toast lock")

-- unlock with two equipped items and no swap yet: "[A] replaces [B]" with real links
E[10] = plain; E[6] = belt
ok(Q.last == nil, "a swap is already recorded")
UI.slash("toast unlock")
local t = f.title:GetText()
ok(t:find("|Hitem:", 1, true) and f.repl:GetText() == "replaces" and f.old:GetText():find("|Hitem:", 1, true), "preview lacks links: " .. t)
ok(not t:find("(empty)", 1, true), "preview shows (empty): " .. t)
ok(t:find(plain, 1, true) or t:find(belt, 1, true), "preview does not use an equipped link: " .. t)
ok(f.old:GetText() ~= t, "old line repeats the new item")
UI.slash("toast lock")

-- icon dropped (#208)
ok(not f.icon, "toast still has an icon texture")

-- real swap: title holds both links; the frame takes hyperlink events and stays a plain Frame
E[10] = plain; Q.Snapshot(); E[10] = big
local rec = Q.Flush()
ok(rec and f:IsShown(), "no toast after a swap")
t = f.title:GetText()
ok(t == big and f.old:GetText() == plain, "new/old lines wrong: " .. t .. " / " .. tostring(f.old:GetText()))
ok(f.__hl, "toast does not take hyperlinks")
ok(f.__kind == "Frame", "toast is not a plain Frame")
f:GetScript("OnHyperlinkEnter")(f, "item:7758:0")
ok(tip.link == "item:7758:0" and tip.shown, "hover did not show the item tooltip")
f:GetScript("OnHyperlinkLeave")(f)
ok(tip.shown == false, "leaving the link left the tooltip up")
f:GetScript("OnHyperlinkClick")(f, "item:7758:0", "[x]", "LeftButton")
ok(clicked and clicked.link == "item:7758:0" and clicked.btn == "LeftButton", "click did not go to SetItemRef")

-- Options checkboxes
UI.slash("")
A.SetTab(1); A.RefreshWindow()
local on, lock = _G.GearMeterOptToast, _G.GearMeterOptToastLock
ok(on, "no GearMeterOptToast checkbox")
ok(lock, "no GearMeterOptToastLock checkbox")
ok(on:GetChecked() == true, "toast box not ticked by default")
ok(lock:GetChecked() == false, "lock-to-move box ticked while locked")
UI.check(on, false); ok(DB.equipDiff == false, "unticking the toast box left it on")
UI.check(on, true); ok(DB.equipDiff == true, "ticking the toast box left it off")
UI.check(lock, true); ok(DB.equipDiffLock == false, "unlock box did not unlock")
ok(f:IsShown(), "unlocking from Options showed no toast to move")
UI.check(lock, false); ok(DB.equipDiffLock == true, "unticking the unlock box did not lock")
print("run90 OK")
