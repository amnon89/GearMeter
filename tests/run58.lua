-- run58: Weights tab editor is locked until the player confirms; chat weight commands take effect at once
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local DB = UpgradeScoutDB
local function fail(msg) error("run58 FAIL: " .. msg, 0) end
local function ok(c, msg) if not c then fail(msg) end end
local failures = {}
local function section(fn) local s, e = pcall(fn); if not s then failures[#failures + 1] = tostring(e) end end
local KEY, PROF = A.ActiveProfile()
local function ov() return DB.overrides[KEY] and DB.overrides[KEY].sta end

-- what the Weights tab says Stamina is worth: weight text, and whether it is marked as an override
local function staLine()
  A.SetTab(3); A.RefreshWindow()
  local w, star = UI.text():match("([%d%.]+)%s+Stamina(%*?)")
  return w, star == "*"
end
local function reset()
  DB.overrides[KEY] = nil
  A.Invalidate()
  A.SetTab(3); A.RefreshWindow()
end

UI.slash("")
ok(UpgradeScoutFrame and UpgradeScoutFrame:IsShown(), "/us did not open the window")
A.SetTab(3); A.RefreshWindow()

section(function()
-- criterion 10: locked by default
ok(UpgradeScoutWeightsEdit, "criterion 10: Weights tab has no Edit button")
ok(UI.visible(UpgradeScoutWeightsEdit), "criterion 10: Edit button is not visible on the Weights tab")
local box = UpgradeScoutWeight_sta
ok(not box or not UI.visible(box), "criterion 10: Stamina edit box is visible while the editor is locked")
if box then
  UI.commit(box, "0")
  ok(ov() == nil, "criterion 10: committing into the locked Stamina box created an override")
end
ok(DB.overrides[KEY] == nil or DB.overrides[KEY].sta == nil, "criterion 10: locked editor changed an override")

-- clicking Edit only asks
local n = #UI.popups
UI.click(UpgradeScoutWeightsEdit)
ok(#UI.popups == n + 1 and UI.lastPopup().which == "UPGRADESCOUT_CONFIRM", "criterion 10: Edit did not show the confirmation popup")
local popup = UI.lastPopup()
A.RefreshWindow()
box = UpgradeScoutWeight_sta
ok(not box or not UI.visible(box), "criterion 10: editor unlocked before the player accepted")
UI.cancel(popup)
A.RefreshWindow()
box = UpgradeScoutWeight_sta
ok(not box or not UI.visible(box), "criterion 10: editor unlocked when the popup was cancelled")

-- accepting unlocks it
UI.accept(popup)
A.RefreshWindow()
box = UpgradeScoutWeight_sta
ok(box and UI.visible(box), "criterion 10: accepting did not show the Stamina edit box")
ok(UpgradeScoutWeightClear_sta and UI.visible(UpgradeScoutWeightClear_sta), "criterion 10: no Clear button for Stamina once unlocked")
ok(UpgradeScoutWeight_agi and UpgradeScoutWeight_ap and UpgradeScoutWeight_critp and UpgradeScoutWeight_hitr, "criterion 10: not every stat has an edit box")
ok(UpgradeScoutWeightsLock, "criterion 10: no Lock button once unlocked")
ok(UpgradeScoutWeightsClearAll, "criterion 10: no Clear all button once unlocked")

-- a real value takes effect at once (not after the 10 s cache)
reset(); UI.accept(popup); A.RefreshWindow()
UI.commit(UpgradeScoutWeight_sta, "7")
ok(ov() == 7, "criterion 10: committing 7 left override at " .. tostring(ov()))
local w, star = staLine()
ok(w == "7.00" and star, "criterion 10: Weights tab shows '" .. tostring(w) .. "' for Stamina after setting 7 (want 7.00 with *)")
UI.commit(UpgradeScoutWeight_sta, "0")
ok(ov() == 0, "criterion 10: committing 0 did not set the override to 0 (got " .. tostring(ov()) .. ")")
local wt = A.Weights(KEY, PROF, A.GetChar(PROF))
ok(wt.sta == 0, "criterion 10: scoring still uses Stamina " .. tostring(wt.sta) .. " after setting 0")
w = staLine()
ok(w == nil, "criterion 10: Weights tab still lists Stamina at " .. tostring(w) .. " after setting 0")

-- rejects bad input
UI.commit(UpgradeScoutWeight_sta, "7")
UI.commit(UpgradeScoutWeight_sta, "-1")
ok(ov() == 7, "criterion 10: '-1' was accepted (override " .. tostring(ov()) .. ")")
UI.commit(UpgradeScoutWeight_sta, "abc")
ok(ov() == 7, "criterion 10: 'abc' was accepted (override " .. tostring(ov()) .. ")")

-- leaving the box commits too
UI.commitOnBlur(UpgradeScoutWeight_sta, "4")
ok(ov() == 4, "criterion 10: leaving the box did not commit 4")

-- empty box and Clear button both remove the override
UI.commit(UpgradeScoutWeight_sta, "")
ok(ov() == nil, "criterion 10: an empty box did not remove the override")
UI.commit(UpgradeScoutWeight_sta, "6")
UI.click(UpgradeScoutWeightClear_sta)
ok(ov() == nil, "criterion 10: the Clear button did not remove the override")

-- Lock locks again
UI.click(UpgradeScoutWeightsLock)
A.RefreshWindow()
box = UpgradeScoutWeight_sta
ok(not box or not UI.visible(box), "criterion 10: Lock left the Stamina box visible")
if box then UI.commit(box, "9"); ok(ov() == nil, "criterion 10: a locked box still changed the override") end

-- Clear all asks first, then clears
reset()
UI.click(UpgradeScoutWeightsEdit); UI.accept(UI.lastPopup()); A.RefreshWindow()
DB.overrides[KEY] = { sta = 3, agi = 2 }
n = #UI.popups
UI.click(UpgradeScoutWeightsClearAll)
ok(#UI.popups == n + 1 and UI.lastPopup().which == "UPGRADESCOUT_CONFIRM", "criterion 10: Clear all did not show the confirmation popup")
ok(DB.overrides[KEY] and DB.overrides[KEY].sta == 3, "criterion 10: Clear all acted before the player confirmed")
UI.cancel(UI.lastPopup())
ok(DB.overrides[KEY] and DB.overrides[KEY].sta == 3, "criterion 10: Clear all acted when cancelled")
UI.accept(UI.lastPopup())
ok(DB.overrides[KEY] == nil or next(DB.overrides[KEY]) == nil, "criterion 10: accepting Clear all left overrides behind")

end)

section(function()
-- criterion 11: chat weight commands take effect immediately (no stale cache)
reset()
DB.overrides[KEY] = { sta = 7 }; A.Invalidate(); A.RefreshWindow()   -- window shows and caches 7
w, star = staLine()
ok(w == "7.00" and star, "setup: Weights tab should show 7.00 for Stamina, shows " .. tostring(w))
UI.slash("set sta 0")
w = staLine()
ok(w == nil, "criterion 11: after '/us set sta 0' the Weights tab still lists Stamina at " .. tostring(w))

reset()
DB.overrides[KEY] = { sta = 7 }; A.Invalidate(); staLine()
UI.slash("set sta 9")
w, star = staLine()
ok(w == "9.00" and star, "criterion 11: after '/us set sta 9' the Weights tab shows " .. tostring(w))

UI.slash("unset sta")
w, star = staLine()
ok(not star, "criterion 11: after '/us unset sta' Stamina is still marked as an override (" .. tostring(w) .. ")")

DB.overrides[KEY] = { sta = 7 }; A.Invalidate(); staLine()
UI.slash("reset")
w, star = staLine()
ok(not star, "criterion 11: after '/us reset' Stamina is still marked as an override (" .. tostring(w) .. ")")

end)

if #failures > 0 then error(table.concat(failures, "\n"), 0) end
print("run58 ok")
