-- run96: Arcane Mage profile (#220), built on the Frost pattern (run95) and the draft's
-- reference character (docs/profile-drafts/arcane.md §6, §7, §11).
--   1 automatic pick (most points in Arcane), Fire and Frost still picked on theirs
--   2 manual pick and the list of choices
--   3 reference level 60 raid character: the published stat order, within the draft's tolerance (5%)
--   4 level 30 solo: sane, non-zero, ordered weights
--   5 hit cap: raid boss 17%, leveling 4%; hit past it is worth 0 end to end
--   6 Intellect follows Arcane Blast (talent, measured uptime)
--   7 mana priced over one bar: a measured 180 s raid fight gives exactly 36 x manaW for mp5
--   8 encounter defaults and switches (raid at 60, solo below; measured context wins; party row)
--   9 every key finite and >= 0 on every path; level 10/15; secret values; Talents/Math tabs open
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
local function near(v, want, what) within(v, want, 0.05 * math.abs(want), what .. " (5%)") end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

local CRIT = 20
GetCritChance = function() return CRIT end
GetSpellCritChance = function() return CRIT end
-- the sheet's mana bar and Intellect (nil = the game won't say: the profile guesses by level)
local POOL, INT
UnitPowerMax = function() return POOL end
UnitStat = function() return INT, INT end

local ARCANE = { ["Arcane Mind"] = 5, ["Arcane Instability"] = 3, ["Arcane Concentration"] = 5, ["Arcane Power"] = 1, ["Arcane Blast"] = 1 }
local FIRE   = { Ignite = 5, ["Critical Mass"] = 3, ["Heating Up"] = 1, ["Master of Elements"] = 3, ["Fire Power"] = 3, Incineration = 5, Combustion = 1, ["Improved Scorch"] = 3 }
local FROST  = { ["Ice Shards"] = 5, Shatter = 3, ["Winter's Chill"] = 5, Precision = 3, ["Fingers of Frost"] = 2 }
-- 32/16/3, the draft's reference build (§6)
local REF = {
  ["Improved Channeling"] = 5, Subtlety = 2, ["Arcane Concentration"] = 5, ["Missile Barrage"] = 2,
  ["Arcane Impact"] = 3, ["Arcane Blast"] = 1, ["Arcane Meditation"] = 3, ["Arcane Wrath"] = 1,
  ["Presence of Mind"] = 1, ["Arcane Mind"] = 5, ["Arcane Instability"] = 3, ["Arcane Power"] = 1,
  Incineration = 5, Accelerant = 5, Ignite = 5, Pyroblast = 1,
  Precision = 3,
}

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local function setup(level, talents, sp, crit, pool, int)
  CRIT = crit or 20
  POOL, INT = pool, int
  setTalents(talents)
  for k in pairs(E) do E[k] = nil end
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  DB.manaAuto = true; DB.manaCare = 0.03
  H.set("MAGE", "Human", level, 0, sp or 700)
  A.HandleSlash("profile arcane")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "arcane" and prof, "setup: '/gm profile arcane' did not give the arcane profile (got " .. tostring(key) .. ")")
  return key, prof
end
local function weigh()
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  return w, D, c, key, prof
end
local n = 600
local function ring(lines) n = n + 1; return item(n, "INVTYPE_FINGER", "Miscellaneous", lines) end
local function gearHit(slotLoc, slot, pct)
  n = n + 1
  E[slot] = item(n, slotLoc, "Cloth", { "x", "Equip: Improves your chance to hit with spells by " .. pct .. "%." })
end
local function pct(link) local r, why = A.CompareItem(link, "arcane"); ok(r, "CompareItem gave no result: " .. tostring(why)); return r.pct end
local KEYS = { "int", "spi", "mp5", "critp", "critr", "hitp", "hitr", "haster", "pierce", "sp", "sp_Arcane", "sp_Fire", "sp_Frost" }
local function allFinite(w, what)
  for _, k in ipairs(KEYS) do
    ok(finite(w[k]) and w[k] >= 0, what .. ": weight '" .. k .. "' is not finite and >= 0: " .. tostring(w[k]))
  end
end

