# Demonology Warlock (`demonology`): weight model draft

Status: landed on main in #221 (3 Dec 2026); changes from this draft are in `QUEUE.md`. Draft of 27 Nov 2026. Code: `docs/profile-drafts/demonology.lua`. Block [1] drops in after
`PROFILES.destruction`. Blocks [2] to [8] are changes outside PROFILES. Nothing in the addon, tests or
tools was changed.

Short version:
- **The model rebuilds Demonology's damage part by part, demon included.** It covers the warlock's
  Shadow Bolt or Searing Pain filler, Immolate, Corruption, the Bane, Soul Fire and Drain Life, plus
  the demon's swings, Lash of Pain or Firebolt, and Demonic Brand.
- **Each part has its Forever base damage and coefficient.** The demon parts use Forever's pet scaling:
  - the demon gets 10% of your spell power as spell power and 17% as attack power;
  - it gets your full spell hit and crit;
  - its melee hit is 8/17 of your spell hit.
- **So hit and crit count for both of you, but spell power mostly counts for you.** That is why
  Demonology values hit and crit high relative to spell power.
- **It covers both variants:**
  - Shadow: Succubus out, Imp sacrificed.
  - Fire: Imp out, Succubus sacrificed.
- **Accuracy on a level-63 boss** against Wowhead and ConquestCapped:
  - Hit, crit, haste and the school split land within about 15%.
  - The school split matches MythicSim within 2 points.
  - MythicSim's hit is about 25–35% higher than this model; §6.1 explains why.
- **Solo play works differently.** Your demon tanks and does about 40% of the damage at level 30.
  Life Tap and Drain Life replace drinking, so Spirit and Stamina have real mana value.

The profile is self-contained. `warlockWeights()` is not touched. The only shared edit is one condition
in `Weights()` ([2]), so the demon's share isn't applied twice.

---

## 1. Sources (read in full unless marked)

| Source | URL | Date | Used for | Trust |
|---|---|---|---|---|
| Wowhead Demonology overview, talents, rotation, stats, leveling (Zephan) | https://www.wowhead.com/forever/guide/classes/warlock/demonology/overview-pve-dps and `/talent-builds-pve-dps`, `/rotation-cooldowns-pve-dps`, `/stat-priority-pve-dps`, `/dps-leveling-tips` | updated 14 Nov 2026 | builds (2/31/18 Fire and Shadow), rotation, Brand text (2 charges/rank, 65–68 + 7.8% SP), Decimation, Life Tap 424 + Spirit, Spirit regen, leveling flow, weights "hit ≈ 10 SP, crit ≈ hit (Shadow) / 7 (Fire), haste 7 / 6, off-school ≈ 1/5" | High for mechanics; the weights are paraphrased sim output |
| ConquestCapped stat priority and talents (Kir) | https://conquestcapped.com/guides/wow-forever/wow-forever-demonology-warlock-stat-priority/, `…-demonology-warlock-talents/` | 24 Nov 2026 | hit table 4/5/6/17, pre-raid hit 7–8.8%, Demonic Knowledge = level, Ruin 5/5, ISB 20%/12 s, Aftermath 5/5, "hit ≈ 10 SP, crit ≈ hit / 7, haste 6–7", talent lists for both builds | Medium-high |
| MythicSim Warlock hub and Demonology stat priority | https://mythicsim.com/wow-forever/warlock, https://mythicsim.com/wow-forever/stat-priority/demonology-warlock | engine a667dce84, client 1.60.1.70707, 10k iterations, simmed 26 Nov 2026 | EP: hit 1.29 (12.9 SP per 1%), haste 0.87, crit rating 0.77 (10.8 per 1%), Int 0.45, mp5 0.28, pierce 2.26, Shadow 0.79, Fire 0.18, Sta 0; 988 DPS at 0.777 DPS/SP | High (independent engine) |
| MythicSim engine source (`sage3648/mythicsim-forever-engine`, commit 5eb7225, 27 Nov) | `src/classes/warlock/prepare/pets.rs`, `prepare/talents/demonology.rs`, `prepare/talents/destruction.rs`, `talents/demonic_brand.rs`, `talents/decimation.rs`, `talents/improved_shadow_bolt.rs`, `spells/life_tap.rs`, `data/spells.jsonl`, `docs/levels.md`, `fixtures/mage/prepared-v2/production-demonology-warlock.*` | read 27 Nov 2026 | client spell rows (bases, coefficients), pet inheritance (0.10 SP, 0.17 AP, full hit/crit, 8/17 melee hit), demon base weapons, talent values, ISB warlock-only, 25 Nov Succubus crit hotfix, demon level scaling, a 120 s Shadow fight log (damage by spell and demon) | **High for client data**; the fixture is an older Go-reference APL (brand refresh less often than the live preset) |
| Warcraft Tavern Demonology guide (Zephan) | https://www.warcrafttavern.com/forever/guides/demonology-warlock | updated 1 Nov 2026 | "demon deals about a fifth of your damage", builds within 3%, Life Tap 424 + Spirit, Demonic Energies | Medium (older) |

