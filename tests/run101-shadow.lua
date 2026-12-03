-- run101: Shadow Priest profile (#224).
-- Reference characters and tolerances: docs/profile-drafts/shadow.md §5 and §8.
--   1 automatic pick: most points in Shadow -> shadow; a priest with no talents -> shadow
--   2 reference level 60 raid priest (13/0/38, M1): the published stat order, within the draft's tolerances
--   3 ForeverDB's sim (9/0/42, no Meditation, 180 s; SP=1: Int 3.85, hit rating 1.39, haste rating 0.43)
--   4 mana priced over one bar: a measured 180 s raid fight gives exactly 36 x manaW for mp5
--   5 encounter defaults and switches (raid at 60, solo below; measured context wins; hit cap follows)
--   6 level 30 solo: sane, non-zero, ordered weights
--   7 the character sheet: secret values reuse the last clean reading; no sheet API at all
--   8 measured mana wins; talents on the path
--   9 items and schools: Shadow vs all-school spell damage, Night Elf Starshards, set name hints
--  10 levels 1-9 with nothing learned; Talents and Math tabs open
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
local function between(v, lo, hi, what)
  ok(type(v) == "number" and v >= lo and v <= hi, string.format("%s: expected %.3f..%.3f, got %s", what, lo, hi, tostring(v)))
end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

-- the character sheet (draft §5 M1): 6046 mana, 40 mana/sec while casting, 230 Spirit, 21% crit
local CRIT, POOL, REGEN, SPI = 21, 6046, 40, 230
GetCritChance = function() return CRIT end
GetSpellCritChance = function() return CRIT end
UnitPowerMax = function() return POOL end
GetManaRegen = function() return REGEN / 2, REGEN end
UnitStat = function(_, i) if i == 5 then return SPI, SPI end return 0, 0 end
local realSheet = { UnitPowerMax, GetManaRegen, UnitStat }

-- §5 M1, the standard raid build (13/0/38)
local REF = {
  ["Twin Disciplines"] = 5, ["Mental Strength"] = 5, Meditation = 3,
  ["Shadow Focus"] = 5, ["Improved Mind Blast"] = 5, ["Improved Shadow Word: Pain"] = 2, ["Shadow Reach"] = 2, ["Mind Flay"] = 1,
  ["Improved Mind Flay"] = 2, ["Dark Inspiration"] = 5, ["Vampiric Embrace"] = 1, ["Shadow Weaving"] = 3, Silence = 1,
  ["Devouring Contagion"] = 2, ["Early Demise"] = 2, Darkness = 5, Shadowform = 1, Blackout = 1,
}
-- §5 M3, ForeverDB's "Shadow Dungeon DPS for Level 60" build (9/0/42): no Meditation, Spirit Tap
local FDB = {
  ["Twin Disciplines"] = 5, ["Mental Strength"] = 4,
  ["Shadow Focus"] = 5, ["Spirit Tap"] = 5, ["Improved Mind Blast"] = 5, ["Improved Shadow Word: Pain"] = 2, ["Shadow Reach"] = 2,
  ["Mind Flay"] = 1, ["Improved Mind Flay"] = 2, ["Dark Inspiration"] = 5, ["Vampiric Embrace"] = 1, ["Shadow Weaving"] = 3,
  Silence = 1, ["Devouring Contagion"] = 2, ["Early Demise"] = 2, Darkness = 5, Shadowform = 1,
}
local HOLY = { ["Twin Disciplines"] = 5, ["Mental Strength"] = 5, ["Inner Focus"] = 1, ["Improved Power Word: Shield"] = 3, Meditation = 3, ["Soul Warding"] = 1,
  ["Improved Renew"] = 3, ["Holy Specialization"] = 5, ["Divine Fury"] = 5, ["Holy Nova"] = 1, Inspiration = 3, ["Improved Healing"] = 3,
  ["Holy Binding"] = 1, ["Litany of Light"] = 2, ["Spirit of Redemption"] = 1, ["Spiritual Guidance"] = 5, ["Spiritual Healing"] = 3, ["Prayer of Mending"] = 1 }
-- a level 30 leveling build (21 points in Shadow)
local LVL30 = { ["Shadow Focus"] = 3, ["Spirit Tap"] = 5, ["Improved Mind Blast"] = 5, ["Improved Shadow Word: Pain"] = 2,
  ["Mind Flay"] = 1, ["Improved Mind Flay"] = 2, Blackout = 3 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local n = 700
local function gear(loc, sub, lines) n = n + 1; return item(n, loc, sub, lines) end
-- 5% hit from gear (Shadow Focus 5/5 adds 5 more: 10%, §5) and a 45 dps wand
local function wear(hitPct, wandDps)
  for k in pairs(E) do E[k] = nil end
  if hitPct and hitPct > 0 then E[1] = gear("INVTYPE_HEAD", "Cloth", { "Head", "Equip: Improves your chance to hit with spells by " .. hitPct .. "%." }) end
  if wandDps then E[18] = gear("INVTYPE_RANGEDRIGHT", "Wands", { "Wand", "(" .. wandDps .. ".0 damage per second)" }) end
  A.Invalidate()
end
local function setup(level, talents, sp, race, opts)
  opts = opts or {}
  CRIT, POOL, REGEN, SPI = opts.crit or 21, opts.pool or 6046, opts.regen or 40, opts.spi or 230
  UnitPowerMax, GetManaRegen, UnitStat = realSheet[1], realSheet[2], realSheet[3]
  issecretvalue = nil
  for k in pairs(A.PROFILES.shadow._last) do A.PROFILES.shadow._last[k] = nil end
  setTalents(talents)
  wear(opts.hit == nil and 5 or opts.hit, opts.wand == nil and 45 or opts.wand)
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  DB.manaAuto = false; DB.manaCare = opts.manaCare or 0.005
  H.set("PRIEST", race or "Troll", level, 0, sp or 600)
  A.HandleSlash("profile shadow")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "shadow" and prof, "setup: '/gm profile shadow' did not give the profile (got " .. tostring(key) .. ")")
  return key, prof
end
local function weigh()
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  return w, D, c, key, prof
end

-- 1: automatic choice
section("1 (automatic profile)", function()
  H.set("PRIEST", "Troll", 60, 0, 600)
  for _, b in ipairs({ { REF, "13/0/38" }, { FDB, "9/0/42" } }) do
    setTalents(b[1]); auto()
    local key, prof, manual = A.ActiveProfile()
    ok(key == "shadow", b[2] .. ": expected 'shadow', got " .. tostring(key))
    ok(manual == false, "an automatic pick must not be reported as manual")
    ok(prof.name == "Shadow Priest" and prof.class == "PRIEST" and prof.tree == 3 and prof.spSchool == 6 and not prof.healing,
      "shadow profile fields wrong")
  end
  -- 15/3/33 (Discipline 15, Holy 3, Shadow 33): most points in Shadow
  local mixed = { ["Twin Disciplines"] = 5, ["Mental Strength"] = 5, Meditation = 3, ["Inner Focus"] = 1, ["Silent Resolve"] = 1,
    ["Holy Specialization"] = 3, ["Shadow Focus"] = 5, ["Improved Mind Blast"] = 5, ["Mind Flay"] = 1, ["Improved Mind Flay"] = 2,
    ["Dark Inspiration"] = 5, ["Shadow Weaving"] = 3, ["Devouring Contagion"] = 2, Darkness = 5, Shadowform = 1, Blackout = 4 }
  setTalents(mixed); auto()
  local pts = A.TreePoints("PRIEST")
  ok(pts[1] == 15 and pts[2] == 3 and pts[3] == 33, string.format("15/3/33 read as %s/%s/%s", pts[1], pts[2], pts[3]))
  ok(A.ActiveProfile() == "shadow", "15/3/33: expected 'shadow', got " .. tostring((A.ActiveProfile())))
  setTalents(HOLY); auto()
  ok(A.ActiveProfile() == "holypriest", "18/33/0: expected 'holypriest', got " .. tostring((A.ActiveProfile())))
  -- levels 1-9: no talent points yet. A priest levels by dealing damage: Shadow.
  H.set("PRIEST", "Troll", 8, 0, 0)
  setTalents({}); auto()
  ok(A.ActiveProfile() == "shadow", "no talent points: expected 'shadow', got " .. tostring((A.ActiveProfile())))
  local listed = {}
  for _, k in ipairs(A.ClassProfiles()) do listed[k] = true end
  ok(listed.shadow and listed.holypriest, "a priest's selectable profiles should include shadow and holypriest")
  UI.chat = {}
  A.HandleSlash("profile shadow")
  local key, _, manual = A.ActiveProfile()
  ok(key == "shadow" and manual == true and UI.chatText():find("Shadow Priest", 1, true), "/gm profile shadow: got " .. tostring(key))
  A.HandleSlash("profile auto")
end)

-- 2: the reference raid priest (§5 M1): Troll 60, 13/0/38, 600 Shadow power, 21% crit, 10% hit,
-- 6046 mana, 40 mana/sec while casting, 230 Spirit, 45 dps wand, /gm mana low. Draft §8 test 1.
section("2 (reference level 60 raid priest)", function()
  setup(60, REF)
  local w, D, c, _, prof = weigh()
  ok(c.hitNow == 10, "setup: 5% gear hit + Shadow Focus 5/5 = 10%, got " .. tostring(c.hitNow))
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.enc == "raid" and x.horizon == 180, "level 60 with no data: raid over 180 s, got " .. tostring(x.enc) .. " / " .. tostring(x.horizon))
  ok(x.mana.short < 0.05 and x.mana.value == c.manaUsed, "M1 has about 15% to spare: the /gm mana value is used unchanged, got f = " .. tostring(x.mana.short))
  ok(w.sp == 1 and w.sp_Shadow == 1 and w.sp_Arcane == 0 and w.sp_Fire == 0 and w.sp_Frost == 0, "spell power: all Shadow")
  between(D, 1400, 1530, "D")
  between(w.hitr, 1.15, 1.45, "hit rating (sims 0.88-1.39)")
  between(w.critr, 0.75, 0.97, "crit rating (sims 0.79-1.00)")
  between(w.haster, 0.2, 0.5, "haste rating (sims -0.22-0.65)")
  between(w.int, 0.20, 0.40, "Intellect (sims 0.22-0.27)")
  ok(w.spi < 0.2, "Spirit with mana to spare and /gm mana low: under 0.2, got " .. tostring(w.spi))
  between(w.pierce, 2.0, 2.5, "spell penetration (sims 2.06-2.53)")
  ok(w.wanddps == 0, "a raid priest with mana to spare never wands: " .. tostring(w.wanddps))
  for k, v in pairs(w) do ok(finite(v), "weight '" .. k .. "' not finite: " .. tostring(v)) end
  -- the published order (Icy Veins: Hit > SP > Crit > Pierce, per point pierce first; Wowhead: Hit > Crit > SP > Int):
  -- per point pierce > hit > spell power > crit > haste, Intellect; per 1% hit >= crit >> haste
  ok(w.pierce > w.hitr and w.hitr > w.sp and w.sp > w.critr and w.critr > w.haster and w.critr > w.int,
    string.format("stat order broken: pierce %.2f hit %.2f sp 1 crit %.2f haste %.2f int %.2f", w.pierce, w.hitr, w.critr, w.haster, w.int))
  ok(w.hitp >= w.critp * 0.95 and w.critp > 3 * (w.haster * 10), "per 1%: hit ~ crit, both far above haste")
end)

