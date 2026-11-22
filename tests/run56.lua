-- run56: settings live in the Overview tab; the command list moved to /us help; silent controls
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local DB = UpgradeScoutDB
local function fail(msg) error("run56 FAIL: " .. msg, 0) end
local function ok(c, msg) if not c then fail(msg) end end
local failures = {}
local function section(fn) local s, e = pcall(fn); if not s then failures[#failures + 1] = tostring(e) end end

local KEY = A.ActiveProfile()
local CK = "Tester-PvE"

-- Reads the Stamina weight line the Weights tab shows (nil when not listed)
local function staWeight()
  local save = nil
  A.SetTab(3); A.RefreshWindow()
  local s = UI.text():match("([%d%.]+)%s+Stamina%*?")
  A.SetTab(1); A.RefreshWindow()
  return s
end
-- true when the action drops cached weights: a weight changed behind the addon's back shows up afterwards
local function invalidates(action)
  DB.overrides[KEY] = { sta = 21 }
  A.Invalidate(); A.SetTab(3); A.RefreshWindow()          -- caches 21
  DB.overrides[KEY] = { sta = 22 }                         -- no invalidation
  action()
  A.SetTab(3); A.RefreshWindow()
  local seen = UI.text():match("([%d%.]+)%s+Stamina%*?")
  DB.overrides[KEY] = nil
  A.Invalidate()
  A.SetTab(1); A.RefreshWindow()
  return seen == "22.00"
end

-- open the window (Overview is the first tab)
UI.slash("")
local win = UpgradeScoutFrame
ok(win and win:IsShown(), "/us did not open the window")
A.SetTab(1); A.RefreshWindow()

section(function()
-- criterion 1: Settings controls are on the Overview tab
for _, n in ipairs({ "UpgradeScoutOptEnabled", "UpgradeScoutOptBags", "UpgradeScoutOptDoll", "UpgradeScoutOptMinimap",
  "UpgradeScoutOptScale", "UpgradeScoutOptCalOn", "UpgradeScoutOptCalApply", "UpgradeScoutOptThreshold",
  "UpgradeScoutOptHitCap", "UpgradeScoutOptExpCap", "UpgradeScoutOptDefCap", "UpgradeScoutOptTank",
  "UpgradeScoutOptGearSet", "UpgradeScoutOptTrack", "UpgradeScoutOptProfile_auto",
  "UpgradeScoutOptGear_auto", "UpgradeScoutOptGear_solo", "UpgradeScoutOptGear_dungeon", "UpgradeScoutOptGear_raid",
  "UpgradeScoutOptMana_auto", "UpgradeScoutOptMana_low", "UpgradeScoutOptMana_med", "UpgradeScoutOptMana_high",
  "UpgradeScoutOptDangerToggle" }) do
  local f = _G[n]
  ok(f, "criterion 1: Overview tab has no control " .. n)
  ok(UI.visible(f), "criterion 1: control " .. n .. " is not visible on the Overview tab")
end
for _, k in ipairs(A.ClassProfiles()) do
  ok(_G["UpgradeScoutOptProfile_" .. k], "criterion 1: no profile button for " .. k)
end
ok(UI.text():find("Settings", 1, true), "criterion 1: the Overview has no Settings heading")
end)

section(function()
-- criterion 1: no Commands heading / command list in the Overview, short or expanded; a /us help hint instead
local short = UI.text()
ok(not short:find("Commands", 1, true), "criterion 1: short Overview still has a Commands heading")
ok(short:find("/us help", 1, true), "criterion 1: short Overview has no '/us help' hint")
local more = UI.buttonWithText("Click to read more")
ok(more, "criterion 1: no 'Click to read more' button")
UI.click(more)
local long = UI.text()
ok(long:find("What UpgradeScout does", 1, true), "setup: expanded Overview did not open")
ok(not long:find("Commands", 1, true), "criterion 1: expanded Overview still has a Commands heading")
ok(not long:find("show recent errors", 1, true), "criterion 1: expanded Overview still lists /us errors")
ok(not long:find("print profile and weights in chat", 1, true), "criterion 1: expanded Overview still lists /us status")
ok(long:find("/us help", 1, true), "criterion 1: expanded Overview has no '/us help' hint")
UI.click(UI.buttonWithText("Show less"))
end)

section(function()
-- criterion 2: /us help prints the whole command list
UI.chat = {}
UI.slash("help")
local helpText = UI.chatText()
for _, w in ipairs({ "status", "profile", "track", "probe", "trace", "gearset", "gear", "log", "hitcap", "expcap",
  "defcap", "mana", "scale", "set", "unset", "reset", "bags", "threshold", "tank", "doll", "minimap", "debug",
  "errors", "on" }) do
  ok(helpText:find("/us " .. w, 1, true), "criterion 2: /us help does not list '/us " .. w .. "'")
end
ok(helpText:find("off", 1, true), "criterion 2: /us help does not mention off")
end)

section(function()
-- criterion 3: unticking bag marks is silent and drops cached upgrades; the typed command still talks
ok(UpgradeScoutOptBags, "criterion 3: no bags checkbox on the Overview")
DB.bags = true
A.RefreshWindow()
ok(UpgradeScoutOptBags:GetChecked() == true, "criterion 3: bags box not ticked while DB.bags is true")
UI.chat = {}
local before = #UI.chat
local inv = invalidates(function() UI.check(UpgradeScoutOptBags, false) end)
ok(DB.bags == false, "criterion 3: unticking did not set DB.bags to false")
ok(inv, "criterion 3: unticking did not invalidate cached upgrades/weights")
ok(#UI.chat == before, "criterion 3: unticking printed to chat: " .. UI.chatText())
DB.bags = true
UI.chat = {}
UI.slash("bags off")
ok(UI.chatText():find("bag upgrade marks off", 1, true), "criterion 3: '/us bags off' no longer prints its confirmation")
DB.bags = true
end)

section(function()
-- criterion 4: threshold box
UI.chat = {}
UI.commit(UpgradeScoutOptThreshold, "3")
ok(DB.bagThreshold == 3, "criterion 4: entering 3 left DB.bagThreshold at " .. tostring(DB.bagThreshold))
UI.commit(UpgradeScoutOptThreshold, "abc")
ok(DB.bagThreshold == 3, "criterion 4: 'abc' changed the threshold to " .. tostring(DB.bagThreshold))
ok(UpgradeScoutOptThreshold:GetText() == "3", "criterion 4: box shows '" .. UpgradeScoutOptThreshold:GetText() .. "' instead of the current 3 after bad input")
UI.commitOnBlur(UpgradeScoutOptThreshold, "5")
ok(DB.bagThreshold == 5, "criterion 4: leaving the box did not commit 5")
ok(UI.chatText() == "", "criterion 4: threshold box printed to chat: " .. UI.chatText())
end)

section(function()
-- criterion 5: mana importance buttons, silent
UI.chat = {}
UI.click(UpgradeScoutOptMana_low)
ok(DB.manaAuto == false and DB.manaCare == 0.005, "criterion 5: Mana low did not set a manual low value")
UI.click(UpgradeScoutOptMana_high)
ok(DB.manaAuto == false, "criterion 5: Mana high left DB.manaAuto on")
ok(DB.manaCare == 0.03, "criterion 5: Mana high set manaCare " .. tostring(DB.manaCare))
UI.click(UpgradeScoutOptMana_auto)
ok(DB.manaAuto == true, "criterion 5: Mana auto did not turn DB.manaAuto on")
ok(UI.chatText() == "", "criterion 5: mana buttons printed to chat: " .. UI.chatText())
end)

section(function()
-- criterion 6: profile buttons force / release the profile
local other
for _, k in ipairs(A.ClassProfiles()) do if k ~= KEY then other = k end end
ok(other, "setup: no second profile for this class")
UI.chat = {}
UI.click(_G["UpgradeScoutOptProfile_" .. other])
ok(DB.profiles[CK] == other, "criterion 6: profile button did not force " .. other .. " (got " .. tostring(DB.profiles[CK]) .. ")")
UI.click(UpgradeScoutOptProfile_auto)
ok(DB.profiles[CK] == nil, "criterion 6: Profile auto did not clear the forced profile")
ok(UI.chatText() == "", "criterion 6: profile buttons printed to chat: " .. UI.chatText())
end)

section(function()
-- criterion 7: a chat command is reflected by the open window after it refreshes
ok(UpgradeScoutOptBags, "criterion 7: no bags checkbox on the Overview")
DB.bags = true
A.RefreshWindow()
ok(UpgradeScoutOptBags:GetChecked() == true, "criterion 7: setup, bags box should be ticked")
UI.slash("bags off")
A.RefreshWindow()
ok(UpgradeScoutOptBags:GetChecked() == false, "criterion 7: window still shows bags ticked after /us bags off")
UI.slash("bags on")
A.RefreshWindow()
ok(UpgradeScoutOptBags:GetChecked() == true, "criterion 7: window did not follow /us bags on")
end)

section(function()
-- criterion 8: Danger zone starts collapsed, every time the window opens
local function dangerShown()
  return UI.visible(UpgradeScoutOptDangerCalChar) or UI.visible(UpgradeScoutOptDangerCalAll)
    or UI.visible(UpgradeScoutOptDangerOverrides) or UI.visible(UpgradeScoutOptDangerDollPos)
end
ok(UpgradeScoutOptDangerCalAll and UpgradeScoutOptDangerToggle, "criterion 8: danger zone widgets missing")
ok(not dangerShown(), "criterion 8: danger buttons are visible when the window opens")
UI.click(UpgradeScoutOptDangerToggle)
ok(UI.visible(UpgradeScoutOptDangerCalAll) and UI.visible(UpgradeScoutOptDangerOverrides), "criterion 8: toggle did not reveal the danger buttons")
UI.slash("")                                   -- close
ok(not win:IsShown(), "setup: /us did not close the window")
UI.slash("")                                   -- reopen
ok(win:IsShown(), "setup: /us did not reopen the window")
A.RefreshWindow()
ok(not dangerShown(), "criterion 8: danger zone stayed expanded after closing and reopening the window")
end)

if #failures > 0 then error(table.concat(failures, "\n"), 0) end
print("run56 ok")