**Hotfixes.** I didn't read the November hotfix posts themselves. Two are cited inside the MythicSim
source, which matters for the demon:
- **25 Nov:** the Succubus/Incubus had 5% too much crit, now removed. That leaves it 1.2% crit of its
  own; the model uses about 4% own crit on swings (see the open items).
- **11 Nov:** class tuning changed Firebolt ranks 1–4, which affects leveling only.

**Build.** The brief says 0/31/20. Every source uses **2/31/18**: Suppression 1 and Improved
Corruption 1. The model reads every talent by name, so either build works.

## 2. Code study: what the profile plugs into

- **`casterBase` / `warlockWeights` are not used.** A single `7 × level` term can't cover the
  base/coefficient ratios here:
  - Shadow Bolt is 313 SP units and Searing Pain 266.
  - The demon's swing is 6171 SP units, so it is almost all base damage.
  - Instead, D is built as in the Frost draft: `D = 1 / Σ s_x / (B_x + SP)`.
- **`c` fields read:**
  - `level`, `sp` (`GetSpellBonusDamage(6)`, Shadow plus generic, which already includes Demonic
    Knowledge), `crit`, `hitNow` (gear + Suppression + Dwarf), `t()`;
  - `cal` (`ctx`, `fightLen`, `gap`, `b`, `srcShare`, `schools`), `gearDelta.int`, and `ctx` if the
    Frost draft's [5] lands.
- **APIs:** `UnitExists`/`UnitCreatureFamily("pet")` (pcall, secret-safe) to see which demon is out,
  and `UnitPowerMax` (as Frost).
- **Stat keys output:** `sp sp_Shadow sp_Fire int spi mp5 sta critp critr hitp hitr haster pierce
  armor wanddps`, with `str agi ap wdps expp expr` set to 0. No new parser key.
- **What `Weights()` does after the profile:**
  - It remixes `sp_<School>` from `cal.schools`. That split counts your own spells only, so the
    demon's generic-only ~2% is folded into the schools; this overvalues school items by ≤2%.
  - It applies the Human/Gnome tweaks and the overrides.
  - It divides D by `1 − pet share` for every WARLOCK profile. **That is wrong here:** this profile
    already includes the demon in D and blends the measured demon share through `srcShare`. [2]
    gates the division behind `not prof.petInD`.
- **`srcShare` includes demon sources.** `Measure` divides by the total including the pet. The
  profile maps Firebolt, Lash of Pain, Demonic Brand and white hits (Melee / Auto Attack) to the demon
  parts. Anything unknown (wand, trinkets) is non-scaling `other`.
- **Footgun rules:** no top-level local, no early return, and every key is set on every path.

## 3. Forever mechanics used

