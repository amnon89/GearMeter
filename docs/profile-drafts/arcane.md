# Arcane Mage (`arcane`): weight model draft

Status: landed on main in #220 (3 Dec 2026); the changes from this draft are in `QUEUE.md`. Draft of 27 Nov 2026. Code: `docs/profile-drafts/arcane.lua` (block [1] drops in after
`PROFILES.frost`; blocks [2] to [7] are the changes outside PROFILES). Nothing in the addon, tests or
tools was changed. Numbers below were computed with a line-for-line JavaScript port of block [1]
(no shell was used).

Short version. The model rebuilds the Arcane-Fire damage mix spell by spell. Arcane Missiles come from
Missile Barrage, then Arcane Wrath, Arcane Blast, the pre-pull Pyroblast, and a Fireball filler once mana
runs short. Each spell uses its Forever base damage and coefficient. On top of that it prices Arcane's two
Intellect mechanics: Arcane Blast's stacks (12% of Intellect as spell damage per stack, for every
spell), and Arcane Wrath (5% of max mana as spell damage). It also prices Arcane Mind's 200% Arcane crits.

Against a raid boss it lands within 5–10% of SixtySim and MythicSim for crit, Intellect, spell
piercing and the school split. Hit comes out 12–14% below both. The haste and mana stats move with
`/us mana`, as in the Frost draft. At the mana weight the sims imply, haste lands on SixtySim. Encounter
defaults follow the Frost pattern (`enc` table, measured `fightLen`/`gap`/`srcShare`/buff uptime
blended by `cal.b`). It adds a `party` row and AoE shares for dungeons.

---

## 1. Sources (read with webfetch unless marked)

| Source | URL | Date | Used for | Trust |
|---|---|---|---|---|
| SixtySim Arcane guide: overview, talents, rotation, stat weights (WoWSims Forever, client 1.60.1.71091, hotfixes to 25 Nov) | https://sixtysim.com/guides/mage/arcane/ and `/talents/`, `/rotation/`, `/stats/` | 26 Nov 2026 | weights for 1/2/3 min and 3 bosses; damage split; crit by spell; uptimes; mana per minute; talent values; mechanics text | **High** |
| MythicSim Arcane stat priority (engine a667dce84, client 1.60.1.70707, 10k iterations, 32/16/3 "Arc Fire", ~2 min) | https://mythicsim.com/wow-forever/stat-priority/arcane-mage | 24–27 Nov 2026 | independent EP | **High** (engine), rotation differs (§6.1) |
| MythicSim multi-target tier list (5 targets, 1 min) | https://mythicsim.com/wow-forever/tier-list/multi-target | 26 Nov 2026 | Arcane #1 on 5 targets (2,084 DPS, ×2.17 over single target), 32/16/3 | High |
| wowsims/forever fork, mage sources | https://github.com/gunba/wow-forever-sim/tree/forever/sim/mage (`arcane_blast.go`, `arcane_missiles.go`, `arcane_explosion.go`, `pyroblast.go`, `fire_blast.go`, `talents.go`, `evocation.go`, `mage.go`, `TestForeverMageArcane.results`) | read 26–27 Nov 2026 | base damage, coefficients, Arcane Wrath ranks, talent effects, Spirit regen formula | **High for client data**. Arcane Blast there is stale: 15%/15 s/+175%. Test weights are stale and unlabelled, so not used |
| wow-forever.gg / bindonforever / wowfdb Arcane Blast pages, Blizzard 6 Nov hotfix (search results) | https://wow-forever.gg/db/spells/1239700-arcane-blast/, https://bindonforever.com/spell/400574, https://wowfdb.com/classes/mage/changes/ | 3–25 Nov 2026 | **live Arcane Blast**: 218–254, 1.5 s, 15% base mana, 12% Int per stack, +100% cost per stack, 4 stacks, 18 s from the first; ranks at 20/30/40/50/60 | High (client files plus Blizzard notes) |
| Icy Veins Arcane guide: intro, talents, rotation, stats, leveling (Farmerfarms) | https://www.icy-veins.com/wow-forever/arcane-mage-ranged-dps-pve-guide, `…-spec-builds-talents`, `…-rotation-cooldowns-abilities`, `…-stat-priority`, `…/arcane-mage-leveling` | intro 23 Nov; talents/stats 4 Nov; rotation 10 Nov; leveling 19 Nov | build (Arcane-Fire with **Heating Up** + Pyroblast), priority (Hit > SP > Crit > Int > Spirit > mp5), "Arcane damage = spell damage, higher item budget", 100% casting regen from 34, "mp5 not worth stacking", "haste ~3× hit", leveling rotation, AE spam on packs | Medium: qualitative, no numbers |
| Wowhead Arcane overview / stat pages (Foolipe) | https://www.wowhead.com/forever/guide/classes/mage/arcane/overview-pve-dps, `…/stat-priority-pve-dps` | 14 / 17 Nov 2026 | **not readable**: the fetch returned only page chrome | — |
| Mobalytics, Method, wowhandbook, DistillNote, theforeverguides (search snippets) | https://mobalytics.gg/wow-forever/classes/arcane-mage-guide, https://www.method.gg/wow-forever/class-guides/arcane-mage/bis-gear-and-stats, https://wowhandbook.com/classes/mage/stat-priority/, https://distillnote.com/classes/mage/arcane/stats | 9–25 Nov 2026 | orderings; wowhandbook editor weights (hit 14.7, crit 10.36, Int 0.83); DistillNote 6 Nov sim (pre-hotfix) | Low–medium |
| `docs/profile-coverage.json` (arcane entry), `docs/profile-drafts/frost.md` | local | 26 Nov 2026 | scope; shared mana and Spirit constants, Frostbolt rank fit, hit-cap table | — |

