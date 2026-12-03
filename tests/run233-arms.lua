-- run233: Arms Warrior profile (#233).
-- Reference character and tolerances: docs/profile-drafts/arms.md §4 and §6.
--   1 automatic pick: most points in Arms -> arms; Fury stays fury; a shield -> protection
--   2 reference level 60 raid warrior (32/18/1, two-handed axe): MythicSim's order and numbers
--   3 encounter defaults and switches (raid at 60, solo below; measured context and fight length)
--   4 level 30 solo: sane, non-zero, ordered weights
--   5 other layouts: sword Weaponmaster, no Improved Slam, Rage starvation, level 1
--   6 Talents and Math tabs open; set-name hint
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

local CRIT, SPEED_MH = 30, 3.6
local KNOWN = { Whirlwind = 901, Charge = 902 }
GetCritChance = function() return CRIT end
UnitAttackSpeed = function() return SPEED_MH, nil end
C_Spell = { GetSpellInfo = function(name) local id = KNOWN[name]; return id and { spellID = id } or nil end }

-- MythicSim's 32/18/1 (arms.md §3)
local REF = {
  ["Improved Heroic Strike"] = 3, ["Improved Rend"] = 3, ["Improved Tactical Mastery"] = 3, ["Improved Overpower"] = 2,
  ["Anger Management"] = 1, ["Deep Wounds"] = 3, ["Spearing Strike"] = 1, ["Two-Handed Weapon Specialization"] = 3,
  Impale = 2, Bloodthrill = 2, ["Sweeping Strikes"] = 1, Weaponmaster = 5, ["Improved Slam"] = 2, ["Mortal Strike"] = 1,
  Cruelty = 5, ["Unbridled Wrath"] = 5, Enrage = 5, ["Reckless Swings"] = 1, ["Improved Execute"] = 2,
  ["Improved Bloodrage"] = 1,
}
-- level 30 leveling: 21 points in Arms (no Mortal Strike yet)
local LVL30 = { ["Improved Heroic Strike"] = 3, ["Improved Rend"] = 3, ["Improved Charge"] = 2, ["Improved Overpower"] = 2,
  ["Anger Management"] = 1, ["Deep Wounds"] = 3, ["Two-Handed Weapon Specialization"] = 3, Impale = 2, Bloodthrill = 2 }
local FURY = { Cruelty = 5, ["Unbridled Wrath"] = 5, ["Furious Precision"] = 3, Enrage = 5, ["Dual Wield Specialization"] = 5,
  Flurry = 3, Bloodthirst = 1, ["Improved Heroic Strike"] = 3, ["Deep Wounds"] = 3, Impale = 2 }

local function setTalents(t)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(t) do T[k] = v end
  A.ResetTalents(); A.Invalidate()
end
local function auto() A.HandleSlash("profile auto"); A.Invalidate() end
local n = 2330
local function gear(loc, sub, lines) n = n + 1; return item(n, loc, sub, lines) end
local function wear(hitPct, mh, sub, kind)
  for k in pairs(E) do E[k] = nil end
  if hitPct and hitPct > 0 then E[1] = gear("INVTYPE_HEAD", "Plate", { "Head", "Equip: Improves your chance to hit by " .. hitPct .. "%." }) end
  if mh and mh > 0 then E[16] = gear("INVTYPE_2HWEAPON", sub or "Two-Handed Axes", { "Weapon", "(" .. mh .. " damage per second)" }) end
  if kind == "shield" then
    E[16] = gear("INVTYPE_WEAPONMAINHAND", "One-Handed Axes", { "Axe", "(40 damage per second)" })
    E[17] = gear("INVTYPE_SHIELD", "Shields", { "Shield", "2500 Armor", "45 Block" })
  end
  A.Invalidate()
end
-- §4 R: Human 60, 1700 AP, two-handed axe 66 DPS 3.6 s, 8% hit (MythicSim: at the cap), 30% crit
local function setup(level, talents, ap, opts)
  opts = opts or {}
  CRIT, SPEED_MH = opts.crit or 30, opts.smh or 3.6
  KNOWN.Whirlwind = (opts.ww ~= false) and 901 or nil
  setTalents(talents)
  wear(opts.hit == nil and 8 or opts.hit, opts.mh == nil and 66 or opts.mh, opts.sub)
  DB.cal = {}; DB.contexts = nil; DB.gearFor = nil
  H.set("WARRIOR", opts.race or "Human", level, ap or 1700, 0)
  A.HandleSlash("profile arms")
  A.ResetTalents(); A.Invalidate()
  local key, prof = A.ActiveProfile()
  ok(key == "arms" and prof, "setup: '/gm profile arms' did not give the profile (got " .. tostring(key) .. ")")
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

section("probe", function()
  local _, prof = setup(60, REF)
  local w, D, c = weigh()
  local _, _, x = prof.weights(c, 0)
  local s = w.str
  print(string.format("D %.0f crit %.2f exp %.2f hit %.2f haste %.2f agi %.3f ap %.3f wdps %.2f rage %.2f gen %.2f",
    D, w.critp / s, w.expp / s, w.hitp / s, w.haster * 10 / s, w.agi / s, w.ap / s, w.wdps, x.parts.rage, x.parts.gen))
  for k, v in pairs(x.parts) do print(k, string.format("%.1f %.3f", v, v / x.dmg)) end
end)

if #failures > 0 then error("run233 FAIL:\n  " .. table.concat(failures, "\n  "), 0) end
print("run233 ok")