| Mechanic | Value | Source / disagreement |
|---|---|---|
| Shadow Bolt r10 | 268 base, 0.857, 3.0 s (2.5 with Bane 5/5), 380 mana | client row; matches the MythicSim log (avg hit 1180 at ≈600 SP × 1.51 Shadow multipliers) |
| Searing Pain r6 | 114, 0.429, 1.5 s, 168 mana | client |
| Immolate r8 | 158 / 0.20 direct, 55 / 0.13 × 5 ticks | client |
| Corruption r7 | 73 / 0.20 × 6 ticks, 2.0 s (1.6 with Improved Corruption 1) | client, Wowhead |
| Bane of Agony / Doom | 46 / 0.133 × 12 ticks; Doom 1742 + **4.0** × SP after 60 s, 60 s cooldown | client (Doom coefficient 4.0 looks high; open) |
| Soul Fire r2 | 439, 1.0; Bane −2 s, Decimation 2/2 −40% cast, 6 s cooldown, no shard below 35% | client, Wowhead |
| Drain Life r6 | 51 / 0.10 a tick (a 15 s version 403689 also exists) | client |
| Demon scaling | demon SP = 10% of yours (+ its own Demonic Knowledge = level), AP = 17% of your SP, your full spell hit and crit, melee hit = 8/17 × your spell hit | MythicSim `pets.rs`, citing the Forever devs (22 Oct) |
| Demon school damage | **not inherited** (MythicSim, from logs: "81 fire and shadow spell damage the demon does not inherit") | **conflict:** Wowhead and ConquestCapped say "your highest school". Model: generic only |
| Succubus | swing 95–131 / 2.0 s; Lash of Pain 50 + 0.429 × demon SP, 12 s cd; Improved Sayaad +10%/rank | MythicSim |
| Imp | Firebolt r7 45.2 + 0.571 × demon SP, a cast every 2.4 s, 115 mana; Improved Imp +10%/rank; Demonic Energies feeds it Life Tap mana | MythicSim, Wowhead |
| Voidwalker / Felhunter | swing 31–46 / 70–97, no damage spells | MythicSim |
| Demonic Brand | Searing Pain → 2 charges/rank (6), 10 s; each landed direct demon hit adds 65–68 + 7.8% of (your SP + school power); crits for 150% | Wowhead, MythicSim `demonic_brand.rs` |
| Demonic Sacrifice (Forever) | Imp → +15% Shadow; Succubus → +15% Fire; 2 h; Pact keeps it while a different demon is out | Wowhead, client 18789/18791 |
| Master Demonologist | +2%/rank (10%) to the out demon's school, for you and the demon | client, MythicSim |
| Soul Link | +3% damage for both; 30% of damage taken goes to the demon | client 25228 |
| Demonic Knowledge | 33/67/100% of level as SP for both while the demon is out | MythicSim, ConquestCapped |
| Unholy Power | +2%/rank demon damage | MythicSim |
| Ruin | +20%/rank crit bonus on Destruction spells → 200% | client, all guides. Assumed to cover Immolate's DoT too (open) |
| Improved Shadow Bolt | Shadow Bolt crit → +4%/rank Shadow damage taken, 12 s, no charges, **warlock only** | MythicSim. **Conflict:** ConquestCapped says it covers the Succubus |
| Agonizing Flames | +3/7/10% Destruction damage and Immolate DoT; +3/7/10% Searing Pain crit | MythicSim |
| Aftermath | +10%/rank Immolate impact | MythicSim |
| Decimation | below 35%: Shadow Bolt and Searing Pain +3%/rank; Soul Fire as above | MythicSim |
| Malevolence | +1%/rank crit, Shadow spells (client 1310949) | Wowhead leveling "more Shadow crit". The MythicSim hub's "Malevolence gives the pet tree a raid contribution" is a different (SoD-era) row 449919 |
| DoT crits | yes, for 150% (Pandemic +33%/rank) | Wowhead, MythicSim |
| Haste | own casts and GCD only; not DoT ticks, channels or the demon | Wowhead, ConquestCapped |
| Hit cap | 17% boss, 6% level 62, 5% level 61, 4% your level; no 1% floor | ConquestCapped, Wowhead; MythicSim uses 16% (floor) |
| Life Tap r6 | 420 (+level) + Spirit, ×1.1/rank Improved Life Tap; doesn't break the 5-second rule | client, Wowhead (424) |
| Spell pierce | DoTs take 1/10 of its effect | **conflict:** Wowhead says 1/10; MythicSim's pierce EP (2.26) implies full. Model: full on your spells, 0 on demon swings |
| Felguard | **not in Forever** (absent from the Demonology talent list in `TREES` and every guide) | the brief mentions it; solo tanking is the Voidwalker or the Succubus with Brand |

**Raid rotation** (Wowhead, MythicSim presets):
- **Both variants:** keep Corruption, Immolate and the Bane up (Doom with ≥1 min left, else Agony),
  plus the assigned curse.
- **Shadow:** recast Searing Pain whenever the brand drops (≈ every 8–10 s), and fill with Shadow Bolt.
- **Fire:** Searing Pain is the filler (so the brand is always up); cast Soul Fire on cooldown during
  Decimation; Life Tap when the Imp runs low.

**Leveling** (Wowhead):
- Voidwalker until 20, then the Succubus.
- DoT the mob, let the demon tank, and keep the brand on its target from 25–27.
- Wand filler until 30, then Drain Life; Life Tap for mana, Drain Life for health.
- At 40, Pact: sacrifice the Imp and keep the Succubus.
- The last 20 points go to Affliction (Improved Corruption, Improved Life Tap, Suppression, Improved
  Drains, Pandemic).