-- 1: automatic choice
section("1 (automatic profile)", function()
  H.set("MAGE", "Human", 60, 0, 700)
  setTalents(REF); auto()
  local key, prof, manual = A.ActiveProfile()
  ok(key == "arcane", "32/16/3: expected 'arcane', got " .. tostring(key))
  ok(prof and prof.name == "Arcane Mage", "expected the name 'Arcane Mage', got " .. tostring(prof and prof.name))
  ok(prof.key == "arcane" and prof.class == "MAGE" and prof.tree == 1 and prof.spSchool == 7, "arcane profile fields wrong")
  ok(manual == false, "an automatic pick must not be reported as manual")
  setTalents(ARCANE); auto()
  ok(A.ActiveProfile() == "arcane", "most points in Arcane: expected 'arcane', got " .. tostring((A.ActiveProfile())))
  setTalents(FIRE); auto()
  ok(A.ActiveProfile() == "fire", "most points in Fire: expected 'fire', got " .. tostring((A.ActiveProfile())))
  setTalents(FROST); auto()
  ok(A.ActiveProfile() == "frost", "most points in Frost: expected 'frost', got " .. tostring((A.ActiveProfile())))
  setTalents({}); auto()
  ok(A.ActiveProfile() == "fire", "no talent points: expected 'fire', got " .. tostring((A.ActiveProfile())))
  -- a level 20 leveler with every point in Arcane gets a profile, not none
  H.set("MAGE", "Human", 20, 0, 40)
  setTalents({ ["Arcane Subtlety"] = 2, ["Arcane Focus"] = 5, ["Arcane Concentration"] = 4 }); auto()
  ok(A.ActiveProfile() == "arcane", "level 20, all Arcane: expected 'arcane', got " .. tostring((A.ActiveProfile())))
end)

-- 2: manual choice and the list of choices
section("2 (manual choice)", function()
  H.set("MAGE", "Human", 60, 0, 700)
  setTalents(FIRE); auto()
  UI.chat = {}
  A.HandleSlash("profile arcane")
  local key, _, manual = A.ActiveProfile()
  ok(key == "arcane" and manual == true, "/gm profile arcane: got " .. tostring(key) .. ", manual " .. tostring(manual))
  ok(UI.chatText():find("Arcane Mage", 1, true), "/gm profile arcane: the reply should say 'Arcane Mage', got: " .. UI.chatText())
  local seen = {}
  for i, k in ipairs(A.ClassProfiles()) do seen[k] = i end
  ok(seen.arcane and seen.fire and seen.frost and seen.arcane < seen.fire and seen.fire < seen.frost,
    "the mage's profiles should list arcane, fire, frost in tree order")
  UI.chat = {}
  A.HandleSlash("profile")
  ok(UI.chatText():find("arcane", 1, true), "/gm profile should list 'arcane', got: " .. UI.chatText())
  A.HandleSlash("profile auto")
  ok(A.ActiveProfile() == "fire", "/gm profile auto with Fire talents: expected fire")
end)

-- 3: the draft's reference character (§6): 600 Arcane spell damage, 33.1% sheet crit, 4% gear hit
-- + Precision 3, Intellect 400, 6,500 mana, 32/16/3, raid boss, /gm mana low. Tolerance: §11.2, 5%.
section("3 (reference level 60 raid character)", function()
  setup(60, REF, 600, 33.1, 6500, 400)
  gearHit("INVTYPE_HEAD", 1, 4)
  DB.manaCare = 0.005
  A.Invalidate()
  local w, D, c = weigh()
  within(c.hitNow, 10, 1e-9, "hit now (4% gear + 6% Precision)")
  near(w.hitp, 15.4, "1% hit")
  near(w.critp, 10.33, "1% crit")
  near(w.haster * 10, 12.3, "1% haste")
  near(w.int, 0.910, "Intellect")
  near(w.sp_Arcane, 0.878, "Arcane damage")
  near(w.pierce, 2.57, "spell piercing")
  near(D, 1387, "damage base D")
  local _, _, x = select(2, A.ActiveProfile()).weights(c, c.manaUsed)
  near(x.stacks, 3.09, "average Arcane Blast stacks")
  -- the published order: hit > haste > crit > spell damage > Intellect > Arcane damage
  ok(w.hitp > w.haster * 10 and w.haster * 10 > w.critp and w.critp > w.sp and w.sp > w.int and w.int > w.sp_Arcane,
    string.format("stat order broken: hit %.2f, haste %.2f, crit %.2f, sp %.2f, int %.3f, arcane %.3f",
      w.hitp, w.haster * 10, w.critp, w.sp, w.int, w.sp_Arcane))
  -- items (§11.7): +16 Arcane damage beats +10 spell damage; +20 Intellect beats +15 spell damage
  local arc16 = ring({ "Finger", "Equip: Increases damage done by Arcane spells and effects by up to 16." })
  local sp10  = ring({ "Finger", "Equip: Increases damage and healing done by magical spells and effects by up to 10." })
  ok(pct(arc16) > pct(sp10), "+16 Arcane damage should beat +10 spell damage in a raid")
  DB.manaCare = 0.03; A.Invalidate()
  local int20 = ring({ "Finger", "+20 Intellect" })
  local sp15  = ring({ "Finger", "Equip: Increases damage and healing done by magical spells and effects by up to 15." })
  ok(pct(int20) > pct(sp15), "+20 Intellect should beat +15 spell damage in a raid")
end)