-- 3: ForeverDB's simulator (foreverdb.net/sim/priest/shadow, §1 and §5 M3): 9/0/42 without Meditation,
-- 450 Shadow power, 12% crit, 6.6 mana/sec while casting (Blessing of Wisdom only), 180 s.
-- Its weights at SP = 1: Int 3.85, hit rating 1.39, haste rating 0.43. Hit lands within 0.15; Intellect
-- leads as it does there (the model's 2.4 sits under 3.85: §4.3, ForeverDB spends its marginal mana on
-- DoT uptime); haste stays at or under ForeverDB's 0.43 (§5.1). Crit is not compared: ForeverDB's
-- ticks don't crit (§5.1).
section("3 (ForeverDB cross-check)", function()
  setup(60, FDB, 450, nil, { crit = 12, regen = 6.6 })
  local w, _, c, _, prof = weigh()
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.mana.short == 1, "no Meditation, 6.6 mana/sec: the rotation runs dry, got f = " .. tostring(x.mana.short))
  between(w.hitr, 1.39 - 0.15, 1.39 + 0.15, "hit rating vs ForeverDB 1.39")
  between(w.int, 1.8, 3.85, "Intellect vs ForeverDB 3.85 (§5: 2.36)")
  between(w.haster, 0.05, 0.43, "haste rating vs ForeverDB 0.43")
  ok(w.int > w.hitr and w.hitr > w.sp and w.sp > w.haster,
    string.format("ForeverDB's order Int > hit > SP > haste: int %.2f hit %.2f haste %.2f", w.int, w.hitr, w.haster))
  ok(w.mp5 > 3 and w.wanddps > 0.5 and w.spi > 0.4, string.format("mana-starved: mp5 %.2f wand %.2f spi %.2f", w.mp5, w.wanddps, w.spi))
  -- the mana-comfortable sims (SixtySim, MythicSim, DistillNote: Int 0.22-0.27) are the same character with Meditation
  local _, prof2 = setup(60, REF, 450, nil, { crit = 12 })
  local wc = weigh()
  ok(wc.int < 0.5 and w.int > 4 * wc.int, string.format("Meditation and regen take Intellect from %.2f to %.2f", w.int, wc.int))
  ok(prof2 == A.PROFILES.shadow, "same profile")
