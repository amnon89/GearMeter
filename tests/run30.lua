tinsert = table.insert; UISpecialFrames = {}
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
local function clean(x) return (tostring(x):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
GetSpellBonusHealing = function() return 200 end
function GetCritChance() return 15 end
local function store(o)
  local s = { time=1800, fights=60, src={}, samples=400, manaLow=0, manaEnd=0, manaEndN=60,
    buffs={}, manaStart=0, manaStartN=60, down=0, downN=60, heal={} }
  for k,v in pairs(o) do s[k]=v end
  return s
end
local function setcal(prof, s) UpgradeScoutDB.cal = { ["Tester-PvE"] = { [prof] = { solo = s } } } ; A.Invalidate() end
local function care(prof) local m = A.Cal and nil; return nil end

-- 1. mana: drains dry and has to sit                 vs   never dips
for _, cfg in ipairs({ {"runs dry", 0.08*60, 0.30*400, 0.95*60}, {"never dips", 0.85*60, 0, 0.92*60} }) do
  for k,v in pairs(T) do T[k]=nil end
  T["Mental Quickness"]=2; T["Ancestral Knowledge"]=5
  setcal("healing", store{ manaEnd=cfg[2], manaLow=cfg[3], manaStart=cfg[4], down=45*60,
    src={ ["Lightning Bolt"]={d=1000,school="Nature",kind="me"} },
    heal={ ["Healing Wave"]={h=9000}, ["Healing Stream Totem"]={h=1000} } })
  H.set("SHAMAN","Dwarf",60,600,300)
  E[16] = item(1,"INVTYPE_2HWEAPON","Staves",{"Two-Hand","(30.0 damage per second)"})
  A.HandleSlash("profile healing")
  local key, prof = A.ActiveProfile(); local c = A.GetChar(prof); local w, D = A.Weights(key, prof, c)
  print(string.format("%-11s mana used=%.4f auto=%s   heal=%.2f int=%.2f spi=%.2f mp5=%.2f",
    cfg[1], c.manaUsed, tostring(c.manaAuto), w.heal, w.int, w.spi, w.mp5))
  if c.calNotes then for _, n in ipairs(c.calNotes) do print(string.format("   note: %-38s model %.2f measured %.2f used %.2f", n[1], n[2], n[3], n[4])) end end
end
-- 2. Shield Block uptime changes what block value is worth
for _, up in ipairs({0.70, 0.98}) do
  for k,v in pairs(T) do T[k]=nil end
  T["Shield Slam"]=1; T["Improved Revenge"]=3; T["Anticipation"]=5
  setcal("protection", store{ manaEndN=0, samples=400, buffs={ ["Shield Block"]=up*400 },
    src={ ["Melee (white hits)"]={d=5000,school="Physical",kind="me"}, Revenge={d=2000,school="Physical",kind="me"} } })
  H.set("WARRIOR","Human",60,1400,0)
  function UnitHealthMax() return 6000 end
  function UnitArmor() return 7000, 7000 end
  function GetDodgeChance() return 12 end function GetParryChance() return 14 end
  function GetBlockChance() return 25 end function GetShieldBlock() return 150 end
  E[16] = item(2,"INVTYPE_WEAPON","One-Handed Swords",{"One-Hand","(60.0 damage per second)"})
  E[17] = item(3,"INVTYPE_SHIELD","Shields",{"Shield","2000 Armor","40 Block"})
  A.HandleSlash("profile protection")
  local key, prof = A.ActiveProfile(); local c = A.GetChar(prof); local w = A.Weights(key, prof, c)
  print(string.format("Shield Block %.0f%% -> blockv=%.2f blockp=%.2f sta=%.2f", up*100, w.blockv, w.blockp, w.sta))
end
print("errors", #A.Errs()); for _, e in ipairs(A.Errs()) do print(e) end