-- 4: level 30 solo (§7): Precision 2 (4% = the cap), no Mage Armor, no Arcane Mind
section("4 (level 30 solo weights)", function()
  setup(30, { Precision = 1, ["Arcane Blast"] = 1, ["Arcane Wrath"] = 1, ["Missile Barrage"] = 2, ["Arcane Concentration"] = 5 }, 60, 10, nil, 110)
  local w, D, c = weigh()
  ok(c.hitNow == 2 and A.Caps("arcane", select(2, A.ActiveProfile())) == 4, "setup: expected 2% hit under a 4% cap")
  for _, k in ipairs({ "sp", "sp_Arcane", "int", "spi", "mp5", "critp", "critr", "hitp", "hitr", "haster", "pierce" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  -- ordered: below the cap hit leads, then crit, then spell damage, Intellect, Spirit
  ok(w.hitp > w.critp and w.critp > w.sp and w.sp > w.int and w.int > w.spi,
    string.format("level 30 order broken: hit %.3f, crit %.3f, sp %.3f, int %.3f, spi %.3f", w.hitp, w.critp, w.sp, w.int, w.spi))
  ok(w.sp_Arcane > w.sp_Fire and w.sp_Arcane > w.sp_Frost, "level 30 Arcane build: Arcane should be the largest school")
  -- before Arcane Mind 1% crit buys well under its level 60 share of damage (§7: 0.48% vs 0.75%)
  local _, prof = setup(60, REF, 600, 33.1, 6500, 400)
  local c60 = A.GetChar(prof); c60.hitNow = 10
  local w60, D60 = prof.weights(c60, 0.005)
  ok(w.critp / D < 0.75 * (w60.critp / D60),
    string.format("crit per %% damage at 30 (%.4f) should be well under level 60's (%.4f)", w.critp / D, w60.critp / D60))
end)

-- 5: hit caps, end to end through CompareItem
section("5a (raid hit cap)", function()
  local _, prof = setup(60, REF, 600, 30, 6500, 400)
  local w, _, c = weigh()
  ok(A.Caps("arcane", prof) == 17, "level 60 hit cap should be 17")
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
  local _, prof = setup(30, { ["Arcane Blast"] = 1 }, 60)
  local w, _, c = weigh()
  ok(A.Caps("arcane", prof) == 4 and c.hitNow == 0 and w.hitp > 0, "level 30: cap 4, no hit, hit has value")
  local withHit = ring({ "Finger", "+10 Intellect", "Equip: Improves your chance to hit with spells by 2%." })
  local plain   = ring({ "Finger", "+10 Intellect" })
  ok(pct(withHit) > pct(plain), "with 0 hit a ring with +2% hit should score higher")
  gearHit("INVTYPE_HEAD", 1, 4)
  A.Invalidate()
  local a, b = pct(withHit), pct(plain)
  ok(math.abs(a - b) < 1e-9, string.format("at 4%% hit extra hit must be worth 0: %.6f vs %.6f", a, b))
end)
section("5c (hit cap follows the encounter)", function()
  local _, prof = setup(60, REF, 600, 30, 6500, 400)
  DB.contexts = true
  DB.cal = { ["Tester-PvE"] = { arcane = { dungeon = {
    time = 1800, fights = 45, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    src = { ["Arcane Blast"] = { d = 1000, school = "Arcane", kind = "me" } },
  } } } }
  A.Invalidate()
  ok(A.Caps("arcane", prof) == 6, "dungeon at 60: hit cap should be 6, got " .. tostring(A.Caps("arcane", prof)))
  DB.contexts = nil
  ok(A.Caps("arcane", prof) == 17, "contexts off at 60: hit cap should be the raid boss's 17")
end)

-- 6: Intellect follows Arcane Blast (§11.3)
section("6 (Intellect follows Arcane Blast)", function()
  local _, prof = setup(60, REF, 600, 33.1, 6500, 400)
  local c = A.GetChar(prof); c.hitNow = 10; c.cal = nil
  local w = prof.weights(c, 0.005)
  local noAB = {}; for k, v in pairs(REF) do noAB[k] = v end; noAB["Arcane Blast"] = nil
  setTalents(noAB)
  local c2 = A.GetChar(prof); c2.hitNow = 10; c2.cal = nil
  local w2 = prof.weights(c2, 0.005)
  within(w.int - w2.int, 0.4, 0.1, "Intellect lost without the Arcane Blast talent")
  setTalents(REF)
  local c3 = A.GetChar(prof); c3.hitNow = 10
  c3.cal = { ctx = "raid", b = 1, buffs = { ["Arcane Blast"] = 0.5 } }
  local w3 = prof.weights(c3, 0.005)
  ok(w3.int < w.int, string.format("measured Arcane Blast uptime 0.5: Intellect %.3f should drop below %.3f", w3.int, w.int))
end)

-- 7: mana priced from measured fights
local function measured(fights, downN, down, ctx)
  DB.contexts = ctx ~= "solo" or nil   -- with the split off, every fight is filed under "solo"
  DB.cal = { ["Tester-PvE"] = { arcane = { [ctx or "raid"] = {
    time = 1800, fights = fights, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    down = down, downN = downN,
    src = { ["Arcane Blast"] = { d = 1000, school = "Arcane", kind = "me" } },
  } } } }
  A.Invalidate()
end
section("7 (mp5 from measured fights)", function()
  setup(60, REF, 600, 30, 6500, 400)
  A.HandleSlash("mana med")
  measured(10, 0, 0)            -- 180 s fights, no downtime
  local w, _, c = weigh()
  ok(c.cal, "setup: the measured raid data was not picked up")
  ok(math.abs(w.mp5 - 36 * c.manaUsed) < 1e-9, string.format("180 s raid fights: mp5 should be 36 x manaW = %.6f, got %s", 36 * c.manaUsed, tostring(w.mp5)))
  measured(72, 5, 100)          -- 25 s fights, 20 s downtime
  local w2, _, c2 = weigh()
  ok(finite(w2.mp5) and math.abs(w2.mp5 - 36 * c2.manaUsed) > 1e-6, "25 s fights with downtime: mp5 should differ from 36 x manaW, got " .. tostring(w2.mp5))
  -- contexts off: data filed as solo must not turn a level 60 raider's weights into solo ones
  measured(10, 0, 0, "solo")
  local w3, _, c3 = weigh()
  local _, _, x = select(2, A.ActiveProfile()).weights(c3, c3.manaUsed)
  ok(x.enc == "raid" and w3.hitp > 0, "contexts off, level 60: expected raid weights with hit > 0, got " .. tostring(x.enc))
  DB.contexts = nil
end)

-- 8: encounter defaults and switches, straight through prof.weights (§7, §11.4, §11.8)
section("8 (encounters)", function()
  local _, prof = setup(60, REF, 600, 33.1, 6500, 400)
  DB.contexts = true
  local c = A.GetChar(prof)
  c.hitNow = 10
  c.cal = nil
  local wr, Dr, xr = prof.weights(c, 0.005)
  ok(xr.enc == "raid", "level 60 with no data should weigh for raid, got " .. tostring(xr.enc))
  c.cal = { ctx = "solo", b = 0 }
  local ws, _, xs = prof.weights(c, 0.005)
  ok(xs.enc == "solo" and ws.hitp == 0, "solo at 60 with 10% hit: hit should be worth 0, got " .. tostring(ws.hitp))
  c.cal = { ctx = "dungeon", b = 0 }
  local wd, Dd = prof.weights(c, 0.005)
  ok(wd.hitp == 0, "dungeon at 60 with 10% hit: hit should be worth 0")
  ok(wd.critp > wr.critp and wd.haster > wr.haster, "a dungeon should raise crit and haste above raid")
  ok(wd.int < wr.int, "a dungeon should lower Intellect below raid at the same mana weight")
  ok(Dd > Dr, "Arcane Explosion on trash should raise D")
  -- the party row is inert until a party context records fights, but it must already work
  c.cal = { ctx = "party", b = 0 }
  local wp, Dp, xp = prof.weights(c, 0.005)
  ok(xp.enc == "party" and finite(Dp), "party context: expected party weights, got " .. tostring(xp.enc))
  allFinite(wp, "party")
  c.cal = { ctx = "raid", fightLen = 180, b = 1 }
  ok(math.abs(prof.weights(c, 0.017).mp5 - 36 * 0.017) < 1e-9, "raid, measured 180 s: mp5 should be exactly 36 x manaW")
  local c30 = A.GetChar(prof); c30.level = 30; c30.cal = nil
  local _, _, x30 = prof.weights(c30, 0.03)
  ok(x30.enc == "solo", "below 60 with no data should weigh for solo, got " .. tostring(x30.enc))
  -- a measured AoE grind raises D; an unknown spell counts as 'other' and lowers piercing per %
  c.cal = { ctx = "solo", b = 1, srcShare = { ["Arcane Explosion"] = 0.7, ["Arcane Missiles"] = 0.1, ["Arcane Blast"] = 0.1, Frostbolt = 0.05, Shoot = 0.05 } }
  local wa, Da = prof.weights(c, 0.03)
  c.cal = { ctx = "solo", b = 0 }
  local wsb, Dsb = prof.weights(c, 0.03)
  ok(Da > Dsb and wa.haster > wsb.haster, string.format("AE grind: D %.0f vs %.0f, haste %.4f vs %.4f", Da, Dsb, wa.haster, wsb.haster))
  ok(wa.pierce / (Da / 100) < 0.185, "an unknown spell should lower piercing below 0.185 per %")
  DB.contexts = nil
end)

-- 9: every key on every path (§11.6); secret values; level 10 no talents; tabs
section("9 (every path finite; secrets; tabs)", function()
  local _, prof = setup(60, REF, 600, 33.1, 6500, 400)
  DB.contexts = true
  local builds = {
    [8] = { ["Arcane Focus"] = 1 },
    [15] = { ["Arcane Focus"] = 5, ["Arcane Concentration"] = 1 },
    [30] = { Precision = 1, ["Arcane Blast"] = 1, ["Arcane Wrath"] = 1, ["Missile Barrage"] = 2 },
    [60] = REF,
  }
  for _, L in ipairs({ 8, 15, 30, 60 }) do
    setTalents(builds[L])
    for _, ctx in ipairs({ "raid", "dungeon", "party", "solo", false }) do
      local c = A.GetChar(prof); c.level = L; c.hitNow = 0; c.sp = L * 5
      c.cal = ctx and { ctx = ctx, fightLen = 30, gap = 10, b = 0.5, buffs = { ["Arcane Blast"] = 0.4 } } or nil
      local w, D = prof.weights(c, 0.02)
      ok(finite(D) and D > 0, "level " .. L .. " " .. tostring(ctx) .. ": D is " .. tostring(D))
      allFinite(w, "level " .. L .. " " .. tostring(ctx))
    end
  end
  -- level 15, before Arcane Blast: Frost (Frostbolt filler) is the largest school (§11.5)
  setTalents(builds[15])
  local c15 = A.GetChar(prof); c15.level = 15; c15.hitNow = 0; c15.cal = nil; c15.sp = 0
  local w15 = prof.weights(c15, 0.03)
  ok(w15.sp_Frost > w15.sp_Arcane and w15.sp_Frost > w15.sp_Fire, "level 15: Frost should be the largest school")
  -- secret mana/Intellect fall back to the level estimate without throwing
  setTalents(REF)
  local c = A.GetChar(prof); c.hitNow = 10; c.cal = { ctx = "solo", b = 0 }
  POOL, INT = nil, nil
  local wbase = prof.weights(c, 0.03)
  POOL, INT = 9999, 999
  local oldSecret = issecretvalue
  issecretvalue = function() return true end
  local s, wsec = pcall(prof.weights, c, 0.03)
  issecretvalue = oldSecret
  local wreal = prof.weights(c, 0.03)
  ok(s and math.abs(wsec.int - wbase.int) < 1e-12 and math.abs(wsec.haster - wbase.haster) < 1e-12,
    "secret UnitPowerMax/UnitStat: should fall back to the level estimate, got " .. tostring(s and wsec.int))
  ok(math.abs(wreal.int - wbase.int) > 1e-9, "setup: a readable pool and Intellect should change the weights")
  DB.contexts = nil
  -- a fresh level 10 mage with no talents, then the tabs at 60
  setup(10, {}, 0)
  local errs0 = #A.Errs()
  local w, D, c10, key, p10 = weigh()
  ok(finite(D) and D > 0, "level 10: D is not a finite positive number: " .. tostring(D))
  for k, v in pairs(w) do
    if type(v) == "number" then ok(finite(v) and v >= 0, "level 10 weight '" .. tostring(k) .. "' is not finite and >= 0: " .. tostring(v)) end
  end
  ok(finite(c10.hitNow) and type(A.Caps(key, p10)) == "number", "hit now / cap not numbers")
  setup(60, REF, 600, 33.1, 6500, 400)
  local k60, p60 = A.ActiveProfile()
  local okT, eT = pcall(A.TabTalents, k60, p60)
  ok(okT, "Talents tab threw: " .. tostring(eT))
  local okM, eM = pcall(A.TabMath, k60, p60)
  ok(okM, "Math tab threw: " .. tostring(eM))
  ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
end)

DB.contexts = nil
POOL, INT = nil, nil
if #failures > 0 then error("run96 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run96 ok")