end)

-- 4: mana priced over one bar
local function measured(fights, downN, down, ctx)
  DB.contexts = (ctx or "raid") ~= "solo" or nil   -- with the split off, every fight is filed under "solo"
  DB.cal = { ["Tester-PvE"] = { shadow = { [ctx or "raid"] = {
    time = 1800, fights = fights, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    down = down, downN = downN, src = { ["Mind Flay"] = { d = 1000, kind = "me", school = "Shadow" } },
  } } } }
  A.Invalidate()
end
section("4 (mp5 over one bar)", function()
  local _, prof = setup(60, REF)
  A.HandleSlash("mana med")
  measured(10, 0, 0)            -- 180 s fights, no downtime
  local w, _, c = weigh()
  ok(c.cal and c.cal.fightLen == 180, "setup: the measured raid data was not picked up")
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.horizon == 180 and x.mana.value == c.manaUsed, "setup: 180 s horizon, mana to spare")
  ok(math.abs(w.mp5 - 36 * c.manaUsed) < 1e-9, string.format("180 s raid: mp5 should be 36 x manaW = %.6f, got %.6f", 36 * c.manaUsed, w.mp5))
  -- straight through prof.weights, as PROFILES.frost
  c.cal = { ctx = "raid", fightLen = 180, b = 1 }
  local wr = prof.weights(c, 0.017)
  ok(math.abs(wr.mp5 - 36 * 0.017) < 1e-9, "raid, measured 180 s: mp5 should be exactly 36 x manaW")
  -- a 90 s raid fight: half the horizon
  c.cal = { ctx = "raid", fightLen = 90, b = 1 }
  local wh = prof.weights(c, 0.017)
  ok(math.abs(wh.mp5 - 18 * 0.017) < 1e-9, "raid, measured 90 s: mp5 should be 18 x manaW, got " .. tostring(wh.mp5))
  -- when one fight runs the bar dry, mana is worth the spells it buys: mp5 = 36 x that value, above 36 x manaW
  REGEN = 6.6; setTalents(FDB)
  local cs = A.GetChar(prof); cs.cal = { ctx = "raid", fightLen = 180, b = 1 }
  local ws, _, xs = prof.weights(cs, 0.017)
  ok(xs.mana.value > 0.017 and math.abs(ws.mp5 - 36 * xs.mana.value) < 1e-9, "short of mana: mp5 = 36 x the mana's value")
  -- 25 s fights with 20 s downtime: several fights per bar, a different horizon
  REGEN = 40; setTalents(REF)
  measured(72, 5, 100)
  local w2, _, c2 = weigh()
  local _, _, x2 = prof.weights(c2, c2.manaUsed)
  ok(x2.enc == "raid" and x2.horizon == 25, "measured raid: one bar over the measured 25 s fight, got " .. tostring(x2.horizon))
  ok(finite(w2.mp5) and math.abs(w2.mp5 - 36 * c2.manaUsed) > 1e-6, "25 s fights: mp5 should differ from 36 x manaW")
