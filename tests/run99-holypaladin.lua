-- run99: Holy Paladin profile (#225) and the Paladin groundwork (talent tree, weapons, armor).
-- Numbers: docs/profile-drafts/holypaladin.md §3 (reference character), §4 (SixtySim), §9 (acceptance).
--   1 automatic pick (most points in Holy); Protection gives protpaladin (#228), Retribution its own (#229)
--   2 manual pick and the list of choices
--   3 reference level 60 raid character (31/5/15, healing 650, crit 20%): the draft's weights within 5%
--   4 SixtySim's Holy Light setup at 1/2/3 min: 3 min within 15% per stat and the same order
--   5 level 30 solo: sane, non-zero, ordered weights
--   6 mana priced over one bar: measured 180 s raid fight gives exactly 36 x manaW (no cost talents)
--   7 encounter defaults and switches (raid at 60, solo below; measured context wins; party row)
--   8 talents move the weights the way the draft says; measured heal mix replaces the default
--   9 class tables: plate from 40, paladin weapons; every path finite; secrets; tabs open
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
local function rel(v, want, frac, what) within(v, want, frac * math.abs(want), what .. string.format(" (%g%%)", frac * 100)) end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

local CRIT, HEAL = 20, 650
GetCritChance = function() return CRIT end
GetSpellCritChance = function() return CRIT end
GetSpellBonusHealing = function() return HEAL end
-- the sheet's mana bar and regen (nil = the game won't say: the profile guesses by level)
local POOL, REGEN
UnitPowerMax = function() return POOL end
GetManaRegen = function() if REGEN then return REGEN[1], REGEN[2] end return nil end

-- 31/5/15, the draft's reference build (wow-forever.gg)
local REF = {
  ["Spiritual Focus"] = 5, ["Healing Light"] = 3, Reverence = 2, ["Divine Favor"] = 1, Illumination = 5,
  ["Holy Conduit"] = 3, ["Infusion of Light"] = 2, ["Oath of Light"] = 1, ["Holy Shock"] = 1,
  ["Boundless Light"] = 2, ["Holy Power"] = 5, ["Light's Vigil"] = 1,
  ["Divine Intellect"] = 5,
  Benediction = 5, Conviction = 3, ["Sanctified Judgement"] = 3, ["Improved Judgement"] = 2, Deflection = 2,
}
local PROT = { ["Divine Intellect"] = 5, Redoubt = 5, Precision = 3, ["Shield Specialization"] = 3, Toughness = 5,
  ["Holy Shield"] = 1, Reckoning = 5, Anticipation = 5, ["Sacred Duty"] = 3, Benediction = 5, Conviction = 3 }
local RET = { ["Divine Strength"] = 5, ["Spiritual Focus"] = 2, ["Divine Intellect"] = 5, Precision = 3,
  Benediction = 5, ["Improved Judgement"] = 2, Conviction = 5, ["Seal of Command"] = 1, Vindication = 3,
  ["Two-Handed Weapon Specialization"] = 3, Vengeance = 5, ["Sanctified Judgement"] = 3, Repentance = 1, ["Eye for an Eye"] = 3 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local function setup(level, talents, heal, crit, race)
  CRIT, HEAL = crit or 20, heal or 650
  POOL, REGEN = nil, nil
  setTalents(talents)
  for k in pairs(E) do E[k] = nil end
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  DB.manaAuto = true; DB.manaCare = 0.03
  H.set("PALADIN", race or "Dwarf", level, 0, 0)
  A.HandleSlash("profile holypaladin")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "holypaladin" and prof, "setup: '/gm profile holypaladin' did not give the profile (got " .. tostring(key) .. ")")
  return key, prof
end
-- weights in healing power per point (the draft's tables), plus the diagnostics
local function hp(prof, c, manaW)
  local w, D, x = prof.weights(c, manaW)
  local r = {}
  for k, v in pairs(w) do r[k] = v / w.heal end
  return r, x, w, D
end
local KEYS = { "heal", "int", "spi", "mp5", "critp", "critr", "haster", "sta", "armor", "sp", "hitp", "hitr" }
local function allFinite(w, what)
  for _, k in ipairs(KEYS) do
    ok(finite(w[k]) and w[k] >= 0, what .. ": weight '" .. k .. "' is not finite and >= 0: " .. tostring(w[k]))
  end
end
local n = 900
local function link(loc, sub, lines) n = n + 1; return item(n, loc, sub, lines) end

-- 1: automatic choice
section("1 (automatic profile)", function()
  H.set("PALADIN", "Dwarf", 60, 0, 0)
  setTalents(REF); auto()
  local key, prof, manual = A.ActiveProfile()
  ok(key == "holypaladin", "31/5/15: expected 'holypaladin', got " .. tostring(key))
  ok(prof.name == "Holy Paladin" and prof.class == "PALADIN" and prof.tree == 1 and prof.healing and prof.spSchool == 2,
    "holypaladin profile fields wrong")
  ok(manual == false, "an automatic pick must not be reported as manual")
  for _, b in ipairs({ { 34, 5, 12 }, { 32, 7, 12 }, { 33, 18, 0 } }) do
    -- spread the points over the first names of each tree
    local t, trees = {}, {
      { "Spiritual Focus", "Divine Strength", "Healing Light", "Reverence", "Improved Seals", "Purifying Power", "Illumination", "Holy Conduit" },
      { "Divine Intellect", "Redoubt", "Precision", "Guardian's Favor", "Sacred Duty", "Templar's Bulwark" },
      { "Deflection", "Benediction", "Improved Judgement", "Conviction" } }
    for i = 1, 3 do
      local left = b[i]
      for _, nm in ipairs(trees[i]) do if left > 0 then local r = math.min(5, left); t[nm] = r; left = left - r end end
    end
    setTalents(t); auto()
    ok(A.ActiveProfile() == "holypaladin", string.format("%d/%d/%d: expected 'holypaladin', got %s", b[1], b[2], b[3], tostring((A.ActiveProfile()))))
  end
  setTalents(PROT); auto()
  ok(A.ActiveProfile() == "protpaladin", "most points in Protection: expected 'protpaladin' (#228), got " .. tostring((A.ActiveProfile())))
  setTalents(RET); auto()
  ok(A.ActiveProfile() == "retribution", "most points in Retribution: retribution (#229), got " .. tostring((A.ActiveProfile())))
  setTalents({}); auto()
  ok(A.ActiveProfile() == "retribution", "no talent points: Retribution, got " .. tostring((A.ActiveProfile())))
  -- a level 20 paladin leveling Holy
  H.set("PALADIN", "Dwarf", 20, 0, 0)
  setTalents({ ["Spiritual Focus"] = 5, ["Healing Light"] = 3, Illumination = 3 }); auto()
  ok(A.ActiveProfile() == "holypaladin", "level 20, all Holy: expected 'holypaladin', got " .. tostring((A.ActiveProfile())))
end)

-- 2: manual choice and the list of choices
section("2 (manual choice)", function()
  H.set("PALADIN", "Dwarf", 60, 0, 0)
  setTalents(RET); auto()
  UI.chat = {}
  A.HandleSlash("profile holypaladin")
  local key, _, manual = A.ActiveProfile()
  ok(key == "holypaladin" and manual == true, "/gm profile holypaladin: got " .. tostring(key) .. ", manual " .. tostring(manual))
  ok(UI.chatText():find("Holy Paladin", 1, true), "the reply should say 'Holy Paladin', got: " .. UI.chatText())
  local seen = {}
  for i, k in ipairs(A.ClassProfiles()) do seen[k] = i end
  ok(seen.holypaladin, "the paladin's profiles should list holypaladin")
  A.HandleSlash("profile auto")
end)

-- 3: reference character (§3): level 60, 31/5/15, healing 650, crit 20%, no mana data, raid
section("3 (reference level 60 raid character)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof)
  ok(c.heal == 650 and c.crit == 20, "setup: healing " .. tostring(c.heal) .. ", crit " .. tostring(c.crit))
  local want = {
    { 0.03,  { mp5 = 1.22, int = 0.88, spi = 0.31, critr = 1.11, haster = 0.51 } },
    { 0.015, { mp5 = 0.61, int = 0.59, spi = 0.18, critr = 1.09, haster = 0.77 } },
    { 0.005, { mp5 = 0.20, int = 0.40, spi = 0.09, critr = 1.08, haster = 0.94 } },
  }
  for _, row in ipairs(want) do
    local r, x = hp(prof, c, row[1])
    within(x.D, 2048, 2048 * 0.01, "D")
    ok(x.enc.ctx == "raid" and x.horizon == 180, "no data at 60: expected a 180 s raid, got " .. tostring(x.enc.ctx) .. " " .. tostring(x.horizon))
    for k, v in pairs(row[2]) do rel(r[k], v, 0.05, string.format("manaW %.3f %s", row[1], k)) end
    ok(r.hitp == 0 and r.hitr == 0 and r.sp == 0 and r.str == 0 and r.agi == 0, "heals can't miss; damage stats are worth 0")
    within(r.sta, 0.30, 1e-9, "Stamina")
  end
  -- +1% crit at high mana care: 12.2 direct + 2.0 Illumination + 1.4 Infusion of Light (§3)
  local _, x = hp(prof, c, 0.03)
  rel(x.crit.direct, 12.2, 0.05, "crit direct"); rel(x.crit.illumination, 2.0, 0.05, "crit Illumination")
  rel(x.crit.infusion, 1.4, 0.10, "crit Infusion of Light")
  -- the draft's per-point order at raid/high: mp5 > crit rating > healing power > Int > haste > Spirit
  local r = hp(prof, c, 0.03)
  ok(r.mp5 > r.critr and r.critr > 1 and 1 > r.int and r.int > r.haster and r.haster > r.spi,
    string.format("raid order broken: mp5 %.2f crit %.2f int %.2f haste %.2f spi %.2f", r.mp5, r.critr, r.int, r.haster, r.spi))
  -- end to end: Weights() keeps the scale (10 score = 1% healing)
  local w, D = A.Weights("holypaladin", prof, c)
  within(D, 1000, 1e-9, "Weights D (the healing scale)")
  rel(w.heal, 1000 / 2048, 0.01, "score per healing power")
end)

-- 4: SixtySim's setup (§4): Holy Light only (measured), healing 1074, crit 21%, raid boss.
-- 1 min at manaW 0.005; 2 and 3 min fully mana-bound (0.07). SixtySim, 28 Nov 2026.
section("4 (SixtySim 1/2/3 min)", function()
  local _, prof = setup(60, REF, 1074, 21)
  DB.contexts = true
  local c = A.GetChar(prof)
  local function at(T, mw)
    c.cal = { ctx = "raid", fightLen = T, b = 1, healShare = { ["Holy Light"] = 1 } }
    local r, x = hp(prof, c, mw)
    within(x.shares.HL, 1, 1e-9, "measured mix: Holy Light share")
    return r
  end
  local sim3 = { critr = 1.70, int = 1.87, mp5 = 2.51, spi = 0.58, haster = 0.75 }
  local r3 = at(180, 0.07)
  for k, v in pairs(sim3) do rel(r3[k], v, 0.15, "3 min " .. k) end
  -- SixtySim's 3 min order: mp5 > Int > crit > healing power > haste > Spirit
  ok(r3.mp5 > r3.int and r3.int > r3.critr and r3.critr > 1 and 1 > r3.haster and r3.haster > r3.spi,
    string.format("3 min order broken: mp5 %.2f int %.2f crit %.2f haste %.2f spi %.2f", r3.mp5, r3.int, r3.critr, r3.haster, r3.spi))
  -- 1 min: throughput leads (haste, crit over healing power), mana stats near zero
  local r1 = at(60, 0.005)
  ok(r1.haster > r1.critr and r1.critr > 1 and 1 > r1.int and r1.int > r1.mp5 and r1.mp5 < 0.15 and r1.spi < 0.1,
    string.format("1 min order broken: haste %.2f crit %.2f int %.2f mp5 %.2f spi %.2f", r1.haster, r1.critr, r1.int, r1.mp5, r1.spi))
  -- 2 min: the mana stats pass healing power, haste falls below it
  local r2 = at(120, 0.07)
  ok(r2.mp5 > 1 and r2.int > 1 and r2.critr > 1 and r2.haster < 1 and r2.spi < r2.haster,
    string.format("2 min order broken: mp5 %.2f int %.2f crit %.2f haste %.2f spi %.2f", r2.mp5, r2.int, r2.critr, r2.haster, r2.spi))
  DB.contexts = nil
end)

-- 5: level 30 solo (§9): Holy Shock, no Holy Power yet, no mana data
section("5 (level 30 solo weights)", function()
  local L30 = { ["Spiritual Focus"] = 5, ["Healing Light"] = 3, Illumination = 5, ["Divine Favor"] = 1, ["Holy Conduit"] = 3,
    ["Holy Shock"] = 1, Reverence = 2, ["Divine Intellect"] = 1 }
  local _, prof = setup(30, L30, 150, 8)
  local c = A.GetChar(prof)
  local r, x, w = hp(prof, c, 0.03)
  ok(x.enc.ctx == "solo", "below 60 with no data should weigh for solo, got " .. tostring(x.enc.ctx))
  for _, k in ipairs({ "heal", "int", "spi", "mp5", "critp", "critr", "haster", "sta" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  -- §9: healing power > Int > mp5 > crit rating > haste > Spirit
  ok(1 > r.int and r.int > r.mp5 and r.mp5 > r.critr and r.critr > r.haster and r.haster > r.spi,
    string.format("level 30 order broken: int %.2f mp5 %.2f crit %.2f haste %.2f spi %.2f", r.int, r.mp5, r.critr, r.haster, r.spi))
  rel(x.D, 435, 0.02, "level 30 D")
  ok(w.hitp == 0 and w.sp == 0, "hit and spell damage stay 0 at 30")
end)

-- 6: mana priced over one bar
section("6 (mp5 over one mana bar)", function()
  local noCost = {}; for k, v in pairs(REF) do noCost[k] = v end
  noCost.Illumination, noCost.Benediction = nil, nil
  local _, prof = setup(60, noCost)
  DB.contexts = true
  DB.cal = { ["Tester-PvE"] = { holypaladin = { raid = {
    time = 1800, fights = 10, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    src = {}, heal = { ["Holy Light"] = { h = 5000 }, ["Flash of Light"] = { h = 4000 } },
  } } } }
  A.Invalidate()
  local c = A.GetChar((select(2, A.ActiveProfile())))
  ok(c.cal and c.cal.ctx == "raid" and math.abs(c.cal.fightLen - 180) < 1e-9, "setup: measured 180 s raid fights not picked up")
  local mw = 0.015
  local w, _, x = prof.weights(c, mw)
  -- weights are /D x 1000: undo that to compare with 36 x manaW in healing power units
  within(w.mp5 * x.D / 1000, 36 * mw, 1e-9, "measured 180 s raid: mp5 = 36 x manaW")
  -- with Illumination and Benediction every mana point heals more: mp5 = 36 x manaW / cost
  setTalents(REF)
  local w2, _, x2 = prof.weights(c, mw)
  ok(x2.cost < 1, "Illumination should lower the effective cost, got " .. tostring(x2.cost))
  within(w2.mp5 * x2.D / 1000, 36 * mw / x2.cost, 1e-9, "with cost talents: mp5 = 36 x manaW / cost")
  -- dungeon pulls (55 s, 35 s gaps): 2.25 pulls, horizon 167.5 s; a 90 s gap is a drink per pull
  c.cal = { ctx = "dungeon", fightLen = 55, gap = 35, b = 1 }
  local _, _, xd = prof.weights(c, 0.03)
  within(xd.horizon, 167.5, 1e-9, "dungeon 55 s / 35 s gaps: horizon")
  c.cal = { ctx = "dungeon", fightLen = 55, gap = 90, b = 1 }
  local _, _, xg = prof.weights(c, 0.03)
  within(xg.horizon, 55, 1e-9, "90 s gaps: one pull per bar")
  DB.contexts = nil
end)

-- 7: encounter defaults and switches
section("7 (encounters)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof)
  DB.contexts = true
  c.cal = nil
  local rr, xr = hp(prof, c, 0.03)
  ok(xr.enc.ctx == "raid", "level 60 with no data: raid, got " .. tostring(xr.enc.ctx))
  c.cal = { ctx = "dungeon", b = 0 }
  local rd, xd = hp(prof, c, 0.03)
  ok(xd.enc.ctx == "dungeon" and xd.horizon == 160, "dungeon: 3 pulls of 40 s with 20 s gaps, horizon " .. tostring(xd.horizon))
  rel(rd.mp5, 1.08, 0.05, "dungeon mp5"); rel(rd.spi, 0.40, 0.05, "dungeon Spirit")
  ok(rd.spi > rr.spi, "dungeon gaps should raise Spirit above raid")
  c.cal = { ctx = "solo", b = 0 }
  local rs, xs = hp(prof, c, 0.03)
  ok(xs.enc.ctx == "solo" and rs.mp5 < rd.mp5 and xs.D < xd.D, "solo: shorter horizon, no Light's Vigil")
  -- the party row is inert until a party context records fights, but it must already work
  c.cal = { ctx = "party", b = 0 }
  local _, xp, wp = hp(prof, c, 0.03)
  ok(xp.enc.ctx == "party", "party context: got " .. tostring(xp.enc.ctx))
  allFinite(wp, "party")
  -- contexts off: data filed as solo must not turn a level 60 raider's weights into solo ones
  DB.contexts = nil
  c.cal = { ctx = "solo", b = 1, fightLen = 180 }
  local _, xo = hp(prof, c, 0.03)
  ok(xo.enc.ctx == "raid", "contexts off, level 60: expected raid, got " .. tostring(xo.enc.ctx))
  -- an unknown context name falls back to solo instead of erroring
  DB.contexts = true
  c.cal = { ctx = "battleground", b = 0 }
  local _, xb = hp(prof, c, 0.03)
  ok(xb.enc.ctx == "solo", "unknown context: expected solo, got " .. tostring(xb.enc.ctx))
  DB.contexts = nil
end)

-- 8: talents and measured data move the weights the way the draft says (§3)
section("8 (talents, measured mix, uptime)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof); c.cal = nil
  local base = hp(prof, c, 0.03)
  local function without(name)
    local t = {}; for k, v in pairs(REF) do t[k] = v end; t[name] = nil
    setTalents(t)
    local r = hp(prof, c, 0.03)
    setTalents(REF)
    return r
  end
  rel(without("Holy Power").critr, 0.64, 0.05, "no Holy Power: crit rating")
  local il = without("Illumination")
  rel(il.critr, 0.97, 0.05, "no Illumination: crit rating"); rel(il.mp5, 1.09, 0.05, "no Illumination: mp5")
  rel(without("Reverence").spi, 0.09, 0.10, "no Reverence: Spirit")
  rel(without("Divine Intellect").int, 0.80, 0.05, "no Divine Intellect: Intellect")
  setTalents((function() local t = {}; for k, v in pairs(REF) do t[k] = v end; t["Holy Shock"] = nil; return t end)())
  local _, xn = hp(prof, c, 0.03)
  ok(xn.shares.HS == nil and xn.shares.LV == nil, "without the Holy Shock talent: no Holy Shock or Light's Vigil share")
  setTalents(REF)
  ok(base.critr > 0, "setup")
  -- a measured Flash of Light heavy mix lowers D (smaller base per point); unknown heals are ignored
  c.cal = { ctx = "raid", b = 1, healShare = { ["Flash of Light"] = 0.8, ["Holy Light"] = 0.1, ["Lay on Hands"] = 0.1 } }
  local _, xf = hp(prof, c, 0.03)
  rel(xf.shares.FoL, 0.8 / 0.9, 1e-6, "measured Flash of Light share")
  ok(xf.D < 2048, "Flash of Light heavy mix should lower D, got " .. tostring(xf.D))
  -- too little measured healing in the four spells: keep the default mix
  c.cal = { ctx = "raid", b = 1, healShare = { ["Flash of Light"] = 0.1, ["Lay on Hands"] = 0.9 } }
  local _, xl = hp(prof, c, 0.03)
  rel(xl.shares.HL, 0.45 * 1.12 / (0.45 * 1.12 + 0.38 * 1.12 + 0.07 * 1.12 + 0.10), 1e-6, "under 30% seen: default mix")
  -- solo leaves Light's Vigil out of the default mix; a measured Vigil share still counts
  DB.contexts = true
  c.cal = { ctx = "solo", b = 1, healShare = { ["Holy Light"] = 0.4, ["Flash of Light"] = 0.3, ["Light's Vigil"] = 0.3 } }
  local _, xv = hp(prof, c, 0.03)
  rel(xv.shares.LV or 0, 0.3, 1e-6, "solo, measured Light's Vigil share")
  c.cal = { ctx = "solo", b = 0 }
  local _, xs0 = hp(prof, c, 0.03)
  ok(xs0.shares.LV == nil, "solo default mix: no Light's Vigil share")
  DB.contexts = nil
  -- measured Infusion of Light uptime: always up = every proc wasted
  c.cal = { ctx = "raid", b = 1, buffs = { ["Infusion of Light"] = 1 } }
  local _, xi = hp(prof, c, 0.03)
  within(xi.crit.infusion, 0, 1e-9, "Infusion of Light always up: no crit value from it")
  -- Undead Cannibalize adds to Intellect outside raids; Human Spirit +10% through Weights()
  DB.contexts = true
  c.cal = { ctx = "solo", b = 0 }
  local r0 = hp(prof, c, 0.03)
  c.race = "Scourge"
  local ru = hp(prof, c, 0.03)
  ok(ru.int > r0.int, "Undead solo: Cannibalize should raise Intellect")
  c.race = "Dwarf"
  DB.contexts = nil
end)

-- 9: class tables, every path finite, secret values, tabs
section("9 (plate, weapons, every path, tabs)", function()
  setup(30, { ["Spiritual Focus"] = 5 }, 150, 8)
  local plate = link("INVTYPE_CHEST", "Plate", { "Chest", "Plate", "400 Armor", "+10 Intellect", "+10 Stamina" })
  local r, why = A.CompareItem(plate, "holypaladin")
  ok(r and r.note and r.note:find("Plate until 40", 1, true) or (r and tostring(r.wearNote or ""):find("40")),
    "level 30 plate: expected a 'can't wear Plate until 40' note, got " .. tostring(r and (r.note or r.wearNote)) .. " / " .. tostring(why))
  setup(60, REF)
  local plate60 = link("INVTYPE_CHEST", "Plate", { "Chest", "Plate", "600 Armor", "+20 Intellect", "+10 Stamina" })
  local r60 = A.CompareItem(plate60, "holypaladin")
  ok(r60 and not tostring(r60.note or r60.wearNote or ""):find("until", 1, true), "level 60: plate should be wearable")
  local mace = link("INVTYPE_WEAPONMAINHAND", "One-Handed Maces", { "Main Hand", "Mace", "Equip: Increases healing done by up to 40 and damage done by up to 14 for all magical spells and effects." })
  ok(A.CompareItem(mace, "holypaladin"), "a healing mace should be compared")
  local dagger = link("INVTYPE_WEAPON", "Daggers", { "One-Hand", "Dagger", "Equip: Increases healing done by up to 40 and damage done by up to 14 for all magical spells and effects." })
  local rd, whyd = A.CompareItem(dagger, "holypaladin")
  ok(not rd, "paladins can't use daggers: expected no score, got " .. tostring(rd and rd.pct) .. " / " .. tostring(whyd))
  local healRing = link("INVTYPE_FINGER", "Miscellaneous", { "Finger", "Equip: Increases healing done by up to 22 and damage done by up to 8 for all magical spells and effects." })
  local shadowRing = link("INVTYPE_FINGER", "Miscellaneous", { "Finger", "Equip: Increases damage done by Shadow spells and effects by up to 30." })
  local rr, rs = A.CompareItem(healRing, "holypaladin"), A.CompareItem(shadowRing, "holypaladin")
  ok(rr and rs and rr.pct > rs.pct, "+22 healing should beat +30 Shadow damage, got " .. tostring(rr and rr.pct) .. " vs " .. tostring(rs and rs.pct))
  within(rs.pct, 0, 1e-9, "Shadow damage alone doesn't heal")

  -- every key on every path
  local _, prof = setup(60, REF)
  DB.contexts = true
  local builds = {
    [1] = {}, [10] = { ["Spiritual Focus"] = 1 }, [30] = { ["Healing Light"] = 3, ["Holy Shock"] = 1, Illumination = 5 },
    [45] = { ["Holy Shock"] = 1, ["Light's Vigil"] = 1, ["Oath of Light"] = 1, ["Holy Power"] = 3 }, [60] = REF,
  }
  for _, L in ipairs({ 1, 10, 30, 45, 60 }) do
    setTalents(builds[L])
    for _, ctx in ipairs({ "raid", "dungeon", "party", "solo", false }) do
      for _, mw in ipairs({ 0, 0.005, 0.03 }) do
        local c = A.GetChar(prof); c.level = L; c.heal = L * 5; c.crit = 5 + L / 6
        c.cal = ctx and { ctx = ctx, fightLen = 30, gap = 10, b = 0.5, buffs = { ["Infusion of Light"] = 0.3 },
          healShare = { ["Holy Light"] = 0.5, ["Holy Shock"] = 0.5 } } or nil
        local w, D = prof.weights(c, mw)
        ok(D == 1000, "D should be the healing scale 1000")
        allFinite(w, "level " .. L .. " " .. tostring(ctx) .. " manaW " .. mw)
      end
    end
  end
  -- secret mana bar / regen fall back to the level estimate without throwing
  setTalents(REF)
  local c = A.GetChar(prof); c.cal = { ctx = "solo", b = 0 }
  POOL, REGEN = nil, nil
  local wbase = prof.weights(c, 0.03)
  POOL, REGEN = 12000, { 20, 8 }
  local oldSecret = issecretvalue
  issecretvalue = function() return true end
  local s, wsec = pcall(prof.weights, c, 0.03)
  issecretvalue = oldSecret
  local wreal = prof.weights(c, 0.03)
  ok(s and math.abs(wsec.int - wbase.int) < 1e-12 and math.abs(wsec.mp5 - wbase.mp5) < 1e-12,
    "secret UnitPowerMax/GetManaRegen: should fall back to the level estimate, got " .. tostring(s and wsec.int))
  ok(math.abs(wreal.int - wbase.int) > 1e-9, "setup: a readable pool and regen should change the weights")
  POOL, REGEN = nil, nil
  DB.contexts = nil

  -- tabs at 60 and at level 1
  for _, L in ipairs({ 60, 1 }) do
    setup(L, L == 60 and REF or {})
    local errs0 = #A.Errs()
    local key, p = A.ActiveProfile()
    local okT, eT = pcall(A.TabTalents, key, p)
    ok(okT, "Talents tab threw at " .. L .. ": " .. tostring(eT))
    local okM, eM = pcall(A.TabMath, key, p)
    ok(okM, "Math tab threw at " .. L .. ": " .. tostring(eM))
    local c2 = A.GetChar(p)
    local w2, D2 = A.Weights(key, p, c2)
    local hc, ec = A.Caps(key, p)
    local okC, txt = pcall(A.TabCharacter, key, p, true, c2, D2, hc, ec)
    ok(okC and type(txt) == "string" and txt:find("Holy Light takes 71%", 1, true),
      "Character tab should show the paladin heal note, got " .. tostring(txt):sub(1, 200))
    ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
    ok(hc == 0, "heals can't miss: hit cap should be 0")
  end
end)

DB.contexts = nil
POOL, REGEN = nil, nil
if #failures > 0 then error("run99 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run99 ok")
