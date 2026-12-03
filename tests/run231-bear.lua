-- run231: Feral Bear tank profile (#231). Numbers: docs/profile-drafts/bear.md.
--   1 automatic pick: a Feral druid in Bear / Dire Bear Form -> bear; caster form keeps the last
--     form seen (saved per character); Cat Form -> feral; the form event flips it
--   2 manual pick
--   3 reference level 60 raid character: threat weights per Attack Power against Method's EP
--     (Strength, weapon DPS, hit, expertise within 15%; crit, haste within 30%)
--   4 combined order: Stamina > Strength > Agility > Attack Power per point, expertise > hit >
--     crit > haste per 1%; item armor per point vs Stamina within 40% of Method's
--   5 encounters and caps: raid 8 / 6.5 / 440, dungeon 6 / 5.5 / 440, solo below 60 5 / 5 / 0;
--     Swipe only on packs; a short measured fight lowers Lacerate's share
--   6 armor: x4.6 from items in Dire Bear Form, x2.8 Bear Form, the sheet's armor scaled out of form
--   7 level 30 solo: sane, non-zero, ordered weights
--   8 every path finite; tabs open
local H = dofile("./harness.lua")
local UI = H.uiMock()
local T = H.talents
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

-- the form, as the game reports it: 8 Dire Bear, 5 Bear, 1 Cat, nil caster
local FORM = 8
GetShapeshiftFormID = function() return FORM end
-- the bar index: 0 caster (GetShapeshiftFormID gives nil there), a secret one stays secret
GetShapeshiftForm = function() if FORM == "secret" then return FORM end return FORM == nil and 0 or 1 end
GetShapeshiftFormInfo = function() return "icon", true, true, 0 end

-- 41/0/10 tank build (RankedBoost Forever, 28 Nov 2026), plus Thick Hide 3
local REF = { ["Primal Bite"] = 1, Lacerate = 1, ["Feral Charge"] = 1, ["Natural Reaction"] = 5, ["Rend and Tear"] = 5,
  ["Natural Instinct"] = 2, ["Blood Frenzy"] = 2, ["Savage Fury"] = 2, ["Feral Instinct"] = 3, ["Sharpened Claws"] = 2,
  ["Thick Hide"] = 3, ["Predatory Strikes"] = 3, Ferocity = 5, Furor = 5, ["Shredding Attacks"] = 3,
  ["Heart of the Wild"] = 5, Naturalist = 5 }
local L30 = { Ferocity = 5, ["Thick Hide"] = 3, ["Feral Swiftness"] = 2, ["Savage Fury"] = 2, ["Sharpened Claws"] = 2, Lacerate = 1 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end

-- the reference sheet (Dire Bear Form, raid buffed): AP 1800, weapon 45 DPS, crit 20%, hit 5%,
-- dodge 15%, 8500 health, 12000 armor
local function refChar(prof, level)
  local c = A.GetChar(prof)
  c.wdps, c.crit, c.hitNow, c.expNow, c.dodge, c.parry, c.hp, c.armor = 45, 20, 5, 0, 15, 0, 8500, 12000
  if level and level < 60 then
    c.wdps, c.crit, c.hitNow, c.dodge, c.hp, c.armor = 18, 10, 0, 8, 1800, 3500
  end
  return c
end
local function setup(level, talents, ap)
  setTalents(talents)
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil; DB.tankSurvival = nil
  H.set("DRUID", "Tauren", level, ap or 1800, 0)
  A.HandleSlash("profile bear")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "bear" and prof, "setup: '/gm profile bear' did not give the profile (got " .. tostring(key) .. ")")
  return key, prof
end

-- 1: automatic choice
section("1 (automatic profile)", function()
  H.set("DRUID", "Tauren", 60, 1800, 0)
  DB.bearForm = nil
  setTalents(REF)
  FORM = 1; auto()
  ok(A.ActiveProfile() == "feral", "Feral in Cat Form: expected 'feral', got " .. tostring((A.ActiveProfile())))
  FORM = 8
  local key, prof, manual = A.ActiveProfile()
  ok(key == "bear", "Feral in Dire Bear Form: expected 'bear', got " .. tostring(key))
  ok(prof.name == "Feral Bear tank" and prof.class == "DRUID" and prof.tree == 2 and prof.tank and prof.mix == 45,
    "bear profile fields wrong")
  ok(manual == false, "an automatic pick must not be reported as manual")
  -- caster form (in town): the last form seen stands, and survives a reload (saved)
  FORM = nil
  ok(A.ActiveProfile() == "bear", "caster form after Bear: expected 'bear', got " .. tostring((A.ActiveProfile())))
  ok(DB.bearForm and DB.bearForm["Tester-PvE"] == true, "the bear form seen should be saved per character")
  -- Cat Form flips back; the form event fires the same check
  FORM = 1; H.fire("UPDATE_SHAPESHIFT_FORM")
  ok(not DB.bearForm["Tester-PvE"], "Cat Form event: the saved bear form should clear")
  ok(A.ActiveProfile() == "feral", "Cat Form: expected 'feral', got " .. tostring((A.ActiveProfile())))
  FORM = 5; H.fire("UPDATE_SHAPESHIFT_FORM")
  ok(DB.bearForm["Tester-PvE"] == true, "Bear Form event: the bear form should be saved")
  ok(A.ActiveProfile() == "bear", "Bear Form (below 40): expected 'bear', got " .. tostring((A.ActiveProfile())))
  -- no talents yet: a druid levels as Balance (#230); only a Feral druid's Bear Form means tanking
  setTalents({}); FORM = 8
  ok(A.ActiveProfile() == "balance", "no talents, Bear Form: expected 'balance', got " .. tostring((A.ActiveProfile())))
  -- Balance and Restoration stay themselves in Bear Form
  setTalents({ ["Moonkin Form"] = 1, ["Nature's Grace"] = 1, Moonglow = 3, ["Improved Wrath"] = 5 })
  ok(A.ActiveProfile() == "balance", "Balance in Bear Form: expected 'balance', got " .. tostring((A.ActiveProfile())))
  setTalents({ Swiftmend = 1, ["Improved Rejuvenation"] = 3, ["Gift of Nature"] = 5 })
  ok(A.ActiveProfile() == "bear", "under 31 Restoration, no healing gear, Bear Form: expected 'bear' (#232 makes it Feral), got " .. tostring((A.ActiveProfile())))
  local R31 = { Swiftmend = 1, ["Improved Rejuvenation"] = 3, ["Gift of Nature"] = 5, ["Nature's Focus"] = 5, ["Heart of the Wild"] = 5,
    Naturalist = 5, Subtlety = 5, ["Tranquil Spirit"] = 2 }
  setTalents(R31)
  ok(A.ActiveProfile() == "restodruid", "31 Restoration in Bear Form: expected 'restodruid', got " .. tostring((A.ActiveProfile())))
  -- other classes don't look at the form
  H.set("WARRIOR", "Human", 60, 1800, 0)
  FORM = 8; DB.bearForm = nil
  ok(A.ActiveProfile() ~= "bear", "a warrior is never a bear")
  ok(DB.bearForm == nil or next(DB.bearForm) == nil, "a warrior's forms are not saved")
  FORM = 8
end)

-- 2: manual choice
section("2 (manual choice)", function()
  H.set("DRUID", "Tauren", 60, 1800, 0)
  setTalents(REF); FORM = 1; auto()
  A.HandleSlash("profile bear"); A.Invalidate()
  local key, _, manual = A.ActiveProfile()
  ok(key == "bear" and manual == true, "'/gm profile bear' in Cat Form: expected manual 'bear', got " .. tostring(key))
  auto(); FORM = 8
end)

-- 3: Method's Forever bear EP (1 Dec 2026), per Attack Power: Strength 0.42 / 0.19 = 2.2,
-- weapon DPS 2.68 / 0.19 = 14.1, hit 7.66 / 0.19 = 40.3, expertise 14.91 / 0.19 = 78.5,
-- crit 4.58 / 0.19 = 24.1, haste 2.83 / 0.19 = 14.9 (per 1%)
section("3 (threat weights vs Method)", function()
  local _, prof = setup(60, REF)
  local c = refChar(prof)
  local w, U, x = prof.threat(c)
  ok(x.enc.ctx == "raid", "level 60 default should be raid, got " .. tostring(x.enc.ctx))
  local ap = w.ap
  rel(w.str / ap, 2.2, 0.15, "Strength per AP")
  rel(w.wdps / ap, 14.1, 0.15, "weapon DPS per AP")
  rel(w.hitp / ap, 40.3, 0.15, "1% hit per AP")
  rel(w.expp / ap, 78.5, 0.15, "1% expertise per AP")
  rel(w.critp / ap, 24.1, 0.30, "1% crit per AP")
  rel(w.haster * 10 / ap, 14.9, 0.30, "1% haste per AP")
  within(w.int + w.spi + w.mp5 + w.sp, 0, 1e-12, "no mana or spell stats")
  -- the raid rotation: no Swipe, every other source there
  local p = x.parts
  ok((p.swipe or 0) == 0, "raid: no Swipe")
  ok(p.white > 0 and p.maul > 0 and p.bite > 0 and p.lace > 0 and p.flat > 0, "raid: every single-target source should be there")
  -- without Primal Bite and Lacerate those parts are gone
  setTalents({ Ferocity = 5 })
  local _, _, x2 = prof.threat(c)
  ok(not x2.parts.bite and not x2.parts.lace, "untalented: no Primal Bite or Lacerate")
end)

-- 4: the combined score
section("4 (combined order, survival)", function()
  local _, prof = setup(60, REF)
  local c = refChar(prof)
  local w, scale = prof.weights(c)
  ok(scale == 1000, "tank scale should be 1000 (10 points = 1%), got " .. tostring(scale))
  ok(w.sta > w.str and w.str > w.agi and w.agi > w.ap and w.ap > 0,
    string.format("per point: Stamina %.3f > Strength %.3f > Agility %.3f > AP %.3f", w.sta, w.str, w.agi, w.ap))
  ok(w.expp > w.hitp and w.hitp > w.critp and w.critp > w.haster * 10,
    string.format("per 1%%: expertise %.2f > hit %.2f > crit %.2f > haste %.2f", w.expp, w.hitp, w.critp, w.haster * 10))
  rel(w.armor / w.sta, 0.196, 0.40, "item armor per Stamina (Method 0.20 / 1.02)")
  ok(w.parryp == 0 and w.blockp == 0 and w.blockv == 0, "bears can't parry or block")
  ok(w.defcap > w.sta * 10, "below the defense cap a point should be worth 15 Stamina")
  -- the mix: all survival, then all threat
  DB.tankSurvival = 100
  local ws = prof.weights(c)
  within(ws.hitp, 0, 1e-12, "100% survival: hit scores 0")
  DB.tankSurvival = 0
  local wt = prof.weights(c)
  within(wt.sta, 0, 1e-12, "0% survival: Stamina scores 0")
  DB.tankSurvival = nil
  -- Heart of the Wild: +20% Stamina in bear forms at 5/5
  local s1 = prof.survival(c).sta
  setTalents({})
  rel(s1 / prof.survival(c).sta, 1.2, 1e-9, "Heart of the Wild 5/5 Stamina")
end)

-- 5: encounters, caps, fight length
section("5 (encounters and caps)", function()
  local key, prof = setup(60, REF)
  local hit, exp, def = A.Caps(key, prof)
  ok(hit == 8 and exp == 6.5 and def == 440, string.format("raid caps: want 8 / 6.5 / 440, got %s / %s / %s", hit, exp, def))
  local c = refChar(prof)
  DB.contexts = true
  c.cal = { ctx = "dungeon", b = 0 }
  local _, _, xd = prof.threat(c)
  ok(xd.enc.ctx == "dungeon" and xd.enc.miss == 6 and xd.enc.dodge == 5.5, "dungeon encounter numbers")
  ok((xd.parts.swipe or 0) > 0, "dungeon packs: Swipe should be there")
  DB.contexts = nil
  -- a short measured raid fight: Lacerate's stacks build for less of it
  c.cal = nil
  local _, U0, x0 = prof.threat(c)
  c.cal = { fightLen = 20, b = 1 }
  local _, U1, x1 = prof.threat(c)
  ok(x1.enc.fight == 20, "measured fight length with full data should stand, got " .. tostring(x1.enc.fight))
  ok(x1.parts.lace / U1 < x0.parts.lace / U0, "a 20 sec fight should lower Lacerate's share")
  c.cal = { fightLen = 20, b = 0.5 }
  local _, _, xh = prof.threat(c)
  within(xh.enc.fight, 100, 1e-9, "half the data: 180 and 20 blend to 100")
  -- below 60: solo, no defense cap
  local key2, prof2 = setup(30, L30, 400)
  local h2, e2, d2 = A.Caps(key2, prof2)
  ok(h2 == 5 and e2 == 5 and d2 == 0, string.format("level 30 caps: want 5 / 5 / 0, got %s / %s / %s", h2, e2, d2))
end)

-- 6: armor and the form
section("6 (armor from items in form)", function()
  local _, prof = setup(60, REF)
  within(prof.formMul(60), 4.6, 1e-12, "Dire Bear x4.6")
  within(prof.formMul(30), 2.8, 1e-12, "Bear Form x2.8")
  within(prof.formMul(8), 1, 1e-12, "no form below 10")
  local c = refChar(prof)
  FORM = 8
  local s, d = prof.survival(c)
  ok(d.mul == 4.6 and d.armor == 12000, "in form: the sheet's armor as it is")
  rel(s.armor, 4.6 * (s.agi - s.dodgep / 20) / 2, 1e-9, "item armor = x4.6 the armor Agility gives")
  -- caster form: the sheet shows the caster's armor; the math scales it to the form's
  FORM = nil
  c.armor = 12000 / 4.6
  local s2, d2 = prof.survival(c)
  rel(d2.armor, 12000, 1e-9, "out of form: armor scaled to Dire Bear")
  rel(s2.armor, s.armor, 1e-9, "out of form: same armor weight as in form")
  -- out of form the sheet's health lacks Heart of the Wild's 20%: scaled too
  rel(d2.hp, 8500 * 1.2, 1e-9, "out of form: health scaled by Heart of the Wild")
  -- review: a form the game won't tell is not "out of form" (no double x4.6)
  FORM = "secret"; issecretvalue = function(v) return v == "secret" end
  c.armor = 12000
  local _, d3 = prof.survival(c)
  issecretvalue = nil
  within(d3.armor, 12000, 1e-9, "unknown form: the sheet's armor as it is")
  within(d3.hp, 8500, 1e-9, "unknown form: the sheet's health as it is")
  -- review: a saved set's item armor counts x4.6 in form
  FORM = 8
  c.gear, c.gearDelta = {}, { armor = 500 }
  local _, d4 = prof.survival(c)
  within(d4.armor, 12000 + 3.6 * 500, 1e-9, "set: +500 item armor shows as +2300 in Dire Bear")
  c.gear, c.gearDelta = nil, nil
end)

-- 7: level 30 solo
section("7 (level 30 solo)", function()
  local _, prof = setup(30, L30, 400)
  local c = refChar(prof, 30)
  local w = prof.weights(c)
  local _, _, x = prof.threat(c)
  ok(x.enc.ctx == "solo", "level 30 default should be solo, got " .. tostring(x.enc.ctx))
  for _, k in ipairs({ "sta", "str", "agi", "ap", "wdps", "hitp", "expp", "critp", "haster", "armor", "dodgep" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30: '" .. k .. "' should be > 0, got " .. tostring(w[k]))
  end
  ok(w.sta > w.str and w.str > w.ap, "level 30: Stamina > Strength > AP")
  rel(w.str, 2 * w.ap, 1e-9, "level 30: Strength = 2 AP")
  rel(w.expp, 2 * w.hitp, 1e-9, "level 30: expertise = 2 x hit (dodge and parry from the front)")
  -- the paw's weapon DPS rides on every swing-based ability: 14 AP, a little less with Swipe (AP only)
  ok(w.wdps <= 14 * w.ap + 1e-9 and w.wdps > 12 * w.ap, string.format("level 30: weapon DPS %.3f should be 12-14 x AP %.3f", w.wdps, w.ap))
end)

-- 8: every path finite, tabs open
section("8 (finite everywhere, tabs)", function()
  for _, L in ipairs({ 1, 12, 30, 45, 60 }) do
    for _, ctx in ipairs({ "raid", "dungeon", "solo", "party" }) do
      local _, prof = setup(L, L >= 30 and REF or {}, 50 * L / 2)
      local c = refChar(prof, L)
      DB.contexts = true
      c.cal = { ctx = ctx, fightLen = 30, gap = 10, b = 0.5 }
      local w = prof.weights(c)
      for k, v in pairs(w) do ok(finite(v) and v >= 0, string.format("level %d %s: '%s' = %s", L, ctx, k, tostring(v))) end
      DB.contexts = nil
    end
  end
  for _, L in ipairs({ 60, 1 }) do
    setup(L, L == 60 and REF or {})
    local errs0 = #A.Errs()
    local key, p = A.ActiveProfile()
    local okT, eT = pcall(A.TabTalents, key, p)
    ok(okT, "Talents tab threw at " .. L .. ": " .. tostring(eT))
    local okM, eM = pcall(A.TabMath, key, p)
    ok(okM, "Math tab threw at " .. L .. ": " .. tostring(eM))
    local c = A.GetChar(p); local _, D = A.Weights(key, p, c); local hc, ec = A.Caps(key, p)
    local okC, eC = pcall(A.TabCharacter, key, p, false, c, D, hc, ec)
    ok(okC, "Character tab threw at " .. L .. ": " .. tostring(eC))
    ok(#A.Errs() == errs0, "errors were logged: " .. tostring(A.Errs()[#A.Errs()]))
  end
end)

-- 9: the tooltip of a bear's leather names the profile and scores it
section("9 (tooltip)", function()
  setup(60, REF)
  H.items["93101"] = { "Chest", "Leather", "300 Armor", "+20 Stamina", "+10 Agility", loc = "INVTYPE_CHEST", sub = "Leather" }
  local out, realPrint = {}, print
  print = function(x) out[#out + 1] = tostring(x) end
  local okH, eH = pcall(H.hover, "|Hitem:93101:0|h[Hide]|h")
  print = realPrint
  ok(okH, "hover threw: " .. tostring(eH))
  local text = table.concat(out, "\n")
  ok(text:find("Feral Bear tank", 1, true), "tooltip should name the Feral Bear tank profile:\n" .. text)
  ok(text:find("%d"), "tooltip should show a score:\n" .. text)
end)

if #failures == 0 then
  print("run231 bear: all sections passed")
else
  for _, f in ipairs(failures) do print("FAIL " .. f) end
  error(#failures .. " bear section(s) failed")
end
