-- run64: the tracked spell belongs to one character; logging in as another starts with nothing tracked
local H = dofile("./harness.lua")
local UI = H.uiMock()
local failures = {}
local function section(fn) local s, e = pcall(fn); if not s then failures[#failures + 1] = tostring(e) end end
local function ok(c, msg) if not c then error("run64 FAIL: " .. msg, 0) end end

-- the game's spell book, and which spells the logged-in character has learned
local SPELLS = { stormstrike = { spellID = 17364, name = "Stormstrike" }, ["arcane shot"] = { spellID = 3044, name = "Arcane Shot" } }
local BYID = {}
for _, s in pairs(SPELLS) do BYID[s.spellID] = s end
local known = {}
C_Spell = { GetSpellInfo = function(x)
  if type(x) == "number" then return BYID[x] end
  return SPELLS[tostring(x):lower()]
end, GetSpellName = function(id) return BYID[id] and BYID[id].name end }
IsPlayerSpell = function(id) return known[id] == true end

local A = __EC_ALL()
local DB = UpgradeScoutDB
local who = "Tester"
UnitName = function() return who end

local function login(name, class, spells)
  who = name
  H.set(class, "Dwarf", 30, 400, 20)
  known = {}
  for _, id in ipairs(spells) do known[id] = true end
  H.fire("PLAYER_LOGIN")
  UI.chat = {}
end
local SHAMAN = function() login("Shamy", "SHAMAN", { 17364 }) end
local HUNTER = function() login("Hunty", "HUNTER", { 3044 }) end
local function counterShown() return UpgradeScoutTrack and UpgradeScoutTrack:IsShown() end
local function settingsBox()
  A.SetTab(1); A.RefreshWindow()
  return UpgradeScoutOptTrack and UpgradeScoutOptTrack:GetText()
end

UI.slash("")
ok(UpgradeScoutFrame and UpgradeScoutFrame:IsShown(), "/us did not open the window")

-- criterion 1: another character does not inherit the tracked spell
section(function()
  DB.trackBy = nil; DB.track = nil
  SHAMAN()
  UI.slash("track stormstrike")
  ok(DB.track == "Stormstrike", "criterion 1 setup: the shaman could not track Stormstrike (" .. tostring(DB.track) .. ")")
  ok(counterShown(), "criterion 1 setup: counter not shown for the shaman")
  HUNTER()
  ok(DB.track == nil, "criterion 1: the hunter logs in tracking " .. tostring(DB.track))
  ok(not counterShown(), "criterion 1: the counter is still shown after logging in as the hunter")
  local box = settingsBox()
  ok(box == "", "criterion 1: the hunter's Settings track box shows '" .. tostring(box) .. "'")
end)

-- criterion 2: each character gets its own back
section(function()
  HUNTER()
  UI.slash("track arcane shot")
  ok(DB.track == "Arcane Shot", "criterion 2 setup: the hunter could not track Arcane Shot (" .. tostring(DB.track) .. ")")
  SHAMAN()
  ok(DB.track == "Stormstrike", "criterion 2: back on the shaman DB.track is " .. tostring(DB.track) .. ", want Stormstrike")
  ok(counterShown(), "criterion 2: the counter is hidden for the shaman who tracks Stormstrike")
  ok(settingsBox() == "Stormstrike", "criterion 2: the shaman's Settings box shows '" .. tostring(settingsBox()) .. "'")
  HUNTER()
  ok(DB.track == "Arcane Shot", "criterion 2: back on the hunter DB.track is " .. tostring(DB.track) .. ", want Arcane Shot")
  ok(counterShown(), "criterion 2: the counter is hidden for the hunter who tracks Arcane Shot")
end)

-- criterion 3: turning it off on one character leaves the other alone
section(function()
  SHAMAN(); UI.slash("track stormstrike")
  HUNTER(); UI.slash("track arcane shot")
  UI.slash("track off")
  ok(DB.track == nil, "criterion 3 setup: /us track off left DB.track at " .. tostring(DB.track))
  SHAMAN()
  ok(DB.track == "Stormstrike", "criterion 3: after the hunter turned it off, the shaman has " .. tostring(DB.track))
  HUNTER()
  ok(DB.track == nil and not counterShown(), "criterion 3: the hunter's off did not stick (" .. tostring(DB.track) .. ")")
end)

-- criterion 4: a value saved before per-character tracking
section(function()
  DB.trackBy = nil; DB.track = "Stormstrike"
  HUNTER()
  ok(DB.track == nil, "criterion 4: the legacy 'Stormstrike' went to the hunter (DB.track " .. tostring(DB.track) .. ")")
  ok(not counterShown(), "criterion 4: the counter is shown for the hunter from the legacy value")
  ok(not (DB.trackBy and DB.trackBy["Hunty-PvE"]), "criterion 4: the legacy value was saved for the hunter")
  -- the hunter's login must not throw the legacy value away for the shaman
  DB.trackBy = nil; DB.track = "Stormstrike"
  SHAMAN()
  ok(DB.track == "Stormstrike", "criterion 4: the shaman who knows Stormstrike has " .. tostring(DB.track))
  ok(DB.trackBy and DB.trackBy["Shamy-PvE"] == "Stormstrike", "criterion 4: the legacy value was not saved for the shaman (trackBy " .. tostring(DB.trackBy and DB.trackBy["Shamy-PvE"]) .. ")")
  HUNTER()
  ok(DB.track == nil, "criterion 4: after migration the hunter inherits " .. tostring(DB.track))
end)

if #failures > 0 then error(table.concat(failures, "\n"), 0) end
print("run64 ok")