end)

-- 5: encounter defaults and switches, straight through prof.weights
section("5 (encounters)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof)
  c.cal = nil
  local wr, _, xr = prof.weights(c, 0.03)
  ok(xr.enc == "raid", "level 60 with no data should weigh for raid, got " .. tostring(xr.enc))
  ok(prof.defaultCaps(60).hit == 17, "raid hit cap at 60: 17%")
  -- contexts off: measured data is filed as solo and must not turn a 60 into a solo priest
  c.cal = { ctx = "solo", b = 1 }
  local _, _, xo = prof.weights(c, 0.03)
  ok(xo.enc == "raid", "contexts off, level 60: expected raid weights, got " .. tostring(xo.enc))
  DB.contexts = true
  c.cal = { ctx = "dungeon", b = 0 }
  c.hitNow = 4                      -- under the dungeon's 6% too, so both price hit
  c.cal = nil
  wr = prof.weights(c, 0.03)
  c.cal = { ctx = "dungeon", b = 0 }
  local wd, _, xd = prof.weights(c, 0.03)
  ok(xd.enc == "dungeon" and xd.bars >= 1 and xd.horizon > 40, "dungeon default: more than one 40 s pull per bar, got " .. tostring(xd.horizon))
  ok(wd.hitr > 0 and wd.hitr < wr.hitr, "dungeon: 6% to hit, so each point of hit is worth less than on a boss")
  ok(wd.wanddps > 0 and wr.wanddps == 0, "dungeon: some wand finishing; raid none")
  -- 10% hit is over the dungeon's 6%: worth nothing there
  c.hitNow = 10
  local wcap = prof.weights(c, 0.03)
  ok(wcap.hitr == 0 and wcap.hitp == 0, "hit past the dungeon's 6% miss chance scores 0")
  c.hitNow = 5
  -- measured fight length and gap blend in by cal.b
  c.cal = { ctx = "dungeon", fightLen = 60, gap = 35, b = 0.5 }
  local _, _, xh = prof.weights(c, 0.03)
  ok(math.abs(xh.T - 50) < 1e-9 and math.abs(xh.G - 25) < 1e-9, "blended fight 50 s and gap 25 s, got " .. tostring(xh.T) .. " / " .. tostring(xh.G))
  c.cal = { ctx = "solo", b = 0 }
  local ws, _, xs = prof.weights(c, 0.03)
  ok(xs.enc == "solo" and xs.bars > 1 and ws.wanddps > wd.wanddps, "solo: several fights per bar, the most wand finishing")
  DB.contexts = nil
  local c30 = A.GetChar(prof); c30.level = 30; c30.cal = nil
  local _, _, x30 = prof.weights(c30, 0.03)
  ok(x30.enc == "solo", "below 60 with no data should weigh for solo, got " .. tostring(x30.enc))
  ok(prof.defaultCaps(30).hit == 4, "solo hit cap below 60: 4%")
end)

