-- run177: upgrade toast polish (#177: #207 top padding, #208 no icon, #209 three lines,
-- #210 fade in + count-up, #211 no border and a horizontal 0%-50%-0% black gradient).
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local UI = H.uiMock()
C_Timer = { After = function() end }
local I, E = H.items, H.equipped
local A = __EC_ALL()
local Q = A.Equip
local function ok(c, msg) if not c then error("run177 FAIL: " .. msg, 0) end end
local function item(id, loc, lines)
  I[tostring(id)] = lines; lines.loc = loc; lines.sub = "Leather"
  return "|Hitem:" .. id .. ":0|h[" .. id .. "]|h"
end
H.set("SHAMAN", "Dwarf", 30, 192, 0)
local plain = item(7757, "INVTYPE_HAND", { "+4 Stamina", "+6 Agility" })
local big = item(7758, "INVTYPE_HAND", { "+10 Attack Power", "+5 Agility" })
GearMeterDB.equipDiffLock = true
E[10] = plain; Q.Snapshot(); E[10] = big
local rec = Q.Flush()
local f = GearMeterEquipDiff
ok(rec and f:IsShown(), "no toast")

-- #207: default sits further down than the old 120
UI.slash("toast reset")
local pt = UI.lastPoint(f)
ok(pt.y <= -180, "default top offset too small: " .. tostring(pt.y))

-- #208: no icon
ok(not f.icon, "icon still there")

-- #209: three lines
ok(f.title:GetText() == big, "line 1 is not the new item: " .. tostring(f.title:GetText()))
ok(f.repl:GetText() == "replaces", "line 2: " .. tostring(f.repl:GetText()))
ok(f.old:GetText() == plain, "line 3 is not the old item: " .. tostring(f.old:GetText()))

-- #211: no border, gradient background
ok(not f.__backdrop, "toast has a backdrop/border")
local g = f.bgL and f.bgR
ok(g, "no gradient textures")
local grads = {}
for _, t in ipairs({ f.bgL, f.bgR }) do ok(t.__gradient, "texture without gradient") ; grads[#grads + 1] = t.__gradient end
ok(grads[1][1] == "HORIZONTAL" and grads[1][5] == 0 and grads[1][9] == 0.5, "left half not 0 -> 50%")
ok(grads[2][1] == "HORIZONTAL" and grads[2][5] == 0.5 and grads[2][9] == 0, "right half not 50% -> 0")

-- #210: fade in from 0 and count the percent up over ~0.5s
local alpha = -1
f.SetAlpha = function(_, a) alpha = a end
Q.ShowToast(rec)
ok(alpha == 0, "toast does not start transparent: " .. tostring(alpha))
ok(f.delta:GetText():find("+0.0%", 1, true), "count-up does not start at 0: " .. f.delta:GetText())
f:GetScript("OnUpdate")(f, Q.ANIM / 2)
ok(alpha > 0.4 and alpha < 0.6, "alpha mid-fade: " .. tostring(alpha))
local mid = f.delta:GetText()
ok(not mid:find("+0.0%", 1, true) and not mid:find(string.format("%+.1f%%", rec.pct), 1, true), "mid count-up shows an end value: " .. mid)
ok(mid:find("4fbf5f", 1, true), "colour not final during count-up")
f:GetScript("OnUpdate")(f, Q.ANIM)
ok(alpha == 1, "alpha not 1 after fade: " .. tostring(alpha))
ok(f.delta:GetText():find(string.format("%+.1f%%", rec.pct), 1, true), "count-up did not land on the percent: " .. f.delta:GetText())
f:GetScript("OnUpdate")(f, 1)
ok(alpha == 1, "animation kept running")
print("run177 OK")
