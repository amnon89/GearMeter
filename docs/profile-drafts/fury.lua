------------------------------------------------------------------------
-- DRAFT: Fury Warrior profile (key "fury"). Not loaded by anything yet.
-- Research, derivation and the comparison with published weights:
-- docs/profile-drafts/fury.md.
--
-- WHERE IT GOES
--   * The PROFILES.fury block below goes into UpgradeScout.lua with the other
--     PROFILES entries: after PROFILES.protection and before
--     PROFILES.elemental is the natural spot. Anywhere before the line
--     `for k, p in pairs(PROFILES) do p.key = k end` works.
--   * No new top-level locals. All helpers are fields of the entry
--     (input, model, assume, HS_RANKS, EXEC_RANKS), the way
--     PROFILES.beastmastery.petShare is.
--   * It uses only names declared above PROFILES in the file: KnowsSpell,
--     MeleeCaps, Uptime, ratingPer and ARMOR_W. It does not use Sets,
--     WEAPON_KIND or ShieldEquipped: those are locals declared after PROFILES,
--     so they would read as nil globals here. That is why the two-hander check
--     calls GetItemInfoInstant directly.
--   * The weight function has no early return. Every key is set on every path:
--     dual-wield, two-hander, one weapon only, no talents, and any level.
--
-- ORDER (UpgradeScout.lua, `local ORDER = {...}`): put "fury" right after
-- "protection":
--   local ORDER = { "enhancement", "enhtank", "healing", "protection", "fury", "elemental",
--     "feral", "affliction", "destruction", "combat", "beastmastery", "fire" }
--
-- AUTO (inside the ActiveProfile do-block):
--   WARRIOR = { false, "fury", "protection" },   -- Arms has no profile yet
-- The rest of ActiveProfile already does the right thing:
--   * no talents yet: the fallback `or 2` picks tree 2, so "fury";
--   * a shield equipped: `if class == "WARRIOR" and ShieldEquipped() then key = "protection" end`
--     wins, whatever the talents say.
-- If an Arms profile lands later, tree 1 becomes "arms". Until then, Arms
-- warriors stay silent, as they are today. Mapping tree 1 to "fury" would be
-- wrong: Arms plays Mortal Strike and Slam with a two-hander, and this model
-- has neither.
------------------------------------------------------------------------