-- 6: level 30 solo (21 points in Shadow, 80 spell power, 6% crit, no gear hit, 20 dps wand, /gm mana high)
section("6 (level 30 solo weights)", function()
  local _, prof = setup(30, LVL30, 80, nil, { crit = 6, pool = 1600, regen = 4, spi = 90, hit = 0, wand = 20, manaCare = 0.03 })
  local w, D, c = weigh()
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.enc == "solo", "level 30 with no data should weigh for solo, got " .. tostring(x.enc))
  ok(x.shares.mf and x.shares.mb and x.shares.swp and x.shares.dp and not x.shares.swd, "level 30: Mind Flay, Mind Blast, SW:P, DP; no SW:Death yet")
  ok(finite(D) and D > 80, "level 30: D finite and above spell power, got " .. tostring(D))
  for _, k in ipairs({ "sp", "int", "spi", "mp5", "critp", "critr", "hitp", "hitr", "haster", "wanddps", "pierce", "sta" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  -- spell power leads; then Intellect (mana and crit) over Spirit; without Shadowform crit hits for 150%,
  -- so 1% hit (3% Shadow Focus, 4% to hit) beats 1% crit; haste last
  ok(w.sp > w.int and w.int > w.spi and w.int > w.critr and w.hitp > w.critp and w.critr > w.haster,
    string.format("level 30 order broken: sp 1 int %.3f spi %.3f crit %.3f (1%% %.2f) hit 1%% %.2f haste %.3f",
      w.int, w.spi, w.critr, w.critp, w.hitp, w.haster))
  -- Shadowform doubles the crit bonus: about twice the crit value at the same stats
  local tf = {}; for k, v in pairs(LVL30) do tf[k] = v end; tf.Shadowform = 1
  setTalents(tf)
  local wf = prof.weights(A.GetChar(prof), 0.03)
  ok(wf.critp > 1.7 * w.critp, string.format("Shadowform: crit %.2f vs %.2f without", wf.critp, w.critp))
  -- Shadow Focus 4/5 + 0 gear hit = 4%: an item's hit adds nothing solo below 60
  local t4 = {}; for k, v in pairs(LVL30) do t4[k] = v end; t4["Shadow Focus"] = 4
  setTalents(t4)
  local c4 = A.GetChar(prof)
  ok(c4.hitNow == 4, "Shadow Focus 4/5: 4% hit, got " .. tostring(c4.hitNow))
  local w4 = prof.weights(c4, 0.03)
  ok(w4.hitr == 0, "at the 4% cap hit is worth 0, got " .. tostring(w4.hitr))
end)

-- 7: the character sheet
section("7 (sheet: secret values and no API)", function()
  local _, prof = setup(60, REF)
  local w0, _, _, key = weigh()
  -- in combat every sheet value is secret: the last clean reading is reused, no error
  local errs0 = #A.Errs()
  issecretvalue = function() return true end
  POOL, REGEN, SPI = 999999, 999999, 999999       -- would change the answer if read
  local okS, wS = pcall(function() local c = A.GetChar(prof); return (A.Weights(key, prof, c)) end)
  issecretvalue = nil
  ok(okS, "secret sheet threw: " .. tostring(wS))
  for _, k in ipairs({ "int", "spi", "mp5", "hitr", "critr", "haster" }) do
    ok(math.abs(wS[k] - w0[k]) < 1e-9, "secret values: '" .. k .. "' should equal the clean reading's, got " .. tostring(wS[k]) .. " vs " .. tostring(w0[k]))
  end
  ok(#A.Errs() == errs0, "secret values logged an error")
  -- no sheet API at all: estimates, finite weights
  setup(60, REF)
  UnitPowerMax, GetManaRegen, UnitStat = nil, nil, nil
  local w, D = weigh()
  UnitPowerMax, GetManaRegen, UnitStat = realSheet[1], realSheet[2], realSheet[3]
  ok(finite(D) and D > 0, "no sheet API: D finite")
  for k, v in pairs(w) do ok(finite(v), "no sheet API: weight '" .. k .. "' not finite: " .. tostring(v)) end
  between(w.int, 0.2, 2, "no sheet API: Intellect")
end)

-- 8: measured mana wins; talents priced on the path
section("8 (measured mana, talents)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof)
  c.cal = { ctx = "raid", manaScore = 1, b = 1 }
  local w = prof.weights(c, 0.005)
  ok(w.int > 1, "your own fights say you run dry (manaScore 1): Intellect over 1, got " .. tostring(w.int))
  c.cal = nil
  local w0, _, x0 = prof.weights(c, 0.005)
  local function without(name)
    local t = {}
    for k, v in pairs(REF) do if k ~= name then t[k] = v end end
    setTalents(t)
    return prof.weights(A.GetChar(prof), 0.005)
  end
  local wsf = without("Shadowform")
  ok(wsf.critp < 0.6 * w0.critp, string.format("without Shadowform crit hits for 150%%: %.2f vs %.2f", wsf.critp, w0.critp))
  local wms, _, xms = without("Mental Strength")
  ok(math.abs(w0.int / wms.int - 1.1) < 1e-9 and xms.mana.short == x0.mana.short, "Mental Strength 5/5: Intellect x 1.1")
  local wmf, _, xmf = without("Mind Flay")
  ok(xmf.shares.mf == nil and xmf.mana.wand > 0.3 and wmf.wanddps > 0, "without Mind Flay the wand fills the gaps")
  local wsw = without("Shadow Weaving")
  ok(math.abs(wsw.critr - w0.critr) < 0.05 and wsw.sp_Shadow == 1, "Shadow Weaving multiplies every Shadow spell: crit barely moves")
  setTalents(REF)
end)

-- 9: items. Shadow and all-school spell damage, Night Elf Starshards, set hints
local function pct(link) local res, why = A.CompareItem(link, "shadow"); ok(res, "CompareItem gave no result: " .. tostring(why)); return res.pct end
section("9 (items and schools)", function()
  setup(60, REF)
  E[2] = gear("INVTYPE_NECK", "Miscellaneous", { "Neck" })
  A.Invalidate()
  local shadow = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Increases damage done by Shadow spells and effects by up to 30." })
  local all = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Increases damage and healing done by magical spells and effects by up to 30." })
  local frost = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Increases damage done by Frost spells and effects by up to 30." })
  ok(pct(shadow) > 0 and math.abs(pct(shadow) - pct(all)) < 1e-9, string.format("Troll: +30 Shadow = +30 all schools: %.4f vs %.4f", pct(shadow), pct(all)))
  ok(pct(frost) == 0, "+30 Frost damage scores 0 for a Shadow priest, got " .. tostring(pct(frost)))
  local hitItem = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Improves your chance to hit with spells by 1%." })
  ok(pct(hitItem) > 0, "1% hit below the raid cap scores")
  -- Night Elf with Starshards: part of the damage is Arcane
  local gsi = C_Spell.GetSpellInfo
  C_Spell.GetSpellInfo = function(name) if name == "Starshards" then return { spellID = 10797 } end return nil end
  setup(60, REF, 600, "NightElf")
  local w = weigh()
  ok(w.sp_Arcane > 0.05 and w.sp_Shadow < 1 and math.abs(w.sp_Arcane + w.sp_Shadow - 1) < 1e-9,
    string.format("Night Elf: Shadow %.3f + Arcane %.3f", w.sp_Shadow, w.sp_Arcane))
  E[2] = gear("INVTYPE_NECK", "Miscellaneous", { "Neck" })
  A.Invalidate()
  ok(pct(shadow) < pct(all), "Night Elf: +30 Shadow scores less than +30 all schools")
  C_Spell.GetSpellInfo = gsi
  -- priest cloth and wands
  E[18] = gear("INVTYPE_RANGEDRIGHT", "Wands", { "Wand", "(40.0 damage per second)" })
  A.Invalidate()
  local wand = gear("INVTYPE_RANGEDRIGHT", "Wands", { "Wand", "(50.0 damage per second)", "+10 Intellect" })
  ok(pct(wand) > 0, "a priest scores a wand")
  -- set name hints: "Shadow" before the name's "priest", which also matches "Priest heal"
  local SETS = { [1] = { name = "Priest heal", items = {} }, [2] = { name = "Shadow", items = {} } }
  C_EquipmentSet = {
    GetEquipmentSetIDs = function() return { 1, 2 } end,
    GetEquipmentSetInfo = function(id) return SETS[id].name end,
    GetItemIDs = function(id) return SETS[id].items end,
  }
  local s = A.Sets.For("shadow")
  ok(s and s.name == "Shadow", "the shadow profile should pick the set called 'Shadow', got " .. tostring(s and s.name))
  SETS[2].name = "Raid dps"
  local s2 = A.Sets.For("shadow")
  ok(s2 and s2.name == "Raid dps", "'dps' should win over the name's 'priest', got " .. tostring(s2 and s2.name))
  C_EquipmentSet = nil
end)

-- 10: levels 1-9 with nothing learned; the Talents and Math tabs open
section("10 (low levels; tabs)", function()
  local _, prof = setup(2, {}, 0, nil, { crit = 0, pool = 120, regen = 0, spi = 22, hit = 0, wand = 0, manaCare = 0.03 })
  local errs0 = #A.Errs()
  local w, D, c = weigh()
  ok(finite(D) and D > 0, "level 2: D finite and above 0, got " .. tostring(D))
  for k, v in pairs(w) do ok(finite(v) and v >= 0, "level 2 weight '" .. k .. "' not finite and >= 0: " .. tostring(v)) end
  ok(w.sp_Holy == 1 and w.sp_Shadow == 0, "level 2: Smite is the only spell, so spell damage is Holy, got Holy " .. tostring(w.sp_Holy) .. " Shadow " .. tostring(w.sp_Shadow))
  local holy = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Increases damage done by Holy spells and effects by up to 3." })
  ok(pct(holy) > 0, "level 2: +3 Holy damage scores (Smite)")
  setup(8, {}, 5, nil, { crit = 0, pool = 300, regen = 0, spi = 30, hit = 0, wand = 10, manaCare = 0.03 })
  local w8, D8 = weigh()
  ok(finite(D8) and w8.wanddps > 1, "level 8, Shadow Word: Pain and the wand: wand damage counts heavily, got " .. tostring(w8.wanddps))
  setup(60, REF)
  local k60, p60 = A.ActiveProfile()
  local okT, eT = pcall(A.TabTalents, k60, p60)
  ok(okT, "Talents tab threw: " .. tostring(eT))
  local okM, eM = pcall(A.TabMath, k60, p60)
  ok(okM, "Math tab threw: " .. tostring(eM))
  ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
  ok(c, "char")
end)

DB.contexts = nil
issecretvalue = nil
UnitPowerMax, GetManaRegen, UnitStat = nil, nil, nil
if #failures > 0 then error("run101 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run101 ok")
