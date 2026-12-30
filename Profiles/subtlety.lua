-- Subtlety Rogue profile (PROFILES.subtlety). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CalHook, Mix, ratingPer = ns.ARMOR_W, ns.CalHook, ns.Mix, ns.ratingPer

-- Subtlety Rogue (#236). Research and derivation: docs/profile-drafts/subtlety.md.
-- Hemorrhage builds combo points (210% weapon damage with a dagger in the main hand) and makes
-- the target take 40% more from Rupture and Garrote; Rupture is kept up at 5 combo points, Death
-- Mark (5 points, every 10 sec) stores part of your damage and releases it 6 sec later, capped;
-- Eviscerate takes the rest. Ghostly Strike every 20 sec lets Garrote be cast out of Stealth.
-- Bleeds ignore armor; Serrated Blades ignores 9% of it for the rest. Checked against WoWSims'
-- Forever "Subtlety Hemo" weights (12/8/31, wowforeverbislist.com, S1).
PROFILES.subtlety = {
  name = "Subtlety Rogue", class = "ROGUE", tree = 3, unit = "Attack Power",
  weapons = "dual", icon = "Ability_Stealth",
  agiCrit = 29, agiAP = 1,
  wdpsWhy = "white swings, Hemorrhage, Ghostly Strike and Shank use your weapons; bleeds, poisons, Eviscerate and Death Mark don't",
  -- caps = the hit table of the encounter the weights are for (Fury's tables: level 63 boss
  -- 8% / 6.5%, level 62 dungeon mobs 6% / 6%, your level 5% / 5%)
  defaultCaps = function(level)
    local F = PROFILES.fury
    local h = F.hitTable(level, F.ctxFor(level, CalHook.For("subtlety")))
    return { hit = h.miss, exp = h.dodge }
  end,
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T    fight length, sec (raid: WoWSims' 3 min default, sourced; others guesses)
  --   arm  share of physical damage left after the target's armor (guesses, as Assassination's:
  --        a debuffed raid boss keeps ~10%, mobs ~30%). Bleeds ignore armor.
  -- Every fight opens with a full Energy bar (+Vigor), spread over T. Rupture and Death Mark
  -- need a target that lives: a 25 sec solo mob still gets one Rupture (16 sec at 5 points).
  enc = {
    raid    = { T = 180, arm = 0.90 },
    dungeon = { T = 40,  arm = 0.70 },
    solo    = { T = 25,  arm = 0.70 },
  },
  encounter = function(c)
    local P, F, cal = PROFILES.subtlety, PROFILES.fury, c.cal
    local ctx = F.ctxFor(c.level, cal)
    local d = P.enc[ctx] or P.enc.solo
    if ctx == "raid" and (c.level or 0) < 60 then d = P.enc.dungeon end   -- a low-level "raid" is dungeon pulls
    local e = { ctx = ctx, tbl = F.hitTable(c.level, ctx) }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    return e
  end,

  -- { learned at level, value }. Eviscerate = average at 5 combo points, Sinister Strike = bonus
  -- damage, Instant Poison = average hit, Deadly Poison = one stack over 12 sec: Assassination's
  -- tables (1.12 at 60, Forever's rank 1 poisons, interpolated between). Rupture = total at 5
  -- combo points over 16 sec: Forever's rank 1 (87, warcraft.wiki.gg), the rest Classic-shaped
  -- guesses. Garrote = total over 18 sec: Classic's ranks (guess).
  -- Dec 7, 2026 tuning is in these tables and AP shares: Eviscerate +11%, Instant Poison +20%,
  -- Deadly Poison +35%
  EVIS = { {1,31},{8,64},{16,142},{24,231},{32,353},{40,531},{48,686},{56,841},{60,1063} },
  SS   = { {1,3},{6,6},{14,10},{22,15},{30,22},{38,33},{46,52},{54,68} },
  IP   = { {20,18},{28,36},{36,60},{44,86},{52,120},{60,156} },
  DP   = { {30,32},{38,70},{46,108},{54,146},{60,184} },
  RUPT = { {20,103},{28,177},{36,271},{44,389},{52,531},{60,684} },
  GAR  = { {14,170},{22,241},{30,333},{38,418},{46,545},{54,680} },
  rank = function(t, L)
    local v = 0
    for _, r in ipairs(t) do if L >= r[1] then v = r[2] end end
    return v
  end,
  -- What the sources don't fix (subtlety.md, open questions)
  assume = {
    hemo = 1.45, hemoDagger = 2.1, hemoBleed = 0.4,   -- Dec 7, 2026 (were 1, 1.45, 0.15)
    snd = 0.2,           -- Slice and Dice: +20% attack speed (1.12; Forever's tooltip unread), as Assassination
    sndCP = 2,           -- Slice and Dice refreshed with 2 combo points (as few as possible: Method)
    evisAP = 0.0333,       -- Eviscerate: 3% of Attack Power per combo point (TBC's), as Assassination
    ruptAP = 0.2832,       -- Rupture at 5 combo points: 24% of Attack Power over its 16 sec (TBC's; guess)
    garAP = 0.2124,        -- Garrote: 18% of Attack Power over 18 sec (TBC's; guess)
    ipAP = 0.18, dpAP = 0.081, poisonCrit = 1,   -- Assassination's fitted poison values
    dmStore = 0.6,       -- Death Mark at 5 combo points: stores 60% of your damage for 6 sec (bleeds twice) ...
    dmCap = 867, dmCapAP = 0.06,   -- ... released, at most 867 + 6% of Attack Power (+50% on Dec 7, 2026) (warcraft.wiki.gg, Forever)
  },

  input = function(c)
    local t = c.t
    local dual = (c.dualWield and (c.ohdps or 0) > 0) or false
    -- Hemorrhage and Ghostly Strike hit harder with a dagger in the main hand. Sets and WEAPON_KIND
    -- come after PROFILES, so the main hand is read here (a saved set's own link first)
    local dagger = false
    local l = (c.gear and c.gear[16]) or GetInventoryItemLink("player", 16)
    local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if l and f then
      local ok, _, _, sub, _, _, _, subID = pcall(f, l)
      dagger = (ok and (sub == "Daggers" or subID == 15)) or false
    end
    -- weapon speeds: read live inside a pcall, so a secret value in combat can't throw
    local sm, so = 1.8, 1.5
    if UnitAttackSpeed then
      local ok, a, b = pcall(function()
        local x, y = UnitAttackSpeed("player")
        return (x and x > 0) and x + 0 or nil, (y and y > 0) and y + 0 or nil
      end)
      if ok and a then sm = a end
      if ok and b then so = b end
    end
    local e = PROFILES.subtlety.encounter(c)
    local L = c.level or 60
    return {
      L = L, A = math.max(c.ap or 0, 0),
      Wm = c.wdps or 0, Wo = dual and (c.ohdps or 0) or 0,
      sm = sm, so = so, dual = dual, dagger = dagger,
      hit = c.hitNow or 0, exp = c.expNow or 0, crit = c.crit or 5, haste = 1,
      tbl = e.tbl, T = e.T, ctx = e.ctx, arm = e.arm,
      hemo = t("Hemorrhage"),                              -- 35 Energy, 145% weapon damage (210% dagger), 1 combo point
      gs = t("Ghostly Strike"),                            -- 40 Energy, 20 sec, 125% (180% dagger), 1 combo point; Garrote out of Stealth
      sb = t("Serrated Blades"),                           -- ignore 3% armor and +10% Rupture a rank
      opp = t("Opportunity"),                              -- +4% Garrote, Ambush and Backstab a rank
      init = t("Initiative"),                              -- Garrote: an extra combo point (certain at 3/3)
      dd = t("Dirty Deeds"),                               -- Garrote -10 Energy a rank (Classic's; guess) and from the front
      bk = t("Boot Knife"),                                -- Shank: 20% a rank to add 2 combo points
      dm = (t("Death Mark") > 0 and L >= 40) and 1 or 0,
      shank = (L >= 24 and dual) and 1 or 0,               -- off hand, 50% weapon damage, 10 sec, +15 Energy
      snd = (L >= 10) and 1 or 0,
      leth = t("Lethality"),                               -- +10% builder crit damage a rank
      rs = t("Relentless Strikes"),                        -- 4% per combo point a rank: 25 Energy back
      ruth = t("Ruthlessness"),                            -- 20% a rank: a finisher leaves a combo point
      isnd = t("Improved Slice and Dice"),                 -- +15% duration a rank
      es = t("Efficient Strikes"),                         -- Sinister Strike -3 / -5 Energy
      dws = t("Dual Wield Specialization"),                -- +25% off-hand damage a rank
      vigor = t("Vigor"),                                  -- +5 max Energy a rank
    }
  end,

  -- Damage per second for an input table i: the total, the flat part (grows with neither Attack
  -- Power nor weapon damage), and the parts.
  model = function(i)
    local P = PROFILES.subtlety
    local S, tb = P.assume, i.tbl
    local max, min = math.max, math.min
    local L, A = i.L, i.A
    local mY, dg, g, gl, cs = tb.miss, tb.dodge, tb.glance, tb.gloss, tb.supp
    local d = max(dg - i.exp, 0) / 100
    local my = max(mY - i.hit, 0) / 100                       -- abilities
    local mw = i.dual and max(mY + 19 - i.hit, 0) / 100 or my -- white swings
    local land, landW = 1 - my - d, 1 - mw - d
    local ce = max(i.crit - cs, 0) / 100
    local cw = min(ce, max(1 - mw - d - g, 0))
    local Mw = 1 - mw - d - gl * g + cw
    local ohm = 0.5 * (1 + 0.25 * i.dws)
    -- armor: Serrated Blades ignores 3% of it a rank; bleeds ignore all of it
    local arm = 1 - (1 - i.arm) * (1 - 0.03 * i.sb)
    local H = (1 + S.snd * i.snd) * i.haste
    local rM, rO = H / i.sm, i.dual and H / i.so or 0
    local white = rM * (i.Wm + A / 14) * i.sm * Mw + rO * (i.Wo + A / 14) * i.so * ohm * Mw
    local norm = i.dagger and 1.7 or 2.4
    local nM = i.Wm * i.sm + A / 14 * norm                    -- one normalized main-hand strike
    local lk = 1 + 0.1 * i.leth
    -- builder: Hemorrhage, else Sinister Strike
    local bCost, bHit, bFlat
    if i.hemo > 0 then
      local k = (i.dagger and S.hemoDagger or S.hemo) * (1 + lk * ce) * land
      bHit, bFlat, bCost = nM * k, 0, 35
    else
      local ssB = P.rank(P.SS, L)
      local k = (1 + lk * ce) * land
      bHit, bFlat = (nM + ssB) * k, ssB * k
      bCost = 45 - ({ 0, 3, 5 })[min(i.es, 2) + 1]
    end
    -- Ghostly Strike every 20 sec, and the Garrote it allows (Method's rotation)
    local gsR = (i.gs > 0) and 1 / 20 or 0
    local GSd = gsR * nM * (i.dagger and 1.8 or 1.25) * (1 + ce) * land
    local garB = P.rank(P.GAR, L)
    local gaR = (gsR > 0 and garB > 0) and gsR or 0
    local shR = i.shank * 0.1
    local fixE = gsR * 40 + gaR * (50 - 10 * min(i.dd, 2))
    local cpF = gsR * land + gaR * land * (1 + i.init / 3) + shR * (1 - d) * 0.2 * i.bk * 2
    -- finishers: Slice and Dice at 2 points, Rupture kept up at 5, Death Mark at 5 every 10 sec, Eviscerate the rest
    local r = 0.2 * i.ruth
    local rsBack = 5 * 0.04 * i.rs * 25                       -- Relentless Strikes on a 5-point finisher
    local sCP = S.sndCP
    local sDur = (6 + 3 * sCP) * (1 + 0.15 * i.isnd)
    local s = i.snd / sDur
    local sC = (25 - sCP * 0.04 * i.rs * 25) / max(land, 0.01)
    local need = max(sCP - r, 0)
    local ruR = (L >= 20) and 1 / 16 or 0
    local dmR = i.dm / 10
    -- a finisher that misses or is dodged keeps its combo points but not its Energy: it is cast
    -- again, so a missed finisher costs Energy, not damage
    local evC = (35 - rsBack) / max(land, 0.01)
    local fin5 = (25 - rsBack) / max(land, 0.01)              -- Rupture and Death Mark
    -- Energy a second: 10 (haste speeds it up in Forever, as Assassination), Shank's +15 for 5
    -- every 10 sec, the opening bar over the fight
    local R = 10 * i.haste + shR * 10 + (100 + 5 * i.vigor) / max(i.T, 1)
    -- x builders a second; F 5-point finishers a second take what Slice and Dice leaves.
    -- Energy: x * bCost + fixE + s * sC + F * avgC = R, F = (x * land + cpF - s * need) / (5 - r)
    local avgC, x, F, ru, dm, ev = fin5, 0, 0, 0, 0, 0
    for _ = 1, 8 do
      x = (R - fixE - s * sC - avgC * (cpF - s * need) / (5 - r)) / (bCost + avgC * land / (5 - r))
      x = max(x, 0)
      F = max(x * land + cpF - s * need, 0) / (5 - r)
      ru = min(ruR, F)
      dm = min(dmR, F - ru)
      ev = F - ru - dm
      avgC = (F > 0) and ((ru + dm) * fin5 + ev * evC) / F or fin5
    end
    -- bleeds: no armor, no crit; Hemorrhage's debuff (+40% Rupture and Garrote, 15 sec) by uptime
    local hU = (i.hemo > 0) and min(1, x * land * 15) or 0
    local bleedK = 1 + S.hemoBleed * hU
    -- the last Rupture and Garrote of a fight run past it: about half their length is lost per fight
    local Tf = max(i.T, 1)
    local ruptB = P.rank(P.RUPT, L)
    local ruK = max(0, 1 - 8 / Tf) * (1 + 0.1 * i.sb) * bleedK
    local gaK = max(0, 1 - 9 / Tf) * (1 + 0.04 * i.opp) * bleedK * land
    local RUd = ru * (ruptB + S.ruptAP * A) * ruK
    local GAd = gaR * (garB + S.garAP * A) * gaK
    local evB = P.rank(P.EVIS, L)
    local evK = 1 + ce
    local EVd = ev * (evB + S.evisAP * 5 * A) * evK
    local Bd = x * bHit
    local SHd = shR * 0.5 * (i.Wo * i.so + A / 14 * (i.so < 2 and 1.7 or 2.4)) * ohm * (1 + ce) * (1 - d)
    -- poisons: Instant on the main hand (from 20), Deadly on the off hand (from 30; Instant before)
    local pk = 1 + S.poisonCrit * ce
    local hM = rM * landW + (x + gsR) * land
    local hO = rO * landW + shR * (1 - d)
    local ipD = (L >= 20) and P.rank(P.IP, L) + S.ipAP * A or 0
    local IPd = hM * ipD * 0.2 * pk
    local DPd, dpFlat = 0, 0
    if L >= 30 then
      -- each landed application adds a stack (up to 5) and refreshes them all for 12 sec, so the
      -- stacks only fall off after 12 sec without one; the first 5 / rate sec ramp up
      local ra = hO * 0.3
      local stacks = (ra > 0) and 5 * (1 - math.exp(-12 * ra)) * max(0, 1 - 2.5 / (ra * max(i.T, 1))) or 0
      DPd = stacks * (P.rank(P.DP, L) + S.dpAP * A) / 12 * pk
      dpFlat = stacks * P.rank(P.DP, L) / 12 * pk
    else
      IPd = IPd + hO * ipD * 0.2 * pk
    end
    local phys = (white + Bd + GSd + EVd + SHd) * arm
    local bleed = RUd + GAd
    -- Death Mark: 60% of 6 sec of damage stored (bleeds twice), released up to its cap. The
    -- tooltip says the cap grows with crit too: taken as one crit roll on the release (guess).
    local DMd = 0
    if dm > 0 then
      local stored = S.dmStore * 6 * (phys + IPd + DPd + 2 * bleed)
      local cap = (S.dmCap + S.dmCapAP * A) * (1 + ce)
      DMd = dm * min(stored, cap)
    end
    local T = phys + bleed + IPd + DPd + DMd
    local ipFlat = (ipD > 0) and IPd * P.rank(P.IP, L) / ipD or 0
    local flat = (bFlat * x + evB * evK * ev) * arm + ru * ruptB * ruK
      + gaR * garB * gaK + ipFlat + dpFlat + dm * S.dmCap * (1 + ce)
    return T, flat, { white = white * arm, builder = Bd * arm, gs = GSd * arm, evis = EVd * arm, shank = SHd * arm,
      rupt = RUd, gar = GAd, dm = DMd, ip = IPd, dp = DPd, builders = x, ruptures = ru, marks = dm, evisc = ev,
      hemoUp = hU }
  end,

  weights = function(c, manaW)
    local P = PROFILES.subtlety
    local i = P.input(c)
    local L, tb = i.L, i.tbl
    local function at(k, v)
      local j = {}
      for a, b in pairs(i) do j[a] = b end
      j[k] = v
      return (P.model(j))
    end
    local T0, flat, parts = P.model(i)
    local dA = (at("A", i.A + 10) - T0) / 10
    if not (dA > 0) then dA = 1 / 14 end
    local D = math.max(T0 / dA, 50)
    local capY, dg = tb.miss, tb.dodge
    local h0, e0 = math.min(i.hit, capY - 1), math.min(i.exp, dg - 1)
    local hitp = (at("hit", h0 + 1) - at("hit", h0)) / dA
    local expp = (at("exp", e0 + 1) - at("exp", e0)) / dA
    local critp = (at("crit", i.crit + 1) - T0) / dA
    local hasteP = (at("haste", 1.01) - T0) / dA
    local wdps = (at("Wm", i.Wm + 1) - T0) / dA
    local ohdps
    if i.dual then
      ohdps = (at("Wo", i.Wo + 1) - T0) / dA
    elseif L >= 10 then
      -- one weapon: what an off hand would add (white swings, Shank, Deadly Poison), priced on a
      -- dual-wield copy holding a 1.5 sec off hand of 80% the main hand's DPS
      local j = {}
      for a, b in pairs(i) do j[a] = b end
      j.dual, j.so, j.Wo, j.shank = true, 1.5, 0.8 * i.Wm, (L >= 24) and 1 or 0
      local o0 = P.model(j)
      j.Wo = j.Wo + 1
      ohdps = math.max((P.model(j) - o0) / dA, 0)
    else
      ohdps = 0
    end
    -- past the ability cap, dual-wield white swings miss up to 19% more
    local soft = false
    if i.dual then
      local hs = math.min(math.max(i.hit, capY), capY + 18)
      local gain = (at("hit", hs + 1) - at("hit", hs)) / dA
      soft = { extra = 19, factor = (hitp > 0) and math.max(0, gain / hitp) or 0 }
    end
    c.subSoft = soft
    local w = {
      ap = 1, str = 1,                                       -- rogues: 1 Attack Power per Strength
      agi = 1 + critp / 29 + 2 * ARMOR_W,
      wdps = wdps, ohdps = ohdps,
      critp = critp, critr = critp / ratingPer(14, L),
      hitp = hitp, hitr = hitp / ratingPer(10, L),
      expp = expp, expr = expp / ratingPer(10, L),
      haster = hasteP / ratingPer(10, L),
      sta = 0.15, armor = ARMOR_W, spi = 0.02,
      int = 0, mp5 = 0, sp = 0, pierce = 0,                  -- Energy, not mana
    }
    return w, D, { soft = soft or nil, flat = (T0 > 0) and flat / T0 or 0, parts = parts, dmg = T0,
      enc = i.ctx, T = i.T, miss = capY, dodge = dg, hemo = i.hemo > 0, dagger = i.dagger }
  end,
  talentHit = function(c) return c.t("Precision") end,
  talentExp = function(c) return c.t("Weapon Expertise") end,
  softHit = function(c)
    if c.subSoft == nil then PROFILES.subtlety.weights(c, 0) end
    return c.subSoft or nil
  end,
  damageParts = function(c)
    local _, _, x = PROFILES.subtlety.weights(c, 0)
    local p = x.parts
    return { { "White swings", p.white, "gold" }, { x.hemo and "Hemorrhage" or "Sinister Strike", p.builder, "orange" },
      { "Rupture", p.rupt, "green" }, { "Garrote", p.gar, "green" }, { "Death Mark", p.dm, "purple" },
      { "Eviscerate", p.evis, "purple" }, { "Ghostly Strike", p.gs, "blue" }, { "Shank", p.shank, "blue" },
      { "Instant Poison", p.ip, "teal" }, { "Deadly Poison", p.dp, "teal" } }, x.dmg,
      "Rupture and Garrote ignore armor and can't crit; Death Mark's release is capped, so past the cap more damage doesn't add to it."
  end,
}
