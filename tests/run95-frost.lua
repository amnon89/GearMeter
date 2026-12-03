-- run95: Frost Mage profile (#219). Ported from feat/frost-mage's run73/run74 and extended with the
-- draft's reference character (docs/profile-drafts/frost.md §6, §12).
--   1 automatic pick (most points in Frost), Fire and Arcane untouched
--   2 manual pick and the list of choices
--   3 reference level 60 raid character: the published stat order, within the draft's tolerances
--   4 level 30 solo: sane, non-zero, ordered weights
--   5 hit cap: raid boss 17%, leveling 4%; hit past it is worth 0 end to end
--   6 spell damage schools
--   7 mana priced over one bar: a measured 180 s raid fight gives exactly 36 x manaW for mp5
--   8 encounter defaults and switches (raid at 60, solo below; measured context wins)
--   9 a fresh level 10 mage with no talents: every weight finite, no errors; Talents/Math tabs open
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

local CRIT = 20
GetCritChance = function() return CRIT end
GetSpellCritChance = function() return CRIT end

local FROST  = { ["Ice Shards"] = 5, Shatter = 3, ["Winter's Chill"] = 5, Precision = 3, ["Fingers of Frost"] = 2 }
local FIRE   = { Ignite = 5, ["Critical Mass"] = 3, ["Heating Up"] = 1, ["Master of Elements"] = 3, ["Fire Power"] = 3, Incineration = 5, Combustion = 1, ["Improved Scorch"] = 3 }
local ARCANE = { ["Arcane Mind"] = 5, ["Arcane Instability"] = 3, ["Arcane Concentration"] = 5, ["Arcane Power"] = 1 }
-- Icy Veins 18/0/33, the draft's reference build (§6)
local REF = {
  ["Improved Frostbolt"] = 5, Precision = 3, ["Ice Shards"] = 5, ["Ice Lance"] = 1, Shatter = 3,
  ["Improved Cone of Cold"] = 3, ["Cold Snap"] = 1, ["Fingers of Frost"] = 2, ["Winter's Chill"] = 5, ["Ice Barrier"] = 1,
  ["Arcane Meditation"] = 3, ["Arcane Concentration"] = 5, ["Missile Barrage"] = 2,
}

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local function setup(level, talents, sp, race, crit)
  CRIT = crit or 20
  setTalents(talents)
  for k in pairs(E) do E[k] = nil end
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  DB.manaAuto = true; DB.manaCare = 0.03
  H.set("MAGE", race or "Human", level, 0, sp or 700)
  A.HandleSlash("profile frost")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "frost" and prof, "setup: '/gm profile frost' did not give the frost profile (got " .. tostring(key) .. ")")
  return key, prof
end
local function weigh()
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  return w, D, c, key, prof
end
local n = 500
local function ring(lines) n = n + 1; return item(n, "INVTYPE_FINGER", "Miscellaneous", lines) end
local function gearHit(slotLoc, slot, pct)
  n = n + 1
  E[slot] = item(n, slotLoc, "Cloth", { "x", "Equip: Improves your chance to hit with spells by " .. pct .. "%." })
end
local function pct(link) local r, why = A.CompareItem(link, "frost"); ok(r, "CompareItem gave no result: " .. tostring(why)); return r.pct end

-- 1: automatic choice
section("1 (automatic profile)", function()
  H.set("MAGE", "Human", 60, 0, 700)
  setTalents(FROST); auto()
  local key, prof, manual = A.ActiveProfile()
  ok(key == "frost", "most points in Frost: expected 'frost', got " .. tostring(key))
  ok(prof and prof.name == "Frost Mage", "expected the name 'Frost Mage', got " .. tostring(prof and prof.name))
  ok(prof.key == "frost" and prof.class == "MAGE" and prof.tree == 3 and prof.spSchool == 5, "frost profile fields wrong")
  ok(manual == false, "an automatic pick must not be reported as manual")
  setTalents(REF); auto()
  ok(A.ActiveProfile() == "frost", "18/0/33: expected 'frost', got " .. tostring((A.ActiveProfile())))
  setTalents(FIRE); auto()
  ok(A.ActiveProfile() == "fire", "most points in Fire: expected 'fire', got " .. tostring((A.ActiveProfile())))
  setTalents({}); auto()
  ok(A.ActiveProfile() == "fire", "no talent points: expected 'fire', got " .. tostring((A.ActiveProfile())))
  setTalents(ARCANE); auto()
  ok(A.ActiveProfile() == nil, "most points in Arcane: expected no automatic profile, got " .. tostring((A.ActiveProfile())))
  setTalents({ ["Improved Frostbolt"] = 1 }); auto()
  ok(A.ActiveProfile() == "frost", "one Frost point: expected 'frost', got " .. tostring((A.ActiveProfile())))
end)

