-- Fury Warrior profile (PROFILES.fury). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CalHook, KnowsSpell, Mix, Uptime, ratingPer, DB = ns.ARMOR_W, ns.CalHook, ns.KnowsSpell, ns.Mix, ns.Uptime, ns.ratingPer, ns.DB

------------------------------------------------------------------------
-- Fury Warrior: dual-wield, Bloodthirst + Whirlwind, Heroic Strike with spare Rage, Execute
-- below 20%, Deep Wounds. Research and the comparison with published weights:
-- docs/profile-drafts/fury.md (MythicSim's Forever Fury weights, 18/31/2).
--
-- The model works out damage per second (before armor) from the hit table, the Rage budget
-- and the rotation. Each weight is the extra damage from one more point of that stat divided
-- by the extra damage from 1 Attack Power, so weights are in Attack Power units. D = damage /
-- (damage per Attack Power), so D / 100 is the score per +1% damage.
--
-- Rage: Forever normalizes white-hit Rage (3.46 x weapon speed per main-hand hit, 4.5 for a
-- two-hander, half for the off hand, double on a crit), so Rage per second depends on swings
-- landed, not damage. Hit, expertise, crit and haste make Rage; Strength and weapon damage
-- don't. Bloodthirst and Whirlwind are paid first; the rest goes to Heroic Strike, or to
-- Execute in the last 20% of a fight. Short of Rage, Bloodthirst and Whirlwind go out less.
------------------------------------------------------------------------
PROFILES.fury = {
  name = "Fury Warrior", class = "WARRIOR", tree = 2, unit = "Attack Power",
  weapons = "dual", icon = "Ability_Warrior_InnerRage",
  agiCrit = 20,          -- Agility gives warriors crit (20 per 1%) and armor, no Attack Power
  wdpsWhy = "white swings, Heroic Strike and Whirlwind use your weapon; Bloodthirst and Execute don't",
  -- The caps are the hit table of the encounter the weights are for (a dungeon pull at 60 is
  -- level 62 mobs: 6% / 6%, not a boss's 8% / 6.5%).
  defaultCaps = function(level)
    local P = PROFILES.fury
    local h = P.hitTable(level, P.ctxFor(level, CalHook.For("fury")))
    return { hit = h.miss, exp = h.dodge }
  end,
  -- Hit tables by target, from wowsims/forever's core (S5 in fury.md; MythicSim uses the same):
  -- per point of the target's defense over your weapon skill (5 a level): miss 5% + 0.1%, or
  -- + 0.2% once more than 10 over (8% at +3); dodge 5% + 0.1% (from behind, no parry); glancing
  -- 10% of white swings + 10% per level above you, for 0.91-0.99 damage at your level, 0.80-0.90
  -- at +2, 0.55-0.75 at +3 (gloss = 1 - average); crit suppression 0.2% (2% at +2, 3% at +3).
  -- bleed: Deep Wounds ignores armor, worth about 20% more on a sundered boss, 15% on mobs (guess).
  tables = {
    boss  = { miss = 8, dodge = 6.5, glance = 0.40, gloss = 0.35, supp = 3, bleed = 1.25 },  -- level 63
    plus2 = { miss = 6, dodge = 6,   glance = 0.30, gloss = 0.15, supp = 2, bleed = 1.15 },  -- dungeon mobs
    same  = { miss = 5, dodge = 5,   glance = 0.10, gloss = 0.05, supp = 0, bleed = 1.15 },  -- your level
  },
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T      fight length, sec (sourced for raid: MythicSim's default 3 min; others guesses)
  --   charge Charge opens the fight (9 Rage, +3 per Improved Charge rank), spread over T (guess)
  --   hurt   Rage per second from being hit: you tank your own pulls solo (guess, fury.md U2)
  --   wwT    targets Whirlwind hits (guess: a dungeon pack keeps two in reach on average)
  -- raid:    one level 63 boss, 3 min, raid buffs, nobody hits you, no Charge at the pull.
  -- dungeon: a pull of level 62 mobs, 40 sec, the tank holds them, Whirlwind on packs.
  -- solo:    one mob your level, 25 sec, opened with Charge, it hits you.
  -- Downtime between fights doesn't matter: Rage drains out of combat whatever you wear.
  enc = {
    raid    = { T = 180, charge = false, hurt = 0, wwT = 1 },
    dungeon = { T = 40,  charge = true,  hurt = 0, wwT = 2 },
    solo    = { T = 25,  charge = true,  hurt = 1, wwT = 1 },
  },
  -- Which encounter the weights are for: the gear context you score for when solo, dungeon and
  -- raid are kept apart (/gm contexts on), else raid at 60 and solo below it.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  hitTable = function(level, ctx)
    local t = PROFILES.fury.tables
    if ctx == "solo" then return t.same end
    if ctx == "raid" and (level or 0) >= 60 then return t.boss end
    return t.plus2                                -- dungeons, and a low-level "raid" (dungeon mobs)
  end,
  encounter = function(c)
    local P, cal = PROFILES.fury, c.cal
    local ctx = P.ctxFor(c.level, cal)
    local d = P.enc[ctx] or P.enc.solo
    if ctx == "raid" and (c.level or 0) < 60 then d = P.enc.dungeon end   -- a low-level "raid" is dungeon pulls
    local e = { ctx = ctx, tbl = P.hitTable(c.level, ctx) }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    return e
  end,

  -- { learned at level, bonus damage }: Heroic Strike ranks 1-9 (rank 9 = +157, the MythicSim engine's)
  HS_RANKS = { {1,11},{8,21},{16,32},{24,44},{32,58},{40,80},{48,111},{56,138},{60,157} },
  -- { level, base damage, damage per extra Rage }: Execute ranks 1-5 (rank 5 = 600 + 15/Rage;
  -- Execute does not scale with Attack Power)
  EXEC_RANKS = { {24,125,3},{32,200,6},{40,325,9},{48,450,12},{56,600,15} },
  -- Assumptions the sources don't fix (fury.md §10)
  assume = {
    execute = 0.2,       -- share of a fight spent under 20% health (Execute range)
    execExtra = 20,      -- Rage an Execute spends beyond its cost
    rsRage = 0.8,        -- Reckless Swings: 20 Rage per 15 sec, pressed on 60% of cooldowns
    ibrRage = 0.083,     -- Improved Berserker Rage, per rank: 10 Rage per 30 sec at 2/2, used half the time
  },

  -- What the model reads off the character. Talents come in through c.t, so a half-built tree works.
  input = function(c)
    local t = c.t
    local dual = (c.dualWield and (c.ohdps or 0) > 0) or false
    -- a two-hander: Rage x4.5/3.46 a swing and a 3.3 normalized Whirlwind. Read off the main hand
    -- directly; Sets and WEAPON_KIND are declared after PROFILES and aren't visible here.
    local twoH = false
    if not dual then
      local l = (c.gear and c.gear[16]) or GetInventoryItemLink("player", 16)
      local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
      if l and f then
        local ok, _, _, _, loc = pcall(f, l)
        twoH = (ok and loc == "INVTYPE_2HWEAPON") or false
      end
    end
    -- weapon speeds: read live inside a pcall, so a secret value in combat can't throw.
    -- A saved set uses the worn weapons' speeds.
    local sm, so = twoH and 3.5 or 2.6, 2.5
    if UnitAttackSpeed then
      local ok, a, b = pcall(function()
        local x, y = UnitAttackSpeed("player")
        return (x and x > 0) and x + 0 or nil, (y and y > 0) and y + 0 or nil
      end)
      if ok and a then sm = a end
      if ok and b then so = b end
    end
    local e = PROFILES.fury.encounter(c)
    return {
      L = c.level or 60, A = math.max(c.ap or 0, 0),
      Wm = c.wdps or 0, Wo = dual and (c.ohdps or 0) or 0,
      sm = sm, so = so, dual = dual, twoH = twoH,
      hit = c.hitNow or 0, exp = c.expNow or 0, crit = c.crit or 5,
      haste = 1, fu = 1,
      tbl = e.tbl, T = e.T, ctx = e.ctx, hurt = e.hurt, wwT = e.wwT,
      start = (e.charge and KnowsSpell("Charge")) and (9 + 3 * t("Improved Charge")) or 0,
      ww = KnowsSpell("Whirlwind"),                       -- trained at 36
      bt = t("Bloodthirst"),                              -- 45% of Attack Power + 48, every 6 sec
      fp = t("Furious Precision"),                        -- +10% off-hand hit at 3/3 (off hand only)
      dws = t("Dual Wield Specialization"),               -- +25% off-hand damage, +50% off-hand Rage at 5/5
      fl = t("Flurry"),                                   -- +30% attack speed for 3 swings at 3/3
      uw = t("Unbridled Wrath"),                          -- 60% chance of +1 Rage per weapon hit at 5/5
      imp = t("Impale"),                                  -- ability crits deal 220% at 2/2
      dwd = t("Deep Wounds"),                             -- crits bleed 60% of weapon average damage at 3/3
      iww = t("Improved Whirlwind"),                      -- -2 sec cooldown, +30% to the closest enemy at 2/2
      ihs = t("Improved Heroic Strike"),                  -- -1 Rage per rank
      ie = t("Improved Execute"),                         -- -5 Rage at 2/2
      rs = t("Reckless Swings"), am = t("Anger Management"), ibr = t("Improved Berserker Rage"),
    }
  end,

  -- Damage per second before armor for an input table i. Returns the total, the flat part
  -- (doesn't grow with Attack Power or weapon damage), and the parts.
  model = function(i)
    local P = PROFILES.fury
    local S, tb = P.assume, i.tbl
    local max, min = math.max, math.min
    local L = i.L
    -- the hit table; dual-wielding adds 19% miss to white swings
    local mY, dg, g, gl, cs = tb.miss, tb.dodge, tb.glance, tb.gloss, tb.supp
    local fpHit = 10 * i.fp / 3
    local d = max(dg - i.exp, 0) / 100
    local my = max(mY - i.hit, 0) / 100                         -- abilities
    local myO = max(mY - i.hit - fpHit, 0) / 100                -- Whirlwind's off-hand strike
    local mwM = i.dual and max(mY + 19 - i.hit, 0) / 100 or my  -- white main hand
    local mwO = max(mY + 19 - i.hit - fpHit, 0) / 100           -- white off hand
    local ce = max(i.crit - cs, 0) / 100
    -- white swings can't crit past the room the table leaves (the "crit cap")
    local cwM = min(ce, max(1 - mwM - d - g, 0))
    local cwO = min(ce, max(1 - mwO - d - g, 0))
    local cb = 1 + 0.1 * i.imp                                  -- ability crit bonus (Impale)
    local My = (1 - my - d) * (1 + cb * ce)                     -- abilities: hit roll, then crit roll
    local MyO = (1 - myO - d) * (1 + cb * ce)
    local MwM = 1 - mwM - d - gl * g + cwM                      -- white: one roll
    local MwO = 1 - mwO - d - gl * g + cwO
    -- Flurry: every white swing spends a charge, so it's up after a crit in the last 3 swings
    local U = min(1, (1 - (1 - ce) ^ 3) * i.fu)
    local H = (1 + 0.1 * i.fl * U) * i.haste
    local ohm = 0.5 * (1 + 0.05 * i.dws)
    local A = i.A
    local sM = i.sm * (i.Wm + A / 14)
    local sO = i.dual and i.so * (i.Wo + A / 14) * ohm or 0
    local rM = H / i.sm
    local rO = i.dual and H / i.so or 0
    -- Rage per second
    local k2 = i.twoH and 4.5 / 3.46 or 1
    local landM = 1 - mwM - d
    local landO = i.dual and (1 - mwO - d) or 0
    local gen = 3.46 * k2 * H * (landM + cwM)
      + (i.dual and 1.73 * (1 + 0.1 * i.dws) * H * (landO + cwO) or 0)
      + 0.12 * i.uw * (rM * landM + rO * landO)
      + i.am / 3 + (L >= 10 and 1 / 3 or 0)                     -- Anger Management, Bloodrage
      + S.rsRage * i.rs + S.ibrRage * i.ibr
      + i.hurt + i.start / max(i.T, 1)                          -- being hit; Charge at the opening
    local btOn = i.bt > 0
    local btBase = 48 * min(1, L / 60)
    local wwCD = 10 - i.iww
    local spend = (btOn and 5 or 0) + (i.ww and 25 / wwCD or 0)  -- Bloodthirst 30/6s, Whirlwind 25
    local E = gen - spend
    local useK = (E < 0 and spend > 0) and gen / spend or 1      -- short of Rage: fewer of them
    local hsB = 11
    for _, r in ipairs(P.HS_RANKS) do if L >= r[1] then hsB = r[2] end end
    local ex
    for _, r in ipairs(P.EXEC_RANKS) do if L >= r[1] then ex = r end end
    local ef = S.execute
    -- Heroic Strike takes a main-hand swing's place: it costs its Rage plus the Rage that swing would have made
    local hsC = (15 - i.ihs) + 3.46 * k2 * i.sm * (landM + cwM)
    local hsRate = (E > 0) and min(E * (1 - ef) / hsC, rM * (1 - ef)) or 0
    local fh = hsRate / rM
    local MHw = rM * (1 - fh) * sM * MwM
    local HSd = hsRate * (hsB + sM) * My
    local OHw = rO * sO * MwO
    local BTd = btOn and (0.45 * i.bt * A + btBase) * My / 6 * useK or 0
    -- Whirlwind: a normalized strike with each weapon (Forever), +30% to the closest enemy only
    local ns, tgt = i.twoH and 3.3 or 2.4, (1 + 0.15 * i.iww) + (i.wwT - 1)
    local wwM = (i.Wm * i.sm + A / 14 * ns) * tgt
    local wwO = i.dual and (i.Wo * i.so + A / 14 * 2.4) * ohm * tgt or 0
    local WWd = i.ww and (wwM * My + wwO * MyO) / wwCD * useK or 0
    -- Execute: spare Rage in the last 20%, flat damage per Rage
    local EXd = 0
    if E > 0 and ex then
      local cost = 15 - 2.5 * i.ie
      EXd = ef * min(E, 30) * (ex[2] + ex[3] * S.execExtra) / (cost + S.execExtra)
    end
    -- Deep Wounds: each crit adds 20% per rank of that weapon's average damage; it ignores armor
    local ceY = ce * (1 - my - d)
    local critsM = rM * (1 - fh) * cwM + hsRate * ceY
      + (btOn and useK * ceY / 6 or 0) + (i.ww and useK * ceY * i.wwT / wwCD or 0)
    local critsO = rO * cwO + ((i.ww and i.dual) and useK * ce * (1 - myO - d) * i.wwT / wwCD or 0)
    local DWd = 0.2 * i.dwd * tb.bleed * (critsM * i.Wm * i.sm + critsO * i.Wo * i.so)
    local T = MHw + HSd + OHw + BTd + WWd + EXd + DWd
    local flat = hsRate * hsB * My + (btOn and btBase * My / 6 * useK or 0) + EXd
    return T, flat, { white = MHw + OHw, hs = HSd, bt = BTd, ww = WWd, ex = EXd, dw = DWd, rage = E }
  end,

  weights = function(c, manaW)
    local P = PROFILES.fury
    local i = P.input(c)
    local L, tb = i.L, i.tbl
    -- Flurry uptime: the model's figure, or the measured one once there is data (WATCH has Flurry)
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
    local dA = (at("A", i.A + 10) - T0) / 10                    -- damage per 1 Attack Power
    if not (dA > 0) then dA = 1 / 14 end
    local D = math.max(T0 / dA, 50)
    -- hit and expertise are priced below their caps; ItemValue stops counting them at the cap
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
      -- no off-hand weapon now (a two-hander, or one weapon alone): an off hand's DPS at roughly
      -- the reference ratio, so Pair can still price a dual-wield layout. Dual Wield is trained at 20.
      ohdps = (L >= 20) and wdps * 0.5 * (1 + 0.05 * i.dws) * 1.08 or 0
    end
    -- past the ability cap, white swings still miss up to 19% more (9% for the off hand with
    -- Furious Precision 3/3). One soft band: up to where both hands still gain.
    local soft = false
    if i.dual then
      local extra = math.max(19 - 10 * i.fp / 3, 0)
      local hs = math.min(math.max(i.hit, capY), capY + extra - 1)
      local gain = (at("hit", hs + 1) - at("hit", hs)) / dA
      soft = { extra = extra, factor = (hitp > 0) and math.max(0, gain / hitp) or 0 }
    end
    c.furySoft = soft          -- read by softHit below; c is rebuilt per profile and per gear change
    local w = {
      ap = 1,
      str = 2,                                                  -- 2 Attack Power per Strength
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
      enc = i.ctx, T = i.T, miss = capY, dodge = dg, flurry = U0 }
  end,

  softHit = function(c)
    if c.furySoft == nil then PROFILES.fury.weights(c, 0) end
    return c.furySoft or nil
  end,

  -- the Character tab's "Where your damage comes from"
  damageParts = function(c)
    local _, _, x = PROFILES.fury.weights(c, 0)
    local p = x.parts
    return { { "White swings", p.white, "gold" }, { "Bloodthirst", p.bt, "orange" }, { "Whirlwind", p.ww, "teal" },
      { "Heroic Strike", p.hs, "blue" }, { "Execute", p.ex, "purple" }, { "Deep Wounds", p.dw, "green" } }, x.dmg,
      "Bloodthirst and Execute don't use your weapon, so weapon DPS is worth less than 14 Attack Power. Hit, expertise, crit and haste also make Rage for more Heroic Strikes."
  end,
}