**Where sources disagree:**
- **Heating Up.** Icy Veins' only build takes Heating Up. The tuned SixtySim builds and MythicSim's
  32/16/3 don't (Ignite 5 instead; Pyroblast is pre-pull only). The model reads `c.t("Heating Up")`,
  so it handles both.
- **Haste.** Icy Veins says "nearly 3× hit". Both sims put haste below hit (SixtySim 10.1–12.3 against
  10.2–18.0; MythicSim 6.6 against 17.9). Trusted: the sims. The guide's figure is unsourced.
- **Spell piercing on Arcane Wrath.** SixtySim's own pages contradict each other ("gains from it too"
  versus "gains none of it"). Their measured weight, 2.51, matches the cross-profile convention, which
  is kept.
- **Arcane damage versus generic spell damage.** Icy Veins says value them equally. The sims say 0.85–0.94
  (SixtySim) or 0.56 (MythicSim), because the Fire spells don't get it. The model derives the share.
- **Hit cap.** 17% (SixtySim, Icy Veins, wowhandbook) versus 16% (MythicSim's 1% floor). The addon keeps 17.

## 2. Code study: what the profile plugs into

- Same structure as `PROFILES.frost`: `enc`, `spells`, `encounter`, a `stats` helper (mana bar and
  Intellect, secret-safe), `parts` (shares and D), `weights`. No top-level local, no early return.
- `casterBase` is not used. The spells' base-to-coefficient ratios run from 550 (Arcane Blast) to 1738
  (Arcane Explosion), and Arcane Wrath's base grows with your mana.
- New reads: `UnitStat("player", 4)` for sheet Intellect, through `pcall` with an `issecretvalue`
  check before any comparison, falling back to `1.6L + 0.075L²`. `UnitPowerMax` is read as in Frost.
  `c.gearDelta.int` moves both, times Arcane Mind.
- `spSchool = 7` (Arcane) for `GetSpellBonusDamage` and `GetSpellCritChance`.
- `Uptime(c, "Arcane Blast", e.abUp)` goes live once WATCH lists the buff ([4]).
- Stat keys output: `sp sp_Arcane sp_Fire sp_Frost int spi mp5 sta critp critr hitp hitr haster
  pierce armor wanddps`. Zeroed: `str agi ap wdps expp expr`. **No new parser key.**
- `Weights()` then remixes `sp_<School>` from measured schools, applies Human Spirit and Gnome
  Intellect, then overrides. The third return value has no `model` field.
- `TREES.MAGE` already holds every talent name read. `SCHOOLS` already has Arcane Blast, Missiles,
  Explosion and Wrath, plus the Fire spells. Holy Smite falls into "Other".

## 3. Forever mechanics (live as of 25 Nov 2026)

| Mechanic | Forever value | Source |
|---|---|---|
| Arcane Blast (11-pt talent; rank 5 at 60) | 218–254, coefficient 0.429, 1.5 s cast, 15% base mana. Each cast: +12% of Intellect as spell damage for **all** spells, +100% of base cost, 4 stacks, 18 s from the first stack (no refresh, not spent) | wow-forever.gg / wowfdb (build 70755+), SixtySim; 6 Nov hotfix fixed the 18 s |
| Arcane Missiles (rank 7) | 175 per missile × 5, coefficient 0.286 per missile; on Missile Barrage it is free and fires every 0.5 s | fork, SixtySim |
| Missile Barrage (2 pts) | Arcane Blast 20% a point; Arcane Wrath and Fireball 10% a point; missiles don't proc it. A **missed Arcane Blast still adds its stack and rolls the proc** | SixtySim (fork requires a landed hit; SixtySim is newer) |
| Arcane Wrath (16-pt talent) | rank 4: 406–496 + 5% of max mana, coefficient 1.0, 3.5 s cast (−0.1 s per Accelerant point), 6 s cooldown, 395 mana. Ranks at 25/36/48/60 (120/187/300/451 average, +1.4/2.3/2.4 a level) | fork `arcane_blast.go`, SixtySim |
| Arcane Mind | +2% Intellect a point; +20% crit **damage bonus** a point on Arcane spells → Arcane crits hit for 200% at 5/5 | fork, SixtySim |
| Arcane Impact / Instability | +2% crit a point (Arcane) / +1% damage and +1% crit a point (all) | fork |
| Incineration | +2% crit a point on Arcane Blast, Fire Blast (Ice Lance, Scorch); not Missiles or Wrath | fork, SixtySim |
| Arcane Power / Presence of Mind | +30% damage and +30% cost for 15 s, 3 min / next cast instant, 3 min | fork, SixtySim |
| Heating Up | Fire Blast always adds a stack, a Fire crit adds one; 3 stacks: Pyroblast −75% cast time (6 s → 1.5 s) | fork, Icy Veins |
| Pyroblast (rank 8) | 520–646 at 1.0, plus 212 over 12 s at 0.15; 6 s cast | fork |
| Fire Blast (rank 7) | 417–489 at 0.429, 8 s cooldown | fork |
| Arcane Explosion (rank 6) | 238–259 at 0.143 per target, GCD, 390 mana | fork |
| Precision | 2/4/6% hit, all schools (Arcane Focus removed) | SixtySim, coverage json |
| Regen | 6.25 + Spirit/8 mana/s; Mage Armor 50% while casting (from 34) + Arcane Meditation 17/33/50% = **100%**; Evocation 16× for 8 s, 8 min | fork `mage.go`/`evocation.go`, Icy Veins |
| Hit cap | 17% / 6% / 5% / 4% (boss / +2 / +1 / your level) | SixtySim, wowhandbook |

**Rotation (raid, SixtySim):**
1. Pyroblast at −6 s.
2. Arcane Power and Presence of Mind at 2 stacks, with your other cooldowns.
3. Arcane Missiles on every Missile Barrage.
4. Arcane Wrath on cooldown while the stacks outlast its cast.
5. Arcane Blast otherwise, keeping 4 stacks.
6. On 2–3 min fights, Fireball at 4 stacks when mana runs short.

Damage at 1 min: Missiles 33.3%, Blast 30.6%, Wrath 24.6%, Holy Smite (off-hand) 6.6%, Pyroblast 4.1%,
Fire Blast/Ignite/Fireball 0.8%. Crit by spell: Blast 43.7%, Missiles 35.5%, Wrath 35.1%, Pyroblast 24.0%.
Arcane Blast buff up 91.1%. Mana: 13,813 spent and 8,587 gained per minute.

**Builds:**
- 33/15/3 (SixtySim, 1 min, Horde).
- 32/16/3 (SixtySim, 2–3 min; MythicSim).
- 31/17/3 for 3 targets: no Arcane Blast or Wrath, most Missile Barrage traded for Improved
  Flamestrike, Heating Up and Master of Elements.
- Icy Veins' variant takes Heating Up instead of Ignite's fifth point.
- Leveling (Icy Veins) is Arcane from the start: Improved Channeling, Subtlety, Arcane Blast,
  Missile Barrage, Wrath, Meditation, Mind, Precision 2 early, then Fire.

**Leveling and dungeon play (Icy Veins):**
- Solo: open with Frostbolt, then Arcane Wrath, then 1–3 Arcane Blasts and Missiles on the proc, then
  Frost Nova, Wrath and Fire Blast. "Let the buff drop or you will go OOM."
- Packs: Arcane Explosion spam, with Flamestrike when it isn't safe to stand in. MythicSim puts Arcane
  top of all specs on 5 targets. SixtySim: 3 bosses gives haste 21–30 and makes mana the limit
  (Spirit 0.9).

**Racials (Icy Veins):** none needs a formula. Troll (Berserking) and Gnome (burst) are best for short
fights; Human and Skyborne for long ones (Spirit regen; Human ×1.1 Spirit is already in `Weights()`).
Undead's Touch of the Grave scales with max HP. Orc lost its 1% crit.

## 4. Encounters: what each default assumes

Context selection is exactly Frost's: `cal.ctx`, then `c.ctx`, then raid at 60 and solo below it.

| Field | raid | dungeon | party | solo | Status |
|---|---|---|---|---|---|
| `T` fight sec | 150 | 40 | 20 | 25 | raid: sims run 60–180; rest guess (matches the Frost draft and the plan) |
| `G` downtime sec | 0 | 15 | 10 | 20 | guess (as Frost and the plan) |
| `gapW` | 0 | 0.5 | 0.5 | 1 | guess |
| `miss` % | 17 | 6 | 4 | 4 | sourced (hit table) |
| `abUp` Arcane Blast buff uptime | 0.91 | 0.5 | 0.6 | 0.7 | raid sourced (SixtySim); rest guess |
| `stk` stacks while up | 3.4 | 3.0 | 2.5 | 2.2 | raid derived (ramp 1→4 then 4 for 18 s); rest guess ("1–3 Blasts", Icy Veins) |
| `aoe` Arcane Explosion share | 0 | 0.40 | 0.20 | 0 | guess. AoE grinding solo comes in only through the **measured** mix |
| `fs` Flamestrike share | 0 | 0.10 | 0 | 0 | guess |
| `opener` Frostbolt share | 0 | 0 | 0.04 | 0.08 | guess (Icy Veins' leveling opener) |
| `pyro` pre-pull Pyroblast | 1 | 0.3 | 0 | 0 | raid sourced (SixtySim); rest guess |

For `Cal.ENC` later:
- `T`, `G`, `gapW` and `miss` are the shared fields.
- `abUp`, `stk`, `aoe`, `fs`, `opener` and `pyro` are spec fields. The plan's shared `targets` would
  feed `aoe`.
- The raid row at measured 180 s gives `mp5 = 36 × manaW` exactly (checked: 1.080 at 0.03).
- Measured values win, blended by `cal.b`:
  - `fightLen` (clamped to 8–600 s) and `gap` (0–180 s);
  - `srcShare`, the spell mix;
  - the Arcane Blast buff uptime, once [4] lands;
  - `manaW` itself, through `cal.care`.

## 5. Derivation of each weight

Notation: `p = D/100`. `s.x` is spell x's share of damage. `spE` is spell damage in combat.

### 5.1 Damage base D and school split
- **Base per spell** (base ÷ coefficient, at 60):
  - Arcane Blast 236/0.429 = 550.
  - Arcane Missiles 175/0.286 = 612.
  - Arcane Wrath 451 + 0.05 × mana (766 at 6,500 mana).
  - Pyroblast (583 + 212)/1.15 = 691.
  - Fire Blast 453/0.429 = 1056.
  - Fireball ≈ 620 (estimate).
  - Arcane Explosion 248.5/0.143 = 1738.
  - Flamestrike ≈ 2000 (estimate).
  - Frostbolt 583.
- **Lower levels:** everything but Wrath scales with the Frost draft's Frostbolt rank fit,
  `max(0.162L², 5.5L)/583`. Wrath uses its rank table.
- **Combat spell damage:** `spE = sheet SP + abI × Intellect`, where `abI = 0.12 × stacks × uptime`
  (0.37 in raid). The Arcane Blast stacks raise every spell's damage, so they shrink what +1 gear SP
  adds in %.
- **D** `= 1/Σ s_x/(base_x + spE)`. `sp_Arcane`, `sp_Fire` and `sp_Frost` are each school's part of
  that sum. Arcane Wrath's part (`awF`) is kept for Intellect.
- **Default shares** (SixtySim 1 min, Holy Smite removed):
  - Missiles `0.05 + 0.307 × MB/2` (35.7% at 2/2).
  - Wrath 26.3%.
  - Pre-pull Pyroblast `4.4% × pyro × min(1, 60/T)`.
  - Fireball filler `10% × clamp((T−60)/60)`, from SixtySim's Arcane share falling 0.94 → 0.85 at 2–3 min.
  - Fire Blast 0.5%.
  - With Heating Up, +6% Fire Blast and +10% Pyroblast. That is a guess from the rotation: 2 Fire
    Blasts and a 1.5 s Pyroblast per ~18 s.
  - Arcane Blast takes the rest.
  - Without Arcane Blast (below 20), Missiles are `0.05 + 0.085 × MB/2` and Frostbolt fills.
- **AoE shares** are taken off the top, then the rest is scaled by `1 − aoe − fs`.

### 5.2 Crit
- **Crit bonus by school:**
  - Arcane `0.5 × (1 + 0.2 × Arcane Mind)` = 1.0 at 5/5.
  - Fire `0.5 + 1.5 × 0.08 × Ignite` (Fire profile convention).
  - Frostbolt 0.5.
- **Crit chance per spell:**
  - Arcane spells use the sheet's Arcane crit (Arcane Impact assumed included).
  - Fire spells drop Arcane Impact and add Critical Mass.
  - Incineration adds 2% a point to Arcane Blast and Fire Blast.
- **What can't crit:** Pyroblast's DoT (27%) and Flamestrike's burn (50%) are left out.
- **Heating Up:** a crit on Fire Blast is a second stack, priced as +0.5 bonus.
- **Formula:** `critp = p × Σ s_x × CritMul(bonus_x, crit_x)`, plus Master of Elements as in Fire,
  on the Fire share.
- **Size:** Arcane Mind makes crit Arcane's best stat after hit. At 60, 1% crit = 0.745% damage
  (Frost 0.715%). At level 30, without Arcane Mind, it is **0.476%**.

### 5.3 Hit
- **Formula:** `hitp = p / (1 − (miss − hitNow)/100) × (1 − other) × (1 + 0.76 × s_am × landed)`, and 0
  once hitNow ≥ miss.
- **No Winter's Chill-style bracket.** A missed Arcane Blast still adds its stack and rolls Missile
  Barrage. So only the procs from Wrath and Fireball (1/8 of them with Arcane Blast; all of them
  before 20) are lost.
- **Proc value:** 0.76 is the net gain of a free fast Missiles channel over the Arcane Blast time it
  displaces: 1948 damage in 1.25 s against 465.
- **Size:** raid at 10% hit, 1% hit = 1.11% damage.

### 5.4 Haste
- **Formula:** `haster = max(0.3p, p × (1 − other) × (1 − s_pre) − manaW × 0.01 × rate × n × T) / ratingPer(10)`.
- **Casts:** 1% haste = 1% more casts. The global cooldown scales, so Arcane Explosion scales too. The
  pre-pull Pyroblast doesn't.
- **Mana:** those casts cost mana at `rate = L × (1.8 + 0.5 × stacks) × (1 − 0.02 × AC) × (1 + s_ae + 0.5 × s_fs)`
  (186 mana/s at 60 in raid; SixtySim's 1 min burn is 230 with Arcane Power).
  - Each stack adds Arcane Blast's base cost again.
  - Arcane Explosion is spammed on the global cooldown.
- **Floor:** 0.3p, as in Frost.

### 5.5 Intellect, Spirit, mp5
Mana is priced over one mana bar, exactly as in Frost:
- **Horizon:** raid `H = T`, with Evocation share `(T−60)/120`. Elsewhere `n = pool/(rate × T)` bars per
  fight, clamped to 1–8, `H = n × (T + gapW × G)` and Evocation `H/480`.
- **Intellect** `= (1 + 0.02 × AM) × (15 × manaW × (1 + 0.5 × evo) + critp/59.5 + abI + 0.75 × awF)`,
  four parts:
  1. mana, 15 a point;
  2. crit, 59.5 a 1%;
  3. **Arcane Blast**: `abI` spell damage a point, 0.37 in raid;
  4. **Arcane Wrath**: 15 mana × 5% = 0.75 spell damage on Wrath only, so × Wrath's slope share.
- **Raid split at `/us mana low`:** mana 0.113, crit 0.191, Arcane Blast 0.408, Wrath 0.197, total
  **0.910**.
- **Spirit** `= manaW × (0.125 × n × (castRegen × T + gapW × G) + 8 × evo) + 0.02`. `castRegen` = Mage
  Armor 0.5 (from 34, every context: Arcane has no Frostbite reason to wear Ice Armor) + Arcane
  Meditation 0.5 × r/3, so **1.0** for a 3/3 Arcane at 34+.
- **mp5** `= manaW × H / 5`. Icy Veins' "nice, not worth stacking" falls out: 1 mp5 is 0.15 to 0.9 spell
  damage, against Intellect 0.9 to 1.5.

### 5.6 The rest
- `pierce = 0.185p × (1 − other)`.
- `wanddps` 0.4 while leveling, 0.1 at 60.
- `sta` 0.1, `armor` `ARMOR_W × 0.5`.
- `talentHit = 2 × Precision`.

## 6. Reference character and comparison (level 60, raid boss)

**Gear and sheet.** SixtySim pre-raid benchmark set (item level 61.8, Lord Sakrasis' Scepter, Eye of the
Beast), raid-buffed:
- Arcane SP **600** (assumed; not printed).
- Sheet Arcane crit **33.1%**: SixtySim's 24.1% + Arcane Impact 6 + Arcane Instability 3. This gives
  Arcane Blast 43.1% against the logged 43.7.
- Hit **10%** (Precision 6, printed).
- Intellect **400** (assumed); mana 6,500.

**Talents:** 32/16/3:
- Arcane: Improved Channeling 5, Subtlety 2, Concentration 5, Missile Barrage 2, Impact 3, Blast,
  Meditation 3, Wrath, Presence of Mind, Mind 5, Instability 3, Power.
- Fire: Incineration 5, Accelerant 5, Ignite 5, Pyroblast.
- Frost: Precision 3.

**Fight:** raid T = 150 s. In combat that gives `spE` 749, D 1387, 3.09 average stacks.

Normalised to spell damage = 1:

| Stat | Model low (0.005) | Model med (0.015) | Model high (0.03) | SixtySim 1 min | SixtySim 2 min | SixtySim 3 min | MythicSim ~2 min | wowhandbook¹ |
|---|---|---|---|---|---|---|---|---|
| 1% hit | **15.4** | 15.4 | 15.4 | 10.2 | 17.5 | 18.0 | 17.9 | 14.7 |
| 1% crit | **10.33** | 10.33 | 10.33 | 9.44 | 9.75 | 9.87 | 11.2 | 10.36 |
| 1% haste | **12.3** | 9.56 | 5.49 | 12.3 | 10.6 | 10.1 | 6.6 | — |
| Intellect | **0.910** | 1.137 | 1.477 | 0.93 | 0.97 | 1.05 | 0.99 | 0.83 |
| Arcane damage | **0.878** | 0.878 | 0.878 | 0.94 | 0.85 | 0.86 | 0.56 | 1 |
| Fire damage | 0.122 | 0.122 | 0.122 | 0.06 | — | — | 0.44 | — |
| Spirit | 0.144 | 0.391 | 0.762 | 0.06 | — | — | 0.27 | — |
| mp5 | 0.150 | 0.450 | 0.900 | 0.08 | — | — | 0.43 | — |
| Spell piercing | **2.57** | 2.57 | 2.57 | 2.51 | 2.56 | 2.53 | 4.28 | 0.5 |

¹ Editor weights from a BiS site, not a sim. Listed, not used as a check. DistillNote's 6 Nov sim
predates the 2 Nov–6 Nov Arcane Blast changes and was not used either.

**Model at each sim's own fight length (`/us mana low`):**

| Fight | hit | crit | haste | Int | Arcane | Spirit | mp5 |
|---|---|---|---|---|---|---|---|
| 60 s | 15.38 | 10.07 | 12.68 | 0.874 | 0.954 | 0.057 | 0.060 |
| 120 s | 15.42 | 10.33 | 12.48 | 0.900 | 0.874 | 0.115 | 0.120 |
| 180 s | 15.41 | 10.33 | 12.03 | 0.921 | 0.881 | 0.172 | 0.180 |

**Unbuffed** (SP 450, crit 28%, Int 330): hit 13.3, crit 9.29, haste 10.4, Int 0.894.

**Icy Veins Heating Up variant** (low): D 1427, hit 15.9, crit 10.56, haste 12.7, Int 0.920, Arcane 0.73,
Fire 0.27.

### 6.1 Gaps, explained
- **Hit, SixtySim 1 min (10.2, +51%).** Same cause as in the Frost draft. Eye of the Beast (+7% hit for
  20 s) at the pull takes the 10% set to the 17% cap for a third of the fight, and 15.3 × 2/3 = 10.2.
  The addon ignores "Use:" effects, which is correct for gear.
- **Hit, SixtySim 2–3 min and MythicSim (17.5–18.0, −12 to −14%).** Under 15%, but systematic. Two
  candidates, neither confirmed:
  - The Holy Smite off-hand (6.6%) may need the spell to land, which would add up to +7%.
  - Missile Barrage may need landed Arcane Blasts in their engines (the fork's code does), which would
    add up to +4%.
  Recorded as an open item.
- **Haste at low (12.3 versus SixtySim 10.6/10.1, +16/+21%; versus MythicSim 6.6, +86%).** Mana. At
  low, the model treats mana as nearly free.
  - **SixtySim fits.** At `manaW = 0.01` the 180 s model gives haste **10.4** and Intellect **1.045**
    against SixtySim 3 min 10.1 and 1.05, so one mana weight fits both.
  - **MythicSim at its own implied weight.** Its mp5 0.43 and Spirit 0.27 imply `manaW ≈ 0.018`. At
    that weight (120 s) the model gives haste 9.66, Int 1.168, Spirit 0.36 and mp5 0.43. Haste is
    still +46%.
  - **Why MythicSim is lower.** Its 44% Fire share says its rotation leans much harder on Fireball
    filler (mana-starved), so extra casts are worth less there. That is an engine and rotation
    difference, not a stat one.
- **Arcane/Fire versus MythicSim (0.878/0.122 versus 0.56/0.44).** Same rotation difference. Measured
  `cal.schools` remixes it in `Weights()`. SixtySim agrees with the model (0.85–0.94).
- **Spell piercing versus MythicSim (−40%).** The engines implement piercing differently, as for
  Frost. The model sides with SixtySim.
- **Spirit and mp5 versus SixtySim 1 min.** At 60 s the model gives 0.057/0.060 against 0.06/0.08. That
  matches.

## 7. Encounter contexts and levels

Same level-60 character unless stated; values are low / high `manaW`. "crit %" is % damage per 1% crit.

| Encounter | D | 1% crit | crit % | 1% hit | 1% haste | Int | Spirit | mp5 | stacks | bars, horizon |
|---|---|---|---|---|---|---|---|---|---|---|
| Raid 150 s | 1387 | 10.33 | 0.745 | 15.4 | 12.3 / 5.5 | 0.910 / 1.477 | 0.144 / 0.762 | 0.150 / 0.900 | 3.09 | 1, 150 s |
| Dungeon 40+15 s | 1702 | 12.06 | 0.709 | 0 (10 ≥ 6) | 16.5 / 14.5 | 0.635 / 1.068 | 0.054 / 0.222 | 0.048 / 0.285 | 1.50 | 1, 48 s |
| Party 20+10 s | 1433 | 10.42 | 0.727 | 0 | 14.0 / 12.4 | 0.649 / 1.083 | 0.055 / 0.229 | 0.049 / 0.295 | 1.50 | 2.0, 49 s |
| Solo 25+20 s | 1305 | 9.27 | 0.710 | 0 | 12.7 / 11.1 | 0.660 / 1.108 | 0.080 / 0.378 | 0.084 / 0.506 | 1.54 | 1.9, 84 s |
| Solo, measured AE grind² | 2043 | 14.15 | 0.692 | 0 | — / 16.2 | — / 1.004 | — / 0.381 | — / 0.510 | 1.54 | 1, 85 s |
| Solo L45 (SP 180, crit 15, Int 200, Mage Armor) | 562 | 4.65 | 0.827 | 0 | 5.4 / 4.5 | 0.576 / 1.017 | 0.066 / 0.298 | 0.065 / 0.392 | 1.54 | 1.45, 65 s |
| Solo L30 (SP 60, crit 10, Int 110, Precision 2, no Mage Armor, no Arcane Mind) | 259 | 1.24 | **0.476** | 0 (4 = cap) | 2.5 / 2.0 | 0.452 / 0.847 | 0.047 / 0.185 | 0.051 / 0.308 | 1.54 | 1.1, 51 s |
| Same, Precision 1 (2% hit) | 259 | 1.24 | 0.476 | 2.74 | same | same | same | same | | |
| Same, measured 18 s fights + 45 s drinking | 259 | 1.24 | 0.476 | 0 | 2.5 / 2.0 | 0.455 / 0.869 | 0.082 / 0.391 | 0.100 / 0.599 | | 1.6, 100 s |
| Dungeon L30 | 358 | 1.62 | 0.453 | 3.72 (4 < 6) | 3.4 / 2.4 | 0.401 / 0.795 | 0.041 / 0.147 | 0.048 / 0.285 | 1.50 | 1, 48 s |
| Solo L15 (no Arcane Blast; Frostbolt filler) | 98 | 0.48 | 0.485 | 1.09 | 0.94 / 0.76 | 0.083 / 0.458 | 0.033 / 0.100 | 0.048 / 0.288 | 0 | 1.1, 48 s |

² The AE grind row uses a measured `srcShare` of Arcane Explosion 70%, Missiles 10%, Arcane Blast
10%, Frostbolt 5% and wand 5%.

**How to read it:**
- **Intellect** is Arcane's signature stat and shrinks away from raids. In a raid it is almost a point
  of spell damage, mostly from Arcane Blast's four stacks. Solo and in dungeons the stacks drop
  (1.5 average), so Intellect falls to ~0.65 at low mana weight. Leveling's high measured mana weight
  takes it back above 1. At level 15, before Arcane Blast, it is mana alone.
- **Crit** doubles in worth with Arcane Mind: 0.48% damage per 1% at 30, 0.75–0.83% at 45–60. Dungeon
  crit is high because Arcane Explosion crits for 200% too.
- **Hit** is 1.11% damage per 1% on a raid boss and 0 everywhere else at 60 (Precision's 6%).
- **Haste** grows on packs: the global cooldown paces Arcane Explosion. Its mana cost bites hardest in
  raids, where four stacks cost five times the base.
- **Spirit** gets full value from level 34 (100% while casting). Below 34 it is half that, and the
  leveling gaps measured by the Combat tab raise it.

### 7.1 Three bosses (SixtySim's AoE fight), a check on the AoE regime
Measured mix: Arcane Explosion 55%, Flamestrike 38%, Fire Blast 3%, Pyroblast 2%, Missiles 2%. 31/17/3
build, 17% miss.

| | Model 60 s low / high | Model 180 s low / high | SixtySim 3 bosses 1 / 3 min |
|---|---|---|---|
| D | 2318 | 2318 | — |
| 1% crit | 14.7 / 14.8 | 14.7 / 14.8 | 13.6 / 13.6 |
| 1% haste | 22.2 / 19.7 | 21.3 / 13.7 | 29.6 / 21.0 |
| Intellect | 0.35 / 0.77 | 0.40 / 1.02 | 0.70 / 0.83 |
| Spirit | 0.06 / 0.25 | 0.17 / 0.94 | — / ~0.90 |
| Arcane damage | 0.58 | 0.58 | 0.59 / 0.62 |
| Spell piercing | 4.29 | 4.29 | 3.93 / 3.87 |

This is a much better fit than Frost's AoE regime:
- Crit +8%, school split exact, piercing +10%.
- At 3 min at high, Spirit matches (0.94 against 0.90).

Haste at 1 min is −25%. Short fights put more of the damage inside the Arcane Power and Presence of
Mind window, and SixtySim itself says its 1 min haste step is coarse. The Flamestrike base (2000) is an
estimate. **AoE confidence: medium-low.**

## 8. How a player is routed between `fire` and `arcane`

- `ActiveProfile` picks the tree with the most points (`TreePoints`), a tie going to the lower tree.
  Every Arcane-Fire build (32/16/3, 33/15/3, 31/17/3, Icy Veins') has most points in Arcane and lands
  on **arcane**.
- MythicSim's Fire build 16/32/3 and Frostfire 0/29/22 land on **fire**. There, `PROFILES.fire`
  keeps reading Arcane Blast (one stack, 12% of Intellect) and Arcane Mind (+2% Intellect a point).
  The 16 Arcane points of a Fire build reach Arcane Blast; Arcane Mind's crit bonus is Arcane-only and
  doesn't matter to Fire.
- **Today**, `AUTO.MAGE[1]` is `false`, so a mage with most points in Arcane, including an Arcane
  leveler from 10, gets **no profile**. [2] fixes that.
- Hybrids near the line (25/26) can land on either. The measured spell mix and school share correct
  the weights within ~30 min of play, and `/us profile arcane|fire` pins the choice.
- A talentless mage still defaults to Fire (`or 2`); that is unchanged.

## 9. Open questions and confidence

| # | Item | Effect | Confidence |
|---|---|---|---|
| 1 | Arcane Blast stacks × uptime per context (raid 3.09 from SixtySim; dungeon/party/solo 1.5 guessed). WATCH measures uptime, not stacks | Intellect's largest term (0.41 of 0.91 in raid; 0.20 solo) | raid medium-high; others **low** until measured |
| 2 | Does `c.sp` (last clean `GetSpellBonusDamage`) ever include the Arcane Blast buff? A reading within 18 s of a fight would double-count it | D +10%, Intellect slightly | unknown; test in game (`/us` Math tab out of combat versus right after a fight) |
| 3 | Hit 12–14% below sims (Holy Smite or Missile Barrage needing a landed spell) | hit only | medium |
| 4 | Mana burn `rate = L(1.8 + 0.5 × stacks)`, Evocation split 50/50, Spirit 0.125/s | haste and the mana stats ±30% before `cal.care` is measured | medium-low |
| 5 | Whether the sheet's Arcane crit includes Arcane Impact and Instability | crit dilution ±5% | medium |
| 6 | Heating Up shares (+6% Fire Blast, +10% Pyroblast), Fireball filler 10%, Fireball base 620 and Flamestrike base 2000 | school split, AoE | low (measured mix fixes it) |
| 7 | MythicSim's 44% Fire share and 6.6 haste | comparison only | open |
| 8 | Lower-rank bases via Frostbolt's fit; Arcane Wrath ranks from the fork | leveling D ±10% | medium |
| 9 | Hit cap 17% versus 16% | last 1% | medium (keep 17) |
| 10 | Revelation enchant, Arcane Power and PoM timing, mana gems/potions | not modeled | — |

**Confidence overall:**
- Raid single target: **high** for crit, Intellect, piercing and the SixtySim school split, **medium**
  for hit.
- Haste and the mana stats: **medium**, set by `manaW`.
- Leveling: **medium**: mechanics-derived, no sim.
- Dungeon/AoE: **medium-low**.

## 10. Changes outside PROFILES (all in the .lua as comments)

- **[2] AUTO** (needed): `MAGE = { "arcane", "fire", "frost" }`.
- **[3] ORDER** (needed): `"arcane"` before `"fire"`.
- **[4] WATCH** (recommended): `arcane = { Arcane Blast, Missile Barrage, Clearcasting, Arcane Power }`.
  Optionally add `{ "Arcane Blast", 0.91 }` to the buff-note list in `Weights()`.
- **[5] INFO.fire** note "Arcane has no profile yet" becomes a pointer to Arcane.
- **[6] TALENT_CHECKS.MAGE** candidates: Arcane Blast `(%d+)%% of your Intellect` 12 (the profile
  multiplies 0.12 by `c.t("Arcane Blast")`, so a hotfix propagates), plus Arcane Impact, Incineration
  and Arcane Meditation. Add them only after reading the live tooltips.
- **[7] INFO.arcane** (**required**, drafted).
- No TREES, SCHOOLS, ParseItem or helper changes. `Sets.For` matches "arcane" in set names
  automatically. `check_locals.py`: +0.
- `c.ctx` from the Frost draft's [5] is used if present; nothing is needed from this draft.

## 11. Proposed acceptance criteria (player terms; for QA to turn into tests)

1. **Detection.**
   - A level-60 mage with 32/16/3 sees "Arcane Mage" picked automatically.
   - With 16/32/3 they see "Fire Mage"; with 18/0/33, "Frost Mage".
   - A level-20 mage with all points in Arcane gets Arcane, not no profile.
2. **Raid boss at 60** (the reference character, `/us mana low`, real `Weights()` path):
   - 1% hit ≈ 15.4 spell damage, 1% crit ≈ 10.3, 1% haste ≈ 12.3.
   - Intellect ≈ 0.91, `sp_Arcane` ≈ 0.88, piercing ≈ 2.57; each within ±5%.
   - A measured 180 s raid gives mp5 = 36 × the mana weight exactly.
3. **Intellect follows Arcane Blast.**
   - Without the Arcane Blast talent, Intellect drops by ~0.4 at 60.
   - With a measured Arcane Blast uptime of 0.5 instead of 0.91, Intellect drops.
   - If the tooltip check finds 15% instead of 12%, Intellect rises accordingly.
4. **Contexts at 60.** Solo and dungeon hit = 0 (Precision's 6% covers 4–6%).
   - A dungeon raises crit and haste above raid; Intellect falls below raid at the same mana weight.
5. **Leveling.**
   - At level 30, without Arcane Mind, 1% crit is worth under half its level-60 share of damage.
   - With 2% hit solo, hit is > 0; with 4%, it is 0.
   - At level 15 (before Arcane Blast), every key is finite and ≥ 0, with Frost spell damage the
     largest school share.
6. **Every key on every path.** For raid, dungeon, party and solo, with and without `c.cal`, and at
   levels 8, 15, 30 and 60 with partial builds, all of `int spi mp5 critp critr hitp hitr haster pierce
   sp sp_Arcane sp_Fire sp_Frost` are finite and ≥ 0. Secret `UnitPowerMax`/`UnitStat` values don't
   throw.
7. **Items.**
   - A `+16 Arcane damage` wrist beats a `+10 spell damage` one at 60 raid (0.88 × 16 > 10).
   - A `+1% hit` ring scores ≈ 15 in a raid and 0 solo at 60.
   - A `+20 Intellect` item outscores `+15 spell damage` in a raid (≈ 18 versus 15).
8. **Measured mix.** A solo `srcShare` dominated by Arcane Explosion raises D and haste, with no error.
   An unknown name (`Shoot`) is counted as "other" and lowers piercing per 1% damage.