## 4. Encounters (defaults; every value is a guess unless marked)

Context choice is the same as Frost: `cal.ctx`, then `c.ctx`, then raid at 60 and solo below 60. Measured
`fightLen`, `gap` and `srcShare` (demon included) replace the defaults, blended by `cal.b`.

| | raid | dungeon | solo |
|---|---|---|---|
| T fight, s | 150 (sims: 120) | 40 | 30 |
| G downtime, s / gapW | 0 / 0 | 15 / 0.5 | 20 / 1 |
| miss (spell) | 17 (sourced) | 6 (sourced, level 62 boss) | 4 (sourced) |
| demon melee miss | 8 (17 × 8/17, sourced) | 6 | 5 (sourced) |
| AoE share (Hellfire/Rain) | 0 | 0.25 | 0 (measured mix handles AoE grinding) |
| Brand kept up | 1 | 0.5 (Wowhead: skip the brand on trash) | 1 |
| demon out and attacking | 1 (boss AoE does 50% to demons) | 0.9 | 1 |
| mana from outside, /s | 50 (MythicSim log: pots, rune, JoW, regen) | 20 | 0 |
| health bar spent on Life Tap per fight | 0 (healers) | 0.15 | 0.3 |
| filler | Shadow Bolt / Searing Pain | same | wand below 30, Drain Life from 30 (60% of filler time) |

## 5. Derivation

Notation: `p = D/100` (spell power per +1% of all damage); `s_x` is part x's share of all damage, demon
included.

### 5.1 Damage split and D
- **Reference split.** It was built from a 120 s timeline on the client rows. The reference is 600
  sheet SP, 12% crit, 8% hit and full talents. For the Shadow variant, each part's per-cast damage was
  checked against MythicSim's Shadow fight log (Brand hit 155, Shadow Bolt 1180).

  | Part | Shadow | Fire |
  |---|---|---|
  | Filler | Shadow Bolt 33.0% | Searing Pain 31.5% |
  | Bane | 14.0% | 10.2% |
  | Corruption | 13.0% | 9.6% |
  | Immolate (direct + DoT) | 3.3 + 7.3% | 6.1 + 9.7% |
  | Searing Pain (brand refresh) | 7.7% | (filler) |
  | Soul Fire | — | 13.2% |
  | Demon: swings | 8.9% | — |
  | Demon: Lash / Firebolt | 1.7% | 11.2% |
  | Demonic Brand | 10.9% | 8.5% |
  | **Demon total** | **21.5%** | **19.7%** |

  The demon totals agree with Warcraft Tavern's "about a fifth". MythicSim's older log has 17.6%, with
  fewer brand refreshes.
- **Reshaped by talents and encounter:**
  - Master Demonologist, Demonic Sacrifice (only with Pact), Agonizing Flames, Improved Shadow Bolt
    and Aftermath;
  - Unholy Power, Improved Sayaad / Improved Imp, Demonic Brand rank × brand uptime;
  - Decimation (gates Soul Fire), and which demon is out (Voidwalker swing ×0.34, Felhunter ×0.74);
  - the solo filler swap (wand or Drain Life), and the dungeon Hellfire share.
- **Below 60:** each part moves with `(B_x(L) + SP)/(B_x(60) + 600)`. Own spells' B use
  `(L/60)^1.6`, a fit to the Shadow Bolt rank table (68 at 20, 118 at 36, 223 at 52, 313 at 60).
  Demon swings and spells use `(L/60)^1.2` (creature DPS, 0.345 at 25 in MythicSim); Brand uses `L/60`.
