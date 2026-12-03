-- run102: Survival Hunter profile (#227). The draft's reference characters and checks
-- (docs/profile-drafts/survival.md §5, §9), with mana moved to the per-encounter bar:
--   1 automatic pick (most points in Survival), Beast Mastery and no talents untouched
--   2 manual pick and the list of choices
--   3 reference level 60 weave (MythicSim 0/20/31): within 10% of MythicSim's EP (Kings removed)
--     for crit, Intellect, haste, mp5, ranged AP, item AP and weapon damage; MythicSim's order
--   4 level 30 solo: sane, non-zero, ordered weights
--   5 caps and mana per encounter: raid 8% / 6.5%, a measured 180 s raid gives mp5 = 36 x manaW
--   6 the measured melee share replaces the model's
--   7 dual wield: hit past the cap keeps value for white swings; two-hander: it doesn't
--   8 layout comparison runs, pet share with and without Lone Wolf
--   9 a level 10 hunter with no talents and no weapons: finite weights; Talents, Math, Character tabs
local H = dofile("./harness.lua")
local UI = H.uiMock()
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Weapon", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc = loc; I[tostring(id)].sub = sub; return "|Hitem:" .. id .. ":0|h[" .. id .. "]|h" end
local A = __EC_ALL()
local DB = GearMeterDB
local failures = {}
local function section(name, fn)
  local s, e = pcall(fn)
  if not s then failures[#failures + 1] = name .. ": " .. tostring(e) end
end
local function ok(c, msg) if not c then error(msg, 0) end end
local function near(v, want, rel, what)
  ok(type(v) == "number" and math.abs(v - want) <= rel * want,
    string.format("%s: expected %.3f +- %d%%, got %s", what, want, rel * 100, tostring(v)))
end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

local CRIT = 33
GetCritChance = function() return CRIT end

-- MythicSim's 0/20/31 weave, rank by rank (survival.md §9)
local REF = {
  ["Lethal Attacks"] = 5, ["Improved Stings"] = 3, Efficiency = 1, ["Careful Aim"] = 5, ["Lone Wolf"] = 1,
  ["Trueshot Aura"] = 1, ["Mortal Shots"] = 4, ["Improved Tracking"] = 5, Deflection = 3, ["Savage Strikes"] = 2,
  ["Clever Traps"] = 2, Surefooted = 3, ["Predator's Edge"] = 5, ["Expose Prey"] = 2, ["Survivalist's Discipline"] = 2,
  ["Strider Kick"] = 1, ["Lightning Reflexes"] = 5, ["Lacerating Strikes"] = 1,
}
local BM = { ["Unleashed Fury"] = 5, Frenzy = 5, ["Bestial Wrath"] = 1, Ferocity = 5, ["Focused Fire"] = 2, ["Bestial Discipline"] = 2,
  ["Improved Aspect of the Monkey"] = 5, ["Endurance Training"] = 5, Intimidation = 1 }
local MM = { ["Lethal Attacks"] = 5, ["Careful Aim"] = 5, ["Mortal Shots"] = 5, ["Improved Stings"] = 3, Efficiency = 5, ["Trueshot Aura"] = 1,
  ["Lone Wolf"] = 1, Surefooted = 3 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local n = 900
local function weapon(loc, sub, dps) n = n + 1; return item(n, loc, sub, { "Weapon " .. n, "(" .. dps .. " damage per second)" }) end
local function ammo(dps) n = n + 1; return item(n, "INVTYPE_AMMO", "Bullet", { "Bullet", "Adds " .. dps .. " damage per second" }) end
local function ring(lines) n = n + 1; return item(n, "INVTYPE_FINGER", "Miscellaneous", lines) end
local function weaveGear()
  for k in pairs(E) do E[k] = nil end
  E[16] = weapon("INVTYPE_2HWEAPON", "Two-Handed Axes", 53.8)      -- Arcanite Reaper
  E[18] = weapon("INVTYPE_RANGEDRIGHT", "Guns", 49.8)
  E[0] = ammo(17.5)
end
local function setup(level, talents, ap, rap, crit)
  CRIT = crit or 33
  setTalents(talents)
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  DB.manaAuto = true; DB.manaCare = 0.03
  H.set("HUNTER", "NightElf", level, ap, 0, rap)
  A.HandleSlash("profile survival")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "survival" and prof, "setup: '/gm profile survival' did not give the survival profile (got " .. tostring(key) .. ")")
  return key, prof
end
local function weigh()
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  return w, D, c, key, prof
end
local function pct(link) local r, why = A.CompareItem(link, "survival"); ok(r, "CompareItem gave no result: " .. tostring(why)); return r.pct end
-- a pet: KnowsSpell("Call Pet") is false in the harness unless the spell API says otherwise
local function withPet(fn)
  local oldC, oldP = C_Spell, IsPlayerSpell
  C_Spell = setmetatable({ GetSpellInfo = function(name) return name == "Call Pet" and { spellID = 883 } or nil end }, { __index = oldC or {} })
  IsPlayerSpell = function() return true end
  local s, e = pcall(fn)
  C_Spell, IsPlayerSpell = oldC, oldP
  if not s then error(e, 0) end
end

-- 1: automatic choice
section("1 (automatic profile)", function()
  H.set("HUNTER", "NightElf", 60, 1300, 0, 2099)
  setTalents(REF); auto()
  local key, prof, manual = A.ActiveProfile()
  ok(key == "survival", "0/20/31: expected 'survival', got " .. tostring(key))
  ok(prof and prof.name == "Survival" and prof.class == "HUNTER" and prof.tree == 3, "survival profile fields wrong")
  ok(manual == false, "an automatic pick must not be reported as manual")
  setTalents({ ["Predator's Edge"] = 1 }); auto()
  ok(A.ActiveProfile() == "survival", "one Survival point: expected 'survival', got " .. tostring((A.ActiveProfile())))
  setTalents(BM); auto()
  ok(A.ActiveProfile() == "beastmastery", "most points in Beast Mastery: expected 'beastmastery', got " .. tostring((A.ActiveProfile())))
  setTalents(MM); auto()
  ok(A.ActiveProfile() == "beastmastery", "most points in Marksmanship (no profile): expected 'beastmastery', got " .. tostring((A.ActiveProfile())))
  setTalents({}); auto()
  ok(A.ActiveProfile() == "beastmastery", "no talent points: expected 'beastmastery', got " .. tostring((A.ActiveProfile())))
end)

-- 2: manual choice and the list of choices
section("2 (manual choice)", function()
  H.set("HUNTER", "NightElf", 60, 1300, 0, 2099)
  setTalents(BM); auto()
  UI.chat = {}
  A.HandleSlash("profile survival")
  local key, _, manual = A.ActiveProfile()
  ok(key == "survival" and manual == true, "/gm profile survival: got " .. tostring(key) .. ", manual " .. tostring(manual))
  local listed, bmListed = false, false
  for _, k in ipairs(A.ClassProfiles()) do
    if k == "survival" then listed = true end
    if k == "beastmastery" then bmListed = true end
  end
  ok(listed and bmListed, "Survival and Beast Mastery should both be among the hunter's selectable profiles")
  A.HandleSlash("profile auto")
  ok(A.ActiveProfile() == "beastmastery", "/gm profile auto with BM talents: expected beastmastery")
end)

-- 3: the reference weave (survival.md §5.1): Night Elf, melee AP 1300, RAP 2099, crit 33%,
-- Arcanite Reaper 53.8, gun 49.8 + 17.5 ammo, 7% hit (under the cap), raid boss, manaW 0.03.
-- MythicSim per point of Agility with Kings taken out of its Agility / Strength / Intellect.
section("3 (reference level 60 weave vs MythicSim)", function()
  local _, prof = setup(60, REF, 1300, 2099)
  weaveGear(); A.Invalidate()
  local c = A.GetChar(prof)
  ok(c.wdps == 53.8 and c.rdps == 49.8 and c.ammodps == 17.5 and not c.dualWield, "setup: weapons not read")
  c.hitNow = 7
  local w, D, x = prof.weights(c, 0.03)
  ok(x.enc == "raid" and x.T == 150, "level 60 with no data should weigh for a 150 s raid fight, got " .. tostring(x.enc) .. " " .. tostring(x.T))
  ok(x.model == nil, "the third return must not carry 'model' (Weights() would print the Enhancement note)")
  ok(math.abs(w.ap - 1) < 1e-12 and finite(D) and D > 0, "ap must be 1 and D positive")
  for k, v in pairs(w) do ok(finite(v) and v >= 0, "weight '" .. k .. "' not finite and >= 0: " .. tostring(v)) end
  local a = w.agi
  near(w.critr / a, 0.848, 0.10, "crit rating / Agility")
  near(w.int / a, 0.665, 0.10, "Intellect / Agility")
  near(w.haster / a, 0.454, 0.10, "haste rating / Agility")
  near(w.mp5 / a, 0.431, 0.10, "mp5 / Agility (per-encounter mana bar)")
  near(w.rap / a, 0.226, 0.10, "ranged AP / Agility")
  near(w.ap / a, 0.400, 0.10, "item Attack Power / Agility")
  near((w.wdps / 3.8 + w.rangeddps / 3.0) / a, 1.376, 0.10, "+1 damage on both weapons / Agility")
  -- the draft's stated gaps: expertise and Strength follow the melee share the two sims disagree on
  ok(w.expr / a >= 0.35 and w.expr / a <= 0.75, string.format("expertise rating / Agility %.3f outside [0.35, 0.75]", w.expr / a))
  ok(w.str / a >= 0.15 and w.str / a <= 0.25, string.format("Strength / Agility %.3f outside [0.15, 0.25]", w.str / a))
  ok(x.melee >= 0.25 and x.melee <= 0.40, string.format("melee share %.3f outside [0.25, 0.40]", x.melee))
  -- MythicSim's order: Agility > crit > Intellect > expertise > haste > mp5 > ranged AP > Strength
  local order = { { "Agility", a }, { "crit rating", w.critr }, { "Intellect", w.int }, { "expertise rating", w.expr },
    { "haste rating", w.haster }, { "mp5", w.mp5 }, { "ranged AP", w.rap }, { "Strength", w.str } }
  for i = 2, #order do
    ok(order[i - 1][2] > order[i][2], string.format("order: %s (%.3f) should beat %s (%.3f)",
      order[i - 1][1], order[i - 1][2] / a, order[i][1], order[i][2] / a))
  end
  ok(w.hitr > w.critr, "below the cap hit rating should beat crit rating")
end)

-- 4: level 30 solo, Predator's Edge 5, Strider Kick, Expose Prey 1, a pet (survival.md §5.3)
section("4 (level 30 solo weights)", function()
  withPet(function()
    local _, prof = setup(30, { ["Predator's Edge"] = 5, ["Strider Kick"] = 1, ["Expose Prey"] = 1, ["Lightning Reflexes"] = 5 }, 300, 450, 12)
    for k in pairs(E) do E[k] = nil end
    E[16] = weapon("INVTYPE_2HWEAPON", "Two-Handed Axes", 20)
    E[18] = weapon("INVTYPE_RANGED", "Bows", 18)
    A.Invalidate()
    local w, D, c = weigh()
    local _, _, x = prof.weights(c, c.manaUsed)
    ok(x.enc == "solo", "below 60 with no data should weigh for solo, got " .. tostring(x.enc))
    ok(x.pet > 0.2 and x.pet < 0.45, string.format("level 30 pet share %.3f outside (0.2, 0.45)", x.pet))
    for _, k in ipairs({ "agi", "str", "ap", "rap", "int", "spi", "mp5", "critr", "hitr", "expr", "haster", "wdps", "rangeddps" }) do
      ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
    end
    -- ranged and pet lead early: Agility first, ratings next, item AP over ranged AP over Strength
    ok(w.agi > w.hitr and w.agi > w.critr and math.min(w.hitr, w.critr) > w.ap and w.ap > w.rap and w.rap > w.str and w.critr > w.expr,
      string.format("level 30 order broken: agi %.3f hit %.3f crit %.3f ap %.3f rap %.3f str %.3f exp %.3f",
        w.agi, w.hitr, w.critr, w.ap, w.rap, w.str, w.expr))
  end)
end)

-- 5: caps and mana per encounter
local function measured(ctx, fights, downN, down)
  DB.contexts = ctx ~= "solo" or nil   -- with the split off, every fight is filed under "solo"
  DB.cal = { ["Tester-PvE"] = { survival = { [ctx] = {
    time = 1800, fights = fights, samples = 1, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
    down = down, downN = downN,
    src = { ["Auto Shot"] = { d = 600, school = "Physical", kind = "me" }, ["Raptor Strike"] = { d = 300, school = "Physical", kind = "me" } },
  } } } }
  A.Invalidate()
end
section("5 (caps and mana per encounter)", function()
  local _, prof = setup(60, REF, 1300, 2099)
  weaveGear()
  local hc, ec = A.Caps("survival", prof)
  ok(hc == 8 and ec == 6.5, "level 60 raid caps should be 8 / 6.5, got " .. tostring(hc) .. " / " .. tostring(ec))
  measured("raid", 10, 0, 0)                 -- 180 s fights
  local w, _, c = weigh()
  ok(c.cal, "setup: the measured raid data was not picked up")
  ok(math.abs(w.mp5 - 36 * c.manaUsed) < 1e-9, string.format("180 s raid fights: mp5 should be 36 x manaW = %.6f, got %s", 36 * c.manaUsed, tostring(w.mp5)))
  ok(A.Caps("survival", prof) == 8, "measured raid: hit cap 8")
  -- straight through prof.weights
  local c2 = A.GetChar(prof)
  c2.cal = { ctx = "raid", fightLen = 180, b = 1 }
  DB.contexts = true
  ok(math.abs(prof.weights(c2, 0.017).mp5 - 36 * 0.017) < 1e-9, "raid, measured 180 s: mp5 should be exactly 36 x manaW")
  c2.cal = { ctx = "solo", fightLen = 25, gap = 20, b = 1 }
  local ws, _, xs = prof.weights(c2, 0.03)
  ok(xs.enc == "solo" and xs.bars >= 1 and math.abs(ws.mp5 - 36 * 0.03) > 1e-6, "solo with downtime: mp5 should follow the bar, not 36 x manaW")
  c2.cal = { ctx = "dungeon", b = 1 }
  c2.hitNow = 5
  ok(prof.weights(c2, 0.03).hitp > 0, "dungeon at 5% hit: hit should have value")
  -- the cap follows the encounter
  measured("dungeon", 45, 0, 0)
  ok(A.Caps("survival", prof) == 6, "dungeon at 60: hit cap should be 6, got " .. tostring(A.Caps("survival", prof)))
  -- contexts off: data filed under solo keeps a level 60 raider on raid caps and weights
  measured("solo", 10, 0, 0)
  local w3, _, c3 = weigh()
  local _, _, x3 = prof.weights(c3, c3.manaUsed)
  ok(x3.enc == "raid" and A.Caps("survival", prof) == 8 and math.abs(w3.mp5 - 36 * c3.manaUsed) < 1e-9,
    "contexts off, level 60: expected raid weights and caps, got " .. tostring(x3.enc))
  DB.contexts = nil; DB.cal = {}
  setup(30, {}, 200, 300)
  local h30, e30 = A.Caps("survival", select(2, A.ActiveProfile()))
  ok(h30 == 5 and e30 == 5, "level 30 caps should be 5 / 5, got " .. tostring(h30) .. " / " .. tostring(e30))
end)

-- 6: the measured melee/ranged split replaces the model's
section("6 (measured melee share)", function()
  local _, prof = setup(60, REF, 1300, 2099)
  weaveGear(); A.Invalidate()
  local c = A.GetChar(prof)
  c.cal = nil
  local p0 = prof.parts(c, true)
  ok(math.abs(p0.mf - 0.36) < 1e-9, "model melee share of your own damage should be 0.36, got " .. tostring(p0.mf))
  local w0 = prof.weights(c, 0.03)
  c.cal = { b = 1, srcShare = { ["Auto Shot"] = 0.5, ["Raptor Strike"] = 0.1 } }
  ok(math.abs(prof.parts(c, true).mf - 1 / 6) < 0.01, "measured melee share should be 1/6, got " .. tostring(prof.parts(c, true).mf))
  ok(math.abs(prof.parts(c, false).mf - 0.36) < 1e-9, "parts(c, false) must ignore the measurement")
  local w1 = prof.weights(c, 0.03)
  ok(w1.str / w1.agi < w0.str / w0.agi, "less melee measured: Strength should be worth less")
end)

-- 7: dual wield soft hit cap vs the two-hander
section("7 (dual wield hit)", function()
  local _, prof = setup(60, REF, 1450, 1250, 28)
  E[16] = weapon("INVTYPE_WEAPON", "One-Handed Swords", 44.3)
  E[17] = weapon("INVTYPE_WEAPON", "Daggers", 46.9)
  E[18] = weapon("INVTYPE_RANGEDRIGHT", "Guns", 40); E[0] = ammo(17.5)
  n = n + 1; E[1] = item(n, "INVTYPE_HEAD", "Mail", { "x", "Equip: Improves your chance to hit by 7%." })
  A.Invalidate()
  local c = A.GetChar(prof)
  ok(c.dualWield and c.hitNow >= 8, "setup: dual wield at the hit cap, hitNow " .. tostring(c.hitNow))
  local soft = prof.softHit(c)
  ok(soft and soft.extra == 19 and soft.factor > 0.3 and soft.factor < 0.7, "dual wield soft hit: extra 19, factor in (0.3, 0.7), got " .. tostring(soft and soft.factor))
  local withHit = ring({ "Finger", "+10 Agility", "Equip: Improves your chance to hit by 1%." })
  local plain   = ring({ "Finger", "+10 Agility" })
  ok(pct(withHit) > pct(plain), "dual wielding past the cap, +1% hit should still score")
  E[17] = nil; E[16] = weapon("INVTYPE_2HWEAPON", "Two-Handed Axes", 53.8)
  A.Invalidate()
  local c2 = A.GetChar(prof)
  ok(prof.softHit(c2) == nil, "two-hander: no soft hit cap")
  ok(math.abs(pct(withHit) - pct(plain)) < 1e-9, "two-hander past the cap: +1% hit must be worth 0")
end)

-- 8: layout comparison and the pet
section("8 (layout and pet)", function()
  local _, prof = setup(60, REF, 1300, 2099)
  weaveGear(); A.Invalidate()
  local w, _, c = weigh()
  ok(w.ohdps > 0 and w.wdps > 0 and w.rangeddps > 0, "main hand, off hand and ranged DPS should all be priced")
  local oneH = weapon("INVTYPE_WEAPON", "One-Handed Axes", 45)
  local r, why = A.CompareItem(oneH, "survival")
  ok(r, "a one-hand axe should be compared, got " .. tostring(why))
  local gun = weapon("INVTYPE_RANGEDRIGHT", "Guns", 55)
  ok(pct(gun) > 0, "a better gun should be an upgrade")
  ok(prof.petShare(c) == 0, "Lone Wolf: no pet")
  withPet(function()
    local T2 = {}; for k, v in pairs(REF) do T2[k] = v end; T2["Lone Wolf"] = nil
    setTalents(T2)
    local c2 = A.GetChar(prof)
    local s = prof.petShare(c2)
    ok(s > 0.15 and s < 0.45, string.format("with a pet the share should be in (0.15, 0.45), got %.3f", s))
  end)
end)

-- 9: a fresh level 10 hunter, no talents, no weapons; the tabs build
section("9 (no talents, level 10; tabs)", function()
  setup(10, {}, 20, 30, 5)
  for k in pairs(E) do E[k] = nil end
  A.Invalidate()
  local errs0 = #A.Errs()
  local w, D, c, key, prof = weigh()
  ok(finite(D) and D > 0, "D is not a finite positive number: " .. tostring(D))
  for k, v in pairs(w) do
    if type(v) == "number" then ok(finite(v) and v >= 0, "weight '" .. tostring(k) .. "' is not finite and >= 0: " .. tostring(v)) end
  end
  setup(60, REF, 1300, 2099)
  weaveGear(); A.Invalidate()
  local k60, p60 = A.ActiveProfile()
  local okT, eT = pcall(A.TabTalents, k60, p60)
  ok(okT and type(eT) == "string" and eT:find("Predator's Edge", 1, true), "Talents tab threw or lacks Survival talents: " .. tostring(eT))
  local okM, eM = pcall(A.TabMath, k60, p60)
  ok(okM, "Math tab threw: " .. tostring(eM))
  local c60 = A.GetChar(p60)
  local w60, D60 = A.Weights(k60, p60, c60)
  local hc, ec = A.Caps(k60, p60)
  local okC, tab = pcall(A.TabCharacter, k60, p60, false, c60, D60, hc, ec)
  ok(okC and type(tab) == "string" and tab:find("Melee:", 1, true) and tab:find("Your shots:", 1, true),
    "Character tab should show the shots/melee split: " .. tostring(tab))
  ok(tab:find("Ranged AP=", 1, true), "Character tab chips should show ranged AP")
  ok(A.Why("agi", p60, c60):find("2 ranged AP", 1, true), "Agility reason should say it gives 2 ranged AP: " .. A.Why("agi", p60, c60))
  local da = A.Describe("agi", { agi = 10 }, {}, c60, p60)
  local di = A.Describe("int", { int = 10 }, {}, c60, p60)
  ok(da:find("+20 ranged AP", 1, true) and di:find("melee and ranged AP", 1, true),
    "breakdown should give Agility's ranged AP and Careful Aim's both APs: " .. da .. " / " .. di)
  ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
end)

DB.contexts = nil
if #failures > 0 then error("run102 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run102 ok")
