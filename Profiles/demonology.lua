-- Demonology profile (PROFILES.demonology). GearMeter.toc loads this after GearMeter.lua,
-- which hands over the profile table and its shared helpers through the addon namespace.
local _, ns = ...
local PROFILES = ns.PROFILES
local ARMOR_W, CalHook, CritMul, Mix, ratingPer, DB = ns.ARMOR_W, ns.CalHook, ns.CritMul, ns.Mix, ns.ratingPer, ns.DB

-- Demonology Warlock. Spell bases and coefficients: Forever client rows (MythicSim engine data,
-- 1.60.1); demon scaling: MythicSim pets.rs (10% of your spell power as the demon's spell power,
-- 17% as its attack power, your full spell hit and crit, 8/17 of your spell hit as melee hit).
-- Checked against MythicSim (a667dce84, 2/31/18 Shadow), Wowhead (Zephan) and ConquestCapped (Kir).
-- Derivation and sources: docs/profile-drafts/demonology.md. Tables and helpers hang off the profile.
PROFILES.demonology = {
  petAuto = 0.8,                      -- demon auto attack damage (Dec 2026: -20%)
  name = "Demonology", class = "WARLOCK", tree = 2, unit = "spell power",
  weapons = "caster", icon = "Spell_Shadow_Metamorphosis",
  spSchool = 6, intCrit = 60.6,   -- school 6 = Shadow for GetSpellBonusDamage
  -- The hit cap is the miss chance of the encounter the weights are for (as for Frost).
  defaultCaps = function(level)
    local prof = PROFILES.demonology
    return { hit = prof.miss(level, prof.ctxFor(level, CalHook.For("demonology"))), exp = 0 }
  end,
  -- The demon's damage grows with your spell power, hit and crit, so this profile prices it itself
  -- (and blends in the measured demon share through the spell mix). Weights() leaves D
  -- alone for it (its WARLOCK demon division skips petInD profiles).
  petInD = true,
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T, G, gapW  fight length, time out of combat before the next one, share of G spent refilling
  --   miss        your spell miss chance before hit      mmiss  your demon's melee miss chance
  --   aoe         Hellfire / Rain of Fire share           brand  share of Demonic Brand kept up
  --   petUp       share of the fight your demon is out and attacking
  --   ext         mana per sec from outside you (potions, runes, Judgement of Wisdom, regen)
  --   hpTap       share of your health bar each fight spends on Life Tap and gets back in downtime
  -- raid:    level 63 boss, 2.5 min, raid buffs; healers refill the health you tap.  (sims: 2 min)
  -- dungeon: level 61-62 pull, 40 s; packs get Hellfire; no brand on fast trash.        (guess)
  -- solo:    one mob your level, 30 s, 20 s between; your demon tanks; Drain Life fills from 30.
  enc = {
    raid    = { T = 150, G = 0,  gapW = 0,   miss = 17, mmiss = 8, aoe = 0,    brand = 1,   petUp = 1,   ext = 50, hpTap = 0 },
    dungeon = { T = 40,  G = 15, gapW = 0.5, miss = 6,  mmiss = 6, aoe = 0.25, brand = 0.5, petUp = 0.9, ext = 20, hpTap = 0.15 },
    solo    = { T = 30,  G = 20, gapW = 1,   miss = 4,  mmiss = 5, aoe = 0,    brand = 1,   petUp = 1,   ext = 0,  hpTap = 0.3, drain = true },
  },
  -- the Combat tab's source labels -> parts; anything else (wand, your own white hits, trinkets,
  -- the Imp's Fire Shield) is "other": doesn't scale. The demon's are labeled "Pet melee" and
  -- "Pet <spell>"; Demonic Brand is listed both ways, as the game may credit it to you or the demon.
  -- Other warlock trees' spells count as the closest part (they scale with spell power too).
  spells = {
    ["Shadow Bolt"] = "sb", ["Death Coil"] = "sb", ["Shadowburn"] = "sb", ["Haunt"] = "sb",
    ["Searing Pain"] = "sear", ["Incinerate"] = "sear", ["Conflagrate"] = "sear", ["Immolate"] = "imm",
    ["Soul Fire"] = "sf", ["Corruption"] = "corr", ["Siphon Life"] = "corr", ["Unstable Affliction"] = "corr",
    ["Bane of Agony"] = "bane", ["Bane of Doom"] = "bane", ["Curse of Agony"] = "bane", ["Curse of Doom"] = "bane",
    ["Drain Life"] = "dl", ["Drain Soul"] = "dl", ["Hellfire"] = "hf", ["Hellfire Effect"] = "hf", ["Rain of Fire"] = "hf",
    ["Seed of Corruption"] = "hf",
    ["Pet melee"] = "pm", ["Pet Torment"] = "pm", ["Pet Shadow Bite"] = "pm", ["Pet Firebolt"] = "pf",
    ["Pet Lash of Pain"] = "pl", ["Pet Demonic Brand"] = "brand", ["Demonic Brand"] = "brand",
  },
  -- Each part's base damage over its coefficient (spell-power units) at level 60. Client rows:
  -- Shadow Bolt 268 / 0.857, Searing Pain 114 / 0.429, Immolate 158 / 0.20 + 55 / 0.13 a tick,
  -- Soul Fire 439 / 1.0, Corruption 73 / 0.20, Bane of Doom 1742 / 4.0, Bane of Agony 46 / 0.133,
  -- Drain Life 51 / 0.10. Demons, in YOUR spell power: Succubus swing (113 + 258 AP / 7) over
  -- 0.17 x 2/14; Lash of Pain 50 / (0.429 x 0.10); Firebolt 45.2 / (0.571 x 0.10); Demonic Brand
  -- 66.5 / 0.078. Lash and Firebolt add 10 x level x Demonic Knowledge/3 (the demon's own bonus).
  B = { sb = 313, sear = 266, immD = 790, immT = 423, sf = 439, corr = 365, doom = 436, agony = 346,
    dl = 510, hf = 2000, pm = 6171, pl = 1166, pf = 792, brand = 853 },
  REF = { sb = 313, sear = 266, immD = 790, immT = 423, sf = 439, corr = 365, bane = 436, dl = 510,
    hf = 2000, pm = 6171, pl = 1766, pf = 1392, brand = 853 },
  -- Damage split on a raid boss at 60, 600 spell power, full talents, 2 min (a timeline built from
  -- the client rows, checked against MythicSim's 2/31/18 Shadow fight log). Demon parts in PET.
  SHADOW = { sb = 0.33, bane = 0.14, corr = 0.13, immD = 0.033, immT = 0.073, sear = 0.077 },
  FIRE   = { sear = 0.315, immD = 0.061, immT = 0.097, sf = 0.132, corr = 0.096, bane = 0.102 },
  PET    = { pm = 0.089, pl = 0.017, pf = 0.112, brandM = 0.109, brandI = 0.085 },

  -- The demon that is out, if the game will say (nil otherwise: dismissed, dead, or no API).
  demon = function()
    if not (UnitExists and UnitCreatureFamily) then return nil end
    local ok, ex = pcall(UnitExists, "pet")
    if not ok or (issecretvalue and issecretvalue(ex)) or not ex then return nil end
    local ok2, f = pcall(UnitCreatureFamily, "pet")
    if not ok2 or (issecretvalue and issecretvalue(f)) or type(f) ~= "string" then return nil end
    if f == "Sayaad" or f == "Incubus" then f = "Succubus" end
    if f == "Succubus" or f == "Imp" or f == "Voidwalker" or f == "Felhunter" then return f end
    return nil
  end,

  -- Which encounter: the gear context you score for with /gm contexts on, else raid at 60 and
  -- solo below it (with the split off every fight is filed as "solo", so cal.ctx says nothing).
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  miss = function(level, ctx)
    if (level or 0) < 60 and ctx == "raid" then return 6 end   -- a low-level "raid" is dungeon mobs
    return (PROFILES.demonology.enc[ctx] or PROFILES.demonology.enc.solo).miss
  end,
  encounter = function(c)
    local prof, cal = PROFILES.demonology, c.cal
    local ctx = prof.ctxFor(c.level, cal)
    local d = prof.enc[ctx] or prof.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    e.miss = prof.miss(c.level, ctx)
    if (c.level or 0) < 60 and ctx == "raid" then e.mmiss = 6 end
    return e
  end,

  -- Returns the damage shares (demon included), D (+1 spell power = +1/D of ALL your damage, demon
  -- included), the Shadow and Fire parts of what spell power adds, the variant, the demon and the
  -- demon's modeled share (before the measured mix: the Character tab shows it against the measured one).
  parts = function(c, e)
    local prof = PROFILES.demonology
    local t, L, sp = c.t, c.level, math.max(c.sp or 0, 0)
    local cal = c.cal
    -- Variant: Fire = Imp out, Succubus sacrificed; Shadow = Succubus out, Imp sacrificed.
    local live = prof.demon()
    local lean = t("Improved Shadow Bolt") + t("Improved Sayaad") - t("Improved Imp") - t("Aftermath")
    local fire
    if live == "Imp" and t("Demonic Pact") > 0 then fire = true
    elseif live == "Succubus" then fire = false
    else fire = lean < 0 end
    if cal and cal.schools and (cal.b or 0) >= 0.5 and (cal.schools.Fire or 0) > (cal.schools.Shadow or 0) + 0.2 then fire = true end
    local demon = live or (fire and "Imp") or (L >= 20 and "Succubus") or (L >= 10 and "Voidwalker") or "Imp"

    local lv = math.max(L, 8) / 60
    local fo, fp = math.max(lv ^ 1.6, 0.03), lv ^ 1.2     -- own spell ranks / demon creature scaling
    local dk = t("Demonic Knowledge") / 3
    local B = prof.B
    local base = { sb = B.sb * fo, sear = B.sear * fo, immD = B.immD * fo, immT = B.immT * fo, sf = B.sf * fo,
      corr = B.corr * fo, bane = ((e.T >= 60 and L >= 60) and B.doom or B.agony) * fo, dl = B.dl * fo,
      hf = B.hf * fo, pm = B.pm * fp, pl = B.pl * fp + 10 * L * dk, pf = B.pf * fp + 10 * L * dk,
      brand = B.brand * lv }

    -- the reference split, reshaped by the talents you actually have
    local a = { sb = 0, sear = 0, immD = 0, immT = 0, sf = 0, corr = 0, bane = 0, dl = 0, hf = 0,
      pm = 0, pl = 0, pf = 0, brand = 0, other = 0 }
    for k, x in pairs(fire and prof.FIRE or prof.SHADOW) do a[k] = x end
    local dsOn = t("Demonic Sacrifice") > 0 and t("Demonic Pact") > 0
    local msch = (1 + 0.02 * t("Master Demonologist")) / 1.1 * (dsOn and 1 or 1 / 1.15)
    local afp = ({ 0, 3, 7, 10 })[math.min(3, math.floor(t("Agonizing Flames"))) + 1] or 0
    local afd = (1 + afp / 100) / 1.1
    if fire then
      a.sear = a.sear * msch * afd
      a.immD = a.immD * msch * afd * (1 + 0.1 * t("Aftermath")) / 1.5
      a.immT = a.immT * msch * afd
      a.sf = a.sf * msch * afd * math.min(1, t("Decimation") / 2) * (L >= 48 and 1 or 0)
    else
      local isb = (1 + 0.01 * t("Improved Shadow Bolt")) / 1.05      -- 4% a rank, ~25% uptime
      a.sb, a.corr, a.bane = a.sb * msch * afd * isb, a.corr * msch * isb, a.bane * msch * isb
      a.sear = a.sear * afd * (t("Demonic Brand") > 0 and 1 or 0.25)
      a.immD = a.immD * afd * (1 + 0.1 * t("Aftermath"))
      a.immT = a.immT * afd
    end
    if L < 18 then a.sear = 0 end
    local P = prof.PET
    local up = (1 + 0.02 * t("Unholy Power")) / 1.1 * e.petUp
    local br = t("Demonic Brand") / 3 * e.brand
    if demon == "Imp" then
      a.pf = P.pf * (1 + 0.1 * t("Improved Imp")) / 1.3 * up
      a.brand = P.brandI * br * up
    elseif demon == "Succubus" then
      a.pm = P.pm * prof.petAuto * up
      a.pl = (L >= 20 and P.pl or 0) * (1 + 0.1 * t("Improved Sayaad")) / 1.3 * up
      a.brand = P.brandM * br * up
    else                                                -- Voidwalker or Felhunter: melee only
      a.pm = P.pm * prof.petAuto * ((demon == "Felhunter") and 0.74 or 0.34) * up
      a.brand = P.brandM * br * up
    end
    -- the same split at your level and spell power: damage ~ (base + spell power)
    for k, b in pairs(base) do a[k] = a[k] * (b + sp) / (prof.REF[k] + 600) end
    -- solo: your demon tanks, you DoT and fill with the wand (below 30) or Drain Life (from 30)
    if e.drain then
      local fk = fire and "sear" or "sb"
      local f = a[fk]
      if L >= 30 then a.dl, a[fk] = 0.6 * f, 0.4 * f else a.other, a[fk] = 0.5 * f, 0.5 * f end
    end
    if e.aoe > 0 and L >= 30 then
      local own = a.sb + a.sear + a.immD + a.immT + a.sf + a.corr + a.bane + a.dl
      a.hf = e.aoe / (1 - e.aoe) * own * (fire and 1 or 0.8)
    end
    local tot = 0
    for _, v in pairs(a) do tot = tot + v end
    tot = math.max(tot, 1e-6)
    local s = {}
    for k, v in pairs(a) do s[k] = v / tot end
    local petModel = s.pm + s.pl + s.pf + s.brand      -- the demon's share before any measured mix

    -- your own mix, demon included, once the Combat tab has seen enough of it
    if cal and cal.srcShare then
      local meas, seen = { sb = 0, sear = 0, imm = 0, sf = 0, corr = 0, bane = 0, dl = 0, hf = 0,
        pm = 0, pl = 0, pf = 0, brand = 0, other = 0 }, 0
      for name, v in pairs(cal.srcShare) do
        if type(v) == "number" then
          local k = prof.spells[name] or "other"
          meas[k] = meas[k] + v
          seen = seen + v
        end
      end
      if seen > 0.5 then
        local split = (s.immD + s.immT > 0) and s.immD / (s.immD + s.immT) or 0.3
        meas.immD, meas.immT, meas.imm = meas.imm * split, meas.imm * (1 - split), nil
        for k, v in pairs(meas) do s[k] = Mix(s[k] or 0, v / seen, cal.b or 0) end
      end
    end

    local inv, sh, fi = 0, 0, 0
    for k, b in pairs(base) do
      local x = (s[k] or 0) / (b + sp)
      inv = inv + x
      if k == "sb" or k == "corr" or k == "bane" or k == "dl" or (k == "brand" and demon ~= "Imp") then sh = sh + x
      elseif k == "sear" or k == "immD" or k == "immT" or k == "sf" or k == "hf" or k == "brand" then fi = fi + x end
    end
    inv = math.max(inv, 1e-6)
    return s, 1 / inv, sh / inv, fi / inv, fire, demon, petModel
  end,

  weights = function(c, manaW)
    local prof = PROFILES.demonology
    local t, L = c.t, c.level
    local e = prof.encounter(c)
    local s, D, shF, fiF, fire, demon, petModel = prof.parts(c, e)
    local p = D / 100
    local other = s.other or 0
    local hn = c.hitNow or 0

    -- Crit. Ruin: Shadow Bolt, Searing Pain, Immolate and Soul Fire crit for 200% at 5/5. DoT ticks
    -- crit for 150% (Pandemic raises it). Your demon crits with your spell crit: its spells and
    -- Demonic Brand for 150%, its swings for 200% (plus ~4% crit of its own). Agonizing Flames adds
    -- 10% crit to Searing Pain, Malevolence 1% a rank to Shadow spells. Shadow variant: each Shadow
    -- Bolt crit puts up Improved Shadow Bolt (+4% a rank to your Shadow damage for 12 s), so crit
    -- also raises its uptime.
    local cr, mal = c.crit or 0, t("Malevolence")
    local afc = ({ 0, 3, 7, 10 })[math.min(3, math.floor(t("Agonizing Flames"))) + 1] or 0
    local bR, bD = 0.5 * (1 + t("Ruin") / 5), 0.5 * (1 + t("Pandemic") / 3)
    local function cm(b, x) return (cr + x < 100) and CritMul(b, cr + x) or 0 end
    local m = math.max(0, e.miss - hn) / 100
    local critFrac = s.sb * cm(bR, mal) + s.sear * cm(bR, afc) + (s.immD + s.immT + s.sf + s.hf) * cm(bR, 0)
      + (s.corr + s.bane + s.dl) * cm(bD, mal) + (s.pl + s.brand) * cm(0.5, 0) + s.pf * cm(0.5, 4.4) + s.pm * cm(1, 4)
    local I = t("Improved Shadow Bolt")
    if I > 0 and s.sb > 0 then
      local k = math.min(6, math.max(0.5, 2.4 * s.sb / 0.33))     -- Shadow Bolts per 12 s
      local pc = math.min(0.99, (cr + mal) / 100 * (1 - m))
      local U = 1 - (1 - pc) ^ k
      local dU = k * (1 - pc) ^ (k - 1) * 0.01 * (1 - m)
      local so = s.sb + s.corr + s.bane + s.dl
      critFrac = critFrac + 100 * 0.04 * I * so * dU / (1 + 0.04 * I * U * so)
    end
    local critPct = p * critFrac

    -- Hit, against this encounter's miss chance. Your demon uses your spell hit for its spells and
    -- 8/17 of it as melee hit; Demonic Brand fires on the demon's hits that land. A missed DoT is
    -- recast and costs about a cast (0.45 of its damage, as for Affliction). Past the miss chance
    -- your own spells gain nothing, but the demon's swings still do until its melee cap.
    local hitPct = 0
    local own = s.sb + s.sear + s.immD + s.sf + s.hf + s.dl + 0.45 * (s.corr + s.bane + s.immT)
      + s.pl + s.pf + (demon == "Imp" and s.brand or 0)
    if hn < e.miss then hitPct = p * own / (1 - (e.miss - hn) / 100) end
    local mm = e.mmiss - 8 / 17 * hn
    if mm > 0 then
      hitPct = hitPct + p * (s.pm + (demon ~= "Imp" and s.brand or 0)) * (8 / 17) / (1 - mm / 100 - 0.065)
    end

    -- Mana over one bar's horizon. Warlock mana comes from Life Tap (420 + Spirit a tap at 60):
    -- Spirit adds to every tap (and, with Demonic Energies, to the Imp's), mp5 runs the horizon,
    -- Intellect is 15 mana per bar. Solo, the health you tap is your second bar: Stamina refills it.
    local pool = 30 * L + 1.2 * L * L
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    if c.gearDelta and c.gearDelta.int then pool = math.max(100, pool + 15 * c.gearDelta.int) end
    local rate = 2.3 * L                                -- mana per sec while casting (145 in MythicSim's log)
    local n = e.gapW > 0 and math.max(1, math.min(8, 2 * pool / (rate * e.T))) or 1
    local H = n * (e.T + e.gapW * e.G)
    local ilt = t("Improved Life Tap")
    local perTap = ((L >= 56 and 420 or math.max(20, 7.5 * L)) + 100) * (1 + 0.1 * ilt)
    local taps = math.max(0, (rate - e.ext) * n * e.T - pool) / perTap
    local spiLT = 1 + ((demon == "Imp") and t("Demonic Energies") / 2 or 0)
    local demb = 1 + 0.03 * t("Demonic Embrace")
    -- haste: 1% more casts of your filler (DoT ticks, channels and the demon don't speed up),
    -- and 1% more of the mana a bar's worth of fights costs
    local filler = (fire and s.sear or s.sb) + s.dl
    local hf = math.min(1.2, filler / 0.5)

    local w = {
      sp = 1, sp_Shadow = shF, sp_Fire = fiF,
      int = 15 * manaW * (1 + 0.05 * t("Fel Vitality")) + critPct / ratingPer(60.6, L),
      spi = manaW * (taps * (1 + 0.1 * ilt) * spiLT + 0.125 * n * e.gapW * e.G) + 0.02,
      mp5 = manaW * H / 5,
      sta = 0.2 * demb + manaW * 10 * demb * e.hpTap * n,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      haster = math.max(0.3 * p * hf, p * hf - manaW * 0.01 * rate * n * e.T) / ratingPer(10, L),
      pierce = p * 0.185 * (1 - other - s.pm - s.pl - s.pf - s.brand), armor = ARMOR_W * 0.5,   -- your demon doesn't pierce
      wanddps = L < 60 and 0.6 or 0.2,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }
    -- third value: display/tests (Weights() reads x.pet for the demon note; x.model is absent here)
    return w, D, { enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H, taps = taps, shares = s,
      variant = fire and "fire" or "shadow", demon = demon, pet = petModel, petUsed = s.pm + s.pl + s.pf + s.brand }
  end,
  talentHit = function(c) return c.t("Suppression") end,   -- 1% a rank
}