------------------------------------------------------------------------
-- Fury Warrior: dual-wield, Bloodthirst + Whirlwind, Heroic Strike with
-- spare Rage, Execute below 20%. WoW Forever rules as of the Nov 16-23, 2026
-- hotfixes. Checked against MythicSim's Forever Fury weights (17/32/2) and
-- the Mobalytics and WoW Handbook pre-raid EP sets; see
-- docs/profile-drafts/fury.md.
--
-- The model works out damage per second (before armor) from the hit table,
-- the Rage budget and the rotation. Each weight is the extra damage from one
-- more point of that stat, divided by the extra damage from 1 Attack Power,
-- so weights are in Attack Power units, as in the other melee profiles.
-- D = damage / (damage per Attack Power), so D / 100 is the score per +1% damage.
--
-- Rage is where Fury differs from a Rogue. Forever normalizes white-hit Rage:
-- 3.46 x weapon speed per main-hand hit (4.5 for a two-hander), half that
-- for the off hand (+50% at Dual Wield Specialization 5/5), and double on a
-- crit. Rage per second therefore depends on swings landed, not on damage.
-- Hit, expertise, crit and haste make Rage; Strength and weapon damage do not.
-- Rage pays for Bloodthirst and Whirlwind first. What is left goes to Heroic
-- Strike, or to Execute in the last 20% of a fight. If there is too little
-- Rage, Bloodthirst and Whirlwind get pressed less. Both cases are in the model.
------------------------------------------------------------------------
PROFILES.fury = {
  name = "Fury", class = "WARRIOR", tree = 2, unit = "Attack Power",
  weapons = "dual", icon = "Ability_Warrior_InnerRage",
  defaultCaps = MeleeCaps,
  agiCrit = 20,          -- Agility gives warriors crit (20 per 1%) and armor, no Attack Power

  -- { learned at level, bonus damage }: Heroic Strike ranks 1-9 (Classic values; Forever's
  -- rank 9, 25286, is the +157 the MythicSim engine reads)
  HS_RANKS = { {1,11},{8,21},{16,32},{24,44},{32,58},{40,80},{48,111},{56,138},{60,157} },
  -- { level, base damage, damage per extra Rage }: Execute ranks 1-5 (rank 5 = 600 + 15/Rage,
  -- the engine's Forever value; Execute does not scale with Attack Power)
  EXEC_RANKS = { {24,125,3},{32,200,6},{40,325,9},{48,450,12},{56,600,15} },

  -- Assumptions the sources don't fix. Each one is explained in fury.md.
  assume = {
    execute = 0.2,       -- share of a fight spent under 20% health (Execute range)
    execExtra = 20,      -- Rage an Execute spends beyond its cost
    rsRage = 0.8,        -- Reckless Swings: 20 Rage per 15 sec, pressed on 60% of cooldowns
    ibrRage = 0.083,     -- Improved Berserker Rage, per rank: 10 Rage per 30 sec at 2/2, used half the time
    hurtRage = 1,        -- Rage per second from being hit while leveling (you tank your own pulls); 0 at 60
    bleed60 = 1.25,      -- Deep Wounds ignores armor: about 20% armor reduction on a sundered boss
    bleed = 1.15,        -- ... and about 13% on leveling mobs
  },

  -- What the model reads off the character. Talents come in through c.t, so a half-built tree works.
  input = function(c)
    local t = c.t
    local dual = (c.dualWield and (c.ohdps or 0) > 0) or false
    -- a two-hander: Rage x4.5/3.46 a swing and a 3.3 normalized Whirlwind. Read off the main hand
    -- directly; Sets and WEAPON_KIND are declared after PROFILES and aren't visible here.
    local twoH = false
    if not dual then
      local l = (c.gear and c.gear[16]) or (GetInventoryItemLink and GetInventoryItemLink("player", 16))
      local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
      if l and f then
        local ok, _, _, _, loc = pcall(f, l)
        twoH = (ok and loc == "INVTYPE_2HWEAPON") or false
      end
    end
    -- weapon speeds: read live, inside a pcall so a secret value in combat can't throw.
    -- Sets the player isn't wearing use the worn weapons' speeds (see fury.md, open items).
    local sm, so = twoH and 3.5 or 2.6, 2.5
    if UnitAttackSpeed then
      local ok, a, b = pcall(function()
        local x, y = UnitAttackSpeed("player")
        return (x and x > 0) and x + 0 or nil, (y and y > 0) and y + 0 or nil
      end)
      if ok and a then sm = a end
      if ok and b then so = b end
    end
    return {
      L = c.level or 60, A = math.max(c.ap or 0, 0),
      Wm = c.wdps or 0, Wo = dual and (c.ohdps or 0) or 0,
      sm = sm, so = so, dual = dual, twoH = twoH,
      hit = c.hitNow or 0, exp = c.expNow or 0, crit = c.crit or 5,
      haste = 1, fu = 1,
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

  -- Damage per second before armor for an input table i. Returns total, the flat part
  -- (doesn't grow with Attack Power or weapon damage), and the parts.
  model = function(i)
    local P = PROFILES.fury
    local S = P.assume
    local max, min = math.max, math.min
    local L = i.L
    local boss = L >= 60
    -- the hit table (wowsims/forever core, used by MythicSim): a level 63 boss has 8% miss,
    -- 6.5% dodge (from behind), 40% glancing for about 65% damage, and 3% crit suppression.
    -- A mob your own level has 5%, 5% and 10% glancing for about 95% damage. Dual-wielding
    -- adds 19% miss to white swings.
    local mY, dg = boss and 8 or 5, boss and 6.5 or 5
    local g, gl, cs = boss and 0.40 or 0.10, boss and 0.35 or 0.05, boss and 3 or 0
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
    -- Rage
    local k2 = i.twoH and 4.5 / 3.46 or 1
    local landM = 1 - mwM - d
    local landO = i.dual and (1 - mwO - d) or 0
    local gen = 3.46 * k2 * H * (landM + cwM)
      + (i.dual and 1.73 * (1 + 0.1 * i.dws) * H * (landO + cwO) or 0)
      + 0.12 * i.uw * (rM * landM + rO * landO)
      + i.am / 3 + (L >= 10 and 1 / 3 or 0)                     -- Anger Management, Bloodrage
      + S.rsRage * i.rs + S.ibrRage * i.ibr
      + (boss and 0 or S.hurtRage)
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
    -- Whirlwind: normalized strike with each weapon (Forever), +30% to the closest enemy
    local ns, iw = i.twoH and 3.3 or 2.4, 1 + 0.15 * i.iww
    local wwM = (i.Wm * i.sm + A / 14 * ns) * iw
    local wwO = i.dual and (i.Wo * i.so + A / 14 * 2.4) * ohm * iw or 0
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
      + (btOn and useK * ceY / 6 or 0) + (i.ww and useK * ceY / wwCD or 0)
    local critsO = rO * cwO + ((i.ww and i.dual) and useK * ce * (1 - myO - d) / wwCD or 0)
    local DWd = 0.2 * i.dwd * (boss and S.bleed60 or S.bleed) * (critsM * i.Wm * i.sm + critsO * i.Wo * i.so)
    local T = MHw + HSd + OHw + BTd + WWd + EXd + DWd
    local flat = hsRate * hsB * My + (btOn and btBase * My / 6 * useK or 0) + EXd
    return T, flat, { white = MHw + OHw, hs = HSd, bt = BTd, ww = WWd, ex = EXd, dw = DWd, rage = E }
  end,

  weights = function(c, manaW)
    local P = PROFILES.fury
    local i = P.input(c)
    local L = i.L
    -- Flurry uptime: the model's figure, or the measured one once there is data (WATCH has Flurry)
    local ce0 = math.max(i.crit - (L >= 60 and 3 or 0), 0) / 100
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
    local capY, dg = (L >= 60) and 8 or 5, (L >= 60) and 6.5 or 5
    -- hit and expertise are priced below their caps; ItemValue stops counting them at the cap
    local h0, e0 = math.min(i.hit, capY - 1), math.min(i.exp, dg - 1)
    local hitp = (at("hit", h0 + 1) - at("hit", h0)) / dA
    local expp = (at("exp", e0 + 1) - at("exp", e0)) / dA
    local critp = (at("crit", i.crit + 1) - T0) / dA
    local hasteP = (at("haste", 1.01) - T0) / dA
    local wdps = (at("Wm", i.Wm + 1) - T0) / dA
    local ohm = 0.5 * (1 + 0.05 * i.dws)
    local ohdps
    if i.dual then
      ohdps = (at("Wo", i.Wo + 1) - T0) / dA
    else
      -- no off-hand weapon now (a two-hander, or one weapon alone): an off-hand's DPS at roughly
      -- the reference ratio, so Pair can still price a dual-wield layout. Dual Wield is trained at 20.
      ohdps = (L >= 20) and wdps * ohm * 1.08 or 0
    end
    -- past the 8% ability cap, white swings still miss up to 27% (17% for the off hand with
    -- Furious Precision 3/3). One soft band can be expressed: up to where both hands still gain.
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
      int = 0, mp5 = 0, sp = 0, pierce = 0,
    }
    return w, D, { soft = soft or nil, flat = (T0 > 0) and flat / T0 or 0, parts = parts, T = T0 }
  end,

  softHit = function(c)
    if c.furySoft == nil then PROFILES.fury.weights(c, 0) end
    return c.furySoft or nil
  end,

  other = function(c)
    local _, _, x = PROFILES.fury.weights(c, 0)
    return x.flat, "Flat ability damage"
  end,
}

------------------------------------------------------------------------
-- Companion entries in EXISTING tables. Each belongs in the named table; none
-- needs a new local. Copy each into place; they are commented out here so this
-- file never defines them twice.
------------------------------------------------------------------------

--[[ 1. TALENT_CHECKS.WARRIOR (inside the CheckTalents do-block). Append these rows; Cruelty and
--       Impale are already there. Values are max rank, from WoW Handbook's talent reference
--       (client 1.60.1.71139) and Icy Veins' DB tooltips.
      { "Flurry", "attack speed by (%d+)%%", 30 },
      { "Dual Wield Specialization", "off%-hand weapon by (%d+)%%", 25 },
      { "Furious Precision", "off%-hand attacks by (%d+)%%", 10 },
      { "Unbridled Wrath", "a (%d+)%% chance", 60 },
      { "Deep Wounds", "dealing (%d+)%% of your", 60 },
      { "Improved Whirlwind", "closest enemy by (%d+)%%", 30 },
      { "Bloodthirst", "(%d+)%% of your Attack Power", 45 },
--]]

--[[ 2. WATCH (inside the Combat/Cal do-block, next to protection = {...}):
      fury = { { "player", "Flurry" }, { "player", "Enrage" } },
--       Flurry's measured uptime replaces the model's (Uptime(c, "Flurry", ...) in weights above).
--]]

--[[ 3. INFO (the Talents-tab text table):
  fury = {
    talents = {
      { "Bloodthirst", 1, "45% of Attack Power + 48 every 6 sec: Attack Power is worth more than weapon damage" },
      { "Flurry", 3, "+10% attack speed per rank after a crit: crit also means more swings and more Rage" },
      { "Dual Wield Specialization", 5, "+5% off-hand damage and +10% off-hand Rage per rank" },
      { "Furious Precision", 3, "+3.3% off-hand hit per rank: off-hand white swings miss less (not counted toward the 8% cap)" },
      { "Unbridled Wrath", 5, "12% chance per rank of +1 Rage per weapon hit: hit and haste make more Rage" },
      { "Impale", 2, "+10% ability crit damage per rank: crit worth more" },
      { "Deep Wounds", 3, "crits bleed 20% of the weapon's average damage per rank: crit and weapon damage worth more" },
      { "Improved Whirlwind", 2, "-1 sec Whirlwind cooldown and +15% damage per rank" },
      { "Improved Heroic Strike", 3, "-1 Rage per rank: spare Rage goes further" },
      { "Reckless Swings", 1, "+20 Rage every 15 sec (counted as used 60% of the time)" },
      { "Cruelty", 5, "flat crit; doesn't change what stats are worth" },
      { "Enrage", 5, "+10% physical damage after being hit: multiplies everything, rarely up in raids" },
      { "Death Wish", 1, "+20% physical damage for 30 sec: multiplies everything" },
    },
    notes = {
      "Chosen automatically with most points in Fury, or with no talents yet (/us profile fury). A shield equipped switches to Protection.",
      "Damage = white swings (both hands) + Bloodthirst + Whirlwind (both weapons) + Heroic Strike with spare Rage + Execute below 20% + Deep Wounds. The % on items is of the total.",
      "Rage comes from swings that land, not from how hard they hit: hit, expertise, crit and haste make Rage, Strength and weapon DPS don't. Spare Rage goes to Heroic Strike (or Execute).",
      "Caps at 60 vs raid bosses: 8% hit for abilities, 6.5% expertise (dodge, from behind). White swings keep gaining hit to 27% (17% for the off hand with Furious Precision 3/3) at about 60% of the value. While leveling: 5% / 5%, white 24%.",
      "Crit cap: white swings can't crit past 100% - miss - dodge - 40% glancing (about 36% on the character sheet with 7% hit). Past it, crit only helps abilities and is worth about a third less.",
      "Checked against MythicSim's Forever Fury weights at 60: per 1% vs 1 Strength, expertise 15.3, hit 13.3, crit 14.3, haste 8.7; Agility 0.80, Attack Power 0.45.",
      "Weapon DPS: main hand worth about 7 Attack Power per DPS and off hand about 5, less than the usual 14 because Bloodthirst scales with Attack Power and not with weapon damage.",
      "Not modeled: Windfury Totem, Recklessness, weapon skill, armor penetration, multiple targets (Whirlwind and Cleave). Warrior Strength is 2 Attack Power; Blessing of Kings would add 10%.",
    },
  },
--]]

--[[ 4. INFO.protection.notes[1] still says "Arms and Fury have no profile yet": change it to
--       "Arms has no profile yet." The AUTO comment says the same and is updated by the AUTO line above.
--]]
