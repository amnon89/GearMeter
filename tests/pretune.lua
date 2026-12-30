-- Puts a profile's tuned constants back to what they were before the Dec 2026 class tuning.
-- The sim comparisons and draft reference numbers in the pinned tests predate that tuning, so
-- they check the model on the data they were made with. The tuned values themselves are
-- checked against Blizzard's numbers, by hand, in run291-dec2026-tuning.lua.
local function set(t, new) for k, v in pairs(new) do t[k] = v end end
local BEFORE = {
  arcane = function(p)
    set(p.BASE, { ab = 550, am = 612, py = 691, fx = 1056, fbl = 620, ig = 620 }); p.awMul = 1
  end,
  discipline = function(p)
    p.K.soulWarding = 0.15
    p.RANKS["Power Word: Shield"] = { {6,44,0.1}, {12,86,0.1}, {18,154,0.1}, {24,226,0.1}, {30,291,0.1},
      {36,368,0.1}, {42,470,0.1}, {48,591,0.1}, {54,749,0.1}, {60,928,0.1} }
    p.RANKS["Penance"] = { {30,133,0.19}, {40,208,0.19}, {50,279,0.19}, {60,425,0.19} }
  end,
  bear = function(p)
    set(p.K.maul, { threat = 1.75 }); set(p.K.bite, { threat = 3 })
    set(p.K.lace, { stack = 0.1, threat = 10 / 3, dotThreat = 10 / 3 }); p.K.hpPerSta = 10
  end,
  arms = function(p) p.msMul = 1; p.spear = { rage = -15, cd = 20 } end,
  holypaladin = function(p)
    p.RANKS.HS = { {30,114,0.429,160}, {40,156,0.429,225}, {48,230,0.429,275}, {56,320,0.429,325} }
    p.RANKS.LV = { {40,324,0.143,730}, {50,514,0.143,1000}, {60,704,0.143,1340} }
    set(p.K.oathPer, { HL = 6.67, FoL = 1.92, HS = 3.83 }); p.K.illum = 0.5
  end,
  protpaladin = function(p)
    set(p.K.seal, { base = 0.6, coef = 0.1 }); set(p.K.shield, { base = 3.68, coef = 0.05 })
    set(p.K.judge, { base = 2.0, coef = 0.429 }); p.K.rfAll = 1
  end,
  subtlety = function(p)
    p.EVIS = { {1,28},{8,58},{16,128},{24,208},{32,318},{40,478},{48,618},{56,758},{60,958} }
    p.IP = { {20,15},{28,30},{36,50},{44,72},{52,100},{60,130} }
    p.DP = { {30,24},{38,52},{46,80},{54,108},{60,136} }
    p.RUPT = { {20,87},{28,150},{36,230},{44,330},{52,450},{60,580} }
    p.GAR = { {14,144},{22,204},{30,282},{38,354},{46,462},{54,576} }
    set(p.assume, { evisAP = 0.03, ruptAP = 0.24, garAP = 0.18, ipAP = 0.15, dpAP = 0.06,
      dmCap = 578, dmCapAP = 0.04, hemo = 1, hemoDagger = 1.45, hemoBleed = 0.15 })
  end,
}
return function(A, key) BEFORE[key](A.PROFILES[key]) end
