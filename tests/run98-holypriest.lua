-- run98: Holy Priest profile (#222) and the PRIEST groundwork (TREES, class tables, auto-pick).
-- Reference character and tolerances: docs/profile-drafts/holypriest.md §7 and §13.
--   1 automatic pick (Holy -> holypriest; Discipline -> discipline since #223; Shadow -> none until #224;
--     0 talents -> the Shadow slot, holypriest until #224)
--   2 manual pick and the list of choices
--   3 reference level 60 raid character: the published stat order, within the draft's tolerances
--   4 Forever's low-rank rule: Heal rank 4 keeps 55% of its share at 60 (raises D)
--   5 level 30 solo: sane, non-zero, ordered weights
--   6 mana priced over one bar: a measured 180 s raid fight gives exactly 36 x manaW for mp5
--   7 encounter defaults and switches (raid at 60, solo below; measured context wins)
--   8 talents priced on the path; measured spell mix
--   9 items: priest weapons and armor, healing vs spell power
--  10 a fresh level 10 priest with no talents: finite weights; Talents/Math/Character tabs open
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

local CRIT, HEAL = 12, 650
GetCritChance = function() return CRIT end
GetSpellCritChance = function() return CRIT end
GetSpellBonusHealing = function() return HEAL end

-- ForeverDB's most played Holy build, 18/33/0 (draft §4.1)
local REF = {
  ["Twin Disciplines"] = 5, ["Mental Strength"] = 5, ["Inner Focus"] = 1, ["Improved Power Word: Shield"] = 3, Meditation = 3, ["Soul Warding"] = 1,
  ["Improved Renew"] = 3, ["Holy Specialization"] = 5, ["Divine Fury"] = 5, ["Holy Nova"] = 1, Inspiration = 3, ["Improved Healing"] = 3,
  ["Holy Binding"] = 1, ["Litany of Light"] = 2, ["Spirit of Redemption"] = 1, ["Spiritual Guidance"] = 5, ["Spiritual Healing"] = 3, ["Prayer of Mending"] = 1,
}
local DISC = { ["Twin Disciplines"] = 5, ["Mental Strength"] = 5, ["Inner Focus"] = 1, ["Improved Power Word: Shield"] = 3, Meditation = 3,
  ["Soul Warding"] = 1, Penance = 1, ["Power Infusion"] = 1, ["Renewed Hope"] = 5, ["Divine Aegis"] = 5 }
local SHADOW = { ["Spirit Tap"] = 5, Blackout = 5, ["Mind Flay"] = 1, Shadowform = 1, Darkness = 5 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local function setup(level, talents, heal, race, crit)
  CRIT, HEAL = crit or 12, heal or 650
  setTalents(talents)
  for k in pairs(E) do E[k] = nil end
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  DB.manaAuto = false; DB.manaCare = 0.03
  H.set("PRIEST", race or "Dwarf", level, 0, 0)
  A.HandleSlash("profile holypriest")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "holypriest" and prof, "setup: '/gm profile holypriest' did not give the profile (got " .. tostring(key) .. ")")
  return key, prof
end
local function weigh()
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  return w, D, c, key, prof
end
local function r(w, k) return w[k] / w.heal end

-- 1: automatic choice, and the PRIEST talent trees are read
section("1 (automatic profile)", function()
  H.set("PRIEST", "Dwarf", 60, 0, 0)
  setTalents(REF); auto()
  local key, prof, manual = A.ActiveProfile()
  ok(key == "holypriest", "18/33/0: expected 'holypriest', got " .. tostring(key))
  ok(manual == false, "an automatic pick must not be reported as manual")
  ok(prof.name == "Holy Priest" and prof.class == "PRIEST" and prof.tree == 2 and prof.spSchool == 2
    and prof.healing == true and prof.pctLabel == "healing", "holypriest profile fields wrong")
  local pts = A.TreePoints("PRIEST")
  ok(pts[1] == 18 and pts[2] == 33 and pts[3] == 0, string.format("TreePoints(PRIEST): expected 18/33/0, got %s/%s/%s", pts[1], pts[2], pts[3]))
  setTalents(DISC); auto()
  ok(A.ActiveProfile() == "discipline", "Discipline points: expected 'discipline' (#223), got " .. tostring((A.ActiveProfile())))
  setTalents(SHADOW); auto()
  ok(A.ActiveProfile() == nil, "Shadow points (no shadow profile yet): expected no profile, got " .. tostring((A.ActiveProfile())))
  local p3 = A.TreePoints("PRIEST")
  ok(p3[3] == 17, "Shadow talents should count in tree 3, got " .. tostring(p3[3]))
  setTalents({}); auto()
  ok(A.ActiveProfile() == "holypriest", "no talent points: expected 'holypriest' (the Shadow slot until #224), got " .. tostring((A.ActiveProfile())))
end)

-- 2: manual choice and the list of choices
section("2 (manual choice)", function()
  H.set("PRIEST", "Dwarf", 60, 0, 0)
  setTalents(REF); auto()
  UI.chat = {}
  A.HandleSlash("profile holypriest")
  local key, _, manual = A.ActiveProfile()
  ok(key == "holypriest" and manual == true, "/gm profile holypriest: got " .. tostring(key) .. ", manual " .. tostring(manual))
  ok(UI.chatText():find("Holy Priest", 1, true), "the reply should say 'Holy Priest', got: " .. UI.chatText())
  local listed, others = false, 0
  for _, k in ipairs(A.ClassProfiles()) do
    if k == "holypriest" then listed = true elseif k ~= "discipline" then others = others + 1 end
  end
  ok(listed and others == 0, "a priest's selectable profiles should be holypriest and discipline")
  A.HandleSlash("profile auto")
end)

-- 3: reference character (§7): level 60 Dwarf (no racial scaling), 18/33/0, 650 healing power, 12% crit,
-- /gm mana high, no data -> raid. The draft's ratios to healing power, +-0.05 (§13.2).
section("3 (reference level 60 raid character)", function()
  setup(60, REF)
  local w, D, c, key, prof = weigh()
  ok(D == 1000, "a healing profile returns the 1000 scale, got " .. tostring(D))
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.enc == "raid" and x.horizon == 180, "level 60 with no data: raid over 180 s, got " .. tostring(x.enc) .. " / " .. tostring(x.horizon))
  within(x.D, 2110, 25, "healing base D (draft 1970, +7% with the low-rank rule)")
  within(w.heal, 1000 / x.D, 1e-9, "healing power weight = 1000 / D")
  within(r(w, "mp5"), 1.27, 0.05, "mp5 / healing power")
  within(r(w, "spi"), 0.72, 0.05, "Spirit / healing power")
  within(r(w, "int"), 0.74, 0.05, "Intellect / healing power")
  within(r(w, "critr"), 0.63, 0.05, "crit rating / healing power")
  within(r(w, "haster"), 0.49, 0.05, "haste rating / healing power")
  within(r(w, "sta"), 0.30, 1e-9, "Stamina / healing power")
  ok(w.hitp == 0 and w.expp == 0 and w.sp == 0 and w.sp_Holy == 0 and w.wanddps == 0, "hit, expertise, spell damage and wand dps must score 0")
  -- the model's raid order (§7): mp5 > healing power > Intellect ~ Spirit > crit > haste > Stamina
  ok(w.mp5 > w.heal and w.heal > w.int and w.heal > w.spi and math.min(w.int, w.spi) > w.critr
    and w.critr > w.haster and w.haster > w.sta,
    string.format("stat order broken: mp5 %.3f heal %.3f int %.3f spi %.3f crit %.3f haste %.3f sta %.3f",
      w.mp5, w.heal, w.int, w.spi, w.critr, w.haster, w.sta))
  -- /gm mana med: Spirit's Spiritual Guidance half doesn't shrink, so Spirit passes Intellect; crit passes both (§13.4)
  local wm = prof.weights(c, 0.015)
  ok(wm.spi > wm.int and wm.critr > wm.int, string.format("medium mana: spi %.3f, int %.3f, crit %.3f", wm.spi, wm.int, wm.critr))
end)

-- 4: Forever's low-rank rule (SixtySim): 5% of the share lost per level past the rank's max level + 12
section("4 (low-rank rule)", function()
  local _, prof = setup(60, REF)
  within(prof.keep("Heal", 2, 60), 0, 1e-9, "Heal rank 2 at 60")
  within(prof.keep("Heal", 3, 60), 0.25, 1e-9, "Heal rank 3 at 60")
  within(prof.keep("Heal", 4, 60), 0.55, 1e-9, "Heal rank 4 at 60")
  within(prof.keep("Heal", 4, 51), 1, 1e-9, "Heal rank 4 at 51 (max level 39 + 12)")
  within(prof.keep("Greater Heal", 5, 60), 1, 1e-9, "Greater Heal rank 5 at 60")
  within(prof.keep("Lesser Heal", 3, 30), 0.85, 1e-9, "Lesser Heal rank 3 at 30 (max level 15)")
  within(prof.keep("Renew", 9, 60), 1, 1e-9, "Renew rank 9 at 60 (max level 59)")
  -- with the rule off, D is the draft's 1970: the rule makes healing power worth less, not more
  local c = A.GetChar(prof)
  local D1 = select(1, prof.parts(c))
  local keep = prof.keep
  prof.keep = function() return 1 end
  local D0 = select(1, prof.parts(c))
  prof.keep = keep
  within(D0, 1970, 15, "D without the low-rank rule (draft §6.1)")
  ok(D1 > D0 * 1.05, string.format("Heal rank 4 at 55%% should raise D by over 5%%: %.0f vs %.0f", D1, D0))
  -- below 52 Heal rank 4 is untouched: same D with or without the rule
  c.level = 50
  local a = select(1, prof.parts(c))
  prof.keep = function() return 1 end
  local b = select(1, prof.parts(c))
  prof.keep = keep
  within(a, b, 1e-9, "level 50: the rule changes nothing")
end)

-- 5: level 30 solo: Holy Healer with Holy Binding (no Meditation, no Spiritual Guidance yet)
section("5 (level 30 solo weights)", function()
  local _, prof = setup(30, { ["Improved Renew"] = 3, ["Holy Specialization"] = 5, ["Divine Fury"] = 5, ["Holy Nova"] = 1,
    Inspiration = 3, ["Improved Healing"] = 3, ["Holy Binding"] = 1 }, 120, nil, 6)
  local w, _, c = weigh()
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.enc == "solo", "level 30 with no data should weigh for solo, got " .. tostring(x.enc))
  ok(x.shares["Greater Heal"] == nil and x.shares["Prayer of Mending"] == nil, "level 30: no Greater Heal or Prayer of Mending")
  ok(x.shares["Heal"] and x.shares["Flash Heal"] and x.shares["Renew"] and x.shares["Prayer of Healing"], "level 30: Heal, Flash Heal, Renew and Prayer of Healing")
  for _, k in ipairs({ "heal", "int", "spi", "mp5", "critp", "critr", "haster", "sta" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  -- healing power leads; Intellect (mana and crit) beats mp5 on short solo fights, which beats Spirit
  -- without Meditation or Spiritual Guidance
  ok(w.heal > w.int and w.int > w.mp5 and w.mp5 > w.spi and w.int > w.critr,
    string.format("level 30 order broken: heal %.3f int %.3f mp5 %.3f spi %.3f crit %.3f", w.heal, w.int, w.mp5, w.spi, w.critr))
  ok(w.heal > 1.5, "level 30: a point of healing power should be worth far more than at 60, got " .. tostring(w.heal))
end)

-- 6: mana priced from measured fights
local function measured(fights, downN, down, ctx)
  DB.contexts = ctx ~= "solo" or nil   -- with the split off, every fight is filed under "solo"
  DB.cal = { ["Tester-PvE"] = { holypriest = { [ctx or "raid"] = {
    time = 1800, fights = fights, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    down = down, downN = downN, src = {}, heal = { ["Greater Heal"] = { h = 1000 } },
  } } } }
  A.Invalidate()
end
section("6 (mp5 over one bar)", function()
  local _, prof = setup(60, REF)
  -- without the cost talents mana is manaW itself: 180 s raid -> exactly 36 x manaW
  setTalents({ ["Spiritual Guidance"] = 5, Meditation = 3 })
  A.HandleSlash("mana med")
  measured(10, 0, 0)            -- 180 s fights, no downtime
  local w, _, c = weigh()
  ok(c.cal, "setup: the measured raid data was not picked up")
  local _, _, x = prof.weights(c, c.manaUsed)
  ok(x.cost == 1 and x.horizon == 180, "setup: no cost talents and a 180 s horizon, got " .. tostring(x.cost) .. " / " .. tostring(x.horizon))
  ok(math.abs(r(w, "mp5") - 36 * c.manaUsed) < 1e-9,
    string.format("180 s raid: mp5 should be 36 x manaW = %.6f healing power, got %.6f", 36 * c.manaUsed, w.mp5 / w.heal))
  -- straight through prof.weights, as PROFILES.frost
  c.cal = { ctx = "raid", fightLen = 180, b = 1 }
  local wr = prof.weights(c, 0.017)
  ok(math.abs(wr.mp5 / wr.heal - 36 * 0.017) < 1e-9, "raid, measured 180 s: mp5 should be exactly 36 x manaW")
  -- Improved Healing and Litany of Light make each point of mana heal more: 36 x manaW / cost
  setTalents(REF)
  local wc, _, xc = prof.weights(A.GetChar(prof), 0.017)
  ok(xc.cost < 0.9 and math.abs(wc.mp5 / wc.heal - 36 * 0.017 / xc.cost) < 1e-9, "cost talents: mp5 should be 36 x manaW / cost")
  -- 25 s fights with 20 s downtime: a different horizon
  setTalents({ ["Spiritual Guidance"] = 5, Meditation = 3 })
  measured(72, 5, 100)
  local w2, _, c2 = weigh()
  ok(finite(w2.mp5) and math.abs(w2.mp5 / w2.heal - 36 * c2.manaUsed) > 1e-6, "25 s fights with downtime: mp5 should differ from 36 x manaW")
end)

-- 7: encounter defaults and switches, straight through prof.weights
section("7 (encounters)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof)
  c.cal = nil
  local wr, _, xr = prof.weights(c, 0.03)
  ok(xr.enc == "raid", "level 60 with no data should weigh for raid, got " .. tostring(xr.enc))
  -- contexts off: measured data is filed as solo and must not turn a 60 into a solo healer
  c.cal = { ctx = "solo", fightLen = 180, b = 1 }
  local _, _, xo = prof.weights(c, 0.03)
  ok(xo.enc == "raid", "contexts off, level 60: expected raid weights, got " .. tostring(xo.enc))
  DB.contexts = true
  c.cal = { ctx = "dungeon", b = 0 }
  local wd, _, xd = prof.weights(c, 0.03)
  ok(xd.enc == "dungeon" and xd.horizon == 160, "dungeon default: 3 pulls of 40 s with 20 s gaps = 160 s, got " .. tostring(xd.horizon))
  ok(wd.mp5 < wr.mp5 and wd.spi > wr.spi and math.abs(wd.int - wr.int) < 1e-9,
    "dungeon vs raid: mp5 lower, Spirit higher (regen between pulls), Intellect the same")
  -- measured dungeon pulls (draft §13.3): fight 55, gap 35 -> pulls 1 + 2 x 25/40 = 2.25, H = 167.5
  c.cal = { ctx = "dungeon", fightLen = 55, gap = 35, b = 1 }
  local wm, _, xm = prof.weights(c, 0.03)
  within(xm.horizon, 167.5, 1e-9, "measured dungeon horizon")
  within(r(wm, "mp5"), 1.18, 0.05, "measured dungeon mp5")
  -- half the data: fight and gap blend halfway (47.5 s, 27.5 s)
  c.cal = { ctx = "dungeon", fightLen = 55, gap = 35, b = 0.5 }
  local _, _, xh = prof.weights(c, 0.03)
  within(xh.fight, 47.5, 1e-9, "blended fight length")
  within(xh.gap, 27.5, 1e-9, "blended gap")
  -- long gaps: you drink every fight, one pull per bar
  c.cal = { ctx = "dungeon", fightLen = 55, gap = 90, b = 1 }
  local wg, _, xg = prof.weights(c, 0.03)
  ok(xg.pulls == 1 and wg.mp5 < wm.mp5, "90 s gaps: one pull per bar, mp5 below the 35 s-gap value")
  c.cal = { ctx = "solo", b = 0 }
  local ws, _, xs = prof.weights(c, 0.03)
  ok(xs.enc == "solo" and ws.mp5 < wd.mp5 and ws.int > ws.spi, "solo: shortest horizon, Intellect over Spirit")
  DB.contexts = nil
  local c30 = A.GetChar(prof); c30.level = 30; c30.cal = nil
  local _, _, x30 = prof.weights(c30, 0.03)
  ok(x30.enc == "solo", "below 60 with no data should weigh for solo, got " .. tostring(x30.enc))
end)

-- 8: talents on the path, and the measured spell mix
section("8 (talents and spell mix)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof)
  local w0, _, x0 = prof.weights(c, 0.03)
  local function without(name)
    local t = {}
    for k, v in pairs(REF) do if k ~= name then t[k] = v end end
    setTalents(t)
    local cc = A.GetChar(prof)
    return prof.weights(cc, 0.03)
  end
  local wsg, _, xsg = without("Spiritual Guidance")
  within(w0.spi - wsg.spi, 0.25 * 1000 / x0.D, 1e-9, "Spiritual Guidance 5/5 is 0.25 healing power per Spirit")
  local wi = without("Inspiration")
  ok(wi.critr < 0.75 * w0.critr, string.format("Inspiration is about a third of crit: %.3f vs %.3f", wi.critr, w0.critr))
  local wms = without("Mental Strength")
  within(w0.int / wms.int, 1.1, 1e-9, "Mental Strength 5/5: Intellect x 1.1")
  local wmed = without("Meditation")
  ok(wmed.spi < w0.spi and wmed.int == w0.int, "Meditation: Spirit worth more with it, Intellect untouched")
  local _, _, xp = without("Prayer of Mending")
  ok(xp.shares["Prayer of Mending"] == nil and x0.shares["Prayer of Mending"], "Prayer of Mending only with the talent")
  setTalents(REF)
  c = A.GetChar(prof)
  c.cal = { ctx = "raid", b = 1, healShare = { Renew = 1 } }
  local _, _, xr = prof.weights(c, 0.03)
  within(xr.D, 830 + 650, 1e-6, "all Renew: D = Renew's base + healing power")
  local D, own = prof.healParts(c)
  ok(D == xr.D and own >= 0 and own < D, "healParts returns D and the spells' own part")
end)

-- 9: items. A priest wears cloth and uses maces, staves, daggers and wands
local n = 600
local function gear(loc, sub, lines) n = n + 1; return item(n, loc, sub, lines) end
local function pct(link) local res, why = A.CompareItem(link, "holypriest"); ok(res, "CompareItem gave no result: " .. tostring(why)); return res.pct end
section("9 (items)", function()
  setup(60, REF)
  E[2] = gear("INVTYPE_NECK", "Miscellaneous", { "Neck" })
  A.Invalidate()
  local heal = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "+10 Spirit", "Equip: Increases healing done by up to 22." })
  local int = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "+15 Intellect", "+10 Stamina" })
  ok(pct(heal) > pct(int), string.format("+22 healing +10 Spirit should beat +15 Intellect +10 Stamina: %.3f vs %.3f", pct(heal), pct(int)))
  E[1] = gear("INVTYPE_HEAD", "Cloth", { "Head" })
  A.Invalidate()
  local cloth = gear("INVTYPE_HEAD", "Cloth", { "Head", "Equip: Increases healing done by up to 20." })
  ok(pct(cloth) > 0, "a priest scores cloth")
  E[16] = gear("INVTYPE_WEAPONMAINHAND", "One-Handed Maces", { "Mace" })
  A.Invalidate()
  local mace = gear("INVTYPE_WEAPONMAINHAND", "One-Handed Maces", { "Mace", "Equip: Increases healing done by up to 40." })
  ok(pct(mace) > 0, "a priest scores a one-handed mace")
  local plate = gear("INVTYPE_HEAD", "Plate", { "Head", "Equip: Increases healing done by up to 20." })
  local res, why = A.CompareItem(plate, "holypriest")
  -- no score, and since #183 the tooltip says why
  ok(res == nil and why == "your class can't wear Plate", "a priest can't wear plate (no score, a note), got: " .. tostring(res and res.pct) .. " / " .. tostring(why))
  local mail = gear("INVTYPE_HEAD", "Mail", { "Head", "Equip: Increases healing done by up to 20." })
  local resM, whyM = A.CompareItem(mail, "holypriest")
  ok(resM == nil and whyM == "your class can't wear Mail", "a priest can't wear mail (no score, a note): " .. tostring(whyM))
  local sword = gear("INVTYPE_WEAPONMAINHAND", "One-Handed Swords", { "Sword", "Equip: Increases healing done by up to 40." })
  local resS, whyS = A.CompareItem(sword, "holypriest")
  ok(resS == nil and whyS ~= nil and whyS:find("^your class can't use"), "a priest can't use swords (no score, a note): " .. tostring(whyS))
  E[18] = gear("INVTYPE_RANGEDRIGHT", "Wands", { "Wand" })
  A.Invalidate()
  local wand = gear("INVTYPE_RANGEDRIGHT", "Wands", { "Wand", "+10 Intellect" })
  ok(pct(wand) > 0, "a priest scores a wand")
