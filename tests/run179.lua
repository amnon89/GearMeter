-- run179 (#179): Feral weapon DPS is worth 9.2 Attack Power, not 14.
-- Forever's paw weapon keeps the equipped weapon's DPS (MythicSim engine forms.rs), but only
-- white swings and Shred/Claw use it; Rip, Rake and Ferocious Bite scale with Attack Power.
-- MythicSim's Feral page: Weapon damage EP 3.31, Attack Power 0.36 -> 9.2 AP per DPS.
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
C_Spell.GetSpellInfo = function(n) return {name=n, spellID=1} end
GetSpellInfo = function(n) return n end
IsPlayerSpell = function() return true end
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
local function fail(msg) error("run179 FAIL: " .. msg, 0) end
local function ok(c, msg) if not c then fail(msg) end end
local function clean(x) return (x:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
function GetCritChance() return 30 end

local function setup(cls, race, ap, tal, weapon)
  for k in pairs(T) do T[k] = nil end
  for k, v in pairs(tal) do T[k] = v end
  for k in pairs(E) do E[k] = nil end
  weapon()
  H.set(cls, race, 60, ap, 0)
  A.Invalidate(); A.ResetTalents()
  local key, prof = A.ActiveProfile(); local c = A.GetChar(prof); local w, D = A.Weights(key, prof, c)
  return key, prof, c, w, D
end

-- the run24 Feral reference: AP 2000, 45 DPS staff
local staff = function() E[16] = item(101, "INVTYPE_2HWEAPON", "Staves", {"x","100 - 200 Damage Speed 2.60","(45.0 damage per second)"}) end
local key, prof, c, w, D = setup("DRUID", "Tauren", 2000,
  {["Natural Instinct"]=2,["Heart of the Wild"]=5,Ferocity=5,["Sharpened Claws"]=3,["Predatory Strikes"]=3,["Savage Fury"]=2,["Leader of the Pack"]=1,["Blood Frenzy"]=2,["Shredding Attacks"]=2,["Feral Instinct"]=5,["Thick Hide"]=2},
  staff)
ok(key == "feral", "expected the feral profile, got " .. tostring(key))
ok(math.abs(c.wdps - 45) < 0.01, "weapon DPS read as " .. tostring(c.wdps))

-- weapon DPS per Attack Power: MythicSim 3.31 / 0.36 = 9.2 (was 14)
local perAP = w.wdps / w.ap
ok(math.abs(perAP - 9.2) < 0.3, string.format("Feral weapon DPS worth %.1f AP, MythicSim says 9.2", perAP))
-- and per Agility, against the sim's 3.31 (was 5.6, 69% high). The rest of the gap is the
-- model's Agility, about 15% under the sim's relative to Attack Power (run24), not the weapon.
local perAgi = w.wdps / w.agi
ok(math.abs(perAgi - 3.31) / 3.31 < 0.2, string.format("Feral weapon DPS %.2f per Agility, MythicSim 3.31", perAgi))

-- damage base: (AP + 9.2 x weapon DPS) / 0.78
local wantD = (2000 + 9.2 * 45) / 0.78
ok(math.abs(D - wantD) < 1, string.format("Feral damage base %.0f, want %.0f", D, wantD))

-- Character tab: the weapon slice is 0.78 x 9.2 x DPS / (AP + 9.2 x DPS) and is labelled with 9.2
local hc, ec = A.Caps(key, prof)
local tab = clean(A.TabCharacter(key, prof, false, c, D, hc, ec))
local wshare = tab:match("Weapon DPS x9%.2:([%d%.]+):")
ok(wshare, "Character tab bar has no 'Weapon DPS x9.2' slice:\n" .. (tab:match("@@stack~[^\n]*") or tab:sub(1, 400)))
local want = 0.78 * 9.2 * 45 / (2000 + 9.2 * 45)
ok(math.abs(tonumber(wshare) - want) < 0.005, string.format("weapon share %.3f, want %.3f", tonumber(wshare), want))
ok(not tab:find("x14", 1, true), "Feral Character tab still says x14")

-- the leveling case from the report: AP 560, 55 DPS weapon was shown as ~45%; now ~37%
key, prof, c, w, D = setup("DRUID", "Tauren", 560, {["Heart of the Wild"]=5,["Natural Instinct"]=2},
  function() E[16] = item(102, "INVTYPE_2HWEAPON", "Staves", {"x","100 - 200 Damage Speed 2.60","(55.0 damage per second)"}) end)
tab = clean(A.TabCharacter(key, prof, false, c, D, A.Caps(key, prof)))
wshare = tonumber(tab:match("Weapon DPS x9%.2:([%d%.]+):") or "0")
ok(wshare > 0.35 and wshare < 0.39, string.format("leveling Feral weapon share %.3f, want ~0.37", wshare))

-- other melee keep 14 AP per DPS: Combat Rogue's bar still says x14
key, prof, c, w, D = setup("ROGUE", "Human", 1700, {["Dual Wield Specialization"]=2,Precision=3,Malice=4},
  function() E[16] = item(103, "INVTYPE_WEAPON", "One-Handed Maces", {"x","100 - 200 Damage Speed 2.60","(55.0 damage per second)"}) end)
ok(key == "combat", "expected combat, got " .. tostring(key))
tab = clean(A.TabCharacter(key, prof, false, c, D, A.Caps(key, prof)))
ok(tab:find("Weapon DPS x14:", 1, true), "Combat Rogue bar lost its x14 weapon slice")

-- the weapon's tooltip reason: Feral says 9.2 and names the paw, other melee keep 14
ok(A.Why("wdps", A.PROFILES.feral, c):find("9.2 AP", 1, true), "Feral weapon reason doesn't say 9.2 AP")
ok(A.Why("wdps", A.PROFILES.combat, c):find("14 AP", 1, true), "Combat weapon reason lost 14 AP")

print("run179 ok")
