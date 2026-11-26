-- run69: Elemental Weapons (Enhancement talent) scales what Windfury Weapon adds to weapon DPS and crit
-- Rank effect on Windfury Weapon: 0 / +13% / +27% / +40%
local H = dofile("./harness.lua")
local T = H.talents
local failures = {}
local function section(fn) local s, e = pcall(fn); if not s then failures[#failures + 1] = tostring(e) end end
local function ok(c, msg) if not c then error("run69 FAIL: " .. msg, 0) end end
local function near(a, b, tol) return math.abs(a - b) <= (tol or 1e-6) * math.max(1, math.abs(a), math.abs(b)) end

-- the game's spell book: the character may or may not know Windfury Weapon
local knowsWF = true
local SPELLS = { ["windfury weapon"] = { spellID = 8232, name = "Windfury Weapon" } }
C_Spell = { GetSpellInfo = function(x)
  if type(x) == "number" then return x == 8232 and SPELLS["windfury weapon"] or nil end
  return SPELLS[tostring(x):lower()]
end }
IsPlayerSpell = function(id) return id == 8232 and knowsWF end
function GetCritChance() return 0 end

local A = __EC_ALL()
H.set("SHAMAN", "Dwarf", 40, 413, 65)
A.HandleSlash("profile enhancement")

local MUL = { [0] = 0, [1] = 0.13, [2] = 0.27, [3] = 0.40 }

-- weights of the fixture character (Enhancement, 38.8 weapon DPS, 0 crit so crit scaling is linear)
-- at a given Elemental Weapons rank, with Windfury Weapon known or not
local function weightsAt(profKey, rank, wf)
  T["Elemental Weapons"] = rank
  T["Flurry"] = 5; T["Maelstrom Weapon"] = 5; T["Stormstrike"] = 1
  knowsWF = wf
  local prof = A.PROFILES[profKey]
  local c = A.GetChar(prof)
  c.level = 40; c.ap = 413; c.sp = 65; c.wdps = 38.8; c.crit = 0; c.hitNow = 1.0
  local orig = c.t
  c.t = function(n) if n == "Elemental Weapons" then return rank end return orig(n) end
  local w = A.Weights(profKey, prof, c)
  return w
end

section(function()
  for r = 0, 3 do
    local on, off = weightsAt("enhancement", r, true), weightsAt("enhancement", r, false)
    local d = on.wdps - off.wdps
    ok(near(d, 1.0 * (1 + MUL[r]), 1e-4),
      string.format("Windfury's share of the weapon-DPS weight at Elemental Weapons %d/3 should be %.3f, got %.4f", r, 1 + MUL[r], d))
  end
end)

section(function()
  local d0 = weightsAt("enhancement", 0, true).critp - weightsAt("enhancement", 0, false).critp
  ok(d0 > 0, "setup: Windfury adds nothing to the crit weight at rank 0")
  for r = 1, 3 do
    local d = weightsAt("enhancement", r, true).critp - weightsAt("enhancement", r, false).critp
    ok(near(d / d0, 1 + MUL[r], 1e-4),
      string.format("Windfury's share of the crit weight at Elemental Weapons %d/3 should be x%.2f of rank 0, got x%.4f", r, 1 + MUL[r], d / d0))
  end
end)

-- a higher-DPS Windfury weapon beats a lower one by a wider gap as the rank rises
section(function()
  local prev
  for r = 0, 3 do
    local w = weightsAt("enhancement", r, true)
    local gap = w.wdps * (45 - 35)
    if prev then ok(gap > prev, "score gap between a 45 DPS and a 35 DPS Windfury weapon did not widen at rank " .. r) end
    prev = gap
  end
  local g0 = weightsAt("enhancement", 0, true).wdps
  local g3 = weightsAt("enhancement", 3, true).wdps
  local off = weightsAt("enhancement", 0, false).wdps
  ok(near((g3 - off) / (g0 - off), 1.40, 1e-4), "Windfury-driven DPS gap at 3/3 is not x1.40 of 0/3")
end)

-- nothing else moves with the rank
section(function()
  local skip = { wdps = true, critp = true, critr = true, agi = true }
  local base = weightsAt("enhancement", 0, true)
  for r = 1, 3 do
    local w = weightsAt("enhancement", r, true)
    for k, v in pairs(base) do
      if not skip[k] then
        ok(type(v) ~= "number" or near(v, w[k] or 0, 1e-9), string.format("weight '%s' changed with Elemental Weapons %d/3 (%s -> %s)", k, r, tostring(v), tostring(w[k])))
      end
    end
  end
end)

-- without Windfury Weapon the rank changes nothing at all
section(function()
  local base = weightsAt("enhancement", 0, false)
  for r = 1, 3 do
    local w = weightsAt("enhancement", r, false)
    for k, v in pairs(base) do
      ok(type(v) ~= "number" or near(v, w[k] or 0, 1e-9), string.format("without Windfury Weapon, weight '%s' changed with Elemental Weapons %d/3", k, r))
    end
  end
end)

-- the tank profile has no Windfury: the Windfury-driven weights do not move with the rank
section(function()
  local base = weightsAt("enhtank", 0, true)
  for r = 1, 3 do
    local w = weightsAt("enhtank", r, true)
    ok(near(base.wdps, w.wdps, 1e-9), "Enhancement Tank weapon-DPS weight changed with Elemental Weapons " .. r .. "/3")
    ok(near(base.critp, w.critp, 1e-9), "Enhancement Tank crit weight changed with Elemental Weapons " .. r .. "/3")
  end
end)

if #failures > 0 then error(table.concat(failures, "\n"), 0) end
print("run69 ok")
