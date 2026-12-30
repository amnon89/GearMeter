-- Assassination Rogue profile (PROFILES.assassination). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CalHook, Mix, Uptime, ratingPer, DB = ns.ARMOR_W, ns.CalHook, ns.Mix, ns.Uptime, ns.ratingPer, ns.DB

-- Assassination Rogue (#234). Research and derivation: docs/profile-drafts/assassination.md.
-- Mutilate (daggers) builds combo points, Eviscerate spends them, Slice and Dice stays up; Instant
-- Poison on the main hand and Deadly Poison on the off hand do a large share of the damage (Nature:
-- armor doesn't reduce it). Venom: each Shank makes poisons hit 30% harder and land 20% more often
-- for 6 sec. Checked against WoWSims' Forever "Asn Muti" weights (wowforeverbislist.com, S1).
PROFILES.assassination = {
  name = "Assassination Rogue", class = "ROGUE", tree = 1, unit = "Attack Power",
  weapons = "dual", icon = "Ability_Rogue_ShadowStrikes",
  agiCrit = 29, agiAP = 1,
  wdpsWhy = "white swings, Mutilate and Shank use your weapons; poisons and Eviscerate don't",
  -- caps = the hit table of the encounter the weights are for (Fury's tables: level 63 boss
  -- 8% / 6.5%, level 62 dungeon mobs 6% / 6%, your level 5% / 5%)
  defaultCaps = function(level)
    local P = PROFILES.assassination
    local h = PROFILES.fury.hitTable(level, P.ctxFor(level, CalHook.For("assassination")))
    return { hit = h.miss, exp = h.dodge }
  end,
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T    fight length, sec (raid: WoWSims' and MythicSim's 3 min default, sourced; others guesses)
  --   arm  share of physical damage left after the target's armor (guesses: a raid boss under
  --        Sunder Armor, Faerie Fire and Curse of Recklessness keeps ~10%; mobs ~30%). Poisons
  --        are Nature damage and ignore armor, so armor moves weight from weapons to poisons.
  -- Every fight opens with a full Energy bar (+Vigor), spread over T.
  enc = {
    raid    = { T = 180, arm = 0.90 },
    dungeon = { T = 40,  arm = 0.70 },
    solo    = { T = 25,  arm = 0.70 },
  },
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  encounter = function(c)
    local P, cal = PROFILES.assassination, c.cal
    local ctx = P.ctxFor(c.level, cal)
    local d = P.enc[ctx] or P.enc.solo
    if ctx == "raid" and (c.level or 0) < 60 then d = P.enc.dungeon end   -- a low-level "raid" is dungeon pulls
    local e = { ctx = ctx, tbl = PROFILES.fury.hitTable(c.level, ctx) }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    return e
  end,

  -- { learned at level, value }: rank tables. Eviscerate = average 5-combo-point damage, Sinister
  -- Strike = bonus damage, Instant Poison = average hit, Deadly Poison = one stack over 12 sec.
  -- Level 60 ranks are the 1.12 client's; Forever's rank 1 poisons (13-17, 24) from warcraft.wiki.gg;
  -- the ranks between are interpolated (guess).
  -- Dec 7, 2026 tuning is in these tables and AP shares: Eviscerate +11%, Instant Poison +20%,
  -- Deadly Poison +35%
  EVIS = { {1,31},{8,64},{16,142},{24,231},{32,353},{40,531},{48,686},{56,841},{60,1063} },
  SS   = { {1,3},{6,6},{14,10},{22,15},{30,22},{38,33},{46,52},{54,68} },
  IP   = { {20,18},{28,36},{36,60},{44,86},{52,120},{60,156} },
  DP   = { {30,32},{38,70},{46,108},{54,146},{60,184} },
  rank = function(t, L)
    local v = 0
    for _, r in ipairs(t) do if L >= r[1] then v = r[2] end end
    return v
  end,
  -- What the sources don't fix (assassination.md, open questions)
  assume = {
    mutWpn = 1.0, mutPoisoned = 0.5, aggression = 0.1,   -- Dec 7, 2026 (were 0.9, 0.2, 0.05)
    snd = 0.2,           -- Slice and Dice: +20% attack speed (1.12; Forever's tooltip unread)
    sndCP = 2,           -- Slice and Dice refreshed with 2 combo points (one Mutilate)
    evisAP = 0.0333,       -- Eviscerate: 3% of Attack Power per combo point (TBC's; Forever says it scales)
    -- Forever's poisons scale with Attack Power and crit (Method, Warcraft Tavern), by how much isn't
    -- published: these three are fitted so the reference lands on WoWSims' crit and haste weights
    ipAP = 0.18,         -- Instant Poison: share of Attack Power per hit (fitted)
    dpAP = 0.081,         -- Deadly Poison: share of Attack Power per stack over 12 sec (fitted)
    poisonCrit = 1,      -- poison crits do double damage, like melee (fitted; 0.5 puts crit 20% low)
  },

  input = function(c)
    local t = c.t
    local dual = (c.dualWield and (c.ohdps or 0) > 0) or false
    -- Mutilate needs a dagger in the main hand; Sets and WEAPON_KIND come after PROFILES, so the
    -- main hand is read here (a saved set's own link first)
    local dagger = false
    local l = (c.gear and c.gear[16]) or GetInventoryItemLink("player", 16)
    local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if l and f then
      local ok, _, _, sub, _, _, _, subID = pcall(f, l)
      dagger = (ok and (sub == "Daggers" or subID == 15)) or false
    end
    -- weapon speeds: the game reports them hasted by Slice and Dice (and in-fight buffs), which the
    -- model adds itself. Read out of combat only, Slice and Dice taken back out; in combat (or when the
    -- game gives a secret value) the last clean reading stands.
    local P = PROFILES.assassination
    local fight = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player"))
    if UnitAttackSpeed and not fight then
      local ok, a, b = pcall(function()
        local x, y = UnitAttackSpeed("player")
        return (x and x > 0) and x + 0 or nil, (y and y > 0) and y + 0 or nil
      end)
      -- a hidden buff (nil) can't be taken out: keep the last reading
      local has = CalHook.HasBuff and CalHook.HasBuff("player", "Slice and Dice")
      if ok and a and has ~= nil then
        local k = has and (1 + P.assume.snd) or 1
        P._sm, P._so = a * k, b and b * k or nil
      end
    end
    local sm, so = P._sm or 1.8, P._so or 1.5
    local e = P.encounter(c)
    local L = c.level or 60
    return {
      L = L, A = math.max(c.ap or 0, 0),
      Wm = c.wdps or 0, Wo = dual and (c.ohdps or 0) or 0,
      sm = sm, so = so, dual = dual, dagger = dagger,
      hit = c.hitNow or 0, exp = c.expNow or 0, crit = c.crit or 5, haste = 1,
      tbl = e.tbl, T = e.T, ctx = e.ctx, arm = e.arm,
      mut = (t("Mutilate") > 0 and dagger and dual) and 1 or 0,   -- 100% weapon damage + 40, both weapons, 2 combo points
      shank = (L >= 24 and dual) and 1 or 0,               -- off hand, 50% weapon damage, 10 sec, +15 Energy
      snd = (L >= 10) and 1 or 0,
      sndUp = Uptime(c, "Slice and Dice", 1),             -- measured once the Combat tab has some
      venomUp = Uptime(c, "Venom", 0.6),                   -- 6 sec of every 10 (Shank on cooldown)
      venom = t("Venom"),                                  -- after Shank: poisons +30% damage, +20% chance, 6 sec
      vile = t("Vile Poisons"),                            -- +4% poison damage a rank
      ipoi = t("Improved Poisons"),                        -- +2% poison chance a rank
      leth = t("Lethality"),                               -- +10% builder crit damage a rank
      pw = t("Puncturing Wounds"),                         -- +5% Mutilate crit a rank
      sf = t("Seal Fate"),                                 -- builder crit: 33% a rank of an extra combo point
      rs = t("Relentless Strikes"),                        -- 4% per combo point a rank: 25 Energy back
      ruth = t("Ruthlessness"),                            -- 20% a rank: a finisher leaves a combo point
      isnd = t("Improved Slice and Dice"),                 -- +15% duration a rank
      agg = t("Aggression"),                               -- +10% Sinister Strike and Eviscerate a rank
      fe = t("Flawless Execution"),                        -- Eviscerate -15 Energy
      es = t("Efficient Strikes"),                         -- Sinister Strike -3 / -5 Energy
      dws = t("Dual Wield Specialization"),                -- +25% off-hand damage a rank
      vigor = t("Vigor"),                                  -- +5 max Energy a rank
    }
  end,

  -- Damage per second for an input table i: the total, the flat part (grows with neither Attack
  -- Power nor weapon damage), and the parts.
  model = function(i)
    local P = PROFILES.assassination
    local S, tb = P.assume, i.tbl
    local max, min = math.max, math.min
    local L, A = i.L, i.A
    local mY, dg, g, gl, cs = tb.miss, tb.dodge, tb.glance, tb.gloss, tb.supp
    local d = max(dg - i.exp, 0) / 100
    local my = max(mY - i.hit, 0) / 100                       -- abilities
    local mw = i.dual and max(mY + 19 - i.hit, 0) / 100 or my -- white swings
    local land, landW = 1 - my - d, 1 - mw - d
    local ce = max(i.crit - cs, 0) / 100
    local cw = min(ce, max(1 - mw - d - g, 0))                -- white crits fit in what the table leaves
    local Mw = 1 - mw - d - gl * g + cw
    local ohm = 0.5 * (1 + 0.25 * i.dws)
    local H = (1 + S.snd * i.snd * i.sndUp) * i.haste
    local rM, rO = H / i.sm, i.dual and H / i.so or 0
    local wM = i.Wm * i.sm + A / 14 * i.sm                    -- one main-hand swing
    local wO = i.Wo * i.so + A / 14 * i.so
    local white = rM * wM * Mw + rO * wO * ohm * Mw
    -- builder: Mutilate (both weapons, normalized 1.7, +50% on a poisoned target) or Sinister Strike
    local poisoned = (L >= 20) and 1 + S.mutPoisoned or 1
    local bCost, bDmg, bFlat, cpb, nMH, nOH
    local lk = 1 + 0.1 * i.leth
    if i.mut > 0 then
      local cm = min(ce + 0.05 * i.pw, 1)
      local mh = S.mutWpn * (i.Wm * i.sm + A / 14 * 1.7) + 40
      local oh = (S.mutWpn * (i.Wo * i.so + A / 14 * 1.7) + 40) * ohm
      bDmg = (mh + (i.dual and oh or 0)) * poisoned * (1 + lk * cm) * land
      bFlat = (40 + (i.dual and 40 * ohm or 0)) * poisoned * (1 + lk * cm) * land
      bCost = 60
      cpb = land * (2 + i.sf / 3 * (1 - (1 - cm) ^ (i.dual and 2 or 1)))
      nMH, nOH = land, i.dual and land or 0
    else
      local ssB = P.rank(P.SS, L)
      local norm = i.sm < 2 and 1.7 or 2.4
      local k = (1 + S.aggression * i.agg) * (1 + lk * ce) * land
      bDmg = (i.Wm * i.sm + A / 14 * norm + ssB) * k
      bFlat = ssB * k
      bCost = 45 - ({ 0, 3, 5 })[min(i.es, 2) + 1]
      cpb = land * (1 + i.sf / 3 * ce)
      nMH, nOH = land, 0
    end
    -- finishers: Eviscerate at 5 combo points, Slice and Dice kept up
    local r = 0.2 * i.ruth                                    -- combo points a finisher leaves behind
    local evB = P.rank(P.EVIS, L)
    local evK = (1 + S.aggression * i.agg) * (1 + ce) * land
    local evD = (evB + S.evisAP * 5 * A) * evK
    local evC = (35 - 15 * i.fe) - 5 * 0.04 * i.rs * 25
    local sCP = S.sndCP
    local sDur = (6 + 3 * sCP) * (1 + 0.15 * i.isnd)
    local s = i.snd * i.sndUp / sDur
    local sC = 25 - sCP * 0.04 * i.rs * 25
    -- Energy a second: 10 (haste speeds it up in Forever, Icy Veins S4), Shank's +15 for 5 every
    -- 10 sec, the opening bar over the fight
    local R = 10 * i.haste + i.shank * 1 + (100 + 5 * i.vigor) / max(i.T, 1)
    -- x builders a second make x * cpb combo points: s * (sCP - r) go to Slice and Dice, the rest to
    -- Eviscerates at (5 - r) each. Energy: x * bCost + e * evC + s * sC = R.
    local need = max(sCP - r, 0)
    local x = (R - s * sC + s * need * evC / (5 - r)) / (bCost + cpb * evC / (5 - r))
    x = max(x, 0)
    local e = max(x * cpb - s * need, 0) / (5 - r)
    local B, EV = x * bDmg, e * evD
    local SH = i.shank * 0.1 * 0.5 * (i.Wo * i.so + A / 14 * (i.so < 2 and 1.7 or 2.4)) * ohm * (1 + ce) * (1 - d)
    -- poisons: Instant on the main hand (from 20), Deadly on the off hand (from 30; Instant before)
    local vU = (i.venom > 0 and i.shank > 0) and i.venomUp or 0
    local pk = (1 + 0.04 * i.vile) * (1 + S.poisonCrit * ce)
    local function chance(p) return (1 - vU) * p + vU * (p + 0.2) * 1.3 end   -- damage-weighted
    local function apps(p) return (1 - vU) * p + vU * (p + 0.2) end
    local hM = rM * landW + x * nMH
    local hO = rO * landW + x * nOH + i.shank * 0.1 * (1 - d)
    local ipD = (L >= 20) and P.rank(P.IP, L) + S.ipAP * A or 0
    local pI = 0.2 + 0.02 * i.ipoi
    local IPd = hM * ipD * chance(pI) * pk
    local DPd, dpFlat = 0, 0
    if L >= 30 then
      local stacks = min(5, hO * apps(0.3 + 0.02 * i.ipoi) * 12)
      local per = (P.rank(P.DP, L) + S.dpAP * A) / 12
      DPd = stacks * per * (1 + 0.3 * vU) * pk
      dpFlat = stacks * P.rank(P.DP, L) / 12 * (1 + 0.3 * vU) * pk
    else
      IPd = IPd + hO * ipD * chance(pI) * pk
    end
    local phys = (white + B + EV + SH) * i.arm
    local T = phys + IPd + DPd
    local ipFlat = (ipD > 0) and IPd * P.rank(P.IP, L) / ipD or 0
    local flat = (bFlat * x + evB * evK * e) * i.arm + ipFlat + dpFlat
    return T, flat, { white = white * i.arm, mut = B * i.arm, evis = EV * i.arm, shank = SH * i.arm,
      ip = IPd, dp = DPd, poison = (IPd + DPd) / max(T, 1e-9), builders = x, evisc = e }
  end,

  weights = function(c, manaW)
    local P = PROFILES.assassination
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
    else
      ohdps = (L >= 10) and wdps * 0.5 * (1 + 0.25 * i.dws) or 0
    end
    -- past the ability cap, dual-wield white swings miss up to 19% more
    local soft = false
    if i.dual then
      local hs = math.min(math.max(i.hit, capY), capY + 18)
      local gain = (at("hit", hs + 1) - at("hit", hs)) / dA
      soft = { extra = 19, factor = (hitp > 0) and math.max(0, gain / hitp) or 0 }
    end
    c.asnSoft = soft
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
      enc = i.ctx, T = i.T, miss = capY, dodge = dg, mutilate = i.mut > 0 }
  end,
  talentHit = function(c) return c.t("Precision") end,
  talentExp = function(c) return c.t("Weapon Expertise") end,
  softHit = function(c)
    if c.asnSoft == nil then PROFILES.assassination.weights(c, 0) end
    return c.asnSoft or nil
  end,
  damageParts = function(c)
    local _, _, x = PROFILES.assassination.weights(c, 0)
    local p = x.parts
    return { { "White swings", p.white, "gold" }, { x.mutilate and "Mutilate" or "Sinister Strike", p.mut, "orange" },
      { "Eviscerate", p.evis, "purple" }, { "Shank", p.shank, "blue" },
      { "Instant Poison", p.ip, "green" }, { "Deadly Poison", p.dp, "teal" } }, x.dmg,
      "Poisons are Nature damage: armor doesn't reduce them, and they grow with Attack Power and crit but not with weapon DPS."
  end,
}
