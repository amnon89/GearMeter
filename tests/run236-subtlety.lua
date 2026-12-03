-- run236: Subtlety Rogue profile (#236). Research and tolerances: docs/profile-drafts/subtlety.md.
--   1 automatic pick: most points in Subtlety -> subtlety; Combat stays combat; no talents -> combat
--   2 reference level 60 raid rogue (12/8/31 "Subtlety Hemo"): WoWSims' Forever weights within 20%
--   3 encounter defaults and switches (raid at 60, solo below; measured context and fight length)
--   4 level 30 solo: sane, non-zero, ordered weights
--   5 other layouts: no dagger, no Hemorrhage, one weapon, level 1
--   6 Talents, Math, Weights and Character tabs open; Strength reads as 1 AP; set-name hint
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
local function between(v, lo, hi, what)
  ok(type(v) == "number" and v >= lo and v <= hi, string.format("%s: expected %.3f..%.3f, got %s", what, lo, hi, tostring(v)))
end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

local CRIT, SPEED_MH, SPEED_OH = 28, 1.7, 1.3
GetCritChance = function() return CRIT end
UnitAttackSpeed = function() return SPEED_MH, SPEED_OH end

-- WoWSims' "Subtlety Hemo" preset, 12/8/31 (wowforeverbislist.com, S1 in subtlety.md)
local REF = {
  Malice = 5, Ruthlessness = 3, ["Improved Slice and Dice"] = 3, ["Blood Splatter"] = 1,
  ["Coup de Grace"] = 3, ["Efficient Strikes"] = 2, Precision = 3,
  Opportunity = 5, ["Dirty Deeds"] = 2, Camouflage = 3, ["Improved Ambush"] = 3, Initiative = 3, Premeditation = 1,
  ["Serrated Blades"] = 3, Elusiveness = 2, ["Ghostly Strike"] = 1, Preparation = 1, Hemorrhage = 1,
  ["Boot Knife"] = 5, ["Death Mark"] = 1,
}
-- a Combat build: stays combat
local COMBAT = { Malice = 5, Ruthlessness = 3, Lethality = 2, ["Improved Slice and Dice"] = 3,
  Precision = 3, ["Weapon Expertise"] = 2, ["Dual Wield Specialization"] = 2, Aggression = 3, ["Lightning Reflexes"] = 5,
  ["Blade Flurry"] = 1, ["Adrenaline Rush"] = 1, ["Hack and Slash"] = 5, ["Flash of Steel"] = 5 }
-- level 30 leveling: 21 points in Subtlety (Hemorrhage, no Boot Knife or Death Mark yet)
local LVL30 = { Opportunity = 5, ["Dirty Deeds"] = 2, ["Improved Ambush"] = 3, Initiative = 3, Premeditation = 1,
  ["Serrated Blades"] = 3, Elusiveness = 2, ["Ghostly Strike"] = 1, Hemorrhage = 1 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local n = 2360
local function gear(loc, sub, lines) n = n + 1; return item(n, loc, sub, lines) end
local function wear(hitPct, mh, oh, mhSub)
  for k in pairs(E) do E[k] = nil end
  if hitPct and hitPct > 0 then E[1] = gear("INVTYPE_HEAD", "Leather", { "Head", "Equip: Improves your chance to hit by " .. hitPct .. "%." }) end
  if mh then
    local sub = mhSub or "Daggers"
    E[16] = gear("INVTYPE_WEAPONMAINHAND", sub, { sub, "(" .. mh .. " damage per second)" })
  end
  if oh then E[17] = gear("INVTYPE_WEAPON", "Daggers", { "Dagger", "(" .. oh .. " damage per second)" }) end
  A.Invalidate()
end
-- subtlety.md §4 R: Human 60, AP 1400 (raid-buffed pre-raid), main hand 45.6 DPS 1.7 s dagger
-- (Felstriker), off hand 40.8 DPS 1.3 s dagger, 3% hit from gear + 3% Precision, 28% crit
local function setup(level, talents, ap, opts)
  opts = opts or {}
  CRIT, SPEED_MH, SPEED_OH = opts.crit or 28, opts.smh or 1.7, opts.soh or 1.3
  setTalents(talents)
  wear(opts.hit == nil and 3 or opts.hit, opts.mh == nil and 45.6 or opts.mh, opts.oh == nil and 40.8 or (opts.oh or nil), opts.mhSub)
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  H.set("ROGUE", opts.race or "Human", level, ap or 1400, 0)
  A.HandleSlash("profile subtlety")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "subtlety" and prof, "setup: '/gm profile subtlety' did not give the profile (got " .. tostring(key) .. ")")
  return key, prof
end
local function weigh()
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  return w, D, c, key, prof
end
local function pct(link)
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  local hc, ec = A.Caps(key, prof)
  local v = A.ItemValue(A.ParseItem(link), {}, c, w, prof, 2, hc, ec)
  return v / D * 100, v
end

if os.getenv("GM_PROBE") then
  setup(60, REF)
  local w, D, c, _, prof = weigh()
  local _, _, x = prof.weights(c, 0)
  local hasteP = w.haster * (w.hitp / w.hitr)
  print(string.format("D %.0f crit %.2f hit %.2f exp %.2f haste %.2f agi %.3f mh %.2f oh %.2f soft %.2f",
    D, w.critp, w.hitp, w.expp, hasteP, w.agi, w.wdps, w.ohdps, x.soft and x.soft.factor or -1))
  local p = x.parts
  for _, k in ipairs({ "white", "builder", "gs", "evis", "shank", "rupt", "gar", "dm", "ip", "dp", "builders", "ruptures", "marks", "evisc", "hemoUp" }) do
    io.write(string.format("%s=%.3f ", k, p[k]))
  end
  print(" dmg " .. x.dmg)
end

-- 1: automatic choice
section("1 (automatic profile)", function()
  H.set("ROGUE", "Human", 60, 1400, 0)
  wear(3, 45.6, 40.8)
  setTalents(REF); auto()
  local pts = A.TreePoints("ROGUE")
  ok(pts[1] == 12 and pts[2] == 8 and pts[3] == 31, string.format("12/8/31 read as %s/%s/%s", pts[1], pts[2], pts[3]))
  local key, prof, manual = A.ActiveProfile()
  ok(key == "subtlety" and manual == false, "12/8/31: expected an automatic 'subtlety', got " .. tostring(key))
  ok(prof.name == "Subtlety Rogue" and prof.class == "ROGUE" and prof.tree == 3 and prof.unit == "Attack Power",
    "subtlety profile fields wrong")
  setTalents(COMBAT); auto()
  ok(A.ActiveProfile() == "combat", "a Combat build: expected 'combat', got " .. tostring((A.ActiveProfile())))
  H.set("ROGUE", "Human", 8, 60, 0)
  setTalents({}); auto()
  ok(A.ActiveProfile() == "combat", "no talent points: expected 'combat', got " .. tostring((A.ActiveProfile())))
  local listed = {}
  for _, k in ipairs(A.ClassProfiles()) do listed[k] = true end
  ok(listed.subtlety and listed.combat, "a rogue's selectable profiles should include subtlety and combat")
  UI.chat = {}
  A.HandleSlash("profile subtlety")
  local k2, _, m2 = A.ActiveProfile()
  ok(k2 == "subtlety" and m2 == true and UI.chatText():find("Subtlety Rogue", 1, true), "/gm profile subtlety: got " .. tostring(k2))
  A.HandleSlash("profile auto")
end)

-- 2: the reference raid rogue. WoWSims (S1, per 1 Attack Power): expertise 24.2, hit 21.2, crit
-- 22.82, haste 14.3 per 1%; Agility 1.93, Strength 1.1 (Blessing of Kings: the model has 1).
-- Tolerance (subtlety.md §6): 20% on crit, hit, expertise and Agility; WoWSims' order
-- expertise > hit > Agility > crit > haste (per point: Agility > crit rating > haste rating).
section("2 (reference level 60 raid rogue)", function()
  local _, prof = setup(60, REF)
  local w, D, c = weigh()
  ok(math.abs(c.hitNow - 6) < 1e-9 and c.dualWield and c.wdps == 45.6 and c.ohdps == 40.8 and c.crit == 28,
    "setup: sheet read wrong (hit " .. tostring(c.hitNow) .. ", crit " .. tostring(c.crit) .. ")")
  local _, _, x = prof.weights(c, 0)
  ok(x.enc == "raid" and x.T == 180 and x.hemo and x.dagger, "level 60 with no data: raid over 180 s, Hemorrhage with a dagger")
  for k, v in pairs(w) do ok(finite(v), "weight '" .. k .. "' not finite: " .. tostring(v)) end
  for _, k in ipairs({ "str", "ap", "agi", "wdps", "ohdps", "critp", "critr", "hitp", "hitr", "expp", "expr", "haster", "sta", "armor" }) do
    ok(finite(w[k]) and w[k] > 0, "weight '" .. k .. "' should be positive, got " .. tostring(w[k]))
  end
  ok(w.int == 0 and w.mp5 == 0 and w.sp == 0, "Energy, not mana: Intellect, mp5 and spell power are worth 0")
  ok(w.ap == 1 and w.str == 1, "1 Strength = 1 Attack Power for a rogue")
  local hasteP = w.haster * (w.hitp / w.hitr)
  between(w.critp, 22.82 * 0.8, 22.82 * 1.2, "crit per 1% vs WoWSims 22.82")
  between(w.hitp, 21.2 * 0.8, 21.2 * 1.2, "hit per 1% vs WoWSims 21.2")
  between(w.expp, 24.2 * 0.8, 24.2 * 1.2, "expertise per 1% vs WoWSims 24.2")
  -- haste: known gap (subtlety.md §6): haste speeds Energy in the model (as Assassination), +30%
  between(hasteP, 14.3 * 0.9, 14.3 * 1.4, "haste per 1% vs WoWSims 14.3 (known gap: Energy)")
  between(w.agi, 1.93 * 0.8, 1.93 * 1.2, "Agility vs WoWSims 1.93")
  ok(w.expp > w.hitp and w.hitp > w.critp and w.critp > hasteP, string.format("order: exp %.2f hit %.2f crit %.2f haste %.2f", w.expp, w.hitp, w.critp, hasteP))
  ok(w.agi > w.str and w.agi > w.critr, "per point: Agility above Strength and crit rating")
  ok(w.wdps > w.ohdps, "main-hand DPS above off-hand DPS (Hemorrhage and Ghostly Strike use the main hand)")
  between(D, 2000, 3200, "D (subtlety.md: about 2500)")
  -- the rotation: every part present, Rupture kept up, Hemorrhage's debuff up; combo points run
  -- short of Death Mark's 10 sec cooldown, so nothing is left for Eviscerate
  local p = x.parts
  ok(p.builder > 0 and p.rupt > 0 and p.gar > 0 and p.dm > 0 and p.gs > 0 and p.shank > 0 and p.ip > 0 and p.dp > 0,
    "every part of the rotation does damage")
  ok(math.abs(p.ruptures - 1 / 16) < 1e-9 and p.marks > 0 and p.marks < 0.1 and p.evisc == 0 and p.hemoUp == 1,
    "Rupture kept up, Death Mark with the combo points left, Hemorrhage debuff up")
  -- 10 points = 1% of your score
  local crit1 = gear("INVTYPE_NECK", "Miscellaneous", { "Neck", "Equip: Improves your chance to get a critical strike by 1%." })
  local p1 = pct(crit1)
  between(p1, w.critp / D * 100 * 0.999, w.critp / D * 100 * 1.001, "+1% crit = critp / D of your score")
  local soft = prof.softHit(c)
  ok(soft and soft.extra == 19 and soft.factor > 0 and soft.factor < 0.6, "dual wield: hit past the cap keeps a reduced value")
end)

-- 3: encounter defaults and switches
section("3 (encounters)", function()
  local _, prof = setup(60, REF)
  local c = A.GetChar(prof)
  c.cal = nil
  local wr, _, xr = prof.weights(c, 0)
  ok(xr.enc == "raid", "level 60 with no data: raid, got " .. tostring(xr.enc))
  local cap = prof.defaultCaps(60)
  ok(cap.hit == 8 and cap.exp == 6.5, "raid caps at 60: 8% hit, 6.5% expertise")
  c.cal = { ctx = "solo", b = 1 }
  local _, _, xo = prof.weights(c, 0)
  ok(xo.enc == "raid", "contexts off, level 60: raid weights, got " .. tostring(xo.enc))
  DB.contexts = true
  c.cal = { ctx = "dungeon", b = 0 }
  local wd, _, xd = prof.weights(c, 0)
  ok(xd.enc == "dungeon" and xd.T == 40 and xd.miss == 6 and xd.dodge == 6, "dungeon: 40 s pulls of level 62 mobs")
  ok(wd.hitp > 0 and wr.hitp > 0 and prof.defaultCaps(60).hit == 8, "dungeon and raid both price hit")
  c.cal = { ctx = "solo", fightLen = 45, gap = 10, b = 0.5 }
  local _, _, xh = prof.weights(c, 0)
  ok(xh.enc == "solo" and math.abs(xh.T - 35) < 1e-9, "blended solo fight 25 -> 45 at b 0.5 = 35 s, got " .. tostring(xh.T))
  c.cal = { ctx = "solo", b = 0 }
  local _, _, xs = prof.weights(c, 0)
  ok(xs.miss == 5 and xs.dodge == 5 and xs.T == 25, "solo at 60: 5% / 5%, 25 s")
  -- the last Rupture of a fight runs past it: a 25 sec fight keeps 1 - 8/25 of it
  local i = prof.input(c)
  i.T = 25
  local _, _, ps = prof.model(i)
  i.T = 1e6
  local _, _, pl = prof.model(i)
  between(ps.rupt / pl.rupt, (1 - 8 / 25) * 0.98, (1 - 8 / 25) * 1.02, "Rupture kept in a 25 s fight")
  local cl = A.GetChar(prof); cl.level = 50; cl.cal = { ctx = "raid", b = 0 }
  local _, _, xl = prof.weights(cl, 0)
  ok(xl.miss == 6 and xl.T == 40, "level 50 raid: dungeon table and 40 s pulls")
  DB.contexts = nil
  local cap30 = prof.defaultCaps(30)
  ok(cap30.hit == 5 and cap30.exp == 5, "solo caps below 60: 5% / 5%")
end)

-- 4: level 30 solo (21 points in Subtlety, 450 AP, daggers 20 / 18 DPS, 12% crit, no hit)
section("4 (level 30 solo weights)", function()
  local _, prof = setup(30, LVL30, 450, { crit = 12, hit = 0, mh = 20, oh = 18 })
  local w, D, c = weigh()
  local _, _, x = prof.weights(c, 0)
  ok(x.enc == "solo" and x.miss == 5, "level 30 with no data: solo, got " .. tostring(x.enc))
  ok(finite(D) and D > 450, "level 30: D finite and above Attack Power, got " .. tostring(D))
  for _, k in ipairs({ "str", "ap", "agi", "wdps", "ohdps", "critp", "critr", "hitp", "hitr", "expp", "expr", "haster" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30 weight '" .. k .. "' should be positive and finite, got " .. tostring(w[k]))
  end
  ok(x.parts.dm == 0 and x.parts.builder > 0 and x.parts.rupt > 0, "level 30: Hemorrhage and Rupture, no Death Mark yet")
  ok(w.hitp > w.critp * 0.5 and w.critp > w.agi and w.wdps > w.ohdps and w.wdps > w.agi and w.agi > w.str,
    string.format("level 30 order: hit %.2f crit %.2f mh %.2f oh %.2f agi %.2f str %.2f", w.hitp, w.critp, w.wdps, w.ohdps, w.agi, w.str))
end)

-- 5: other layouts
section("5 (layouts)", function()
  local _, p0 = setup(60, REF)
  local w0, _, c0 = weigh()
  local _, _, x0 = p0.weights(c0, 0)
  -- a sword in the main hand: Hemorrhage at 100%, Ghostly Strike at 125%
  local _, ps = setup(60, REF, 1400, { mhSub = "One-Handed Swords", smh = 2.6 })
  local _, _, cs = weigh()
  local _, _, xs = ps.weights(cs, 0)
  ok(not xs.dagger and xs.parts.builder < x0.parts.builder, "no dagger: Hemorrhage weaker")
  -- no Hemorrhage: Sinister Strike builds, Rupture without the debuff
  local noH = {}
  for k, r in pairs(REF) do noH[k] = r end
  noH.Hemorrhage, noH["Death Mark"], noH["Boot Knife"] = nil, nil, nil
  local _, pn = setup(60, noH)
  local _, _, cn = weigh()
  local _, _, xn = pn.weights(cn, 0)
  ok(not xn.hemo and xn.parts.builder > 0 and xn.parts.hemoUp == 0 and xn.parts.dm == 0, "no Hemorrhage: Sinister Strike, no debuff, no Death Mark")
  -- one weapon: no Shank, no off-hand swings, no soft band
  local _, p1 = setup(60, REF, 1400, { oh = false })
  local w1, _, c1 = weigh()
  local _, _, x1 = p1.weights(c1, 0)
  ok(not c1.dualWield and x1.parts.shank == 0 and p1.softHit(c1) == nil and w1.ohdps > 0, "one weapon: no Shank or soft band; off-hand DPS still priced")
  -- an off hand adds white swings, Shank and Deadly Poison, not Hemorrhage: well under half the main hand's value
  ok(w1.ohdps < w1.wdps * 0.45, string.format("one weapon: off-hand DPS %.2f should be under 0.45 x main hand %.2f", w1.ohdps, w1.wdps))
  -- level 1, nothing: still returns
  setup(1, {}, 0, { crit = 0, hit = 0, mh = 0, oh = false })
  local wl, Dl = weigh()
  ok(finite(Dl) and Dl >= 50, "level 1: D >= 50, got " .. tostring(Dl))
  for k, v in pairs(wl) do ok(finite(v) and v >= 0, "level 1 weight '" .. k .. "' not finite and >= 0: " .. tostring(v)) end
  ok(w0.critp > 0, "reference still positive")
end)

-- 6: tabs, Strength wording, set-name hint
section("6 (tabs, set names)", function()
  setup(60, REF)
  local errs0 = #A.Errs()
  local k60, p60 = A.ActiveProfile()
  local okT, eT = pcall(A.TabTalents, k60, p60)
  ok(okT, "Talents tab threw: " .. tostring(eT))
  local okM, eM = pcall(A.TabMath, k60, p60)
  ok(okM, "Math tab threw: " .. tostring(eM))
  local w, D, c = weigh()
  local hc, ec = A.Caps(k60, p60)
  local okW, eW = pcall(A.TabWeights, k60, p60, c, w, hc, ec)
  ok(okW, "Weights tab threw: " .. tostring(eW))
  local okC, eC = pcall(A.TabCharacter, k60, p60, false, c, D, hc, ec)
  ok(okC, "Character tab threw: " .. tostring(eC))
  ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
  ok(tostring(eC):find("Hemorrhage", 1, true) and tostring(eC):find("Rupture", 1, true) and tostring(eC):find("Death Mark", 1, true),
    "where your damage comes from, by ability")
  ok(tostring(eM):find("10 points = 1% of your score", 1, true) and tostring(eM):find("Your score =", 1, true), "Math tab notes: score wording")
  ok(not tostring(eM):find("% damage", 1, true), "Math tab: score wording, not % damage")
  local s = A.Describe("str", { str = 10 }, {}, c, p60)
  ok(s and s:find("+10 AP", 1, true), "Strength reads as 1 AP for a rogue, got " .. tostring(s))
  C_EquipmentSet = {
    GetEquipmentSetIDs = function() return { 1, 2 } end,
    GetEquipmentSetInfo = function(id) return id == 1 and "Rogue Combat" or "Rogue Hemo", 0, id end,
    GetItemLocations = function() return {} end, GetItemIDs = function() return {} end,
  }
  local e = A.Sets.For("subtlety")
  ok(e and e.name == "Rogue Hemo", "subtlety set hint: expected 'Rogue Hemo', got " .. tostring(e and e.name))
  C_EquipmentSet = nil
end)

DB.contexts = nil
GetCritChance, UnitAttackSpeed = nil, nil
if #failures > 0 then error("run236 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run236 ok")
