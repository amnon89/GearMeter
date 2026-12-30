-- Arms Warrior profile (PROFILES.arms). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CalHook, KnowsSpell, Mix, Uptime, ratingPer = ns.ARMOR_W, ns.CalHook, ns.KnowsSpell, ns.Mix, ns.Uptime, ns.ratingPer

------------------------------------------------------------------------
-- Arms Warrior: a two-hander, Mortal Strike, Slam (Improved Slam: no swing delay), Overpower
-- from dodges and Bloodthrill (needs Rend up), Spearing Strike, Heroic Strike with spare Rage,
-- Execute below 20%, Deep Wounds, Weaponmaster. Research, sources and the comparison with
-- published weights: docs/profile-drafts/arms.md (MythicSim's Forever Arms weights, 32/18/1).
--
-- Same method and Rage rules as Fury (the hit tables, ctxFor, Heroic Strike and Execute ranks
-- are Fury's): damage per second before armor, each weight the extra damage from one point
-- over the extra damage from 1 Attack Power. Rage pays for Rend, Overpower, Slam, Mortal
-- Strike and Whirlwind in that order (Spearing Strike is free and gives Rage); what's left goes to Heroic Strike, and
-- in the last 20% of a fight everything goes to Execute. Short of Rage, the last ones drop.
------------------------------------------------------------------------
PROFILES.arms = {
  msMul = 1.5,                        -- Mortal Strike weapon damage (Dec 15, 2026; was 1.0)
  spear = { rage = 15, cd = 15 },     -- Spearing Strike: Rage gained (negative: cost), cooldown (Dec 15, 2026)
  name = "Arms Warrior", class = "WARRIOR", tree = 1, unit = "Attack Power",
  weapons = "2h", icon = "Ability_Warrior_SavageBlow",
  agiCrit = 20,
  wdpsWhy = "white swings, Mortal Strike, Slam, Overpower and Deep Wounds all use your weapon; Execute doesn't",
  defaultCaps = function(level)
    local F = PROFILES.fury
    local h = F.hitTable(level, F.ctxFor(level, CalHook.For("arms")))
    return { hit = h.miss, exp = h.dodge }
  end,
  -- Encounters until the Combat tab has measured yours (T sourced for raid: MythicSim's 3 min;
  -- the rest guesses, as Fury's). tgt: enemies in reach (a dungeon pack keeps two, guess):
  -- Sweeping Strikes and Whirlwind use it.
  enc = {
    raid    = { T = 180, charge = false, hurt = 0, tgt = 1, wf = 0.2 },
    dungeon = { T = 40,  charge = true,  hurt = 0, tgt = 2, wf = 0 },
    solo    = { T = 25,  charge = true,  hurt = 1, tgt = 1, wf = 0 },
  },
  encounter = function(c)
    local P, F, cal = PROFILES.arms, PROFILES.fury, c.cal
    local ctx = F.ctxFor(c.level, cal)
    local d = P.enc[ctx] or P.enc.solo
    if ctx == "raid" and (c.level or 0) < 60 then d = P.enc.dungeon end   -- a low-level "raid" is dungeon pulls
    local e = { ctx = ctx, tbl = F.hitTable(c.level, ctx) }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    return e
  end,
  -- { learned at level, bonus damage }. Mortal Strike: ForeverDB's tooltip gives rank 1 (+85);
  -- ranks 2-4 are Classic's (guess). Slam, Overpower, Rend: Classic's ranks (Forever's values
  -- not published). Rend = { level, total damage, seconds }.
  MS_RANKS = { {40,85},{48,110},{54,135},{60,160} },
  SLAM_RANKS = { {30,32},{38,43},{46,68},{54,87} },
  OP_RANKS = { {12,5},{28,15},{44,25},{60,35} },
  REND_RANKS = { {4,15,9},{10,28,12},{20,45,15},{30,66,18},{40,98,21},{50,126,21},{60,147,21} },
  -- Rage costs and cooldowns. Sourced: Overpower 5 Rage, Spearing Strike generates 15 Rage / 15 sec (Dec 2026),
  -- Slam 15 Rage / 15 sec (-2.5 sec per Improved Slam rank), Mortal Strike 6 sec, Whirlwind
  -- 10 sec (SixtySim, ForeverDB). Guesses (Classic): Mortal Strike 30, Rend 10, Overpower 5 sec.
  cost = { ms = 30, slam = 15, op = 5, rend = 10, ww = 25, sweep = 30 },
  assume = {
    execute = 0.2, execExtra = 20, ibrRage = 0.083,   -- as Fury's
    rsRage = 4 * 5 / 15,  -- Reckless Swings on every cooldown: ForeverDB's Arms priority puts it first
    sweepCD = 30,        -- Sweeping Strikes: next 5 melee hits copied, every 30 sec (Classic; guess)
  },
  lookup = function(list, L, i)
    local v
    for _, r in ipairs(list) do if L >= r[1] then v = r end end
    return v and v[i or 2] or 0, v
  end,

  input = function(c)
    local t = c.t
    local dual = (c.dualWield and (c.ohdps or 0) > 0) or false
    local twoH, sword = false, false
    local l = (c.gear and c.gear[16]) or GetInventoryItemLink("player", 16)
    local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if l and f then
      local ok, _, _, sub, loc, _, _, subID = pcall(f, l)
      if ok then
        twoH = loc == "INVTYPE_2HWEAPON"
        sword = subID == 7 or subID == 8 or (subID == nil and type(sub) == "string" and sub:find("Sword") ~= nil)
      end
    end
    if not l then twoH = not dual end   -- nothing to read (a saved set): Arms means a two-hander
    local sm, so = twoH and 3.6 or 2.6, 2.5
    if UnitAttackSpeed then
      local ok, a, b = pcall(function()
        local x, y = UnitAttackSpeed("player")
        return (x and x > 0) and x + 0 or nil, (y and y > 0) and y + 0 or nil
      end)
      if ok and a then sm = a end
      if ok and b then so = b end
    end
    local e = PROFILES.arms.encounter(c)
    local L = c.level or 60
    return {
      L = L, A = math.max(c.ap or 0, 0),
      Wm = c.wdps or 0, Wo = dual and (c.ohdps or 0) or 0,
      sm = sm, so = so, dual = dual, twoH = twoH,
      hit = c.hitNow or 0, exp = c.expNow or 0, crit = c.crit or 5,
      haste = 1, fu = 1,
      tbl = e.tbl, T = e.T, ctx = e.ctx, hurt = e.hurt, tgt = e.tgt, wf = e.wf or 0,
      start = (e.charge and KnowsSpell("Charge")) and (9 + 3 * t("Improved Charge")) or 0,
      ww = KnowsSpell("Whirlwind"),
      ms = t("Mortal Strike"),                            -- 150% normalized weapon + 160 at rank 4, 6 sec
      isl = t("Improved Slam"),                           -- Slam: -2.5 sec cooldown and -0.25 sec cast per rank; 2/2: no swing delay
      iop = t("Improved Overpower"),                      -- +25% Overpower crit per rank
      bth = t("Bloodthrill"),                             -- 10% per rank: a main-hand swing on a Rended target allows Overpower
      spear = t("Spearing Strike"),                       -- 75% normalized weapon damage, +15 Rage, 15 sec
      ss = t("Sweeping Strikes"),
      ir = t("Improved Rend"),                            -- +35% Rend at 3/3
      wm = sword and t("Weaponmaster") or 0,              -- swords: 1% per rank of an extra swing per hit
      fl = t("Flurry"), dws = t("Dual Wield Specialization"),
      uw = t("Unbridled Wrath"), imp = t("Impale"), dwd = t("Deep Wounds"),
      ihs = t("Improved Heroic Strike"), ie = t("Improved Execute"),
      rs = t("Reckless Swings"), am = t("Anger Management"), ibr = t("Improved Berserker Rage"),
    }
  end,

  -- Damage per second before armor for input i: total, the flat part, the parts.
  model = function(i)
    local P, F = PROFILES.arms, PROFILES.fury
    local S, tb, C = P.assume, i.tbl, P.cost
    local max, min = math.max, math.min
    local L = i.L
    local mY, dg, g, gl, cs = tb.miss, tb.dodge, tb.glance, tb.gloss, tb.supp
    local d = max(dg - i.exp, 0) / 100
    local my = max(mY - i.hit, 0) / 100
    local mwM = i.dual and max(mY + 19 - i.hit, 0) / 100 or my
    local mwO = max(mY + 19 - i.hit, 0) / 100
    local ce = max(i.crit - cs, 0) / 100
    local cwM = min(ce, max(1 - mwM - d - g, 0))
    local cwO = min(ce, max(1 - mwO - d - g, 0))
    local cb = 1 + 0.1 * i.imp
    local land = 1 - my - d                                     -- a yellow strike lands
    local My = land * (1 + cb * ce)
    local MwM = 1 - mwM - d - gl * g + cwM
    local MwO = 1 - mwO - d - gl * g + cwO
    local U = min(1, (1 - (1 - ce) ^ 3) * i.fu)
    local H = (1 + 0.1 * i.fl * U) * i.haste
    local A = i.A
    local ns = i.twoH and 3.3 or 2.4
    local sM = i.sm * (i.Wm + A / 14)                           -- a main-hand swing (Slam, Heroic Strike)
    local nM = i.Wm * i.sm + A / 14 * ns                        -- a normalized strike (MS, Overpower, Spearing, WW)
    local ohm = 0.5 * (1 + 0.05 * i.dws)
    local sO = i.dual and i.so * (i.Wo + A / 14) * ohm or 0
    local landM = 1 - mwM - d
    local landO = i.dual and (1 - mwO - d) or 0
    -- Slam without Improved Slam 2/2 holds the next swing for its cast (it's only used with 1+)
    local ef = (L >= 24) and S.execute or 0                     -- the Execute phase's share of the fight
    local slamOn = i.isl > 0 and L >= 30
    local slamCD = 15 - 2.5 * i.isl
    local hold = (slamOn and i.isl < 2) and (1 - ef) * (1.5 - 0.25 * i.isl) / slamCD or 0   -- no Slam below 20%
    -- Weaponmaster (sword): an extra main-hand swing per landed white swing, 1% per rank
    -- Windfury Totem in a raid (both SixtySim's and MythicSim's raid sims have it): 20% of landed
    -- main-hand swings add one more, which makes Rage too (Nov 16 hotfix). Its +AP is left out.
    local xw = 1 + (0.01 * i.wm + i.wf) * landM
    local rM = H / i.sm * (1 - hold) * xw
    local rO = i.dual and H / i.so or 0
    local k2 = i.twoH and 4.5 / 3.46 or 1
    local gen = 3.46 * k2 * i.sm * rM * (landM + cwM)
      + (i.dual and 1.73 * (1 + 0.1 * i.dws) * H * (landO + cwO) or 0)
      + 0.12 * i.uw * (rM * landM + rO * landO)
      + i.am / 3 + (L >= 10 and 1 / 3 or 0)
      + S.rsRage * i.rs + S.ibrRage * i.ibr
      + i.hurt + i.start / max(i.T, 1)
    -- Spearing Strike: on cooldown, free, and gives 15 Rage (Dec 2026)
    local spOn, spRage = i.spear > 0 and L >= 25, P.spear.rage
    local spRate = (spOn and spRage > 0) and 1 / P.spear.cd or 0
    gen = gen + spRage * spRate
    -- the rotation, in priority order, while the target is above 20%
    local R = gen
    local function take(maxRate, cost)
      local r = (maxRate > 0) and min(maxRate, max(R, 0) / cost) or 0
      R = R - r * cost
      return r
    end
    -- Sweeping Strikes first on a pack (30 Rage every 30 sec: Classic's, guess)
    local ssRate = take((i.ss > 0 and i.tgt >= 2) and 1 / S.sweepCD or 0, C.sweep)
    local rend, rendL = P.lookup(P.REND_RANKS, L, 2)
    local rendRate = take(rend > 0 and 1 / rendL[3] or 0, C.rend)
    local rendUp = rendL and min(1, rendRate * rendL[3]) or 0
    -- Overpower: offered by a dodge of any of your attacks, or by Bloodthrill on a Rended target
    local opB = P.lookup(P.OP_RANKS, L)
    local swingsY = (i.ms > 0 and L >= 40 and 1 / 6 or 0) + (slamOn and 1 / slamCD or 0)
    local offers = d * (rM + rO + swingsY) + 0.1 * i.bth * rendUp * rM * landM
    -- 5 sec cooldown; an offer during it waits (the window lasts 5 sec), so after each Overpower
    -- the next comes at the cooldown's end if one was offered meanwhile, else at the next offer
    local opMax = (offers > 1e-9) and 1 / (5 + math.exp(-5 * offers) / offers) or 0
    local opRate = take(opB > 0 and opMax or 0, C.op)
    local slamRate = take(slamOn and 1 / slamCD or 0, C.slam)
    local msRate = take((i.ms > 0 and L >= 40) and 1 / 6 or 0, C.ms)
    if spOn and spRage <= 0 then spRate = take(1 / P.spear.cd, -spRage) end   -- a cost (before Dec 2026)
    local wwRate = take((i.ww and i.tgt >= 2) and 1 / 10 or 0, C.ww)   -- Berserker Stance: packs only
    local E = R                                                 -- spare Rage per second (negative: short)
    local hsB = P.lookup(F.HS_RANKS, L)
    local hsC = (15 - i.ihs) + 3.46 * k2 * i.sm * (landM + cwM)
    local hsRate = (E > 0) and min(E / hsC, rM) or 0
    local fh = hsRate / max(rM, 1e-9)
    local up = 1 - ef                                           -- the rotation's share of the fight
    local opCrit = min(1, ce + 0.25 * i.iop)
    local MHw = rM * (1 - fh * up) * sM * MwM
    local OHw = rO * sO * MwO
    local HSd = up * hsRate * (hsB + sM) * My
    local MSb, SLb = P.lookup(P.MS_RANKS, L), P.lookup(P.SLAM_RANKS, L)
    local MSd = up * msRate * (P.msMul * nM + MSb) * My
    local SLd = up * slamRate * (sM + SLb) * My
    local OPd = up * opRate * (nM + opB) * (1 - my) * (1 + cb * opCrit)   -- Overpower can't be dodged
    local SPd = up * spRate * 0.75 * nM * My
    local WWd = up * wwRate * nM * i.tgt * My
    local REd = up * rendRate * rend * (1 + 0.35 * i.ir / 3) * land * tb.bleed
    -- Execute: all Rage in the last 20%, flat damage (no Attack Power)
    local EXd = 0
    local _, ex = P.lookup(F.EXEC_RANKS, L)
    if ef > 0 and ex then
      local cost = 15 - 2.5 * i.ie
      EXd = ef * max(gen, 0) * (ex[2] + ex[3] * S.execExtra) / (cost + S.execExtra) * My
    end
    -- Weaponmaster (sword) from yellow strikes: extra swings, damage only
    local yl = up * (msRate + slamRate + spRate + hsRate + wwRate) * land + up * opRate * (1 - my)
    local XWd = 0.01 * i.wm * yl * sM * MwM
    -- Sweeping Strikes: on two or more targets, the next 5 landed hits copied every 30 sec
    local hits = rM * landM + rO * landO + yl
    local SWd = 0
    if ssRate > 0 and hits > 0 then
      SWd = up * min(1, 5 * ssRate / hits) * (MHw + OHw + HSd + MSd + SLd + OPd + SPd)
    end
    -- Deep Wounds: each crit bleeds 20% per rank of the main hand's average damage; ignores armor
    local critsM = rM * (1 - fh * up) * cwM + ce * yl + up * opRate * (1 - my) * (opCrit - ce) + ce * land * ef * math.max(gen, 0) / (15 - 2.5 * i.ie + S.execExtra)
    local critsO = rO * cwO
    local DWd = 0.2 * i.dwd * tb.bleed * (critsM * i.Wm * i.sm + critsO * i.Wo * i.so)
    local T = MHw + OHw + HSd + MSd + SLd + OPd + SPd + WWd + REd + EXd + XWd + SWd + DWd
    local flat = up * (hsRate * hsB * My + msRate * MSb * My + slamRate * SLb * My + opRate * opB * (1 - my) * (1 + cb * opCrit))
      + REd + EXd
    return T, flat, { white = MHw + OHw + XWd, ms = MSd, slam = SLd, op = OPd, spear = SPd, ww = WWd, rend = REd,
      hs = HSd, ex = EXd, dw = DWd, sweep = SWd, rage = E, gen = gen }
  end,

  weights = function(c, manaW)
    local P = PROFILES.arms
    local i = P.input(c)
    local L, tb = i.L, i.tbl
    local ce0 = math.max(i.crit - tb.supp, 0) / 100
    local U0 = 1 - (1 - ce0) ^ 3
    if i.fl > 0 and U0 > 0.01 then i.fu = Uptime(c, "Flurry", U0) / U0 end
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
    else
      ohdps = (L >= 20) and wdps * 0.5 * (1 + 0.05 * i.dws) * 1.08 or 0
    end
    -- dual-wielding: white swings keep missing for 19% past the ability cap
    local soft = false
    if i.dual then
      local hs = math.min(math.max(i.hit, capY), capY + 18)
      local gain = (at("hit", hs + 1) - at("hit", hs)) / dA
      soft = { extra = 19, factor = (hitp > 0) and math.max(0, gain / hitp) or 0 }
    end
    c.armsSoft = soft
    local w = {
      ap = 1, str = 2,
      agi = critp / 20 + 2 * ARMOR_W,
      wdps = wdps, ohdps = ohdps,
      critp = critp, critr = critp / ratingPer(14, L),
      hitp = hitp, hitr = hitp / ratingPer(10, L),
      expp = expp, expr = expp / ratingPer(10, L),
      haster = hasteP / ratingPer(10, L),
      sta = 0.15, armor = ARMOR_W, spi = 0.02,
      int = 0, mp5 = 0, sp = 0, pierce = 0,                     -- Rage, not mana
    }
    return w, D, { soft = soft or nil, flat = (T0 > 0) and flat / T0 or 0, parts = parts, dmg = T0,
      enc = i.ctx, T = i.T, miss = capY, dodge = dg, flurry = U0, tgt = i.tgt }
  end,

  softHit = function(c)
    if c.armsSoft == nil then PROFILES.arms.weights(c, 0) end
    return c.armsSoft or nil
  end,

  damageParts = function(c)
    local _, _, x = PROFILES.arms.weights(c, 0)
    local p = x.parts
    return { { "White swings", p.white, "gold" }, { "Mortal Strike", p.ms, "orange" }, { "Slam", p.slam, "teal" },
      { "Overpower", p.op, "blue" }, { "Execute", p.ex, "purple" }, { "Deep Wounds", p.dw, "green" },
      { "Rend", p.rend, "green" }, { "Spearing Strike", p.spear, "teal" }, { "Heroic Strike", p.hs, "blue" },
      { "Whirlwind", p.ww, "orange" }, { "Sweeping Strikes", p.sweep, "gold" } }, x.dmg,
      "Execute doesn't use your weapon or Attack Power. Hit, expertise, crit and haste also make Rage: short of it, Whirlwind and Heroic Strike are the first to go."
  end,
}
