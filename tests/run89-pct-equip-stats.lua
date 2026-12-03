-- run89: percentage equip stats (#142). WoW Forever writes them with a decimal ("by 1.0%")
-- and capitalised ("Critical Strike with Melee and Ranged attacks by 1%"); both were
-- dropped by ParseItem, so the item scored and compared as if the line weren't there.
-- Tooltip text below is verbatim from the Forever item database.
local H = dofile("./harness.lua")
local I = H.items
local A = __EC_ALL()
local function fail(msg) error("run89 FAIL: " .. msg, 0) end
local function ok(c, msg) if not c then fail(msg) end end
local function near(a, b) return math.abs((a or 0) - (b or 0)) < 1e-9 end

local function item(id, loc, sub, lines)
  I[tostring(id)] = lines; lines.loc = loc; lines.sub = sub
  return "|Hitem:" .. id .. ":0|h[" .. id .. "]|h"
end
H.set("ROGUE", "Human", 60, 1000, 0)

-- Devilsaur Gauntlets (15063) on Forever
local dino = item(15063, "INVTYPE_HAND", "Leather", {
  "Leather", "103 Armor", "+9 Stamina",
  "Equip: Improves your chance to get a critical strike by 1.0%.",
  "Equip: +28 Attack Power.",
  "(2) Set: Improves your chance to hit by 2%.",
})
-- Blackhand's Breadth (13965) on Forever
local bb = item(13965, "INVTYPE_TRINKET", "Miscellaneous", {
  "Trinket",
  "Equip: Improves your chance to get a Critical Strike with Melee and Ranged attacks by 1%.",
  "Use: Marks your target, increasing your Critical Strike chance against them by 5% for 20 sec. This effect is doubled against Orcs and Ogres. (5 Min Cooldown)",
})
-- Master Dragonslayer's Ring (19384) and Band of Forced Concentration (19403) on Forever
local mdr = item(19384, "INVTYPE_FINGER", "Miscellaneous", {
  "+14 Stamina", "Equip: Improves your chance to hit by 1.0%.", "Equip: +48 Attack Power.",
})
local bfc = item(19403, "INVTYPE_FINGER", "Miscellaneous", {
  "+12 Intellect", "+9 Stamina", "Equip: Improves your chance to hit by 1.0%.",
  "Equip: Increases damage and healing done by magical spells and effects by up to 21.",
})
-- Classic wording, and the defensive percentages with a decimal or a capital
local classic = item(13966, "INVTYPE_TRINKET", "Miscellaneous", {
  "Equip: Improves your chance to get a critical strike by 2%.",
  "Equip: Improves your chance to hit with spells by 1%.",
})
local tank = item(13967, "INVTYPE_FINGER", "Miscellaneous", {
  "Equip: Increases your chance to dodge an attack by 1.0%.",
  "Equip: Increases your chance to Parry an attack by 1%.",
  "Equip: Increases your chance to block attacks with a shield by 1.5%.",
})

local d = A.ParseItem(dino)
ok(near(d.critp, 1), "Devilsaur Gauntlets: critp should be 1, got " .. tostring(d.critp))
ok(near(d.ap, 28) and near(d.sta, 9), "Devilsaur Gauntlets: AP/Stamina misparsed")
ok(d.hitp == nil, "Devilsaur Gauntlets: the set bonus must not count as item hit")

local b = A.ParseItem(bb)
ok(near(b.critp, 1), "Blackhand's Breadth: critp should be 1, got " .. tostring(b.critp))

local m = A.ParseItem(mdr)
ok(near(m.hitp, 1), "Master Dragonslayer's Ring: hitp should be 1, got " .. tostring(m.hitp))
local f = A.ParseItem(bfc)
ok(near(f.hitp, 1), "Band of Forced Concentration: hitp should be 1, got " .. tostring(f.hitp))

local cl = A.ParseItem(classic)
ok(near(cl.critp, 2) and near(cl.hitp, 1), "classic wording: critp 2 / hitp 1 expected")

local t = A.ParseItem(tank)
ok(near(t.dodgep, 1) and near(t.parryp, 1) and near(t.blockp, 1.5),
  string.format("tank: dodge/parry/block %% expected 1/1/1.5, got %s/%s/%s", tostring(t.dodgep), tostring(t.parryp), tostring(t.blockp)))

-- the score moves by exactly the weighted amount of the percentage
local c = { level = 60, hitNow = 0, expNow = 0 }
local w = { critp = 8, hitp = 10, ap = 1, sta = 0, armor = 0 }
local prof = { key = "test" }
local _, pd = A.ItemValue(d, {}, c, w, prof, 10, 9, 0)
ok(near(pd.critp, 8), "Devilsaur Gauntlets: crit should add 1% x 8 = 8, got " .. tostring(pd.critp))
local _, pb = A.ItemValue(b, {}, c, w, prof, 13, 9, 0)
ok(near(pb.critp, 8), "Blackhand's Breadth: crit should add 1% x 8 = 8, got " .. tostring(pb.critp))
local _, pm = A.ItemValue(m, {}, c, w, prof, 11, 9, 0)
ok(near(pm.hit, 10), "Master Dragonslayer's Ring: hit should add 1% x 10 = 10, got " .. tostring(pm.hit))

-- comparison: the trinket beats the same trinket without its crit line by the crit's worth
local bare = A.ParseItem(item(13968, "INVTYPE_TRINKET", "Miscellaneous", { "Trinket" }))
local vb = A.ItemValue(b, {}, c, w, prof, 13, 9, 0)
local v0 = A.ItemValue(bare, {}, c, w, prof, 13, 9, 0)
ok(near(vb - v0, 8), "Blackhand's Breadth vs a blank trinket should differ by 8, got " .. tostring(vb - v0))

print("run89 OK")