- **D and the school split:**
  - `D = 1 / Σ s_x/(B_x + SP)`.
  - Demon parts have huge B (swing 6171), so they add little to D but count fully for hit and crit.
  - `sp_Shadow` = the Shadow slope (Shadow Bolt, Corruption, Bane, Drain Life, and the Brand when a
    Shadow demon is out, since Brand reads school power).
  - `sp_Fire` = the Fire slope (Searing Pain, Immolate, Soul Fire, Hellfire, and the Imp's Brand).
  - The demon's swing, Lash and Firebolt use generic SP only.

### 5.2 Crit
`critp = p · Σ s_x · CritMul(bonus_x, crit + extra_x)`, per part:

| Part | Bonus | Extra crit |
|---|---|---|
| Shadow Bolt | Ruin bonus (1.0 at 5/5) | + Malevolence |
| Searing Pain | Ruin | +10% (Agonizing Flames 3/3) |
| Immolate (both parts), Soul Fire, Hellfire | Ruin | 0 |
| Corruption, Bane, Drain Life | 0.5 × (1 + Pandemic/3) | + Malevolence |
| Lash of Pain, Brand | 0.5 | 0 |
| Firebolt | 0.5 | +4.4 (Imp Intellect) |
| Demon swings | 1.0 | +4 |

**Improved Shadow Bolt (Shadow variant).** Its uptime is `U = 1 − (1 − p_c)^k`, where k ≈ 2.4 Shadow
Bolts per 12 s. Each 1% crit adds `0.04·ISB · dU/dcrit · (own Shadow share)`. That is +2.5 SP per 1% at
the reference, and it is why crit ≈ hit in the Shadow variant but not in Fire.

### 5.3 Hit
`hitp = p · [own + demon spells] / (1 − (miss − hitNow)/100)`, plus the demon's swings and the Brand
they trigger, which get `(8/17) / landed`.
- **Own part:** direct spells count 1. DoTs count 0.45: a miss is recast and costs about a GCD plus
  mana (0.42 for Corruption, 0.12 for Doom, 0.37 for Agony by the numbers; the same convention as
  Affliction).
- **The two halves cap separately:**
  - Own spells and demon spells stop at the encounter's miss chance.
  - Swings keep gaining until 8/17 × hit reaches the melee miss (17% at 60 raid, 10.6% vs your level).
- **Cap and 60-solo cases:**
  - In a raid, both halves hit their cap at 17%.
  - Solo at 60, only the small demon part is left (≈0.1% damage per 1%), and `Caps()` stops it at 17%.
  - Below 60, `Caps()` cuts all hit at 4%, so the swing-only tail above 4% is ignored (≈0.2 SP; not
    worth a `softHit`).

### 5.4 Haste
1% haste frees 1% of your casting time for the filler. The filler takes about half the fight, so
`haste% = p · min(1.2, s_filler/0.5)`. The filler is Shadow Bolt (Shadow) or Searing Pain (Fire), plus
Drain Life solo.

The extra casts' mana is subtracted as in Frost: `− manaW · 0.01 · 2.3L · n · T`, floored at 30%.
Demon, DoT ticks and Soul Fire (cooldown-bound) don't gain.

### 5.5 Mana, priced over one bar's horizon
- `rate = 2.3·L` mana/s (138 at 60; MythicSim's log spends 145).
- `n = clamp(1, 8, 2·pool/(rate·T))` solo/dungeon (taps cover about half the spend), 1 in raids.
  `H = n·(T + gapW·G)`.
- **Taps per horizon:** `max(0, (rate − ext)·n·T − pool) / ((420 + 100)·(1 + 0.1·ILT))`. That is 13.6
  taps in the raid default; MythicSim's log has 7.3 per 120 s with consumables.
- **The stats:**
  - `int = 15·manaW·(1 + 0.05·Fel Vitality) + critp/ratingPer(60.6, L)`
  - `mp5 = manaW·H/5`. Raid with a measured 180 s fight gives **exactly `36·manaW`** (checked).
  - `spi = manaW·(taps·(1 + 0.1·ILT)·(1 + Demonic Energies/2 if the Imp is out) + 0.125·n·gapW·G) + 0.02`.
    Every tap gains +1 mana per Spirit, and the Imp gets the same again; regen counts out of combat only.
  - `sta = 0.2·(1 + 0.03·Demonic Embrace) + manaW·10·(…)·hpTap·n`. Solo, the health you tap is your
    second mana bar; in raids healers refill it, so only the survival convention stays.

### 5.6 The rest
- `pierce = p·0.185·(1 − other − demon swings)`: the cross-profile convention, applied fully to DoTs
  (see §3 for the conflict).
- `wanddps` 0.6 below 60, 0.2 at 60 (as for warlockWeights).
- `talentHit = Suppression`.

## 6. Reference character and comparison (level 60, raid boss, 150 s)

Pre-raid, raid-buffed: sheet SP 600 (including Demonic Knowledge's 60), crit 12%, hit 8% (7% gear,
ConquestCapped, + Suppression 1), pool 6500, full 2/31/18. Normalised to spell damage = 1. The
"@770" column puts the model at the SP where its D equals MythicSim's (988 DPS / 0.777 = 1272).

**Shadow variant (Succubus out, Shadow Bolt):**

| Stat | Model low (manaW 0.005) | Model high (0.03) | Model @770 SP | MythicSim | Wowhead | ConquestCapped |
|---|---|---|---|---|---|---|
| 1% hit | **8.52** | 8.52 | 9.91 | 12.9 | ~10 | ~10 |
| 1% crit | **10.2** | 10.2 | 12.0 | 10.8 | ≈ hit | ≈ hit |
| 1% haste | **6.21** | 2.17 | 7.56 | 8.7 | ~7 | 6–7 |
| Shadow damage | **0.776** | 0.776 | 0.776 | 0.79 | "nearly SP" | — |
| Fire damage | **0.202** | 0.202 | 0.202 | 0.18 | ~1/5 | ~1/5 |
| Intellect | 0.255 | 0.687 | 0.283 | 0.45 | low | low |
| mp5 | 0.150 | 0.900 | 0.150 | 0.28 | — | — |
| Spirit | 0.088 | 0.428 | 0.088 | — | below Int | — |
| Spell pierce | 1.85 | 1.85 | 2.16 | 2.26 | tiebreak | tiebreak |
| Stamina | 0.20 | 0.20 | 0.20 | 0 | 0 | — |
| D / demon share | 1096 / 21.5% | | 1266 / 20.1% | 1272 / — | | |

**Fire variant (Imp out, Searing Pain, Soul Fire execute):**

| Stat | Model low | Model high | Model @770 | Wowhead | ConquestCapped |
|---|---|---|---|---|---|
| 1% hit | **9.77** | 9.77 | 11.3 | ~10 | ~10 |
| 1% crit | **7.45** | 7.45 | 8.69 | ~7 | ~7 |
| 1% haste | **5.65** | 2.01 | 6.96 | ~6 | 6–7 |
| Fire damage | **0.730** | | | "nearly SP" | |
| Shadow damage | **0.210** | | | ~1/5 | ~1/5 |
| Intellect | 0.209 | 0.641 | | | |
| Spirit | 0.156 | 0.837 (Imp fed by taps) | | | |
| Spell pierce | 1.96 | | 2.28 | | |
| D / demon share | 1061 / 19.7% | | 1231 / 18.7% | | |

MythicSim publishes the Shadow build only. Fire crit/hit = 0.76 and Shadow crit/hit = 1.20 reproduce
both guides' "crit ≈ hit in Shadow, ≈ 7 in Fire" shape.

### 6.1 Gaps over 15%, explained
- **Hit vs MythicSim (−34% at 600 SP, −23% at 770).**
  - About half of it is D: their SP is higher, and our "@770" closes 10 of the 26 points.
  - The rest is the DoT-miss factor (0.45). Using 1.0 would give 10.9, but mechanically a missed DoT
    is recast for one GCD. MythicSim's own Affliction weights (hit 5.2 vs crit 9.7) show its engine
    treats DoT misses as cheap too, so that isn't their source.
  - Remaining candidates: a reference with less hit than ours, or their demon's melee-hit handling.
  - Wowhead and ConquestCapped both say "≈ 10 SP in both builds", citing warlock sims. The model is
    within 15% of that (8.5 Shadow, 9.8 Fire). **Trusted: the mechanics and the two guides**; flagged.
- **Haste vs MythicSim (−29% at 600, −13% at 770):** D, as above. Within 15% of both guides.
- **Intellect and mp5 vs MythicSim:**
  - Their mp5 0.28 implies manaW ≈ 0.0117. At that manaW the model gives Int 0.37 (−18%) and mp5
    0.35 (+25%).
  - The model values mana per bar and per horizon, while their sim values it through Life Tap time;
    same direction, different split.
  - Low confidence until the Combat tab measures `care`.
- **Haste at the high mana setting (−70%):** intended, as in Frost. When mana binds, extra casts cost
  taps.
- **Stamina 0.2 vs 0 (MythicSim):** the survival convention every warlock profile uses; solo it rises
  on purpose (§7).
- **Spell pierce vs Wowhead:**
  - Wowhead says DoTs take 1/10 of pierce. That would give ≈1.0 for Shadow, against 1.85 here and
    2.26 for MythicSim.
  - The model follows MythicSim and the cross-profile convention.

## 7. Raid vs dungeon vs solo, and level 30

"%" columns are % damage per 1% of the stat (they remove D). Shadow variant unless noted. Int, mp5,
Spirit and Sta are at the high manaW (0.03); the low value is noted where computed.

| Encounter | D | Demon share | crit % | hit % | Int | mp5 | Spirit | Sta |
|---|---|---|---|---|---|---|---|---|
| Raid boss, 150 s (60) | 1096 | 21.5% | 0.935 | 0.778 | 0.687 (low 0.255) | 0.900 (0.150) | 0.428 (0.088) | 0.20 |
| Dungeon, 40 + 15 s (60) | 1184 | 12.9% | 0.954 | 0.059 (demon swings only) | 0.704 | 0.632 | 0.333 | 0.30 |
| Dungeon, Fire (60) | 1191 | 11.6% | 0.757 | 0 | 0.666 | 0.632 | 0.584 | 0.30 |
| Solo, 30 + 20 s (60) | 1130 | 21.8% | 0.751 | 0.102 (demon only) | 0.658 | 0.887 | 0.595 | **0.466** |
| Solo 45 (SP 180, crit 9, hit 4, Pact) | 541 | 31.0% | 0.536 | 0.148 | 0.565 | 0.730 | 0.462 | 0.419 |
| Solo 30, Succubus (SP 60, crit 7, hit 2, DK 1) | 277 | **41.7%** | 0.564 | 0.679 | 0.543 (low 0.112) | 0.574 (0.096) | 0.346 (0.074) | 0.372 (0.229) |
| Solo 30, Voidwalker tanking | 240 | 31.1% | 0.516 | 0.692 | 0.538 | 0.574 | 0.346 | 0.372 |

Level-30 split:
- Demon 41.7%: swings 19.4%, Brand 19.7%, Lash 2.6%.
- Your spells: Drain Life 13.1%, Corruption 9.9%, Agony 9.5%, Immolate 10.7%, Shadow Bolt 8.7%,
  Searing Pain 6.4%.

How to read it:
- **Demon share.** About a fifth on a boss, about two fifths while leveling. The demon's damage is
  mostly base, and so is Brand's, while your spells at 60 SP are small. Measured `srcShare` replaces
  this after 5 minutes.
- **Hit.** It is the top stat on a boss. Everywhere else at 60 your spells are capped by Suppression
  and gear (4–6%), and only the demon's swings are left. Below 60, 1% hit ≈ 0.7% damage until 4%,
  then 0 (`Caps()`).
- **Crit.**
  - It is worth less solo (0.75%) than on a boss (0.94%). Part of the filler moves to Drain Life,
    which crits for 150%, and the demon's base-heavy damage dilutes it.
  - At level 30 there is no Ruin yet, so it drops to 0.56%.
- **Mana and Stamina.**
  - Solo, Stamina passes Spirit and nears Intellect at "high": tapped health is your second bar,
    matching the old leveling rule.
  - In raids, Spirit's value is per Life Tap, and higher with the Imp out (Demonic Energies).

## 8. Open questions and confidence

| # | Item | Effect | Confidence |
|---|---|---|---|
| 1 | MythicSim hit 12.9 vs model 8.5–9.9 (§6.1) | hit −15 to −35% vs one engine | medium |
| 2 | Does the demon inherit school damage (guides yes, MythicSim logs no)? | `sp_Shadow`/`sp_Fire` ±2% | medium (MythicSim's log evidence) |
| 3 | Demonic Brand base below 60 (assumed ∝ level) | leveling demon share 30–45% | **low** |
| 4 | ISB on the demon's Shadow damage (ConquestCapped yes, MythicSim no) | Shadow crit +3% | medium |
| 5 | Ruin on Immolate's DoT ticks | Fire crit ±4% | medium-low |
| 6 | DoT miss factor 0.45 (shared with Affliction) | hit ±25% | medium |
| 7 | Spell pierce on DoTs (Wowhead 1/10 vs MythicSim full) | pierce ×0.55–1 | low |
| 8 | Bane of Doom coefficient 4.0 in the client row | Bane B 436 vs ~870; D ±3% | medium-low |
| 9 | Demon's own crit on swings (+4% assumed; the Succubus kept 1.2% after the 25 Nov fix, plus Agility) | crit ±1% | medium |
| 10 | `UnitCreatureFamily("pet")` in combat (secret?) and the "Sayaad" family name; pcall'd and nil-safe either way | variant falls back to talents | — |
| 11 | `c.sp` is Shadow SP; for the Fire variant with lots of +Fire gear, D is slightly low | Fire hit/crit −few % | low impact |
| 12 | Weights' school remix folds the demon's generic-only slope (~2%) into the schools | school items +2% | low impact |
| 13 | Encounter defaults (T, G, hpTap, ext, Brand uptime solo/dungeon), the 2.3·L spend, 100 Spirit per tap | Int/Spirit/Sta/mp5 ±30% until measured | medium-low |
| 14 | Felguard (named in the task) doesn't exist in Forever; treated as Voidwalker/Succubus | — | high |
| 15 | Short fights favour Shadow and long ones Fire; the model takes the variant from the demon and talents, not the fight | none on weights | — |

**Overall confidence:**
- Raid single target: **medium-high**. School split and crit are within ~10% of every source; hit and
  haste are within 15% of the guides, with one engine 25–35% higher on hit.
- Leveling: **medium-low**. The mechanics are sound, but the demon/Brand split below 60 is
  extrapolated.
- Mana stats: **medium-low** until measured.

## 9. Changes outside PROFILES

- **[2] `Weights()`** (needed): gate the demon D-division with `not prof.petInD`. The note shows the
  model's demon share for this profile.
  - The before/after is in the .lua.
  - **Proof that Affliction and Destruction don't change:** they have no `petInD`, so `model = 0`,
    `used = Mix(0, cal.pet, cal.b)` as before, and the D line and the note are byte-identical.
  - `warlockWeights` is untouched, so their weights are identical by construction.
- **[3] AUTO** (needed): `WARLOCK = { "affliction", "demonology", "destruction" }`.
- **[4] ORDER:** `"demonology"` after `"affliction"`.
- **[5] WATCH:** `demonology = { player Decimation, pet Demonic Brand }`. Optional; verify the aura
  names first.
- **[6] SCHOOLS:** add `"Drain Soul"` to Shadow. Demon spells stay out (they are pet-sourced).
- **[7] TALENT_CHECKS:** candidate rows only after reading the live tooltips.
- **[8] INFO.demonology** (required by the Talents/Math tabs): drafted in the .lua.
- `TREES`: no change. `check_locals.py`: +0.

## 10. Proposed acceptance criteria (player terms; not written into `tests/`)

1. **Detection.** A 2/31/18 warlock (31 Demonology) gets "Demonology" automatically. A 31/x/x warlock
   still gets Affliction, and a 0/x/31 warlock still gets Destruction.
2. **Shadow at 60 on a raid boss** (600 SP, 12% crit, 8% hit, Succubus out):
   - 1% hit ≈ 8.5 spell damage (±0.6), 1% crit ≈ 10.2 (±0.5), 1% haste ≈ 6.2 at `/us mana low`.
   - A `+20 Shadow damage` item scores ≈ 15.5, and `+20 Fire damage` ≈ 4.
3. **Fire at 60** (Imp out or Improved Imp/Aftermath talents):
   - crit ≈ 7.5, below hit ≈ 9.8.
   - `+20 Fire damage` scores ≈ 14.6, above `+20 Shadow damage`.
4. **Hit is the top stat on a boss and nearly worthless elsewhere at 60.**
   - A `+1% hit` ring scores ≈ 8.5 in raid context.
   - It scores ≈ 1 in solo or dungeon context: the demon's swings only.
5. **The demon isn't counted twice.** With 25% measured demon share, the Shadow weights move by the
   mix change only, not by an extra ×1/(1−0.25) on D. Affliction's and Destruction's weights with the
   same measured demon share are unchanged from today.
6. **Leveling.** A level-30 Succubus warlock solo sees:
   - the demon at ≈40% of its damage;
   - Stamina worth more than Spirit;
   - crit worth ≈0.56% damage per 1%;
   - hit ≈0.7% per 1% up to 4%, then 0.
7. **Convention.** Raid context with a measured 180 s fight gives `mp5 = 36 × manaW` exactly.
8. **Robustness.** At levels 8, 30 and 60, in raid, dungeon and solo, with and without `c.cal`, with no
   talents, and with `UnitCreatureFamily` absent, nil or secret, every output key is finite and ≥ 0,
   and nothing throws.
9. **Measured mix.** A `srcShare` of Hellfire 0.5, Bane of Agony 0.2, Corruption 0.1, Melee 0.2 at
   `b = 1` raises `sp_Fire` above 0.4 without error. An unknown name (`Shoot`) lowers
   `pierce / p` below 0.185.
