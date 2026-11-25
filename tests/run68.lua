-- run68: the on-screen counter for one spell (/us track, the Settings box, the UpgradeScoutTrack frame) is gone
local H = dofile("./harness.lua")
local UI = H.uiMock()
local failures = {}
local function section(fn) local s, e = pcall(fn); if not s then failures[#failures + 1] = tostring(e) end end
local function ok(c, msg) if not c then error("run68 FAIL: " .. msg, 0) end end

-- the game's spell book: the test character knows Lightning Bolt
local SPELLS = { ["lightning bolt"] = { spellID = 403, name = "Lightning Bolt" } }
local BYID = { [403] = SPELLS["lightning bolt"] }
C_Spell = { GetSpellInfo = function(x)
  if type(x) == "number" then return BYID[x] end
  return SPELLS[tostring(x):lower()]
end, GetSpellName = function(id) return BYID[id] and BYID[id].name end }
IsPlayerSpell = function(id) return id == 403 end

local A = __EC_ALL()
local DB = UpgradeScoutDB
local CK = "Tester-PvE"
local function counterShown() return UpgradeScoutTrack ~= nil and UpgradeScoutTrack:IsShown() end

-- criterion 4 first: an old save with a tracked spell, set before login
section(function()
  DB.track = "Lightning Bolt"
  DB.trackBy = { [CK] = "Lightning Bolt", ["Tester"] = "Lightning Bolt" }
  DB.trackLegacy = "Stormstrike"
  DB.trackX = 100
  DB.trackY = 50
  H.set("SHAMAN", "Dwarf", 30, 400, 20)
  H.fire("PLAYER_LOGIN")
  ok(not counterShown(), "criterion 4: a counter appeared after login with an old tracked spell saved")
  ok(UpgradeScoutTrack == nil, "criterion 4: the UpgradeScoutTrack frame was created at login")
  for _, k in ipairs({ "track", "trackBy", "trackLegacy", "trackX", "trackY" }) do
    ok(DB[k] == nil, "criterion 4: old saved field DB." .. k .. " is still there (" .. tostring(DB[k]) .. ")")
  end
end)

-- criterion 1: Overview / Settings
section(function()
  UI.slash("")
  ok(UpgradeScoutFrame and UpgradeScoutFrame:IsShown(), "setup: /us did not open the window")
  A.SetTab(1); A.RefreshWindow()
  ok(UpgradeScoutOptTrack == nil, "criterion 1: the 'On-screen counter for one spell' box (UpgradeScoutOptTrack) still exists")
  ok(not UI.text():find("On-screen counter", 1, true), "criterion 1: the Overview still says 'On-screen counter'")
  local more = UI.buttonWithText("Click to read more")
  if more then
    UI.click(more)
    ok(not UI.text():find("On-screen counter", 1, true), "criterion 1: the expanded Overview still says 'On-screen counter'")
    local less = UI.buttonWithText("Show less")
    if less then UI.click(less) end
  end
end)

-- criterion 2: /us track behaves like any unknown command
section(function()
  local errsBefore = #A.Errs()
  UI.chat = {}
  local s, e = pcall(UI.slash, "track Lightning Bolt")
  ok(s, "criterion 2: '/us track Lightning Bolt' raised an error: " .. tostring(e))
  ok(not counterShown(), "criterion 2: a counter is shown after '/us track Lightning Bolt'")
  ok(UpgradeScoutTrack == nil, "criterion 2: the UpgradeScoutTrack frame was created")
  ok(DB.track == nil, "criterion 2: DB.track was saved (" .. tostring(DB.track) .. ")")
  ok(DB.trackBy == nil, "criterion 2: DB.trackBy was saved")
  local t = UI.chatText()
  ok(not t:find("tracking", 1, true), "criterion 2: chat says it is tracking: [" .. t .. "]")
  ok(t:find("/us status", 1, true) and t:find("/us probe", 1, true), "criterion 2: no help list printed for the unknown command: [" .. t .. "]")
  ok(#A.Errs() == errsBefore, "criterion 2: the addon logged a new error")
end)

-- criterion 3: /us help
section(function()
  UI.chat = {}
  UI.slash("help")
  local t = UI.chatText()
  ok(t:find("/us status", 1, true), "criterion 3 setup: /us help printed no command list: [" .. t .. "]")
  ok(not t:find("/us track", 1, true), "criterion 3: /us help still lists '/us track'")
end)

-- criterion 5: regression guards
section(function()
  UI.chat = {}
  local s, e = pcall(UI.slash, "probe")
  ok(s, "criterion 5: '/us probe' raised an error: " .. tostring(e))
  ok(#UI.chat > 0, "criterion 5: '/us probe' printed nothing")
  UI.chat = {}
  s, e = pcall(UI.slash, "trace")
  ok(s, "criterion 5: '/us trace' raised an error: " .. tostring(e))
  ok(#UI.chat > 0, "criterion 5: '/us trace' printed nothing")
end)

section(function()
  local errsBefore = #A.Errs()
  local function everyone(ev)
    pcall(H.fire, ev)
    for _, f in ipairs(UI.frames) do
      local s = rawget(f, "__scripts")
      if s and s.OnEvent and f ~= UpgradeScoutFrame then
        local good, err = pcall(s.OnEvent, f, ev)
        ok(good, "criterion 5: " .. ev .. " raised an error: " .. tostring(err))
      end
    end
  end
  everyone("PLAYER_REGEN_DISABLED")
  everyone("PLAYER_REGEN_ENABLED")
  ok(#A.Errs() == errsBefore, "criterion 5: ending a fight logged a new addon error: " .. tostring(A.Errs()[#A.Errs()]))
end)

if #failures > 0 then error(table.concat(failures, "\n"), 0) end
print("run68 ok")