-- 2: manual choice and the list of choices
section("2 (manual choice)", function()
  H.set("MAGE", "Human", 60, 0, 700)
  setTalents(FIRE); auto()
  UI.chat = {}
  A.HandleSlash("profile frost")
  local key, prof, manual = A.ActiveProfile()
  ok(key == "frost" and manual == true, "/gm profile frost: got " .. tostring(key) .. ", manual " .. tostring(manual))
  ok(UI.chatText():find("Frost Mage", 1, true), "/gm profile frost: the reply should say 'Frost Mage', got: " .. UI.chatText())
  local listed, fireListed = false, false
  for _, k in ipairs(A.ClassProfiles()) do
    if k == "frost" then listed = true end
    if k == "fire" then fireListed = true end
  end
  ok(listed and fireListed, "Frost and Fire should both be among the mage's selectable profiles")
  UI.chat = {}
  A.HandleSlash("profile")
  ok(UI.chatText():find("frost", 1, true), "/gm profile should list 'frost', got: " .. UI.chatText())
  A.HandleSlash("profile auto")
  ok(A.ActiveProfile() == "fire", "/gm profile auto with Fire talents: expected fire")
end)

-- 3: the draft's reference character (§6): Gnome, 600 spell damage, 18.2% crit, 6% gear hit +
-- Precision 3, 18/0/33, raid boss, /gm mana low. Tolerances are the draft's own (§12.3).
section("3 (reference level 60 raid character)", function()
  setup(60, REF, 600, "Gnome", 18.2)
  gearHit("INVTYPE_HEAD", 1, 3); gearHit("INVTYPE_HAND", 10, 3)
  DB.manaCare = 0.005
  A.Invalidate()
  local w, D, c = weigh()
  within(c.hitNow, 12, 1e-9, "hit now (6% gear + 6% Precision)")
  within(w.hitp, 16.2, 0.6, "1% hit")
  within(w.critp, 8.9, 0.4, "1% crit")
  within(w.haster * 10, 11.7, 0.6, "1% haste")
  within(w.sp_Frost, 0.86, 0.02, "Frost damage")
  within(w.sp_Arcane, 0.14, 0.02, "Arcane damage")
  within(w.pierce, 2.30, 0.15, "spell piercing")
  within(D, 1244, 40, "damage base D")
  local r = w.hitp / w.critp
  ok(r >= 1.6 and r <= 2.1, string.format("hit/crit %.3f outside the sims' band [1.6, 2.1]", r))
  -- the published order: hit > haste > crit > spell damage > Intellect
  ok(w.hitp > w.haster * 10 and w.haster * 10 > w.critp and w.critp > w.sp and w.sp > w.int,
    string.format("stat order broken: hit %.2f, haste %.2f, crit %.2f, sp %.2f, int %.3f", w.hitp, w.haster * 10, w.critp, w.sp, w.int))
end)

