-- docs/profile-drafts/demonology.lua  (draft, 27 Nov 2026 - not loaded by the addon)
--
-- PROFILES.demonology: Demonology Warlock with Demonic Pact (2/31/18 or 0/31/20 at 60, Shadow or
-- Fire variant; any Demonology-heavy build while leveling). Paste block [1] into UpgradeScout.lua
-- right after PROFILES.destruction (before `for k, p in pairs(PROFILES) do p.key = k end`).
-- It adds NO top-level local: tables and helpers hang off the profile (enc, spells, B, REF, SHADOW,
-- FIRE, PET, demon, encounter, parts). Upvalues used, all declared above PROFILES.destruction:
-- PROFILES, Mix, CritMul, ratingPer, SpellCaps, ARMOR_W. No path in weights() returns early.
--
-- warlockWeights() is NOT touched: this profile is self-contained, so Affliction and Destruction
-- are unchanged by construction. The one shared change is [2], a single condition in Weights().
-- Blocks [2] to [8] are changes OUTSIDE PROFILES, written as comments.
-- Derivation, sources and the comparison tables: docs/profile-drafts/demonology.md.

------------------------------------------------------------------------
-- [1] the profile
------------------------------------------------------------------------
-- Demonology Warlock. Spell bases and coefficients: Forever client rows (MythicSim engine data,
-- 1.60.1); demon scaling: MythicSim pets.rs (10% of your spell power as the demon's spell power,
-- 17% as its attack power, your full spell hit and crit, 8/17 of your spell hit as melee hit).
-- Checked against MythicSim (a667dce84, 2/31/18 Shadow), Wowhead (Zephan) and ConquestCapped (Kir).
PROFILES.demonology = {
  name = "Demonology", class = "WARLOCK", tree = 2, unit = "spell power",
  weapons = "caster", icon = "Spell_Shadow_Metamorphosis",
  defaultCaps = SpellCaps, spSchool = 6, intCrit = 60.6,   -- school 6 = Shadow for GetSpellBonusDamage
  -- The demon's damage grows with your spell power, hit and crit, so this profile prices it itself
  -- (and blends in the measured demon share through the spell mix). Weights() must not shrink D
  -- for the demon a second time: see [2].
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
  -- the game meter's names -> parts; anything else (wand, trinkets) is "other": doesn't scale
  spells = {
    ["Shadow Bolt"] = "sb", ["Death Coil"] = "sb", ["Searing Pain"] = "sear", ["Immolate"] = "imm",
    ["Soul Fire"] = "sf", ["Corruption"] = "corr", ["Siphon Life"] = "corr",
    ["Bane of Agony"] = "bane", ["Bane of Doom"] = "bane", ["Curse of Agony"] = "bane", ["Curse of Doom"] = "bane",
    ["Drain Life"] = "dl", ["Drain Soul"] = "dl", ["Hellfire"] = "hf", ["Hellfire Effect"] = "hf", ["Rain of Fire"] = "hf",
    ["Firebolt"] = "pf", ["Lash of Pain"] = "pl", ["Demonic Brand"] = "brand", ["Torment"] = "pm", ["Shadow Bite"] = "pm",
    ["Melee"] = "pm", ["Auto Attack"] = "pm", ["Attack"] = "pm", ["Melee Attack"] = "pm",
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

  -- Which encounter: measured gear context, else your choice (c.ctx), else raid at 60 / solo below.
  encounter = function(c)
    local prof, cal = PROFILES.demonology, c.cal
    local ctx = (cal and cal.ctx) or c.ctx or (((c.level or 0) >= 60) and "raid" or "solo")
    local d = prof.enc[ctx] or prof.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    if (c.level or 0) < 60 and ctx == "raid" then e.miss, e.mmiss = 6, 6 end   -- a low-level "raid" is dungeon mobs
    return e
  end,

  -- Returns the damage shares (demon included), D (+1 spell power = +1/D of ALL your damage, demon
  -- included), the Shadow and Fire parts of what spell power adds, the variant and the demon.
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
      a.pm = P.pm * up
      a.pl = (L >= 20 and P.pl or 0) * (1 + 0.1 * t("Improved Sayaad")) / 1.3 * up
      a.brand = P.brandM * br * up
    else                                                -- Voidwalker or Felhunter: melee only
      a.pm = P.pm * ((demon == "Felhunter") and 0.74 or 0.34) * up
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
    return s, 1 / inv, sh / inv, fi / inv, fire, demon
  end,

  weights = function(c, manaW)
    local prof = PROFILES.demonology
    local t, L = c.t, c.level
    local e = prof.encounter(c)
    local s, D, shF, fiF, fire, demon = prof.parts(c, e)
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
      pierce = p * 0.185 * (1 - other - s.pm), armor = ARMOR_W * 0.5,
      wanddps = L < 60 and 0.6 or 0.2,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }
    -- third value: display/tests (Weights() reads x.model, absent here, and x.pet with [2])
    return w, D, { enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H, taps = taps, shares = s,
      variant = fire and "fire" or "shadow", demon = demon, pet = s.pm + s.pl + s.pf + s.brand }
  end,
  talentHit = function(c) return c.t("Suppression") end,   -- 1% a rank
}

