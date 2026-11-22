-- run62: /us track only accepts a spell the player knows, or a name the damage meter has recorded
local H = dofile("./harness.lua")
local UI = H.uiMock()
local failures = {}
local function section(fn) local s, e = pcall(fn); if not s then failures[#failures + 1] = tostring(e) end end
local function ok(c, msg) if not c then error("run62 FAIL: " .. msg, 0) end end

-- the game's spell book: what C_Spell knows, and which of it the player has learned
local SPELLS = { ["lightning bolt"] = { spellID = 403, name = "Lightning Bolt" },
                 ["chain heal"] = { spellID = 1064, name = "Chain Heal" } }
local BYID = {}
for _, s in pairs(SPELLS) do BYID[s.spellID] = s end
C_Spell = { GetSpellInfo = function(x)
  if type(x) == "number" then return BYID[x] end
  return SPELLS[tostring(x):lower()]
end, GetSpellName = function(id) return BYID[id] and BYID[id].name end }
IsPlayerSpell = function(id) return id == 403 end   -- Chain Heal exists but is not learned

local A = __EC_ALL()
local DB = UpgradeScoutDB
local KEY = A.ActiveProfile()
local CK = "Tester-PvE"

UI.slash("")
local win = UpgradeScoutFrame
ok(win and win:IsShown(), "/us did not open the window")
A.SetTab(1); A.RefreshWindow()

local function reset()
  UI.slash("track off")
  DB.track = nil
  DB.cal = nil
  UI.chat = {}
end
local function counterShown() return UpgradeScoutTrack and UpgradeScoutTrack:IsShown() end
local function counterTitle() return UpgradeScoutTrack and UpgradeScoutTrack.title and UpgradeScoutTrack.title:GetText() or "" end

-- criterion 1: not a spell, no meter entry
section(function()
  reset()
  UI.slash("track Amnon")
  ok(DB.track == nil, "criterion 1: '/us track Amnon' set DB.track to " .. tostring(DB.track))
  ok(not counterShown(), "criterion 1: the counter was shown for 'Amnon'")
  ok(UI.chatText():find("Amnon", 1, true), "criterion 1: no chat message mentioning Amnon: [" .. UI.chatText() .. "]")
  -- a previous valid spell is kept
  reset()
  UI.slash("track lightning bolt")
  ok(DB.track == "Lightning Bolt", "setup: valid spell not accepted (" .. tostring(DB.track) .. ")")
  UI.chat = {}
  UI.slash("track Amnon")
  ok(DB.track == "Lightning Bolt", "criterion 1: a bad name replaced the tracked spell with " .. tostring(DB.track))
  ok(counterShown() and counterTitle():find("Lightning Bolt", 1, true), "criterion 1: the counter changed away from Lightning Bolt (" .. counterTitle() .. ")")
  ok(UI.chatText():find("Amnon", 1, true), "criterion 1: no chat message mentioning Amnon when a spell was already tracked")
end)

-- criterion 2: a known spell, stored with the game's casing
section(function()
  reset()
  UI.slash("track lightning bolt")
  ok(DB.track == "Lightning Bolt", "criterion 2: DB.track is " .. tostring(DB.track) .. ", want 'Lightning Bolt'")
  ok(counterShown(), "criterion 2: the counter is not shown for a known spell")
end)

-- criterion 3: the game knows it, the player doesn't
section(function()
  reset()
  UI.slash("track chain heal")
  ok(DB.track == nil, "criterion 3: an unlearned spell was accepted as " .. tostring(DB.track))
  ok(not counterShown(), "criterion 3: the counter was shown for an unlearned spell")
  ok(UI.chatText():lower():find("chain heal", 1, true), "criterion 3: no chat message about the rejected name: [" .. UI.chatText() .. "]")
end)

-- criterion 4: not a spell, but the damage meter recorded it
section(function()
  reset()
  DB.cal = { [CK] = { [KEY] = { solo = { time = 600, fights = 5, src = { ["Windfury Attack"] = { d = 5000, kind = "me", school = "Physical" } },
    samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {}, heal = {} } } } }
  ok(A.ActiveProfile() == KEY, "setup: profile changed")
  UI.slash("track windfury attack")
  ok(DB.track == "Windfury Attack", "criterion 4: a name from the meter was not accepted (DB.track " .. tostring(DB.track) .. ")")
  ok(counterShown(), "criterion 4: the counter is not shown for a metered name")
end)

-- criterion 5: the Settings box rejects quietly and says why on screen
section(function()
  reset()
  A.SetTab(1); A.RefreshWindow()
  ok(UpgradeScoutOptTrack, "criterion 5: no track box")
  A.Cal.Track.Set("Lightning Bolt"); A.RefreshWindow()   -- previous value, set directly
  ok(UpgradeScoutOptTrack:GetText() == "Lightning Bolt", "criterion 5 setup: box shows " .. UpgradeScoutOptTrack:GetText())
  UI.chat = {}
  UI.commit(UpgradeScoutOptTrack, "Amnon")
  ok(DB.track == "Lightning Bolt", "criterion 5: 'Amnon' in the box changed DB.track to " .. tostring(DB.track))
  ok(UI.chatText() == "", "criterion 5: the box printed to chat: [" .. UI.chatText() .. "]")
  ok(UpgradeScoutOptTrack:GetText() == "Lightning Bolt", "criterion 5: the box shows '" .. UpgradeScoutOptTrack:GetText() .. "', want the previous 'Lightning Bolt'")
  ok(UI.text():find("Amnon", 1, true), "criterion 5: Settings shows no message mentioning Amnon")
  UI.commit(UpgradeScoutOptTrack, "lightning bolt")
  ok(not UI.text():find("Amnon", 1, true), "criterion 5: the message about Amnon stayed after a valid entry")
  ok(DB.track == "Lightning Bolt", "criterion 5: a valid spell typed in the box gave DB.track " .. tostring(DB.track))
  -- also for an empty previous value
  reset()
  A.RefreshWindow()
  UI.commit(UpgradeScoutOptTrack, "Amnon")
  ok(DB.track == nil and UpgradeScoutOptTrack:GetText() == "", "criterion 5: with nothing tracked the box shows '" .. UpgradeScoutOptTrack:GetText() .. "' after a bad name")
end)

-- criterion 6: turning it off still works
section(function()
  reset()
  A.Cal.Track.Set("Lightning Bolt")   -- start it directly so this section does not depend on name checking
  ok(DB.track == "Lightning Bolt" and counterShown(), "criterion 6 setup failed")
  UI.slash("track off")
  ok(DB.track == nil, "criterion 6: '/us track off' left DB.track at " .. tostring(DB.track))
  ok(not counterShown(), "criterion 6: the counter stayed shown after '/us track off'")
  A.Cal.Track.Set("Lightning Bolt")
  UI.commit(UpgradeScoutOptTrack, "")
  ok(DB.track == nil, "criterion 6: a blank box left DB.track at " .. tostring(DB.track))
  ok(not counterShown(), "criterion 6: the counter stayed shown after blanking the box")
end)

if #failures > 0 then error(table.concat(failures, "\n"), 0) end
print("run62 ok")