end)

-- 10: a fresh level 10 priest; the Talents, Math and Character tabs build
section("10 (no talents, level 10; tabs)", function()
  local _, prof = setup(10, {}, 0)
  local errs0 = #A.Errs()
  local w, D, c = weigh()
  ok(D == 1000, "scale 1000")
  for k, v in pairs(w) do
    if type(v) == "number" then ok(finite(v) and v >= 0, "weight '" .. tostring(k) .. "' is not finite and >= 0: " .. tostring(v)) end
  end
  local _, _, x = prof.weights(c, 0.03)
  local names = 0
  for k in pairs(x.shares) do names = names + 1; ok(k == "Lesser Heal" or k == "Renew", "level 10 heals only with Lesser Heal and Renew, got " .. k) end
  ok(names == 2 and w.heal > 9, "level 10: Lesser Heal + Renew, a point of healing power near 1% (" .. tostring(w.heal) .. ")")
  setup(60, REF)
  local k60, p60 = A.ActiveProfile()
  local okT, eT = pcall(A.TabTalents, k60, p60)
  ok(okT, "Talents tab threw: " .. tostring(eT))
  local okM, eM = pcall(A.TabMath, k60, p60)
  ok(okM, "Math tab threw: " .. tostring(eM))
  -- the Character tab explains a priest's heals, not Healing Wave
  local c60 = A.GetChar(p60)
  local _, D60 = A.Weights(k60, p60, c60)
  local hc, ec = A.Caps(k60, p60)
  local okC, tab = pcall(A.TabCharacter, k60, p60, false, c60, D60, hc, ec)
  ok(okC and type(tab) == "string", "Character tab threw: " .. tostring(tab))
  ok(tab:find("Greater Heal", 1, true) and not tab:find("Healing Wave", 1, true), "Character tab should explain priest heals, not Healing Wave")
  ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
end)

DB.contexts = nil
if #failures > 0 then error("run98 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run98 ok")
