-- run172 (#172, #184-#189): the Character tab keeps what was worth keeping from Weights.
--   #184 refreshes live    #185 damage split for DPS profiles only
--   #186 stat priority     #187 "Adjusted to how you play"
--   #188 collapsed score-per-point + weight editor   #189 adjust-weights toggle (DB.calApply)
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local function ok(c, msg) if not c then error("run172 FAIL: " .. msg, 0) end end
local function vis(f) return f and UI.visible(f) end

H.set("SHAMAN", "Dwarf", 40, 300, 100)
UI.slash("")
ok(GearMeterFrame and GearMeterFrame:IsShown(), "setup: window did not open")
A.SetTab(2); A.RefreshWindow()
local txt = UI.text()

-- #186 priority on the Character tab
ok(txt:find("Recommended stat priority right now", 1, true), "no stat priority on the Character tab")
-- #185 DPS profile keeps the split
ok(txt:find("Where your damage really comes from", 1, true), "DPS profile lost the damage split")

-- #187 calibration notes appear once measurements adjust weights
local key, prof = A.ActiveProfile()
local c = A.GetChar(prof); local w, D = A.Weights(key, prof, c); local hc, ec = A.Caps(key, prof)
c.cal = { ctx = "solo", time = 600, b = 1 }
c.calNotes = { { "Spell mix", 0.5, 0.4, 0.45 } }
local tab = A.TabCharacter(key, prof, false, c, D, hc, ec, {}, w)
ok(tab:find("Adjusted to how you play (solo, 10 min of combat)", 1, true), "no 'Adjusted to how you play' section")
ok(tab:find("Recommended stat priority right now", 1, true), "TabCharacter lacks priority when given weights")
c.calNotes = nil
tab = A.TabCharacter(key, prof, false, c, D, hc, ec, {}, w)
ok(not tab:find("Adjusted to how you play", 1, true), "adjusted section shows with no notes")

-- #188 collapsed section: closed by default, opens with its toggle
local function toggle() return UI.buttonWithText("Edit stat weights") end
ok(vis(toggle()), "no weight-editor toggle on the Character tab")
ok(not vis(GearMeterWeightsEdit), "weight editor visible while collapsed")
UI.click(toggle())
ok(vis(GearMeterWeightsEdit), "weight editor missing once opened")
UI.click(toggle())
ok(not vis(GearMeterWeightsEdit), "weight editor still visible after collapsing")

-- #189 toggle bound to DB.calApply, same setting as Settings
local cb = GearMeterCharCalApply
ok(vis(cb), "no adjust-weights checkbox on the Character tab")
ok(cb:GetChecked() == (GearMeterDB.calApply ~= false), "checkbox does not match DB.calApply")
UI.check(cb, false)
ok(GearMeterDB.calApply == false, "unchecking did not turn adjusting off")
A.SetTab(1); A.RefreshWindow()
ok(GearMeterOptCalApply:GetChecked() == false, "Settings checkbox did not follow")
UI.check(GearMeterOptCalApply, true)
A.SetTab(2); A.RefreshWindow()
ok(GearMeterCharCalApply:GetChecked() == true, "Character checkbox did not follow Settings")

-- #184 live: gear / measurement changes redraw the open Character tab
local runs = 0
local orig = GearMeterFrame.__scripts
-- (the Settings block left this tab in #268, so watch the adjust-weights checkbox, which a redraw re-reads from DB.calApply)
local before = GearMeterCharCalApply:GetChecked()
GearMeterDB.calApply = not before
H.fire("PLAYER_EQUIPMENT_CHANGED", 16)
ok(GearMeterCharCalApply:GetChecked() ~= before, "Character tab did not refresh on an equipment event")
before = GearMeterCharCalApply:GetChecked()
GearMeterDB.calApply = not before
A.LiveSoon()
ok(GearMeterCharCalApply:GetChecked() ~= before, "Character tab did not refresh on LiveSoon (buffs / measurements)")
-- stats settle after the event; a later stat event must show the new number, not a 10 s old read (CharFor cache)
H.set("SHAMAN", "Dwarf", 40, 900, 100)
A.LiveSoon()
ok(UI.text():find("900", 1, true), "Character tab kept a stale Attack Power after a stat change")
H.set("SHAMAN", "Dwarf", 40, 300, 100)
A.LiveSoon()
-- closed window or another tab: nothing redrawn
A.SetTab(1); A.RefreshWindow()
before = UI.text()
GearMeterDB.bags = not GearMeterDB.bags
A.LiveSoon()
ok(UI.text() == before, "live refresh redrew a tab that is not Character")
A.SetTab(2)

-- #185 healer: no damage split
H.set("PRIEST", "Human", 40, 0, 300)
A.HandleSlash("profile holypriest") -- main has Shadow now; pick the healer explicitly
A.Invalidate(); A.ResetTalents(); A.SetTab(2); A.RefreshWindow()
local k2, p2 = A.ActiveProfile()
ok(p2 and p2.healing, "setup: expected a healing profile, got " .. tostring(k2))
ok(not UI.text():find("Where your damage really comes from", 1, true), "healer profile shows the damage split")
ok(UI.text():find("Recommended stat priority right now", 1, true), "healer lost the priority list")
-- equipment set note is loud and says what to do
H.set("SHAMAN", "Dwarf", 40, 300, 100)
A.Invalidate(); A.ResetTalents()
local k3, p3 = A.ActiveProfile()
local c3 = A.GetChar(p3); local w3, D3 = A.Weights(k3, p3, c3); local h3, e3 = A.Caps(k3, p3)
c3.setName = "Raid"
local t3 = A.TabCharacter(k3, p3, false, c3, D3, h3, e3, {}, w3)
ok(t3:find("|cffffd100These numbers are your 'Raid' equipment set, not the gear you have on", 1, true), "set note not prominent")
ok(t3:find("/gm gearset", 1, true), "set note does not say how to change it")
-- wearing that set: no note
local worn = {}
for s = 1, 18 do worn[s] = GetInventoryItemLink("player", s) end
local c4 = A.GetChar(p3, worn); local w4, D4 = A.Weights(k3, p3, c4)
c4.setName = "Raid"
ok(not A.TabCharacter(k3, p3, false, c4, D4, h3, e3, {}, w4):find("not the gear you have on", 1, true), "set note shown while wearing the set")
worn[1] = "|Hitem:999999:0|h[other]|h"
local c5 = A.GetChar(p3, worn); c5.setName = "Raid"
ok(A.TabCharacter(k3, p3, false, c5, D4, h3, e3, {}, w4):find("not the gear you have on", 1, true), "set note missing when a piece differs")
print("run172 OK")
