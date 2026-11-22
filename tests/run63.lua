-- run63: the real Enter sequence in a Settings box (Enter commits, then ClearFocus fires focus-lost)
local H = dofile("./harness.lua")
local UI = H.uiMock()
local failures = {}
local function section(fn) local s, e = pcall(fn); if not s then failures[#failures + 1] = tostring(e) end end
local function ok(c, msg) if not c then error("run63 FAIL: " .. msg, 0) end end

C_Spell = { GetSpellInfo = function(x)
  if x == 403 or tostring(x):lower() == "lightning bolt" then return { spellID = 403, name = "Lightning Bolt" } end
end, GetSpellName = function(id) if id == 403 then return "Lightning Bolt" end end }
IsPlayerSpell = function(id) return id == 403 end

-- count the commands the controls send
local cmds = {}
local realSlash = SlashCmdList.UPGRADESCOUT
SlashCmdList.UPGRADESCOUT = function(msg) cmds[#cmds + 1] = msg; return realSlash(msg) end
local function count(prefix) local n = 0; for _, m in ipairs(cmds) do if m:match("^" .. prefix) then n = n + 1 end end return n end

local A = __EC_ALL()
local DB = UpgradeScoutDB
UI.slash("")
ok(UpgradeScoutFrame and UpgradeScoutFrame:IsShown(), "/us did not open the window")
A.SetTab(1); A.RefreshWindow()
cmds = {}

-- the mock itself: ClearFocus fires focus-lost only for a box that has focus
section(function()
  local fired = 0
  local b = CreateFrame("EditBox", nil, UIParent)
  b:SetScript("OnEditFocusLost", function() fired = fired + 1 end)
  b:ClearFocus(); ok(fired == 0, "mock: ClearFocus on an unfocused box fired focus-lost")
  b:SetFocus(); b:ClearFocus(); ok(fired == 1, "mock: ClearFocus on a focused box did not fire focus-lost")
end)

-- criterion 1: Enter on a bad spell name leaves the red message on screen
local function reject(previous)
  UI.slash("track off"); DB.track = nil
  if previous then A.Cal.Track.Set(previous) end
  A.RefreshWindow()
  UI.chat = {}
  UI.enter(UpgradeScoutOptTrack, "Amnon")
  ok(DB.track == previous, "criterion 1: DB.track is " .. tostring(DB.track) .. " after rejecting 'Amnon', want " .. tostring(previous))
  ok(UI.chatText() == "", "criterion 1: the box printed to chat: [" .. UI.chatText() .. "]")
  ok(UI.text():find("Amnon", 1, true), "criterion 1: after pressing Enter on 'Amnon' (previous " .. tostring(previous) .. ") the Settings show no message mentioning Amnon")
  ok(UpgradeScoutOptTrack:GetText() == (previous or ""), "criterion 1: the box shows '" .. UpgradeScoutOptTrack:GetText() .. "', want the previous value")
end
section(function() ok(UpgradeScoutOptTrack, "criterion 1: no track box"); reject(nil) end)
section(function() reject("Lightning Bolt") end)

-- criterion 2: one Enter, one command
section(function()
  ok(UpgradeScoutOptThreshold, "criterion 2: no threshold box")
  DB.bagThreshold = 1; A.RefreshWindow(); cmds = {}
  UI.enter(UpgradeScoutOptThreshold, "5")
  ok(DB.bagThreshold == 5, "criterion 2: Enter did not set the threshold (" .. tostring(DB.bagThreshold) .. ")")
  ok(count("threshold") == 1, "criterion 2: one Enter ran the threshold command " .. count("threshold") .. " times: " .. table.concat(cmds, " | "))
end)

-- criterion 3: clicking outside commits, once
section(function()
  DB.bagThreshold = 1; A.RefreshWindow(); cmds = {}
  UpgradeScoutOptThreshold:SetFocus()
  UpgradeScoutOptThreshold:SetText("6")
  UpgradeScoutOptThreshold:ClearFocus()      -- focus lost without Enter
  ok(DB.bagThreshold == 6, "criterion 3: leaving the box did not commit 6 (" .. tostring(DB.bagThreshold) .. ")")
  ok(count("threshold") == 1, "criterion 3: leaving the box ran the command " .. count("threshold") .. " times")
end)

-- criterion 4: Escape cancels
section(function()
  DB.bagThreshold = 2; A.RefreshWindow(); cmds = {}
  UpgradeScoutOptThreshold:SetFocus()
  UpgradeScoutOptThreshold:SetText("9")
  UpgradeScoutOptThreshold:GetScript("OnEscapePressed")(UpgradeScoutOptThreshold)
  ok(DB.bagThreshold == 2, "criterion 4: Escape committed 9 (" .. tostring(DB.bagThreshold) .. ")")
  ok(UpgradeScoutOptThreshold:GetText() == "2", "criterion 4: after Escape the box shows '" .. UpgradeScoutOptThreshold:GetText() .. "', want 2")
  ok(count("threshold") == 0, "criterion 4: Escape ran a command")
end)

if #failures > 0 then error(table.concat(failures, "\n"), 0) end
print("run63 ok")