-- 4: level 30 solo: Precision 2 and Ice Shards, no Shatter yet
section("4 (level 30 solo weights)", function()
  setup(30, { Precision = 1, ["Ice Shards"] = 5, ["Improved Frostbolt"] = 5 }, 60, nil, 7)
  local w, D, c = weigh()
  ok(c.hitNow == 2 and A.Caps("frost", select(2, A.ActiveProfile())) == 4, "setup: expected 2% hit under a 4% cap")
  for _, k in ipairs({ "sp", "sp_Frost", "int", "spi", "mp5", "critp", "critr", "hitp", "hitr", "haster", "pierce" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  ok(w.sp_Arcane == 0 and w.sp_Frost == 1, "no Missile Barrage: all spell damage should be Frost")
  -- ordered: below the cap hit leads, then crit (Ice Shards, nothing dilutes it), then spell damage, then Intellect
  ok(w.hitp > w.critp and w.critp > w.sp and w.sp > w.int and w.int > w.spi,
    string.format("level 30 order broken: hit %.3f, crit %.3f, sp %.3f, int %.3f, spi %.3f", w.hitp, w.critp, w.sp, w.int, w.spi))
  within(D, 233, 15, "level 30 damage base D (draft §8)")
end)

-- 5: hit caps, end to end through CompareItem
section("5a (raid hit cap)", function()
  local _, prof = setup(60, FROST)
  local w, _, c = weigh()
  ok(A.Caps("frost", prof) == 17, "level 60 hit cap should be 17")
  ok(c.hitNow < 17 and w.hitp > w.critp, "below the cap 1% hit should beat 1% crit")
  local withHit = ring({ "Finger", "+10 Intellect", "Equip: Improves your chance to hit with spells by 3%." })
  local plain   = ring({ "Finger", "+10 Intellect" })
  ok(pct(withHit) > pct(plain), "below the cap a ring with +3% hit should score higher")
  gearHit("INVTYPE_HEAD", 1, 5); gearHit("INVTYPE_HAND", 10, 5); gearHit("INVTYPE_NECK", 2, 5)
  A.Invalidate()
  local _, _, c2 = weigh()
  ok(c2.hitNow >= 17, "setup: hit should reach 17%, hitNow=" .. tostring(c2.hitNow))
  local a, b = pct(withHit), pct(plain)
  ok(math.abs(a - b) < 1e-9, string.format("at the cap extra hit must be worth 0: %.6f vs %.6f", a, b))
end)
section("5b (leveling hit cap)", function()
  local _, prof = setup(30, {})
  local w, _, c = weigh()
  ok(A.Caps("frost", prof) == 4 and c.hitNow == 0 and w.hitp > 0, "level 30: cap 4, no hit, hit has value")
  local withHit = ring({ "Finger", "+10 Intellect", "Equip: Improves your chance to hit with spells by 2%." })
  local plain   = ring({ "Finger", "+10 Intellect" })
  ok(pct(withHit) > pct(plain), "with 0 hit a ring with +2% hit should score higher")
  gearHit("INVTYPE_HEAD", 1, 4)
  A.Invalidate()
  local a, b = pct(withHit), pct(plain)
  ok(math.abs(a - b) < 1e-9, string.format("at 4%% hit extra hit must be worth 0: %.6f vs %.6f", a, b))
end)

-- 6: spell damage schools
for _, lvl in ipairs({ 60, 30 }) do
  section("6 (spell damage schools, level " .. lvl .. ")", function()
    setup(lvl, lvl == 60 and FROST or {})
    local w = weigh()
    ok(w.sp > 0 and w.sp >= w.sp_Frost and w.sp_Frost >= 0.85 * w.sp and w.sp_Fire < 0.3 * w.sp_Frost,
      string.format("schools: sp %.3f, Frost %.3f, Fire %.3f", w.sp, w.sp_Frost, w.sp_Fire))
  end)
end

-- 7: mana priced from measured fights
local function measured(fights, downN, down, ctx)
  DB.contexts = ctx ~= "solo" or nil   -- with the split off, every fight is filed under "solo"
  DB.cal = { ["Tester-PvE"] = { frost = { [ctx or "raid"] = {
    time = 1800, fights = fights, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    down = down, downN = downN,
    src = { Frostbolt = { d = 1000, school = "Frost", kind = "me" } },
  } } } }
  A.Invalidate()
end
section("7 (mp5 from measured fights)", function()
  setup(60, FROST)
  A.HandleSlash("mana med")
  local care = DB.manaCare
  ok(type(care) == "number" and care > 0, "setup: /gm mana med did not set a mana-care value")
  measured(10, 0, 0)            -- 180 s fights, no downtime
  local w, _, c = weigh()
  ok(c.cal, "setup: the measured raid data was not picked up")
  ok(math.abs(w.mp5 - 36 * c.manaUsed) < 1e-9, string.format("180 s raid fights: mp5 should be 36 x manaW = %.6f, got %s", 36 * c.manaUsed, tostring(w.mp5)))
  measured(72, 5, 100)          -- 25 s fights, 20 s downtime
  local w2, _, c2 = weigh()
  ok(finite(w2.mp5) and math.abs(w2.mp5 - 36 * c2.manaUsed) > 1e-6, "25 s fights with downtime: mp5 should differ from 36 x manaW, got " .. tostring(w2.mp5))
end)
-- the solo/dungeon/raid split is off by default: then every fight is filed as "solo", which must
-- not turn a level 60 raider's weights into solo ones (hit worth 0 at 12%)
section("7b (contexts off: measured data keeps the level default)", function()
  setup(60, REF, 600)
  gearHit("INVTYPE_HEAD", 1, 6)
  measured(10, 0, 0, "solo")
  local w, _, c = weigh()
  ok(c.cal and c.cal.ctx == "solo", "setup: expected measured data filed under solo, got " .. tostring(c.cal and c.cal.ctx))
  local _, _, x = select(2, A.ActiveProfile()).weights(c, c.manaUsed)
  ok(x.enc == "raid", "contexts off, level 60: expected raid weights, got " .. tostring(x.enc))
  ok(w.hitp > 0, "contexts off, level 60 at 12% hit: hit should still have value, got " .. tostring(w.hitp))
  ok(math.abs(w.mp5 - 36 * c.manaUsed) < 1e-9, "contexts off, measured 180 s fights: mp5 should be 36 x manaW")
end)

-- 8: encounter defaults and switches, straight through prof.weights
section("8 (encounters)", function()
  local _, prof = setup(60, REF, 600)
  DB.contexts = true
  local c = A.GetChar(prof)
  c.hitNow = 12
  c.cal = nil
  local _, _, xr = prof.weights(c, 0.03)
  ok(xr.enc == "raid", "level 60 with no data should weigh for raid, got " .. tostring(xr.enc))
  local wr, Dr = prof.weights(c, 0.03)
  c.cal = { ctx = "solo", fightLen = 25, gap = 20, b = 1 }
  local ws, Ds, xs = prof.weights(c, 0.03)
  ok(xs.enc == "solo" and ws.hitp == 0, "solo at 60 with 12% hit: hit should be worth 0, got " .. tostring(ws.hitp))
  ok(ws.mp5 < wr.mp5, string.format("solo mp5 (%.3f) should be below raid (%.3f)", ws.mp5, wr.mp5))
  ok(ws.critp / Ds < wr.critp / Dr, "solo crit per % damage should be below raid (freezes dilute it)")
  c.cal = { ctx = "dungeon", b = 1 }
  c.hitNow = 4
  ok(prof.weights(c, 0.03).hitp > 0, "dungeon at 4% hit: hit should have value")
  c.hitNow = 6
  ok(prof.weights(c, 0.03).hitp == 0, "dungeon at 6% hit: hit should be worth 0")
  c.cal = { ctx = "raid", fightLen = 180, b = 1 }
  ok(math.abs(prof.weights(c, 0.017).mp5 - 36 * 0.017) < 1e-9, "raid, measured 180 s: mp5 should be exactly 36 x manaW")
  local c30 = A.GetChar(prof); c30.level = 30; c30.cal = nil
  local _, _, x30 = prof.weights(c30, 0.03)
  ok(x30.enc == "solo", "below 60 with no data should weigh for solo, got " .. tostring(x30.enc))
  -- a measured AoE mix moves D and the Arcane share; an unknown spell counts as 'other'
  c.hitNow = 12
  c.cal = { ctx = "raid", b = 1, srcShare = { Blizzard = 0.55, ["Cone of Cold"] = 0.2, Frostbolt = 0.1, ["Arcane Explosion"] = 0.1, ["Ice Lance"] = 0.05 } }
  local wa, Da = prof.weights(c, 0.03)
  ok(Da > 1.5 * Dr and wa.sp_Arcane > 0.05, string.format("AoE mix: D %.0f vs raid %.0f, Arcane %.3f", Da, Dr, wa.sp_Arcane))
  c.cal = { ctx = "raid", b = 1, srcShare = { Frostbolt = 0.7, Shoot = 0.3 } }
  local wo, Do = prof.weights(c, 0.03)
  ok(wo.pierce / (Do / 100) < 0.185, "an unknown spell should lower piercing below 0.185 per %")
  -- Fireball and Scorch scale with spell power and count as Fire, not as 'other'
  c.cal = { ctx = "raid", b = 1, srcShare = { Frostbolt = 0.5, Fireball = 0.4, Scorch = 0.1 } }
  local wf, Df = prof.weights(c, 0.03)
  ok(wf.sp_Fire > 0.4 and math.abs(wf.pierce / (Df / 100) - 0.185) < 1e-9,
    string.format("Fireball/Scorch: Fire share %.3f, piercing per %% %.4f (want 0.185)", wf.sp_Fire, wf.pierce / (Df / 100)))
  -- secret mana values fall back to the level estimate without throwing
  local oldMax, oldSecret = UnitPowerMax, issecretvalue
  c.cal = { ctx = "solo", b = 0 }   -- solo: the pool sets how many fights one bar lasts
  UnitPowerMax = nil
  local wbase = prof.weights(c, 0.03)
  UnitPowerMax = function() return 9999 end
  issecretvalue = function() return true end
  local s, wsec = pcall(prof.weights, c, 0.03)
  issecretvalue = function() return false end
  local wreal = prof.weights(c, 0.03)
  UnitPowerMax, issecretvalue = oldMax, oldSecret
  ok(s and math.abs(wsec.haster - wbase.haster) < 1e-12, "secret UnitPowerMax: the pool should fall back to the level estimate, got " .. tostring(s and wsec.haster))
  ok(math.abs(wreal.haster - wbase.haster) > 1e-9, "setup: a readable 9999 mana pool should change the weights")
end)

-- 8b: the hit cap follows the encounter (contexts on, measured dungeon): hit past 6% scores 0
section("8b (hit cap follows the encounter)", function()
  local _, prof = setup(60, {}, 600)
  DB.contexts = true
  DB.cal = { ["Tester-PvE"] = { frost = { dungeon = {
    time = 1800, fights = 45, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    src = { Frostbolt = { d = 1000, school = "Frost", kind = "me" } },
  } } } }
  gearHit("INVTYPE_HEAD", 1, 4)
  A.Invalidate()
  local w, _, c = weigh()
  ok(c.cal and c.cal.ctx == "dungeon", "setup: expected measured dungeon data, got " .. tostring(c.cal and c.cal.ctx))
  ok(A.Caps("frost", prof) == 6, "dungeon at 60: hit cap should be 6, got " .. tostring(A.Caps("frost", prof)))
  local two  = ring({ "Finger", "Equip: Improves your chance to hit with spells by 2%." })
  local five = ring({ "Finger", "Equip: Improves your chance to hit with spells by 5%." })
  local a, b = pct(two), pct(five)
  ok(a > 0 and math.abs(a - b) < 1e-9, string.format("at 4%% of a 6%% cap, +5%% hit should score as +2%%: %.6f vs %.6f", b, a))
  DB.contexts = nil
  ok(A.Caps("frost", prof) == 17, "contexts off at 60: hit cap should be the raid boss's 17")
end)

-- 9: a fresh level 10 mage, no talents; the Talents and Math tabs build
section("9 (no talents, level 10; tabs)", function()
  setup(10, {}, 0)
  local errs0 = #A.Errs()
  local w, D, c, key, prof = weigh()
  ok(finite(D) and D > 0, "D is not a finite positive number: " .. tostring(D))
  for k, v in pairs(w) do
    if type(v) == "number" then ok(finite(v) and v >= 0, "weight '" .. tostring(k) .. "' is not finite and >= 0: " .. tostring(v)) end
  end
  ok(finite(c.hitNow) and type(A.Caps(key, prof)) == "number", "hit now / cap not numbers")
  setup(60, REF, 600)
  local k60, p60 = A.ActiveProfile()
  local okT, eT = pcall(A.TabTalents, k60, p60)
  ok(okT, "Talents tab threw: " .. tostring(eT))
  local okM, eM = pcall(A.TabMath, k60, p60)
  ok(okM, "Math tab threw: " .. tostring(eM))
  ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
end)

DB.contexts = nil
if #failures > 0 then error("run95 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run95 ok")
