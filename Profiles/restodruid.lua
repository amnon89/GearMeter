-- Restoration Druid profile (PROFILES.restodruid). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CRIT_PER, CritMul, Mix, ratingPer, DB = ns.ARMOR_W, ns.CRIT_PER, ns.CritMul, ns.Mix, ns.ratingPer, ns.DB

-- Restoration Druid (healer). Derivation, sources and the sim comparison: docs/profile-drafts/restodruid.md
-- (Forever client 1.60.1.71139 via ForeverDB; SixtySim Restoration 1/2/3 min, 28 Nov 2026). As
-- PROFILES.holypriest, everything is in healing-power units, scaled so 10 score = 1% more healing:
-- +1 healing power adds  sum_i s_i * c_i / (b_i + c_i * HP)  of your spells' healing. Bloom heals
-- for your Spirit when a Rejuvenation or Regrowth runs out, so it doesn't grow with healing power
-- (a bigger D) and makes Spirit heal directly. Heal-over-time ticks can crit in Forever.
-- Mana is priced over how long one full bar has to last in the encounter (as PROFILES.frost).
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.restodruid = {
  name = "Restoration Druid", class = "DRUID", tree = 3, unit = "spell power",
  weapons = "caster", icon = "Spell_Nature_HealingTouch",
  pctLabel = "healing", healing = true,
  defaultCaps = function() return { hit = 0, exp = 0 } end,
  -- school 4 = Nature: every druid heal is Nature
  spSchool = 4, intCrit = 60,
  healNote = "Your heals take different shares of your healing power: Healing Touch 100% (rank 10 in a raid, the efficient one), Rejuvenation 80% over 12 sec (100% over 15 with Nature's Splendor), Regrowth 29% at once and 70% over 21 sec, Swiftmend a whole Rejuvenation at once, Wild Growth 23% and Tranquility 34% on each target. Bloom heals for your Spirit, not your healing power. The bigger a spell's own base, the less each extra point of healing power adds in %.",

  -- { level learned, base heal, share of healing power } per rank (ForeverDB spell pages, client
  -- 1.60.1.71139, sourced). Rejuvenation: total over 12 sec, 0.2 a tick x 4. Regrowth: { level,
  -- direct, total over 21 sec }; direct share 0.286 (sourced), 0.1 a tick x 7 (Classic, guess for
  -- Forever). Tranquility: total per target over 10 sec, share 0.335 per target (SixtySim). Wild
  -- Growth: 280 per target (ForeverDB talent text), share 0.231 per target (SixtySim).
  RANKS = {
    ["Healing Touch"] = { {1,44,0.429}, {8,100,0.571}, {14,201,0.714}, {20,362,0.857}, {26,546,1}, {32,707.5,1},
      {38,898,1}, {44,1173,1}, {50,1516,1}, {56,1920,1}, {60,2332,1} },
    ["Rejuvenation"] = { {4,32}, {10,48}, {16,92}, {22,128}, {28,168}, {34,204}, {40,284}, {46,376}, {52,496}, {58,644}, {60,776} },
    ["Regrowth"] = { {12,87,91}, {18,164,154}, {24,235,224}, {30,311,294}, {36,394,364}, {42,504,476}, {48,645,616},
      {54,817,791}, {60,1021,994} },
    ["Tranquility"] = { {30,435}, {40,645}, {50,980}, {60,1425} },
    ["Wild Growth"] = { {40,280} },
  },
  -- Assumptions: judgment calls (guess) unless marked sourced. restodruid.md explains each one.
  K = {
    critEff = 0.6,     -- guess (as holypriest): share of a crit's extra 50% that lands on missing health
    haste = 0.5,       -- guess (as holypriest): haste as a share of throughput with mana no limit
    gapChain = 20,     -- guess: gaps up to this long (sec) are a reset, not a drink
    gapRest = 60,      -- guess: gaps this long or longer mean you drink after every fight
    lag = 3,           -- sourced (the five-second rule): seconds of each gap still inside it
    innervate = 10,    -- sourced (SixtySim): Innervate is 5x Spirit regen for 20 sec, kept while casting: +4 x 0.125 x 20
  },
  -- Per encounter (fight/gap/pulls/out5 as PROFILES.holypriest):
  --   inn    Innervates on yourself per bar     htDown  Healing Touch ranks below the top you cast
  --   mix    share of your spells' healing per spell (Bloom comes on top, from your Spirit)
  -- raid:    SixtySim's single-target mix (1 boss, sourced): HT 56.5 / Regrowth 16.5 / Swiftmend 12.3 /
  --          Rejuvenation 11.6, rescaled without Bloom; HT rank 10 (sourced); one Innervate (guess);
  --          fight 180 s is the 3-minute window every profile prices mp5 on (36 x manaW).
  -- dungeon: Rejuvenation rolled on the group, Wild Growth on cooldown, Tranquility now and then (guess).
  -- solo:    leveling: Regrowth and Rejuvenation on yourself between fights, no Innervate (guess).
  enc = {
    raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.05, inn = 1, htDown = 1,
      mix = { ["Healing Touch"] = 0.583, ["Regrowth"] = 0.170, ["Swiftmend"] = 0.127, ["Rejuvenation"] = 0.120 } },
    dungeon = { fight = 40,  gap = 20, pulls = 3, out5 = 0.15, inn = 0.5, htDown = 0,
      mix = { ["Healing Touch"] = 0.30, ["Regrowth"] = 0.18, ["Swiftmend"] = 0.12, ["Rejuvenation"] = 0.22,
        ["Wild Growth"] = 0.15, ["Tranquility"] = 0.03 } },
    solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.30, inn = 0, htDown = 0,
      mix = { ["Healing Touch"] = 0.40, ["Regrowth"] = 0.30, ["Rejuvenation"] = 0.20, ["Swiftmend"] = 0.10 } },
  },
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  horizon = function(c)
    local P, cal = PROFILES.restodruid, c.cal
    local K = P.K
    local ctx = P.ctxFor(c.level, cal)
    local E = P.enc[ctx] or P.enc.solo
    local F, G = E.fight, E.gap
    if cal and (cal.fightLen or 0) > 0 then F = Mix(E.fight, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then G = Mix(E.gap, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    local chain = math.max(0, math.min(1, (K.gapRest - G) / (K.gapRest - K.gapChain)))
    local pulls = 1 + (E.pulls - 1) * chain
    local H = pulls * F + (pulls - 1) * G
    return H, { ctx = ctx, fight = F, gap = G, pulls = pulls, out5 = E.out5, inn = E.inn, E = E }
  end,

  -- Spirit from the character sheet (Bloom heals for it). The last clean reading stands in while the
  -- client hands back secret numbers in combat; with none, about 5 per level (guess).
  _last = {},
  Spirit = function(c)
    if c.spi then return c.spi end
    local last = PROFILES.restodruid._last
    if UnitStat then
      local ok, _, v = pcall(UnitStat, "player", 5)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then last.spi = v end
    end
    return last.spi or 5 * (c.level or 60)
  end,

  -- One cast of a spell at your level: base heal, share of healing power, and the multiplier the
  -- talents put on it (only Bloom's share depends on that: Bloom isn't raised by them).
  cast = function(c, name, E)
    local P = PROFILES.restodruid
    local L = c.level or 60
    local key = (name == "Swiftmend") and "Rejuvenation" or name
    local ranks, idx = P.RANKS[key], nil
    for i, r in ipairs(ranks) do if L >= r[1] then idx = i end end
    if not idx then return nil end
    if name == "Healing Touch" and E.htDown > 0 then idx = math.max(1, idx - E.htDown) end
    local r = ranks[idx]
    local splendor = c.t("Nature's Splendor") > 0
    local gift = 1 + 0.02 * c.t("Gift of Nature")
    local gen = 1 + 0.02 * c.t("Genesis")      -- periodic healing
    if key == "Rejuvenation" then
      -- Swiftmend heals for the whole Rejuvenation and leaves it ticking (Forever)
      local ticks = splendor and 5 or 4
      return r[2] * ticks / 4, 0.2 * ticks, gift * gen * (1 + 0.05 * c.t("Improved Rejuvenation"))
    elseif key == "Regrowth" then
      local ticks = splendor and 9 or 7
      local hot = r[3] * ticks / 7
      return r[2] + hot, 0.286 + 0.1 * ticks, gift * (r[2] + hot * gen) / (r[2] + hot)
    elseif key == "Tranquility" then
      return r[2], 0.335, gift * gen
    elseif key == "Wild Growth" then
      return r[2], 0.231, gift * gen
    end
    return r[2], r[3], gift
  end,

  -- The healing base D, the spells' own part of it, the shares, and Bloom: per point of healing
  -- your spells do, Bloom adds bloom = sum over Rejuvenation and Regrowth of share x Spirit / heal
  -- per cast. Bloom doesn't grow with healing power: D = (1 + bloom) / sum_i s_i c_i / (b_i + c_i HP).
  -- Measured shares (Combat tab, effective healing per spell) blend in once they cover 30% of it.
  parts = function(c)
    local P = PROFILES.restodruid
    local L = c.level or 60
    local hp = math.max(c.heal or 0, 0)
    local H, Eh = P.horizon(c)
    local E = Eh.E
    -- every heal you have is in (0 where the encounter's mix leaves it out), so a measured
    -- Wild Growth or Tranquility on a raid boss still blends in
    local raw = {}
    for name in pairs(P.RANKS) do raw[name] = 0 end
    raw["Swiftmend"] = 0
    for name, v in pairs(E.mix) do raw[name] = v end
    if c.t("Swiftmend") == 0 then raw["Swiftmend"] = nil end
    if c.t("Wild Growth") == 0 then raw["Wild Growth"] = nil end
    local cal = c.cal
    local meas = cal and cal.healShare
    if meas then
      local seen = 0
      for name in pairs(raw) do seen = seen + (meas[name] or 0) end
      if seen >= 0.3 then
        local tot = 0
        for _, v in pairs(raw) do tot = tot + v end
        for name, v in pairs(raw) do raw[name] = Mix(tot > 0 and v / tot or 0, (meas[name] or 0) / seen, cal.b or 0) end
      end
    end
    local use, tot = {}, 0
    for name, v in pairs(raw) do
      local b, cf, mul = P.cast(c, name, E)
      if b and v > 0 then use[name] = { v, b, cf, mul }; tot = tot + v end
    end
    local spi = P.Spirit(c)
    local critAvg = 1 + 0.5 * math.min(math.max(c.crit or 0, 0), 100) / 100
    local inv, bloom, shares = 0, 0, {}
    for name, e in pairs(use) do
      local s = e[1] / tot
      shares[name] = s
      inv = inv + s * e[3] / (e[2] + e[3] * hp)
      if c.t("Bloom") > 0 and (name == "Rejuvenation" or name == "Regrowth") then
        bloom = bloom + s * spi / ((e[2] + e[3] * hp) * e[4] * critAvg)
      end
    end
    local D = (inv > 0) and math.max((1 + bloom) / inv, 20) or math.max(hp + 100, 20)
    return D, math.max(D - hp, 0), shares, { inv = inv, bloom = bloom, spi = spi, H = H, E = Eh }
  end,
  healParts = function(c)
    local D, own = PROFILES.restodruid.parts(c)
    return D, own
  end,

  weights = function(c, manaW)
    local P = PROFILES.restodruid
    local K, L = P.K, c.level or 60
    local D, _, sh, px = P.parts(c)
    local p = D / 100
    local scales = (c.cal and c.cal.healScales) or 1
    local crit = math.max(c.crit or 0, 0)
    local bShare = px.bloom / (1 + px.bloom)
    -- Crit: heals and HoT ticks crit for 150% (Bloom can't), diluted by the crit you have
    local critPct = p * CritMul(0.5, crit) * K.critEff * (1 - bShare)
    -- Mana: manaW is healing power per point of mana. Tranquil Spirit: -2% a rank on Healing Touch
    -- and Tranquility.
    local cost = 1 - 0.02 * c.t("Tranquil Spirit") * ((sh["Healing Touch"] or 0) + (sh["Tranquility"] or 0))
    local mana = manaW / math.max(cost, 0.5)
    -- Over the horizon H one full bar has to last: Intellect 15 mana once; mp5 H/5; Spirit 0.125 mana
    -- a sec a point, in combat only past the five-second rule (Reflection keeps 50% at 3/3 while
    -- casting), in the gaps once the rule runs out; each Innervate on yourself adds 10 a point.
    local H, E = px.H, px.E
    local refl = 0.5 * math.min(c.t("Reflection") / 3, 1)
    local inCombat = E.pulls * E.fight * (E.out5 + (1 - E.out5) * refl)
    local inGaps = (E.pulls - 1) * math.max(E.gap - K.lag, 0)
    local spiMana = 0.125 * (inCombat + inGaps) + K.innervate * E.inn
    -- Living Spirit +5% Spirit a rank; Heart of the Wild +2% Intellect a rank. Bloom: a point of
    -- Spirit heals bloom / Spirit per point of your spells' healing, in healing power = that / inv.
    local spiMul = 1 + 0.05 * c.t("Living Spirit")
    local intMul = 1 + 0.02 * c.t("Heart of the Wild")
    local bloomSpi = (px.inv > 0 and px.spi > 0) and (px.bloom / px.spi / px.inv) or 0
    local hasteEff = K.haste * (1 - 0.5 * math.min(manaW / 0.03, 1))
    local w = {
      heal = scales,
      -- spell damage alone doesn't heal ("+X Spell Power" lines also carry heal, which counts)
      sp = 0, sp_Nature = 0, sp_Arcane = 0, sp_Fire = 0, sp_Frost = 0, sp_Holy = 0, sp_Shadow = 0,
      int = intMul * (15 * mana + critPct / ratingPer(CRIT_PER.DRUID.int, L)),
      -- 0.05 = shorter drinking
      spi = spiMul * (spiMana * mana + bloomSpi) + 0.05,
      mp5 = mana * H / 5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      haster = p * hasteEff / ratingPer(10, L),
      sta = 0.3, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, hitp = 0, hitr = 0, expp = 0, expr = 0, pierce = 0,
    }
    for k, v in pairs(w) do w[k] = v / D * 1000 end
    -- third value: for display/tests only
    return w, 1000, { enc = E.ctx, horizon = H, pulls = E.pulls, fight = E.fight, gap = E.gap,
      shares = sh, D = D, cost = cost, bloom = bShare, spirit = px.spi }
  end,
}