------------------------------------------------------------------------
-- [2] Weights(): don't shrink D for a demon the profile already prices (needed)
------------------------------------------------------------------------
-- BEFORE (UpgradeScout.lua, Weights(), ~line 1913):
--       if prof.class == "WARLOCK" and cal.pet and cal.pet > 0.005 then
--         local used = Mix(0, cal.pet, cal.b)
--         D = D / (1 - math.min(used, 0.8))
--         notes[#notes + 1] = { "Demon's share of your damage", 0, cal.pet, used }
--       end
-- AFTER:
--       if prof.class == "WARLOCK" and cal.pet and cal.pet > 0.005 then
--         local model = (prof.petInD and x and x.pet) or 0
--         local used = Mix(model, cal.pet, cal.b)
--         if not prof.petInD then D = D / (1 - math.min(used, 0.8)) end
--         notes[#notes + 1] = { "Demon's share of your damage", model, cal.pet, used }
--       end
-- Proof that Affliction and Destruction don't move: neither has petInD, so `model` is 0, `used` is
-- Mix(0, cal.pet, cal.b) exactly as before, the D line runs exactly as before, and the note row is
-- byte-identical. warlockWeights() itself is not edited. Only demonology takes the new branch.
-- (Self-contained alternative if [2] is not wanted: have demonology's weights() return
--  D * (1 - math.min(Mix(0, cal.pet, cal.b), 0.8)) when cal.pet > 0.005, so the division undoes
--  it. Works, but couples the profile to Weights()' internals; not recommended.)

------------------------------------------------------------------------
-- [3] AUTO (inside the ActiveProfile do-block), replace the WARLOCK line (needed):
------------------------------------------------------------------------
--     WARLOCK = { "affliction", "demonology", "destruction" },
-- The no-talents fallback (`class == "WARLOCK" and 1`) keeps Affliction for a fresh warlock.

------------------------------------------------------------------------
-- [4] ORDER: after "affliction"
------------------------------------------------------------------------
-- local ORDER = { "enhancement", "enhtank", "healing", "protection", "elemental", "feral",
--   "affliction", "demonology", "destruction", "combat", "beastmastery", "fire", "frost" }
--   (keep any keys the sibling drafts add)

------------------------------------------------------------------------
-- [5] Combat tab: WATCH entry (Cal block). Optional; nothing in weights() reads these yet.
------------------------------------------------------------------------
--     demonology = { { "player", "Decimation" }, { "pet", "Demonic Brand" } },
-- MythicSim mirrors the brand's charges on the demon as an aura named "Demonic Brand"; check the
-- live aura name and that WATCH can read pet auras before relying on it.

------------------------------------------------------------------------
-- [6] SCHOOLS (Cal block): add the missing names so the measured school split is right
------------------------------------------------------------------------
--     Fire:   "Soul Fire" is there; add nothing.   Shadow: add "Drain Soul", "Demonic Brand"?
-- Demonic Brand is the DEMON's (Shadow from the Succubus/Voidwalker/Felhunter, Fire from the Imp),
-- so it lands in the pet total, not in cal.schools; leave it out of SCHOOLS. Only "Drain Soul" is
-- worth adding to Shadow. TREES needs no change: every talent read here is already listed.

------------------------------------------------------------------------
-- [7] TALENT_CHECKS.WARLOCK candidates (only after reading the live tooltips)
------------------------------------------------------------------------
--     { "Master Demonologist", "by (%d+)%%", 10 },
--     { "Unholy Power", "by (%d+)%%", 10 },
--     { "Improved Shadow Bolt", "by (%d+)%%", 20 },
-- (Ruin, Suppression, Fel Vitality, Improved Life Tap, Demonic Embrace rows already exist.)

------------------------------------------------------------------------
-- [8] INFO.demonology (Talents/Math tabs; required)
------------------------------------------------------------------------
--   demonology = {
--     talents = {
--       { "Demonic Pact", 1, "keeps your Demonic Sacrifice bonus with a different demon out: you get +15% to one school AND your demon's damage" },
--       { "Demonic Sacrifice", 1, "Imp sacrificed: +15% Shadow; Succubus sacrificed: +15% Fire. Multiplies, so it shapes which school damage is worth more" },
--       { "Master Demonologist", 5, "+10% to the school of the demon you keep out (Succubus Shadow, Imp Fire), for you and the demon" },
--       { "Demonic Knowledge", 3, "spell power equal to your level for you and your demon (already in your character sheet)" },
--       { "Demonic Brand", 3, "Searing Pain brands the target: your demon's next hits add 65-68 + 7.8% of your spell power. Hit counts for more: the brand fires on the demon's hits that land" },
--       { "Ruin", 5, "Shadow Bolt, Searing Pain, Immolate and Soul Fire crit for 200%: crit is worth more" },
--       { "Improved Shadow Bolt", 5, "Shadow variant: each Shadow Bolt crit gives +20% Shadow damage for 12 s, so crit is worth more again" },
--       { "Decimation", 2, "below 35%: Fire variant casts fast, free Soul Fire; Shadow variant's Shadow Bolts hit harder" },
--       { "Unholy Power", 5, "+10% demon damage" },
--       { "Soul Link", 1, "+3% damage for you and the demon; it takes 30% of the damage you take" },
--       { "Fel Vitality", 3, "+15% mana for you and the demon: Intellect's mana is worth more" },
--       { "Demonic Energies", 2, "your Life Taps fill the demon's mana too: with the Imp out, Spirit is worth more" },
--       { "Malevolence", 5, "+1% crit a rank on Shadow spells (leveling builds)" },
--       { "Suppression", 5, "+1% hit a rank, counted toward your hit cap" },
--     },
--     notes = {
--       "Chosen automatically with most points in Demonology (or /us profile demonology).",
--       "Two variants: Shadow (Succubus out, Imp sacrificed, Shadow Bolt filler) and Fire (Imp out, Succubus sacrificed, Searing Pain filler, Soul Fire in the execute). Picked from the demon that is out, else from your talents (Improved Shadow Bolt / Improved Sayaad vs Improved Imp / Aftermath).",
--       "Your demon is about a fifth of your damage on a raid boss and about two fifths while leveling. It uses your spell hit and crit, and 10% of your spell power (17% as attack power), so hit and crit count for both of you while spell power mostly counts for you.",
--       "The weights are for one kind of fight: a raid boss at 60 (2.5 min, 17% to hit), a dungeon pull, or one mob your level while leveling (your demon tanks, you DoT and Drain Life). Once the Combat tab has 5 minutes of yours, your fight length, downtime and spell mix (demon included) replace those.",
--       "Shadow damage counts about 78% of spell damage in the Shadow variant and Fire about 73% in the Fire variant; the other school about a fifth.",
--       "Mana: Life Tap is your mana. Spirit adds to every tap, Intellect is 15 mana a bar, mana per 5 runs the whole horizon. Solo, the health you tap is a second bar, so Stamina is worth more.",
--       "Checked at 60 against MythicSim (1% hit 13, crit 10.8, haste 8.7, Shadow 0.79, Fire 0.18 per spell damage, Shadow build) and Wowhead / ConquestCapped (hit about 10; crit about 10 Shadow, 7 Fire; haste 7 Shadow, 6 Fire).",
--       "Not modeled: Doom/Agony timing, cooldown stacking, the demon dying, Soul Fire travel time, trinkets.",
--     },
--   },
