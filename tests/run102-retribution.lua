-- run102: Retribution Paladin profile (#229).
-- Reference characters and tolerances: docs/profile-drafts/retribution.md §4 and §7.
--   1 automatic pick: most points in Retribution -> retribution; no talents -> retribution
--   2 Seal of Command reference (12/8/31, 180 s raid): ForeverDB's sim within 15%, haste > Str > crit
--   3 Seal of Righteousness twisting reference (SixtySim 1 boss 1 min): within 15% (hit 50%), same order
--   4 the branch: Seal of Command talent, fast weapon, Holy Shock, measured seal damage
--   5 level 30 solo: sane, non-zero, ordered weights
--   6 mana over one bar: measured 180 s raid fight gives exactly 36 x manaW for mp5
--   7 encounter defaults and caps (raid at 60, solo below; measured context wins; hit past 8% only for spells)
--   8 Vengeance: crit worth more on short fights; every path finite; tabs open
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
local function rel(v, want, frac, what)
  ok(type(v) == "number" and math.abs(v - want) <= frac * math.abs(want),
    string.format("%s: expected %.3f +- %g%%, got %s", what, want, frac * 100, tostring(v)))
end
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

local CRIT, SPEED = 25, 3.5
GetCritChance = function() return CRIT end
GetSpellCritChance = function() return CRIT end
UnitAttackSpeed = function() return SPEED end
UnitPowerMax = function() return nil end
GetManaRegen = function() return nil end

-- 12/8/31, ForeverDB's most played Retribution build (35% of level 60 Retribution paladins)
local REF = {
  ["Divine Strength"] = 5, ["Spiritual Focus"] = 2, ["Improved Seals"] = 5,
  ["Divine Intellect"] = 5, Precision = 3,
  Benediction = 5, ["Improved Judgement"] = 2, Conviction = 3, ["Sanctified Judgement"] = 3, ["Unyielding Faith"] = 1,
  ["Seal of Command"] = 1, ["Pursuit of Justice"] = 2, ["Sacred Arbiter"] = 1, ["Two-Handed Weapon Specialization"] = 3,
  Repentance = 1, Vengeance = 3, ["Champion of the Light"] = 5, ["Unsealed Wrath"] = 1,
}
local function copy(t, extra) local r = {}; for k, v in pairs(t) do r[k] = v end; for k, v in pairs(extra or {}) do r[k] = v end; return r end
-- a level 30 leveling build: 21 points in Retribution, Seal of Command at 20
local LVL30 = { Benediction = 5, ["Improved Judgement"] = 2, Conviction = 3, ["Sanctified Judgement"] = 3,
  ["Seal of Command"] = 1, ["Pursuit of Justice"] = 2, ["Two-Handed Weapon Specialization"] = 3, ["Sacred Arbiter"] = 1, Deflection = 1 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local n = 900
local function gear(loc, sub, lines) n = n + 1; return item(n, loc, sub, lines) end
local function wear(wdps, hitPct)
  for k in pairs(E) do E[k] = nil end
  E[16] = gear("INVTYPE_2HWEAPON", "Two-Handed Maces", { "Two-Hand", "(" .. string.format("%.1f", wdps) .. " damage per second)" })
  if hitPct and hitPct > 0 then E[1] = gear("INVTYPE_HEAD", "Plate", { "Head", "Equip: Improves your chance to hit by " .. hitPct .. "%." }) end
  A.Invalidate()
end
local function setup(level, talents, o)
  o = o or {}
  CRIT, SPEED = o.crit or 25, o.speed or 3.5
  setTalents(talents)
  wear(o.wdps or 70, o.hit == nil and 5 or o.hit)
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  DB.manaAuto = false; DB.manaCare = o.manaCare or 0.005
  H.set("PALADIN", o.race or "Human", level, o.ap or 1800, o.sp or 60)
  A.HandleSlash("profile retribution")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "retribution" and prof, "setup: '/gm profile retribution' did not give the profile (got " .. tostring(key) .. ")")
  return key, prof
end
local function weigh()
  local key, prof = A.ActiveProfile()
  local c = A.GetChar(prof)
  local w, D = A.Weights(key, prof, c)
  local _, _, x = prof.weights(c, DB.manaCare)
  return w, D, x, c, prof
end

-- in Attack Power per point, the profile's own unit
local function ap(w, k) return w[k] / w.ap end

-- 1: automatic choice
section("1 (automatic profile)", function()
  setup(60, REF)
  auto()
  ok(A.ActiveProfile() == "retribution", "12/8/31: expected 'retribution', got " .. tostring((A.ActiveProfile())))
  setTalents({}); auto()
  ok(A.ActiveProfile() == "retribution", "no talents: expected 'retribution', got " .. tostring((A.ActiveProfile())))
  setTalents({ ["Spiritual Focus"] = 5, ["Healing Light"] = 3, Illumination = 5, ["Holy Shock"] = 1 }); auto()
  ok(A.ActiveProfile() == "holypaladin", "most points in Holy still gives holypaladin, got " .. tostring((A.ActiveProfile())))
  local listed = false
  for _, k in ipairs(A.ClassProfiles("PALADIN")) do if k == "retribution" then listed = true end end
  ok(listed, "retribution is in the paladin's profile list")
end)

-- 2: Seal of Command, ForeverDB's level 60 sim (180 s, best gear; per 1 Attack Power):
-- haste rating 2.49, Strength 2.4, crit rating 2.13. Reference sheet (retribution.md §4.1):
-- AP 1800, 80 dps two-hander at 3.5 sec, 25% crit, hit capped.
section("2 (Seal of Command vs ForeverDB)", function()
  setup(60, REF, { ap = 1800, wdps = 80, crit = 25 })
  local w, _, x = weigh()
  ok(x.branch == "command" and x.enc == "raid", "12/8/31 on a slow two-hander at 60: command branch on a raid boss, got " .. tostring(x.branch) .. "/" .. tostring(x.enc))
  rel(ap(w, "haster"), 2.49, 0.15, "haste rating")
  rel(ap(w, "str"), 2.4, 0.15, "Strength")
  rel(ap(w, "critr"), 2.13, 0.15, "crit rating")
  ok(ap(w, "haster") > ap(w, "str") and ap(w, "str") > ap(w, "critr"), "ForeverDB's order: haste > Strength > crit")
  ok(w.wdps == 14, "weapon DPS = 14 Attack Power")
  -- spell damage barely matters with Seal of Command: under Strength per point
  ok(ap(w, "sp") > 0 and ap(w, "sp") < ap(w, "str"), "command: spell damage worth something, but less than Strength, got " .. ap(w, "sp"))
end)

-- 3: Seal of Righteousness / Seal of Fury twisting, SixtySim 1 boss 1 min (28 Nov 2026), converted
-- from Strength = 1 to Attack Power with its own "attack power 0.41": expertise 5.93, haste 4.41,
-- spell damage 4.22, crit 4.07, Intellect 3.20, Agility 2.76, Strength 2.44, hit 1.71 (at 8% hit:
-- spell hit only). Reference sheet (§4.2): AP 1300, Manual Crowd Pummeler (46.7 dps, 2.0 sec),
-- spell damage 200, crit 28.6%, hit 8%.
section("3 (Seal of Righteousness vs SixtySim)", function()
  setup(60, REF, { ap = 1300, wdps = 46.7, crit = 28.6, speed = 2.0, sp = 200, hit = 5 })
  local w, _, x, c, prof = weigh()
  ok(x.branch == "righteous", "a 2.0 sec two-hander: righteous branch, got " .. tostring(x.branch))
  rel(ap(w, "expr"), 5.93, 0.15, "expertise rating")
  rel(ap(w, "haster"), 4.41, 0.15, "haste rating")
  rel(ap(w, "sp"), 4.22, 0.15, "spell damage")
  rel(ap(w, "sp_Holy"), 4.22, 0.15, "Holy damage")
  rel(ap(w, "critr"), 4.07, 0.15, "crit rating")
  rel(ap(w, "agi"), 2.76, 0.15, "Agility")
  rel(ap(w, "str"), 2.44, 0.15, "Strength (no Kings)")
  -- Intellect: SixtySim's own 1.31 is below its spell damage x 0.6 + crit; with Divine Intellect
  -- the model is 30% over (§4.2)
  rel(ap(w, "int"), 3.20, 0.40, "Intellect")
  -- hit past 8%: only Consecration's spell hit; SixtySim's 1-3 min range is 10.3-17.1 per 1%
  local past = w.hitp * x.soft
  ok(past > 10.3 * 0.8 and past < 17.1, "hit past the melee cap: between SixtySim's 2 min and 1 min values, got " .. past)
  local order = { "expr", "haster", "sp", "critr", "agi", "str" }
  for k = 1, #order - 1 do
    ok(ap(w, order[k]) > ap(w, order[k + 1]), "SixtySim's order: " .. order[k] .. " > " .. order[k + 1])
  end
  -- (SixtySim puts that hit rating at 1.71 Attack Power; the model's Consecration-only spell hit gives
  -- about half: §4.2)
  ok(ap(w, "str") > past / 10, "SixtySim's order: Strength > hit rating past 8%")
  -- the hit cap is the boss's 8% melee miss chance; hit up to 17% still counts for Consecration
  local hc, ec = A.Caps("retribution", prof)
  ok(hc == 8 and ec == 6.5, "raid caps: 8% hit, 6.5% expertise, got " .. tostring(hc) .. "/" .. tostring(ec))
  local soft = prof.softHit(c)
  ok(soft and soft.extra == 9 and soft.factor > 0 and soft.factor < 0.3, "softHit: 9% past the cap at a small factor")
end)

-- 4: the branch
section("4 (branch)", function()
  setup(60, copy(REF, { ["Seal of Command"] = 0 }))
  local _, _, x = weigh()
  ok(x.branch == "righteous", "no Seal of Command talent: righteous")
  ok(x.shares.soc == nil and (x.shares.sor or 0) > 0.2, "no Seal of Command: no share, Righteousness takes it")
  setup(60, copy(REF, { ["Holy Shock"] = 1 }))
  local w1, _, x1 = weigh()
  ok(x1.branch == "righteous" and (x1.shares.shock or 0) > 0.05, "Holy Shock (Shockadin): righteous with a Holy Shock share")
  setup(60, REF, { speed = 3.5 })
  local wc, _, xc, c, prof = weigh()
  ok(xc.branch == "command", "slow weapon with the talent: command")
  ok(ap(w1, "sp") > 2 * ap(wc, "sp"), "spell damage is worth far more on the righteous branch")
  -- measured: Seal of Righteousness damage over Seal of Command switches it, and the shares follow
  c.cal = { ctx = "raid", b = 1, fightLen = 180, srcShare = { ["Seal of Righteousness"] = 0.30, ["Auto Attack"] = 0.25,
    ["Judgement of Righteousness"] = 0.2, Consecration = 0.1, ["Holy Strike"] = 0.1, ["Mystery Proc"] = 0.05 } }
  local _, _, xm = prof.weights(c, 0.005)
  ok(xm.branch == "righteous", "measured Seal of Righteousness damage: righteous")
  ok(math.abs(xm.shares.sor - 0.30) < 0.01 and math.abs(xm.shares.other - 0.05) < 0.01, "measured shares replace the defaults at b = 1")
  c.cal = { ctx = "raid", b = 1, fightLen = 180, srcShare = { ["Seal of Command"] = 0.3, ["Auto Attack"] = 0.5, ["Holy Strike"] = 0.2 } }
  c.speed = 2.0
  local _, _, xm2 = prof.weights(c, 0.005)
  ok(xm2.branch == "command", "measured Seal of Command damage wins over a fast weapon")
  -- review: a haste buff in combat (Pummeler: 3.5 sec reads 2.33) must not flip a Seal of Command
  -- paladin to the righteous branch; the last out-of-combat reading stands
  setup(60, REF, { speed = 3.5 })
  weigh()
  SPEED = 2.33
  InCombatLockdown = function() return true end
  local _, _, xh = weigh()
  InCombatLockdown = nil
  ok(xh.branch == "command", "hasted swing in combat: still command, got " .. tostring(xh.branch))
  local _, _, xo = weigh()
  ok(xo.branch == "righteous", "the same speed out of combat (a fast weapon): righteous")
  -- Windfury Totem's swings are white damage, not "other"
  setup(60, REF)
  local _, _, _, cw, pw = weigh()
  cw.cal = { ctx = "raid", b = 1, fightLen = 180, srcShare = { ["Seal of Command"] = 0.3, ["Auto Attack"] = 0.4, ["Windfury Attack"] = 0.1, ["Holy Strike"] = 0.2 } }
  local _, _, xw = pw.weights(cw, 0.005)
  ok(math.abs(xw.shares.white - 0.5) < 1e-9 and (xw.shares.other or 0) == 0, "Windfury Attack counts as white damage")
end)

-- 5: level 30 solo, Seal of Command leveling build
section("5 (level 30 solo)", function()
  setup(30, LVL30, { ap = 400, wdps = 25, crit = 10, sp = 0, hit = 0 })
  local w, D, x = weigh()
  ok(x.enc == "solo" and x.branch == "command", "level 30: solo, command branch, got " .. tostring(x.enc) .. "/" .. tostring(x.branch))
  for _, k in ipairs({ "str", "agi", "int", "sp", "critr", "haster", "hitr", "expr", "wdps", "mp5", "spi" }) do
    ok(finite(w[k]) and w[k] > 0, "level 30: " .. k .. " non-zero, got " .. tostring(w[k]))
  end
  ok(ap(w, "hitr") > ap(w, "str") and ap(w, "str") > ap(w, "agi") and ap(w, "agi") > ap(w, "int"), "level 30: hit > Strength > Agility > Intellect")
  ok(ap(w, "str") == 2, "level 30, no Divine Strength: Strength = 2 Attack Power")
  ok(finite(D) and D > 100, "level 30: a finite score base")
end)

-- 6: mana over one bar
section("6 (mana horizon)", function()
  setup(60, REF)
  local _, _, _, c, prof = weigh()
  c.cal = { ctx = "raid", fightLen = 180, b = 1 }
  local w = prof.weights(c, 0.02)
  ok(math.abs(w.mp5 - 36 * 0.02) < 1e-9, "raid, measured 180 s fight: mp5 = 36 x manaW exactly, got " .. w.mp5)
  c.cal = { ctx = "raid", fightLen = 90, b = 1 }
  w = prof.weights(c, 0.02)
  ok(math.abs(w.mp5 - 18 * 0.02) < 1e-9, "a 90 s fight: half that")
  c.cal = nil
  local w0 = prof.weights(c, 0)
  local w2 = prof.weights(c, 0.03)
  ok(w2.int > w0.int and w2.spi > w0.spi and w2.mp5 > w0.mp5, "mana stats grow with how much mana matters")
  ok(w0.mp5 == 0, "mana not a concern: mp5 0")
end)

-- 7: encounters and caps
section("7 (encounters)", function()
  setup(60, REF)
  local _, _, _, c, prof = weigh()
  ok(prof.defaultCaps(60).hit == 8 and prof.defaultCaps(30).hit == 5, "default hit caps: 8% at 60 (raid), 5% below (solo)")
  DB.contexts = true
  c.cal = { ctx = "dungeon", b = 0 }
  local wd, _, xd = prof.weights(c, 0.005)
  ok(xd.enc == "dungeon" and xd.miss == 6, "measured context dungeon: dungeon row, 6% miss")
  c.cal = { ctx = "raid", b = 0 }
  local wr, _, xr = prof.weights(c, 0.005)
  ok(xr.enc == "raid", "raid row")
  ok(xd.shares.cons > xr.shares.cons, "Consecration is a bigger share in a dungeon")
  ok(ap(wd, "sp") > ap(wr, "sp"), "so spell damage is worth more in a dungeon")
  DB.contexts = nil
  c.cal = { ctx = "dungeon", b = 1 }
  local _, _, xo = prof.weights(c, 0.005)
  ok(xo.enc == "raid", "contexts off: the level default (raid at 60) stands")
  -- below 60 a "raid" is dungeon mobs
  ok(prof.rowFor(40, "raid") == prof.enc.dungeon, "level 40 'raid': dungeon row")
  -- an item's hit past the cap scores only the spell part
  local cap = A.Caps("retribution", prof)
  ok(cap == 8, "Caps: 8")
end)

-- 8: Vengeance, robustness, tabs
section("8 (Vengeance, finite, tabs)", function()
  setup(60, REF, { crit = 15 })
  local _, _, _, c, prof = weigh()
  c.cal = { ctx = "raid", fightLen = 30, b = 1 }
  local ws = prof.weights(c, 0.005)
  c.cal = { ctx = "raid", fightLen = 300, b = 1 }
  local wl = prof.weights(c, 0.005)
  local noV = copy(REF, { Vengeance = 0 })
  setup(60, noV, { crit = 15 })
  local _, _, _, c2, _ = weigh()
  c2.cal = { ctx = "raid", fightLen = 30, b = 1 }
  local wn = prof.weights(c2, 0.005)
  ok(ws.critp / ws.ap > wl.critp / wl.ap, "Vengeance: crit worth more in a 30 s fight than a 5 min one")
  ok(ws.critp > wn.critp, "Vengeance adds to crit")
  ok(prof.veng(3, 0, 60) == 0 and math.abs(prof.veng(3, 100, 1e6) - 0.15) < 1e-3, "Vengeance: 0 with no crits, 15% at full stacks")
  -- every level, both branches, odd sheets
  for _, L in ipairs({ 1, 5, 10, 20, 44, 59, 60 }) do
    for _, t in ipairs({ {}, REF, LVL30, copy(REF, { ["Holy Shock"] = 1 }) }) do
      setup(L, t, { ap = 0, wdps = 0, crit = 0, sp = 0, hit = 0 })
      local w, D = weigh()
      ok(finite(D) and D > 0, "level " .. L .. ": finite D")
      for k, v in pairs(w) do ok(finite(v), "level " .. L .. ": " .. k .. " finite, got " .. tostring(v)) end
    end
  end
  -- the game won't give the weapon speed in combat (secret): no error, the talents decide
  setup(60, REF)
  local old = issecretvalue
  issecretvalue = function() return true end
  local _, prof2 = A.ActiveProfile()
  local c3 = { level = 60, ap = 1500, wdps = 70, sp = 50, crit = 20, hitNow = 3, expNow = 0, t = function(n) return REF[n] or 0 end }
  local okS, w3 = pcall(prof2.weights, c3, 0.005)
  issecretvalue = old
  ok(okS and finite(w3.str), "secret weapon speed: weights still computed")
  -- Intellect's explanation and item line name Champion of the Light's spell damage
  setup(60, REF)
  local kw, pw2 = A.ActiveProfile()
  local cw2 = A.GetChar(pw2)
  ok(A.Why("int", pw2, cw2):find("spell damage %(Champion of the Light%)"), "Why(int) names Champion of the Light: " .. tostring(A.Why("int", pw2, cw2)))
  -- scoring another set: its Intellect adds Champion of the Light spell damage to the sheet
  local c5 = { level = 60, ap = 1500, wdps = 70, sp = 100, crit = 20, hitNow = 3, expNow = 0, speed = 3.5,
    gearDelta = { int = 100 }, t = function(nm) return REF[nm] or 0 end }
  pw2.weights(c5, 0.005); pw2.weights(c5, 0.005)
  ok(math.abs(c5.sp - 160) < 1e-9, "set with +100 Intellect: +60 spell damage, once, got " .. c5.sp)
  -- tabs open
  setup(60, REF)
  local key, prof3 = A.ActiveProfile()
  local okT, eT = pcall(A.TabTalents, key, prof3)
  ok(okT, "Talents tab: " .. tostring(eT))
  local okM, eM = pcall(A.TabMath, key, prof3)
  ok(okM and eM:find("10 points = 1%% of your score"), "Math tab opens and words the score as a share: " .. tostring(eM))
  ok(not eM:find("%% damage"), "Math tab never says % damage")
  local c4 = A.GetChar(prof3)
  local w4 = A.Weights(key, prof3, c4)
  local hc, ec = A.Caps(key, prof3)
  local okW, eW = pcall(A.TabWeights, key, prof3, c4, w4, hc, ec)
  ok(okW, "Weights tab: " .. tostring(eW))
end)

if os.getenv("PROBE") then
  setup(60, REF, { ap = 1800, wdps = 80, crit = 25 })
  local w, D, x = weigh()
  print("CMD", x.branch, "D", D, "str", w.str, "agi", w.agi, "int", w.int, "sp", w.sp, "critr", w.critr, "haster", w.haster, "hitr", w.hitr, "expr", w.expr, "wdps", w.wdps, "critp", w.critp, "hitp", w.hitp)
  setup(60, REF, { ap = 1300, wdps = 46.7, crit = 28.6, speed = 2.0, sp = 200, hit = 5 })
  w, D, x = weigh()
  print("SOR", x.branch, "D", D, "str", w.str, "agi", w.agi, "int", w.int, "sp", w.sp, "critr", w.critr, "haster", w.haster, "hitr", w.hitr, "expr", w.expr, "wdps", w.wdps, "critp", w.critp, "hitp", w.hitp, "soft", x.soft)
  setup(30, LVL30, { ap = 400, wdps = 25, crit = 10, sp = 0, hit = 0 })
  w, D, x = weigh()
  print("L30", x.branch, x.enc, "D", D, "str", w.str, "agi", w.agi, "int", w.int, "sp", w.sp, "critr", w.critr, "haster", w.haster, "hitr", w.hitr, "expr", w.expr, "critp", w.critp, "hitp", w.hitp, "mp5", w.mp5, "spi", w.spi)
  os.exit(0)
end

if #failures > 0 then
  for _, f in ipairs(failures) do print("  " .. f) end
  error(#failures .. " section(s) failed")
end
print("run102 retribution: all sections passed")
