-- run180: 2026-12-05 bughunt fixes: Describe labels, non-finite slash numbers, bank rescan
-- while closed, "already equipped" for paired slots, thousands separators in ParseItem.
local H = dofile("./harness.lua")
local I, E = H.items, H.equipped
H.set("SHAMAN","Dwarf",40,300,40)
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
local fails = 0
local function check(label, ok) print(label, ok and "ok" or "FAIL"); if not ok then fails = fails + 1 end end
local _, prof = A.ActiveProfile()

-- 1. Describe labels
local c = { level = 40 }
for k, want in pairs({ heal = "healing", ohdps = "off-hand DPS", rangeddps = "ranged weapon DPS", wanddps = "wand DPS" }) do
  local d = A.Describe(k, { [k] = 5 }, {}, c, prof)
  check("describe " .. k .. ": " .. d, d ~= k and d:find(want, 1, true) ~= nil)
end

-- 2. non-finite slash numbers are refused, not saved
local DB = GearMeterDB
A.HandleSlash("threshold 1e999"); check("threshold inf refused", DB.bagThreshold ~= math.huge)
A.HandleSlash("threshold 7"); check("threshold 7 saved", DB.bagThreshold == 7)
A.HandleSlash("set ap 1e999")
local ov = DB.overrides and DB.overrides[next(DB.overrides) or ""]
check("set inf refused", not (ov and ov.ap == math.huge))
A.HandleSlash("tank 1e999"); check("tank inf refused", DB.tankSurvival ~= math.huge and DB.tankSurvival ~= 100)

-- 3. closed bank keeps the remembered copy
GetContainerNumSlots = function() return 0 end
GetContainerItemLink = function() return nil end
DB.bank = { ["Tester-PvE"] = { "kept" } }
BankFrame = { IsShown = function() return false end }
H.fire("PLAYERBANKSLOTS_CHANGED")
check("closed bank not overwritten", DB.bank["Tester-PvE"][1] == "kept")
BankFrame = { IsShown = function() return true end }
H.fire("PLAYERBANKSLOTS_CHANGED")
check("open bank rescanned", #DB.bank["Tester-PvE"] == 0)
BankFrame = nil

-- 4. paired slots
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local ring  = item(20, "INVTYPE_FINGER", "Miscellaneous", {"Finger","+5 Agility"})
local uring = item(21, "INVTYPE_FINGER", "Miscellaneous", {"Unique-Equipped","Finger","+5 Agility"})
local other = item(22, "INVTYPE_FINGER", "Miscellaneous", {"Finger","+2 Agility"})
E[11], E[12] = ring, other
local copies = 2  -- one worn, one in the bags
GetItemCount = function() return copies end
local _, why = A.CompareItem(ring); check("ring in one of two slots is compared: " .. tostring(why), why ~= "equipped")
copies = 2; E[12] = ring
_, why = A.CompareItem(ring); check("ring in both slots: equipped", why == "equipped")
copies = 1
E[11], E[12] = ring, other
_, why = A.CompareItem(ring); check("hovering the only (worn) copy: equipped", why == "equipped")
E[11], E[12] = uring, other
copies = 2
_, why = A.CompareItem(uring); check("unique ring in one slot: equipped", why == "equipped")

-- 5. thousands separators
local plate = item(30, "INVTYPE_CHEST", "Plate", {"Chest","Plate","1,200 Armor","+5 Strength","Equip: Increases attack power by 1,200."})
local st = A.ParseItem(plate)
check("1,200 armor parsed: " .. tostring(st and st.armor), st and st.armor == 1200)
check("by 1,200 ap parsed: " .. tostring(st and st.ap), st and st.ap == 1200)

assert(fails == 0, fails .. " check(s) failed")
