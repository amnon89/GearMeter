-- run97: Demonology Warlock profile (#221), from docs/profile-drafts/demonology.md §6, §7, §10.
--   1 automatic pick: most points in Demonology gives demonology (it gave affliction before #221);
--     Affliction and Destruction still win their own trees
--   2 manual pick and the list of choices
--   3 reference level 60 raid character, Shadow variant (Succubus out): the draft's numbers
--   3b Fire variant (Imp out): crit below hit, Fire leads the schools
--   4 level 30 solo, Succubus out: sane, non-zero, ordered weights; the demon is ~40% of the damage
--   5 hit cap: raid boss 17%, leveling 4%; hit past it is worth 0 end to end
--   6 mana priced over one bar: a measured 180 s raid fight gives exactly 36 x manaW for mp5;
--     contexts off keeps raid weights at 60
--   7 the demon isn't counted twice: Weights() keeps demonology's D; Affliction's division unchanged
--   8 robustness: levels 8/30/60 x raid/dungeon/solo x with/without data x demon API absent/nil/secret;
--     a measured AoE mix; an unknown spell lowers piercing
--   9 Talents and Math tabs open
local H = dofile("./harness.lua")
local UI = H.uiMock()
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc = loc; I[tostring(id)].sub = sub; return "|Hitem:" .. id .. ":0|h[" .. id .. "]|h" end
local A = __EC_ALL()
local DB = GearMeterDB
local failures = {}
local function section(name, fn)
  local s, e = pcall(fn)
  if not s then failures[#failures + 1] = name .. ": " .. tostring(e) end
end
local function ok(c, msg) if not c then error(msg, 0) end end
local function within(v, want, tol, what)
  ok(type(v) == "number" and math.abs(v - want) <= tol,
    string.format("%s: expected %.3f +- %.3f, got %s", what, want, tol, tostring(v)))
end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

local CRIT = 12
GetCritChance = function() return CRIT end
GetSpellCritChance = function() return CRIT end
-- the demon that is out: nil = no pet
local PET
UnitExists = function(u) return u == "pet" and PET ~= nil end
UnitCreatureFamily = function(u) return u == "pet" and PET or nil end

-- 2/31/18, Shadow variant (Succubus out, Imp sacrificed): the draft's build (§1)
local SHADOW = {
  Suppression = 1, ["Improved Corruption"] = 1,
  ["Demonic Embrace"] = 5, ["Improved Sayaad"] = 3, ["Fel Vitality"] = 3, ["Unholy Power"] = 5,
  ["Demonic Sacrifice"] = 1, ["Demonic Brand"] = 3, ["Soul Link"] = 1, ["Demonic Knowledge"] = 3,
  ["Master Demonologist"] = 5, ["Demonic Pact"] = 1, Decimation = 1,
  ["Improved Shadow Bolt"] = 5, Bane = 5, Ruin = 5, ["Agonizing Flames"] = 3,
}
-- 2/31/18, Fire variant (Imp out, Succubus sacrificed)
local FIRE = {
  Suppression = 1, ["Improved Corruption"] = 1,
  ["Demonic Embrace"] = 5, ["Improved Imp"] = 3, ["Fel Vitality"] = 2, ["Unholy Power"] = 5,
  ["Demonic Sacrifice"] = 1, ["Demonic Brand"] = 3, ["Soul Link"] = 1, ["Demonic Knowledge"] = 3,
  ["Master Demonologist"] = 5, ["Demonic Pact"] = 1, Decimation = 2,
  Bane = 5, Aftermath = 5, Ruin = 5, ["Agonizing Flames"] = 3,
}
local AFFLICTION = { Suppression = 5, ["Improved Corruption"] = 5, ["Improved Life Tap"] = 2, ["Soul Harvest"] = 5, Pandemic = 3,
  Nightfall = 2, ["Shadow Mastery"] = 5, ["Siphon Life"] = 1, ["Fel Concentration"] = 3, ["Demonic Embrace"] = 5 }
local DESTRUCTION = { ["Improved Shadow Bolt"] = 5, Bane = 5, Ruin = 5, Cataclysm = 5, ["Destructive Reach"] = 2,
  Intensity = 2, ["Shadow and Flame"] = 5, Conflagrate = 1, ["Demonic Embrace"] = 5 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local function setup(level, talents, sp, pet, crit)
  CRIT = crit or 12
  PET = pet
  setTalents(talents)
  for k in pairs(E) do E[k] = nil end
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  DB.manaAuto = true; DB.manaCare = 0.03
  H.set("WARLOCK", "Human", level, 0, sp or 600)
  A.HandleSlash("profile demonology")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "demonology" and prof, "setup: '/gm profile demonology' did not give the demonology profile (got " .. tostring(key) .. ")")
  return key, prof
end
local function weigh()
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  return w, D, c, key, prof
end
local n = 700
local function ring(lines) n = n + 1; return item(n, "INVTYPE_FINGER", "Miscellaneous", lines) end
local function gearHit(slotLoc, slot, pct)
  n = n + 1
  E[slot] = item(n, slotLoc, "Cloth", { "x", "Equip: Improves your chance to hit with spells by " .. pct .. "%." })
end
local function pct(link) local r, why = A.CompareItem(link, "demonology"); ok(r, "CompareItem gave no result: " .. tostring(why)); return r.pct end

-- 1: automatic choice. Before #221 AUTO sent the Demonology tree to affliction.
section("1 (automatic profile)", function()
  H.set("WARLOCK", "Human", 60, 0, 600)
  PET = nil
  setTalents(SHADOW); auto()
  local key, prof, manual = A.ActiveProfile()
  ok(key == "demonology", "2/31/18 (most points in Demonology): expected 'demonology', got " .. tostring(key))
  ok(prof and prof.name == "Demonology", "expected the name 'Demonology', got " .. tostring(prof and prof.name))
  ok(prof.key == "demonology" and prof.class == "WARLOCK" and prof.tree == 2 and prof.spSchool == 6, "demonology profile fields wrong")
  ok(manual == false, "an automatic pick must not be reported as manual")
  setTalents(FIRE); auto()
  ok(A.ActiveProfile() == "demonology", "Fire 2/31/18: expected 'demonology', got " .. tostring((A.ActiveProfile())))
  setTalents({ ["Demonic Embrace"] = 1 }); auto()
  ok(A.ActiveProfile() == "demonology", "one Demonology point: expected 'demonology', got " .. tostring((A.ActiveProfile())))
  setTalents(AFFLICTION); auto()
  ok(A.ActiveProfile() == "affliction", "most points in Affliction: expected 'affliction', got " .. tostring((A.ActiveProfile())))
  setTalents(DESTRUCTION); auto()
  ok(A.ActiveProfile() == "destruction", "most points in Destruction: expected 'destruction', got " .. tostring((A.ActiveProfile())))
  setTalents({}); auto()
  ok(A.ActiveProfile() == "affliction", "no talent points: expected 'affliction', got " .. tostring((A.ActiveProfile())))
end)

-- 2: manual choice and the list of choices
section("2 (manual choice)", function()
  H.set("WARLOCK", "Human", 60, 0, 600)
  setTalents(AFFLICTION); auto()
  UI.chat = {}
  A.HandleSlash("profile demonology")
  local key, _, manual = A.ActiveProfile()
  ok(key == "demonology" and manual == true, "/gm profile demonology: got " .. tostring(key) .. ", manual " .. tostring(manual))
  ok(UI.chatText():find("Demonology", 1, true), "/gm profile demonology: the reply should say 'Demonology', got: " .. UI.chatText())
  local seen = {}
  for _, k in ipairs(A.ClassProfiles()) do seen[k] = true end
  ok(seen.affliction and seen.demonology and seen.destruction, "all three warlock profiles should be selectable")
  UI.chat = {}
  A.HandleSlash("profile")
  ok(UI.chatText():find("demonology", 1, true), "/gm profile should list 'demonology', got: " .. UI.chatText())
  A.HandleSlash("profile auto")
  ok(A.ActiveProfile() == "affliction", "/gm profile auto with Affliction talents: expected affliction")
end)

-- 3: the draft's reference character (§6): 600 spell damage (Demonic Knowledge included), 12% crit,
-- 8% hit (7% gear + Suppression 1), 2/31/18 Shadow, Succubus out, raid boss, /gm mana low.
-- Tolerances are the draft's own acceptance criteria (§10.2).
section("3 (reference level 60 raid character, Shadow)", function()
  setup(60, SHADOW, 600, "Succubus", 12)
  gearHit("INVTYPE_HEAD", 1, 3); gearHit("INVTYPE_HAND", 10, 4)
  DB.manaCare = 0.005
  A.Invalidate()
  local w, D, c, _, prof = weigh()
  within(c.hitNow, 8, 1e-9, "hit now (7% gear + Suppression 1)")
  within(w.hitp, 8.52, 0.6, "1% hit")
  within(w.critp, 10.2, 0.5, "1% crit")
  within(w.haster * 10, 6.21, 0.6, "1% haste")
  within(w.sp_Shadow, 0.776, 0.02, "Shadow damage")
  within(w.sp_Fire, 0.202, 0.02, "Fire damage")
  within(D, 1096, 50, "damage base D")
  local _, _, x = prof.weights(c, 0.005)
  ok(x.variant == "shadow" and x.demon == "Succubus", "expected the Shadow variant with the Succubus, got " .. tostring(x.variant) .. "/" .. tostring(x.demon))
  within(x.pet, 0.215, 0.03, "demon share of damage")
  -- the published order (Wowhead/ConquestCapped: crit ~ hit > haste > spell damage > Intellect)
  ok(w.critp > w.haster * 10 and w.hitp > w.haster * 10 and w.haster * 10 > w.sp and w.sp > w.int,
    string.format("stat order broken: hit %.2f, crit %.2f, haste %.2f, sp %.2f, int %.3f", w.hitp, w.critp, w.haster * 10, w.sp, w.int))
  local r = w.critp / w.hitp
  ok(r >= 1.0 and r <= 1.4, string.format("Shadow crit/hit %.3f outside [1.0, 1.4] (draft 1.20)", r))
end)

-- 3b: Fire variant, Imp out (§10.3): crit about 7.5, below hit about 9.8; Fire leads
section("3b (reference level 60 raid character, Fire)", function()
  setup(60, FIRE, 600, "Imp", 12)
  gearHit("INVTYPE_HEAD", 1, 3); gearHit("INVTYPE_HAND", 10, 4)
  DB.manaCare = 0.005
  A.Invalidate()
  local w, _, c, _, prof = weigh()
  local _, _, x = prof.weights(c, 0.005)
  ok(x.variant == "fire" and x.demon == "Imp", "expected the Fire variant with the Imp, got " .. tostring(x.variant) .. "/" .. tostring(x.demon))
  within(w.hitp, 9.77, 0.6, "Fire: 1% hit")
  within(w.critp, 7.45, 0.5, "Fire: 1% crit")
  within(w.sp_Fire, 0.730, 0.02, "Fire: Fire damage")
  within(w.sp_Shadow, 0.210, 0.02, "Fire: Shadow damage")
  ok(w.critp < w.hitp and w.sp_Fire > w.sp_Shadow, "Fire variant: crit should sit below hit and Fire above Shadow")
  -- with no demon out, the talents pick the variant
  PET = nil
  local _, _, x2 = prof.weights(A.GetChar(prof), 0.005)
  ok(x2.variant == "fire", "Improved Imp / Aftermath with no demon out: expected the Fire variant, got " .. tostring(x2.variant))
end)

-- 4: level 30 solo, Succubus, DK 1 (§7): the demon is ~40% of the damage, Stamina above Spirit
section("4 (level 30 solo weights)", function()
  -- 21 points: Voidwalker until 20, then the Succubus with the brand on its target from 25 (§3)
  local L30 = { Suppression = 2, ["Demonic Embrace"] = 5, ["Improved Sayaad"] = 3, ["Unholy Power"] = 5,
    ["Demonic Brand"] = 3, ["Demonic Knowledge"] = 1, ["Fel Vitality"] = 2 }
  setup(30, L30, 60, "Succubus", 7)
  local w, D, c, _, prof = weigh()
  ok(c.hitNow == 2 and A.Caps("demonology", prof) == 4, "setup: expected 2% hit under a 4% cap")
  for _, k in ipairs({ "sp", "sp_Shadow", "int", "spi", "mp5", "sta", "critp", "critr", "hitp", "hitr", "haster", "pierce" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  local _, _, x = prof.weights(c, 0.03)
  ok(x.enc == "solo", "level 30 with no data should weigh for solo, got " .. tostring(x.enc))
  within(x.pet, 0.417, 0.06, "level 30 demon share")
  within(w.critp / (D / 100), 0.564, 0.06, "level 30 crit, % damage per 1%")
  within(w.hitp / (D / 100), 0.679, 0.08, "level 30 hit, % damage per 1%")
  ok(w.sta > w.spi, string.format("solo: Stamina (%.3f) should be worth more than Spirit (%.3f)", w.sta, w.spi))
  ok(w.hitp > w.critp and w.critp > w.sp and w.sp > w.int,
    string.format("level 30 order broken: hit %.3f, crit %.3f, sp %.3f, int %.3f", w.hitp, w.critp, w.sp, w.int))
end)

-- 5: hit caps, end to end through CompareItem
section("5a (raid hit cap)", function()
  local _, prof = setup(60, SHADOW, 600, "Succubus")
  local w, _, c = weigh()
  ok(A.Caps("demonology", prof) == 17, "level 60 hit cap should be 17")
  ok(c.hitNow < 17 and w.hitp > 0, "below the cap hit should have value")
  local withHit = ring({ "Finger", "+10 Intellect", "Equip: Improves your chance to hit with spells by 3%." })
  local plain   = ring({ "Finger", "+10 Intellect" })
  ok(pct(withHit) > pct(plain), "below the cap a ring with +3% hit should score higher")
  gearHit("INVTYPE_HEAD", 1, 5); gearHit("INVTYPE_HAND", 10, 5); gearHit("INVTYPE_NECK", 2, 6)
  A.Invalidate()
  local _, _, c2 = weigh()
  ok(c2.hitNow >= 17, "setup: hit should reach 17%, hitNow=" .. tostring(c2.hitNow))
  local a, b = pct(withHit), pct(plain)
  ok(math.abs(a - b) < 1e-9, string.format("at the cap extra hit must be worth 0: %.6f vs %.6f", a, b))
end)
section("5b (leveling hit cap)", function()
  local _, prof = setup(30, {}, 60, "Voidwalker")
  local w, _, c = weigh()
  ok(A.Caps("demonology", prof) == 4 and c.hitNow == 0 and w.hitp > 0, "level 30: cap 4, no hit, hit has value")
  local withHit = ring({ "Finger", "+10 Intellect", "Equip: Improves your chance to hit with spells by 2%." })
  local plain   = ring({ "Finger", "+10 Intellect" })
  ok(pct(withHit) > pct(plain), "with 0 hit a ring with +2% hit should score higher")
  gearHit("INVTYPE_HEAD", 1, 4)
  A.Invalidate()
  local a, b = pct(withHit), pct(plain)
  ok(math.abs(a - b) < 1e-9, string.format("at 4%% hit extra hit must be worth 0: %.6f vs %.6f", a, b))
end)

-- 6: mana priced from measured fights
local function measured(fights, downN, down, ctx, src)
  DB.contexts = ctx ~= "solo" or nil   -- with the split off, every fight is filed under "solo"
  DB.cal = { ["Tester-PvE"] = { demonology = { [ctx or "raid"] = {
    time = 1800, fights = fights, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    down = down, downN = downN,
    src = src or { ["Shadow Bolt"] = { d = 1000, school = "Shadow", kind = "me" } },
  } } } }
  A.Invalidate()
end
section("6 (mp5 from measured fights)", function()
  setup(60, SHADOW, 600, "Succubus")
  A.HandleSlash("mana med")
  local care = DB.manaCare
  ok(type(care) == "number" and care > 0, "setup: /gm mana med did not set a mana-care value")
  measured(10, 0, 0)            -- 180 s fights, no downtime
  local w, _, c = weigh()
  ok(c.cal, "setup: the measured raid data was not picked up")
  ok(math.abs(w.mp5 - 36 * c.manaUsed) < 1e-9, string.format("180 s raid fights: mp5 should be 36 x manaW = %.6f, got %s", 36 * c.manaUsed, tostring(w.mp5)))
  measured(60, 5, 100, "dungeon")   -- 30 s fights, 20 s downtime
  local w2, _, c2 = weigh()
  ok(finite(w2.mp5) and math.abs(w2.mp5 - 36 * c2.manaUsed) > 1e-6, "30 s fights with downtime: mp5 should differ from 36 x manaW, got " .. tostring(w2.mp5))
end)
section("6b (contexts off: measured data keeps the level default)", function()
  setup(60, SHADOW, 600, "Succubus")
  gearHit("INVTYPE_HEAD", 1, 6)
  measured(10, 0, 0, "solo")
  local w, _, c, _, prof = weigh()
  ok(c.cal and c.cal.ctx == "solo", "setup: expected measured data filed under solo, got " .. tostring(c.cal and c.cal.ctx))
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.enc == "raid", "contexts off, level 60: expected raid weights, got " .. tostring(x.enc))
  ok(w.hitp > 0 and A.Caps("demonology", prof) == 17, "contexts off, level 60 at 7% hit: hit should still have value under a 17% cap")
  ok(math.abs(w.mp5 - 36 * c.manaUsed) < 1e-9, "contexts off, measured 180 s fights: mp5 should be 36 x manaW")
end)

-- 7: the demon's share is priced inside the profile, so Weights() must not shrink D for it again.
-- Affliction keeps the old division exactly.
section("7 (demon not counted twice)", function()
  local src = { ["Shadow Bolt"] = { d = 600, school = "Shadow", kind = "me" }, Corruption = { d = 150, school = "Shadow", kind = "me" },
    ["Pet melee"] = { d = 250, school = "Physical", kind = "pet" } }
  local _, prof = setup(60, SHADOW, 600, "Succubus")
  measured(10, 0, 0, "raid", src)
  local c = A.GetChar(prof)
  ok(c.cal and math.abs(c.cal.pet - 0.25) < 1e-9, "setup: expected a measured demon share of 0.25, got " .. tostring(c.cal and c.cal.pet))
  local _, Draw = prof.weights(c, DB.manaCare)
  local _, Dw = A.Weights("demonology", prof, c)
  ok(math.abs(Dw - Draw) < 1e-9, string.format("demonology: Weights() D %.3f should equal the profile's D %.3f (no extra 1/(1-pet))", Dw, Draw))
  local note
  for _, r in ipairs(c.calNotes or {}) do if r[1] == "Demon's share of your damage" then note = r end end
  ok(note and note[3] == c.cal.pet, "the demon note should show the measured share")
  local _, _, x0 = prof.weights(setmetatable({ cal = false }, { __index = c }), DB.manaCare)
  ok(math.abs(note[2] - x0.pet) < 1e-9, string.format("the note's model column (%.3f) should be the share before the measured mix (%.3f)", note[2], x0.pet))
  -- Affliction with the same data: D / (1 - Mix(0, pet, b)), as before #221
  setTalents(AFFLICTION)
  A.HandleSlash("profile affliction"); A.Invalidate()
  DB.cal = { ["Tester-PvE"] = { affliction = DB.cal["Tester-PvE"].demonology } }
  A.Invalidate()
  local _, ap = A.ActiveProfile()
  local ca = A.GetChar(ap)
  local _, Dar = ap.weights(ca, DB.manaCare)
  local _, Daw = A.Weights("affliction", ap, ca)
  local used = ca.cal.b * ca.cal.pet
  ok(math.abs(Daw - Dar / (1 - used)) < 1e-6, string.format("affliction: D should still be divided by 1 - %.3f: %.3f vs %.3f", used, Daw, Dar / (1 - used)))
end)

-- 8: encounters and robustness, straight through prof.weights
section("8 (encounters)", function()
  local _, prof = setup(60, SHADOW, 600, "Succubus")
  DB.contexts = true
  local c = A.GetChar(prof)
  c.hitNow = 8
  c.cal = nil
  local wr, Dr, xr = prof.weights(c, 0.03)
  ok(xr.enc == "raid", "level 60 with no data should weigh for raid, got " .. tostring(xr.enc))
  c.cal = { ctx = "solo", fightLen = 30, gap = 20, b = 1 }
  local ws, _, xs = prof.weights(c, 0.03)
  ok(xs.enc == "solo" and ws.mp5 < wr.mp5 and ws.sta > wr.sta, "solo at 60: mp5 below raid, Stamina above raid")
  c.cal = { ctx = "dungeon", b = 1 }
  c.hitNow = 4
  local wd4 = prof.weights(c, 0.03)
  c.hitNow = 6
  local wd6 = prof.weights(c, 0.03)
  ok(wd4.hitp > wd6.hitp and wd6.hitp / (Dr / 100) < 0.15, "dungeon past 6% hit: only the demon's swings gain from hit")
  c.cal = { ctx = "raid", fightLen = 180, b = 1 }
  ok(math.abs(prof.weights(c, 0.017).mp5 - 36 * 0.017) < 1e-9, "raid, measured 180 s: mp5 should be exactly 36 x manaW")
  -- §10.9: a measured AoE mix raises Fire; an unknown spell counts as 'other'
  c.hitNow = 8
  c.cal = { ctx = "raid", b = 1, srcShare = { Hellfire = 0.5, ["Bane of Agony"] = 0.2, Corruption = 0.1, ["Pet melee"] = 0.2 } }
  local wa = prof.weights(c, 0.03)
  ok(wa.sp_Fire > 0.3 and wa.sp_Fire > 1.5 * wr.sp_Fire, string.format("Hellfire mix: Fire share %.3f should be above 0.3 (raid default %.3f)", wa.sp_Fire, wr.sp_Fire))
  c.cal = { ctx = "raid", b = 1, srcShare = { ["Shadow Bolt"] = 0.7, Shoot = 0.3 } }
  local wo, Do = prof.weights(c, 0.03)
  ok(wo.pierce / (Do / 100) < 0.185, "an unknown spell should lower piercing below 0.185 per %")
  -- the demon's damage as the Combat tab labels it ("Pet melee", "Pet <spell>") stays the demon's:
  -- it scales with your hit and crit and isn't pierced; other warlock spells still scale
  c.cal = { ctx = "raid", b = 1, srcShare = { ["Shadow Bolt"] = 0.4, Corruption = 0.15, Shadowburn = 0.05,
    ["Pet melee"] = 0.15, ["Pet Lash of Pain"] = 0.05, ["Pet Demonic Brand"] = 0.1, ["Melee (white hits)"] = 0.1 } }
  local wm, Dm, xm = prof.weights(c, 0.03)
  ok(math.abs(xm.petUsed - 0.3) < 1e-9, string.format("measured demon labels: demon share should be 0.30, got %.3f", xm.petUsed))
  within(xm.shares.other, 0.1, 1e-9, "only your own white hits count as 'other'")
  within(wm.pierce / (Dm / 100), 0.185 * 0.6, 1e-9, "piercing per %: your own scaling spells only (0.6 of the damage)")
end)
section("8b (robustness)", function()
  local oldF = UnitCreatureFamily
  local apis = {
    { "absent", nil }, { "nil", function() return nil end }, { "unknown", function() return "Doomguard" end },
    { "secret", function() return "Succubus" end, true },
  }
  for _, lvl in ipairs({ 8, 30, 60 }) do
    for _, talents in ipairs({ {}, SHADOW, FIRE }) do
      local _, prof = setup(lvl, talents, lvl * 10, "Imp")
      for _, api in ipairs(apis) do
        UnitCreatureFamily = api[2]
        local oldSecret = issecretvalue
        if api[3] then issecretvalue = function(v) return type(v) == "string" end end
        for _, cal in ipairs({ false, { ctx = "raid", b = 0.5 }, { ctx = "dungeon", b = 1, fightLen = 40, gap = 15 }, { ctx = "solo", b = 1, fightLen = 30, gap = 20 } }) do
          DB.contexts = true
          local c = A.GetChar(prof)
          c.cal = cal or nil
          local s, w, D = pcall(prof.weights, c, 0.03)
          local tag = string.format("level %d, %d talents, demon API %s, %s", lvl, (talents == SHADOW and 1 or talents == FIRE and 2 or 0), api[1], cal and cal.ctx or "no data")
          ok(s, tag .. ": threw " .. tostring(w))
          ok(finite(D) and D > 0, tag .. ": D " .. tostring(D))
          for k, v in pairs(w) do ok(finite(v) and v >= 0, tag .. ": weight " .. k .. " = " .. tostring(v)) end
        end
        issecretvalue = oldSecret
      end
    end
  end
  UnitCreatureFamily = oldF
end)

-- 9: the Talents and Math tabs build
section("9 (tabs)", function()
  setup(60, SHADOW, 600, "Succubus")
  local errs0 = #A.Errs()
  local k60, p60 = A.ActiveProfile()
  local okT, eT = pcall(A.TabTalents, k60, p60)
  ok(okT, "Talents tab threw: " .. tostring(eT))
  local okM, eM = pcall(A.TabMath, k60, p60)
  ok(okM, "Math tab threw: " .. tostring(eM))
  ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
end)

DB.contexts = nil
PET = nil
UnitExists, UnitCreatureFamily = nil, nil
if #failures > 0 then error("run97 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run97 ok")
