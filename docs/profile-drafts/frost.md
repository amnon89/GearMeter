# Frost Mage (`frost`): weight model draft

Status: landed on main in #219 (3 Dec 2026); the one change from this draft is in `QUEUE.md`. Draft of 26 Nov 2026. Code: `docs/profile-drafts/frost.lua` (block [1] drops in after
`PROFILES.fire`; blocks [2] to [7] are the changes outside PROFILES). Nothing in the addon, tests or
tools was changed.

Short version. The model rebuilds Frost's damage spell by spell: Frostbolt, Cone of Cold with
Winter's Chill, Ice Lance on Fingers of Frost, and Arcane Missiles from Missile Barrage. Each spell
uses its Forever base damage and coefficient. Every weight is derived from that mix, the talents
the player actually has, and the encounter being geared for. Against a raid boss it lands within
about 5% of SixtySim (2–3 min fights) and MythicSim for hit, crit, haste, school split and spell
piercing. The one exception is SixtySim's 1-minute hit figure, and that gap is explained below. Mana
is priced over how long one mana bar lasts in the player's own fights (measured `fightLen` and
`gap`), not over a fixed 3 minutes.

---

## 1. Sources (all read in full with webfetch unless marked)

| Source | URL | Date | Used for | Trust |
|---|---|---|---|---|
| SixtySim Frost guide: overview, talents, rotation, stat weights, gear (WoWSims Forever engine 5a8f45e, client 1.60.1.71091, hotfixes to 25 Nov) | https://sixtysim.com/guides/mage/frost/ and `/talents/`, `/rotation/`, `/stats/`, `/gear/` | 26 Nov 2026 | numeric weights for 1/2/3 min and 1/3 bosses, damage breakdown, crit by spell, uptimes, talent values, character sheet | **High**: newest engine, current hotfixes, spells and talents each explained |
| MythicSim Frost stat priority (engine a667dce84, client 1.60.1.70707, 10k iterations, 14/5/32, ~2 min) | https://mythicsim.com/wow-forever/stat-priority/frost-mage | 24–26 Nov 2026 | numeric EP | **High**: independent engine |
| MythicSim Frost BiS and Mage hub | https://mythicsim.com/wow-forever/bis/frost-mage, https://www.mythicsim.com/wow-forever/mage | 22–24 Nov 2026 | reference build, DPS ranks | High |
| wowsims/forever fork, mage sources and test results | https://github.com/gunba/wow-forever-sim/tree/forever/sim/mage (`frostbolt.go`, `ice_lance.go`, `talents.go`, `ice_barrier.go`, `blizzard.go`, `arcane_missiles.go`, `armors.go`, `frost_area.go`, `mage_test.go`, `TestForeverMageFrost.results`) | read 26 Nov 2026 | base damage, coefficients, proc rules, test EP | **High for client data, low for tuning**: Ice Barrier 3%, Ice Lance ×3 and coefficient 0.10 predate the 30 Oct to 4 Nov hotfixes |
| wowsims/forever issue #31 (talent and ability inventory) | https://github.com/wowsims/forever/issues/31 | 20 Sep 2026 | what exists (no Icy Veins spell, no Frozen Orb) | Medium (beta datamine) |
| Forever News, Mage changes (datamined, live 70755/70790) | https://wowforever.news/changes/mage.html | updated 25 Nov 2026 | Ice Barrier 15/5, Ice Lance +300%, Winter's Chill text, Missile Barrage 20% | High |
| Timesaver, 30 Oct hotfix summary | https://timesaver.gg/blog/wow-forever-beta-class-changes-respec-cooldown-manager | Oct 2026 | Precision for all spells, Arcane Focus removed, 8 sec Ice Lance cooldown | Medium |
| Wowhead Ice Barrier spell pages | https://www.wowhead.com/forever/spell=11426/ice-barrier, `spell=13032` | live | 15% + 5% tooltip | High |
| Icy Veins Frost guide: intro, stats, talents, rotation (Teloril) | https://www.icy-veins.com/wow-forever/frost-mage-ranged-dps-pve-guide, `…-stat-priority`, `…-spec-builds-talents`, `…-rotation-cooldowns-abilities` | intro 23 Nov; stats 4 Nov; talents 10 Nov; rotation 9 Nov 2026 | builds (18/0/33 Arcane Meditation, 10/5/36 Incineration, 7/0/44 deep, 18/0/33 AoE), priority, racials, "+Frost has a higher item budget" | Medium: qualitative, **no numeric EP** |
| Icy Veins leveling page (search snippet only) | https://www.icy-veins.com/wow-forever/frost-mage-leveling | 17 Nov 2026 | leveling stat order, Precision 2/3 | Medium |
| ConquestCapped Frost stats and guide (Kir) | https://conquestcapped.com/guides/wow-forever/wow-forever-frost-mage-stat-priority/ and `…-frost-mage-guide/` | 23 Nov 2026 | hit table (4/5/6/17), pre-raid ~7% hit, Mage Armor 50%, piercing "stops at zero for Frost" | Medium |
| Wowhead Frost stat priority (Porom) | https://www.wowhead.com/forever/guide/classes/mage/frost/stat-priority-pve-dps | 29 Oct 2026 | priority (hit to 11–12%, crit, SP) | Low: says "speculative", predates level 60, still lists Arcane Focus |
| Wowhead Frost rotation and overview | https://www.wowhead.com/forever/guide/classes/mage/frost/rotation-cooldowns-pve-dps, `…/overview-pve-dps` (snippets) | Oct 2026 | rotation agrees with the sims | Medium |
| Wowhead DPS tier list (Riyani) | https://www.wowhead.com/forever/guide/classes/tier-lists/dps-pve-rankings | 21 Nov 2026 | Frost B-tier; the "highest-rated" comment | see §9 |
| RankedBoost Frost build | https://rankedboost.com/world-of-warcraft/forever/build/mage/frost-dps/ (snippet) | 22 Nov 2026 | own numeric weights | Low: hit "weighted to the original game figure" |
| wow-forever.gg Frost BiS | https://wow-forever.gg/tools/gear/mage/frost (snippet) | n/a | "editor's weights" | Not a sim, listed only |
| mmonster Frost guide | https://mmonster.co/wow-forever/guides/mage/frost (snippet) | 18 Nov 2026 | Winter's Chill text, 39/12 build, tier ratings | Medium |
| Overgear, Method, wowfdb, wowhandbook, chaosboost (snippets) | https://overgear.com/guides/wow-forever/frost-mage-how-to-play, https://www.method.gg/wow-forever/class-guides/frost-mage, https://wowfdb.com/classes/mage/frost/rotation, https://wowhandbook.com/classes/mage | Oct–Nov 2026 | priorities, leveling builds, "wands don't gain spell power" | Medium-low |
| Blizzard forum thread on the Winter's Chill / Ice Barrier rework | https://us.forums.blizzard.com/en/wow/t/frost-mage-not-happy-with-the-new-winters-chill-or-ice-barrier/2398005 | 1 Nov 2026 | tooltip text, "+12% on sims" | Context only |

The **Mobalytics** Frost guide named in the brief was not reached: no fetch or search in this
session returned it. Its content, as quoted in the first pass, matches Icy Veins and adds no
numbers. Open item: read it if it is ever needed.

## 2. Code study: what the profile plugs into

- `casterBase` is not used. Frost builds its own D (damage in spell-power units, §5.1) because its
  spells' base-to-coefficient ratios differ too much (Frostbolt 583, Ice Lance 1038, Cone of Cold
  716 with 5 stacks or 2659 without, Blizzard 3476). One `7 × level` term cannot cover that.
- `CritMul(bonus, crit)`: crit is diluted by the crit already there. It is used per spell, with
  each spell's own crit chance.
- `SpellHitMul` is not used: it hard-codes 17%/4% by level. Frost needs the encounter's miss
  chance (17/6/4) and the proc term, so the profile does the same arithmetic inline.
- `Uptime(c, "Fingers of Frost", 0.15)`: measured buff uptime, blended by `cal.b`. It only becomes
  live once WATCH lists it ([4]); until then it returns the assumption.
- `Mix`: blends measured `fightLen`, `gap` and `srcShare` into the defaults by `cal.b`.
- `c` fields read: `level`, `sp` (= `GetSpellBonusDamage(5)`, the Frost school including generic
  +spell damage), `crit` (max of the melee and Frost-spell sheet crit), `hitNow` (gear +
  `talentHit` + Dwarf), `t()`, `cal` (`ctx`, `fightLen`, `gap`, `b`, `srcShare`, `buffs`),
  `gearDelta.int` (set comparisons), and `ctx` only if [5] is added.
- `manaW`: `DB.manaCare` (0.005 low, 0.015 medium, 0.03 high), or the measured `cal.care` (same
  range). It is the value of one mana point in spell-power units. The profile keeps that meaning
  and changes only how much mana each stat buys over a mana bar.
- Stat keys output, all produced by `ParseItem`: `sp`, `sp_Frost`, `sp_Arcane`, `sp_Fire`, `int`,
  `spi`, `mp5`, `sta`, `critp`, `critr`, `hitp`, `hitr` (hit is priced through `hitp` and
  `CappedGain`; `hitr` is for display), `haster`, `pierce`, `armor`, and `wanddps` (slot 18
  `wdps`). Zeroed: `str`, `agi`, `ap`, `wdps`, `expp`, `expr`. **No new parser key is needed.**
- `Weights()` then remixes `sp_<School>` from measured school shares, applies the Human ×1.1
  Spirit and Gnome Intellect adjustments, and applies `/us` overrides. The profile's third return
  value has no `model` field, so the `x.model` note is skipped safely.
- No top-level local is added. `enc`, `spells`, `encounter` and `parts` are fields on
  `PROFILES.frost`, like `beastmastery.petShare`. `weights()` has no early return.

## 3. Forever mechanics (live as of 25 Nov 2026)

| Mechanic | Forever value | Source, and any disagreement |
|---|---|---|
| Frostbolt (rank 11, level 60) | 457–493 base, coefficient 0.814, 3.0 s cast (−0.1 s per Improved Frostbolt rank → 2.5 s), 290 mana. Ranks 1–4 have coefficients 0.407 / 0.489 / 0.597 / 0.706 | wowsims `frostbolt.go`; confirms the brief's 0.814 |
| Ice Lance (talent) | rank 6: 136–160; **+300% (×4) on Frozen targets**; 8 s cooldown shared with Fire Blast; instant; 160 mana | Forever News (live 70755); SixtySim; Timesaver. The fork still has ×3 |
| Ice Lance coefficient | **not in client data.** SixtySim 0.143 (TBC 1/7); fork 0.10 (fitted to beta reports) | open item; model uses 0.143 |
| Cone of Cold (rank 5) | 340 + 1.5/level base, coefficient 0.129, 10 s cooldown; Improved Cone of Cold +12/23/35% (multiplicative) | `frost_area.go`, SixtySim |
| Winter's Chill (reworked) | Frostbolt and FoF-empowered Ice Lance: 20%/rank chance (100% at 5/5) to add a stack, up to 5, 15 s. Each stack: next Cone of Cold +20% damage and +7% of spell damage; Cone of Cold spends them. Frost Blast removed from the text 4 Nov | Forever News, SixtySim, mmonster. The fork's 5%-per-stack is pre-30 Oct |
| Fingers of Frost | Chill effects 15% (both ranks); rank 2 = 2 charges; 15 s; procs when Frostbolt finishes casting; each cast spends a charge, Arcane Missiles missiles too, Blizzard doesn't | SixtySim, fork |
| Shatter | 3 ranks, +17/33/50% crit vs Frozen; a boss counts as Frozen only during FoF charges | SixtySim, ConquestCapped |
| Ice Shards | +20% crit damage bonus per rank → Frost crits hit for 200% | fork, Icy Veins, SixtySim |
| Ice Barrier (31-pt talent) | Frigid Power +15% Frost damage for 1 min, +5% more while shielded, no pushback; 30 s cooldown | Wowhead tooltip, Forever News. Fork 3%/3% is stale. Multiplicative, so it doesn't change the weights |
| Precision | 2/4/6% hit for **all spells** (Arcane Focus removed 28 Oct) | Timesaver, SixtySim, ConquestCapped, mmonster. Wowhead's stat page (29 Oct) still says "6% Fire/Frost + 5% Arcane"; the fork code still applies it to Fire/Frost only. Both are stale |
| Missile Barrage | 2 ranks: Frostbolt 10% per rank (20%) → next Arcane Missiles free, missile every 0.5 s; Missiles can't proc it | Forever News, SixtySim, fork |
| Arcane Missiles (rank 7) | 175 per missile, 5 missiles, 0.286 per missile | `arcane_missiles.go` |
| Blizzard (rank 6) | 1168 over 8 ticks, 0.042 per tick (0.336 total), ticks can crit; Improved Blizzard chill is 1.5 s | `blizzard.go`, ConquestCapped |
| Frost Nova | any damage can break it | ConquestCapped |
| Frostbite | chills have a chance to freeze (5%/rank in beta text; Forever value unverified) | fork issue #31 |
| Cold Snap | resets Frost cooldowns, 10 min; negligible single-target gain | Icy Veins rotation |
| Not in Forever | Icy Veins (the spell), Frozen Orb, Brain Freeze, Piercing Ice, Water Elemental | issue #31 (SoD runes excluded); `TREES.MAGE` in GearMeter.lua |
| Arcane Meditation / Mage Armor | 17/33/50% / 50% of Spirit regen continues while casting; they add up | fork `talents.go`/`armors.go`; ConquestCapped, mmonster ("from 34 Mage Armor") |
| Arcane Concentration / Subtlety / Frost Channeling | 2%/rank Clearcasting (1 s ICD) / 15 spell piercing at 2/2 / −5% cost and −10% threat per rank | fork, SixtySim |
| Hit cap | 17% vs a level 63 boss, 6% vs level 62, 5% vs level 61, 4% vs your level | Icy Veins, ConquestCapped, SixtySim ("no 1% floor"). MythicSim uses 16% (1% floor). The addon keeps 17% |
| Spell piercing | past zero resistance becomes extra damage on every spell, binary spells included (SixtySim, from level 20–30 logs) | **conflict**: ConquestCapped says Frost stops at zero (a bug) |
| Wands | don't scale with spell power | wowfdb, SixtySim. **Conflict**: the Icy Veins leveling page says they do |
| Pre-raid character | sheet 12.0% hit (Precision included), 18.2% crit, 1% haste (SixtySim); "about 7% hit from gear" (ConquestCapped) | — |

**Rotation (raid boss).** Ice Barrier at −4.5 s, Frostbolt at −2 s, then:
1. Cone of Cold at 5 Winter's Chill stacks (stand within 10 yards).
2. Ice Lance on Fingers of Frost.
3. Arcane Missiles on Missile Barrage.
4. Ice Barrier when Frigid Power runs out.
5. Frostbolt as filler.

Sources: SixtySim, Icy Veins, Wowhead. SixtySim's 1-minute damage split: Frostbolt 54.4%,
Cone of Cold 19.1%, Arcane Missiles 12.9%, Ice Lance 7.6%, Holy Smite (the Lord Sakrasis' Scepter
off-hand proc) 5.1%, Fire Blast 0.8%. Crit by spell: Frostbolt 29.2%, Cone of Cold 27.6%, Ice Lance
68.3%, Arcane Missiles 39.4%. Fingers of Frost is up 14.6% of the time, Winter's Chill 89.7%.

**Builds.**
- Raid: 18/0/33 with Arcane Meditation (Icy Veins); 17/0/34 (SixtySim, 1 min); 12/4/35 and 11/5/35
  with Incineration for 2–3 min fights; 10/5/36 Incineration (Icy Veins); 14/5/32 (MythicSim).
  All of them take Missile Barrage 2/2 and run Frost down to Ice Barrier.
- Deep Frost: 7/0/44.
- AoE: 18/0/33 with no Winter's Chill or Improved Frostbolt.
- Leveling: Icy Veins plays Frost from the start, with no Arcane dip until late (Missile Barrage
  dropped from the leveling build 9 Nov). wowhandbook goes Arcane to 39, then respecs to 18/0/33 at
  40, or 0/13/38 for AoE. RankedBoost uses 41/10 (Frostbite, Permafrost, Improved Blizzard, Wand
  Specialization, Improved Frost Nova).

**Racials.**
- Undead: Touch of the Grave scales with max HP, so Stamina adds a hair of DPS.
- Troll: Berserking.
- Skyborne: Wind Blessed (2% haste) and Read Leyline (mana).
- Gnome: Eureka!, plus Intellect (the addon already adds Gnome's mana).
- Human: +10% Spirit (already applied in `Weights()`).
- Orc: Blood Fury (+10% spell power for 15 s).

None of these changes a formula. They arrive through the sheet stats or the existing race
adjustments. Icy Veins puts all races within ~0.5%.

## 4. Encounters: what each default assumes

The weights are computed for **one encounter type at a time**:
`cal.ctx` (measured for the gear context) → `c.ctx` (the player's `/us gear` choice; needs [5]) →
otherwise **raid at 60, solo below 60**. That fallback matches the addon's existing 17%/4% hit-cap
split.

| | raid (level 60 default) | dungeon | solo (leveling default) |
|---|---|---|---|
| Target | one level 63 boss, raid buffs | 5-man pull, level 61–62 mobs, boss 62 | one mob your level |
| T, fight length | 150 s (sims run 60–180 s) | 40 s | 25 s |
| G, downtime before the next fight | 0 (counted as 0: you start full) | 15 s, half spent refilling (`gapW` 0.5) | 20 s walk/drink, all of it refilling (`gapW` 1) |
| Miss before hit | 17% | 6% | 4% (below 60: 4%; a "raid" below 60 is treated as 6%) |
| Can be frozen | **no**: Shatter only through FoF charges | trash partly: 5% of Frostbolts frozen, +3% Ice Lance share | yes: Frost Nova and Frostbite, 10% of Frostbolts (+40% per Frostbite rank), +6% Ice Lance share |
| Blizzard share | 0 | 7.5% (15% with Improved Blizzard 3/3) | 0 by default. AoE grinding comes in through the **measured** spell mix |
| Mage Armor | worn (50%) | worn (50%) | half the time (25%): leveling guides favour Ice/Frost Armor for Frostbite chills |
| Evocation | in play from 60 s: share `(T−60)/120`, capped at 1 | once per 8 min of horizon | once per 8 min of horizon |

**Measured values win.** Once the Combat tab has 5+ minutes in a context:
- `fightLen` (in-combat seconds per fight) replaces T, clamped to 8–600 s.
- `gap` (out-of-combat seconds before a fight, capped at 180 by the recorder, needs 3+ samples)
  replaces G.
- `srcShare` replaces the spell mix.
- The Fingers of Frost uptime replaces the 15% assumption.

Each is blended by `cal.b` (0 at 5 min, 1 at 30 min). `manaW` itself is measured too (`cal.care`:
running dry, time below 20%, refilling between fights), which is what moves the leveling weights
the most (§8).

## 5. Derivation of each weight

Notation: `p = D/100` is spell power per +1% damage. `s.x` is spell x's share of damage. `c_x` is
that spell's crit chance.

### 5.1 Damage base D and school split
- Each spell's own base, in spell-power units, is base damage ÷ coefficient:
  - Frostbolt 475/0.814 = 583.
  - Cone of Cold 343/(0.129 + 0.07·WC) = 716 at 5 stacks.
  - Ice Lance 148/0.143 = 1038.
  - Arcane Missiles 175/0.286 = 612.
  - Blizzard 1168/0.336 = 3476.
  - Arcane Explosion ≈1750 (estimate).
  - Fire Blast ≈1040.
- Below 60, Frostbolt's base/coefficient follows the rank table, fitted as
  `max(0.162·L², 5.5·L)` (rank 1 at level 4 is 47 versus 37 fitted; rank 6 at 32 is 173 versus 176;
  rank 9 at 50 is 391 versus 405). The other spells scale with it.
- Multipliers (Ice Barrier, Improved Cone of Cold, Winter's Chill %, the Ice Lance ×4) cancel out
  of the SP slope. They only shape the shares.
- `D = 1 / Σ s_x/(base_x + SP)`. Non-scaling damage (`other`: wand, Holy Smite, procs) adds to the
  total but not to the slope.
- `sp_Frost` = the Frost part of that sum, `sp_Arcane` = Missiles and Explosion, `sp_Fire` = Fire
  Blast.
- **Default shares** (raid boss). These are SixtySim's 1-minute breakdown with Holy Smite and Fire
  Blast removed: Frostbolt the rest (55%), Cone of Cold 20% × WC/5 × the fight-length factor,
  Ice Lance 3% + 2.5% × FoF rank (8% at 2/2), Arcane Missiles 13.5% × MB/2.
- The fight-length factor is `((T/2.5 − 5)/(T/2.5))/0.79`: the last Winter's Chill stacks are
  wasted when the fight ends, and 0.79 is that factor at SixtySim's 60 s. It gives Cone of Cold
  23% at 150 s and 13% at 25 s.

### 5.2 Crit
- Frost bonus `0.5·(1 + 0.2·Ice Shards)` = 1.0 at 5/5. Arcane `0.5·(1 + 0.2·Arcane Mind)`.
- Per-spell crit = sheet crit + extras taken from SixtySim's 17/0/34 log, scaled by `Shatter/3`
  and by measured FoF uptime ÷ 15%:

  | Spell | Extra crit |
  |---|---|
  | Frostbolt | +11 (FoF charges) + 50 × frozen share (solo freezes) |
  | Cone of Cold | +9.4 |
  | Ice Lance | +50 (only cast on Frozen targets) + 2 × Incineration |
  | Arcane Missiles | +15 + 2 × Arcane Impact |
  | Blizzard | 0 |

- `critp = p · Σ s_x · CritMul(bonus_x, c_x)`, zero for any spell already at 100%. Master of
  Elements adds the Fire profile's `10·manaW·rank`, restricted to the Frost share.
- **On Shatter.** Bosses can't be rooted, but **Shatter still works on them through Fingers of
  Frost**: charges count the boss as Frozen. That is why the boss column has Ice Lance at 68% crit.
  Shatter is flat crit, so it never makes gear crit more valuable. It raises the crit already on
  those casts, and that **dilutes** each extra 1%. Solo, freezes put more casts behind Shatter, so
  crit is worth slightly less per point than on a boss (0.69% versus 0.72% of damage per 1%, §8).

### 5.3 Hit
- `hitp = p / (1 − (miss − hitNow)/100) · (1 − other) · (1 + 0.66·s_CoC + 0.53·s_IL + 0.30·s_AM)`.
  It is 0 once `hitNow ≥ miss`.
- The bracket is what a missed Frostbolt costs beyond its own damage: no Winter's Chill stack, no
  Fingers of Frost roll, no Missile Barrage roll.
- Each proc spell's net value is its damage minus the Frostbolt time it displaces:
  - Cone of Cold deals 1.75× a Frostbolt in 0.6 of its cast time → 66%.
  - Ice Lance: 1.27× in 0.6 → 53%.
  - Missiles: 1.44× in 1.0 → 30%.
- Raid boss at 12% hit: 1% hit = 1.30% damage (versus 1.05% from the miss chance alone).
- The encounter's own miss chance is used, so at 60 Precision 3/3 (6%) already zeroes hit for
  dungeons (6%) and solo play (4%). ConquestCapped makes the same point.

### 5.4 Haste
- 1% haste = 1% more casts = 1% more damage (GCD-bound instants included; Forever's GCD scales
  with haste, per Icy Veins).
- It also costs 1% more of the mana one bar's worth of fights uses: `0.01 · rate · n · T` mana.
  `rate` = 1.8·L mana/s while casting (108/s at 60, SixtySim's 6465/min), scaled by Frost
  Channeling, Arcane Concentration and Blizzard.
- `haster = max(0.3p, p·(1 − other) − manaW·0.01·rate·n·T) / ratingPer(10, L)`.
- At `/us mana low` this lands on the sims; at the "high" default it drops by about a third,
  because the haste buys casts the bar can't pay for.

### 5.5 Intellect, Spirit, mp5: priced over one mana bar, not 3 minutes
- **Raid.** One bar per fight: horizon `H = T`. Evocation counts from 60 s (share
  `(T − 60)/120`).
- **Solo and dungeon.** Fights per bar `n = pool / (rate · T)`, clamped to 1–8. The pool is
  `UnitPowerMax`, secret-safe, otherwise `30L + 1.2L²`, plus 15 × the set's Intellect delta.
  Horizon `H = n · (T + gapW · G)`. Evocation share `H/480` (8-minute cooldown).
- The three stats over that horizon:

  | Stat | Formula |
  |---|---|
  | Intellect | `(1 + 0.02·Arcane Mind) · (15·manaW·(1 + 0.5·evo) + critp / ratingPer(59.5, L))` |
  | mp5 | `manaW · H / 5` |
  | Spirit | `manaW · (0.125 · n · (castRegen·T + gapW·G) + 8·evo) + 0.02` |

- Spirit's 0.125 mana/s per Spirit is the Classic mage rate (Spirit/4 per 2 s tick).
  `castRegen` = Mage Armor 0.5 (0.25 solo) + Arcane Meditation 0.17 per rank, capped at 1.
- Evocation is split half to Intellect (refilling a bigger bar) and half to Spirit (8 s at ×16
  regen ≈ 16 mana per Spirit, half counted), because sources disagree on which one limits it.
- **Check against the convention.** With measured T = 180 s in a raid, `mp5 = 36·manaW` exactly:
  the old constant falls out as a special case. Intellect crit uses `ratingPer(59.5, L)`, the rate
  `GetChar` already uses for set deltas. The Fire profile uses a flat 59.5 here (§10).

### 5.6 The rest
- `pierce = p · 0.185 · (1 − other)`: the convention used by every caster profile, and it matches
  SixtySim (2.30 versus 2.28).
- `wanddps` 0.4 while leveling, 0.1 at 60 (as for Fire).
- `sta` 0.1, `armor` ARMOR_W × 0.5.
- `talentHit = 2 × Precision`.

## 6. Reference character (level 60, raid boss)

Pre-raid best-in-slot as SixtySim's gear search picks it: Sageblade with Revelation, Robe and Belt
of the Archmage, Sorcerer's (Dungeon Set 2) pieces, Lord Sakrasis' Scepter, Eye of the Beast and
Draconic Infused Emblem. Item level 61.8. Raid-buffed sheet:

- **Frost spell power 600.** About 420–450 from gear plus flask, elixirs and oil. An assumption:
  SixtySim doesn't print spell power. It is consistent with their per-cast damage ratios.
- **Crit 18.2%** and **hit 12%** (6% gear + 6% Precision). Both are printed by SixtySim.
- Haste 1% (not an input). Mana 6500. Mage Armor.
- Icy Veins 18/0/33:
  - Frost: Improved Frostbolt 5, Precision 3, Ice Shards 5, Ice Lance, Shatter 3, Improved Cone of
    Cold 3, Cold Snap, Fingers of Frost 2, Winter's Chill 5, Ice Barrier.
  - Arcane: Arcane Meditation 3, Arcane Concentration 5, Missile Barrage 2.

The SixtySim 17/0/34 variant (Arcane Impact 3, no Arcane Meditation) changes only crit (8.88) and
Spirit. Default encounter: raid, T = 150 s. The model, normalised to spell damage = 1:

| Stat | Model, `/us mana low` (0.005) | Model, default `high` (0.03) | SixtySim 1 min | SixtySim 2 min | SixtySim 3 min | MythicSim (~2 min) | wowsims/forever test | RankedBoost |
|---|---|---|---|---|---|---|---|---|
| 1% hit | **16.2** | 16.2 | 11.4 | 17.0 | 16.7 | 16.4 | 21.0 | 13.1¹ |
| 1% crit | **8.90** | 8.90 | 8.49 | 8.50 | 8.31 | 9.1 | 9.45 | 9.7¹ |
| 1% haste | **11.7** | 8.07 | 12.5 | 12.2 | 10.8 | 10.9 | — | 9.2¹ |
| hit rating | 1.62 | 1.62 | 1.14 | 1.70 | 1.67 | 1.64 | — | 1.31 |
| crit rating | 0.636 | 0.636 | 0.61 | 0.61 | 0.59 | 0.65 | — | 0.69 |
| haste rating | 1.17 | 0.81 | 1.25 | 1.22 | 1.08 | 1.09 | — | 0.92 |
| Frost damage | **0.861** | 0.861 | 0.86 | 0.86 | 0.86 | 0.85 | 1.00² | — |
| Arcane damage | 0.139 | 0.139 | 0.14 | — | — | 0.15 | 0² | — |
| Fire damage | 0 | 0 | 0.01 | — | — | 0.00 | 0 | — |
| Intellect | **0.253** | 0.768 | 0.16 | 0.15 | 0.29 | 0.18 | 0.376 | 0.51 |
| Spirit | 0.144 | 0.762 | — | — | — | 0.01 | — | — |
| mp5 | 0.150 | 0.900 | 0.00 | — | — | 0.02 | — | 0.84 |
| Spell piercing | **2.30** | 2.30 | 2.28 | 2.29 | 2.22 | 3.93 | — | — |
| D (score per +1% damage ×100) | 1244 | 1244 | | | | | | |

¹ RankedBoost per point, converted at 10 rating per 1% hit and haste and 14 per 1% crit.
² Its build has no Missile Barrage, so all its damage is Frost.

Other published weights that were not used as comparison points:
- wow-forever.gg "editor's weights" (Intellect 1, Spirit 0.5, Stamina 0.3, SP 1, crit rating 0.4,
  hit rating 0.7) are by its own statement not sim output.
- Icy Veins, Wowhead, ConquestCapped, Overgear, Method and mmonster publish order only. All of
  them have hit first and spell damage before or level with crit, which the model reproduces.
  Wowhead's (beta, "speculative") puts crit above spell damage; the model, every sim and the newer
  guides don't.

The same character's model weights at measured fight lengths: 60 s gives hit 15.9, crit 8.85,
haste 12.1, Int 0.224, mp5 0.06 (low). 180 s gives hit 16.2, crit 8.90, haste 11.6, Int 0.262,
mp5 0.18 (low) / 1.08 (high). Unbuffed (SP 450, crit 14%): hit 14.2, crit 8.07, haste 10.2.

### 6.1 Gaps larger than 15%, explained
- **Hit, SixtySim 1 min (11.4, +42%).** SixtySim pops **Eye of the Beast (+7% spell hit, 20 s) at
  the pull**. 12% + 7% = 19% is past the 17% cap for a third of a one-minute fight, so extra hit is
  worth nothing then: 17.0 × 2/3 ≈ 11.3, which is exactly their number. At 2 and 3 minutes, where
  the trinket covers 1/6 and 1/9 of the fight, they agree with the model within 5%. The addon
  ignores "Use:" effects, so it values passive hit for the whole fight. That is correct for gear
  comparisons, and it is why the model sides with the 2–3 minute numbers.
- **Hit, wowsims/forever test (21.0, −23%).** That fork's Frost code predates the 30 Oct to 4 Nov
  hotfixes: Ice Lance ×3 with coefficient 0.10, Ice Barrier 3%/3%, Winter's Chill 5% per stack. Its
  build also has no Missile Barrage, and its fight setup is unknown. A smaller Ice Lance
  coefficient makes D larger and every percent stat bigger in SP terms. Stale, so not trusted for
  tuning.
- **Hit, RankedBoost (13.1, −19%).** Their hit is "weighted to the original game figure", by their
  own note. Low trust.
- **Haste at the high mana setting (8.1 versus 10.8–12.5, −25 to −35%).** Intended. The sims treat
  mana as free over 1–3 minutes (MythicSim mp5 0.02, SixtySim 0.00). At `/us mana low` the model
  is within 7% of both. At `high` the player has told the addon, or the Combat tab has measured,
  that mana runs out, and then extra casts cost mana the bar doesn't have.
- **Intellect (0.253 low versus 0.15–0.18, +40 to +70%; versus 0.29 at 3 min, −13%).** The crit
  part alone is 0.150, the sims' 1–2 minute number. The rest is mana: 0.075 at the lowest
  `manaW`, ×1.375 for Evocation at 150 s. The sims value mana at about 0 until 3 minutes, where
  SixtySim's Intellect jumps to 0.29. The model at 180 s is 0.262. The wowsims test (0.376) runs a
  longer default fight. RankedBoost's 0.51 sits between our low and high values.
- **Spirit and mp5 (0.14/0.15 versus ≈0).** Same cause: `manaW = 0.005` is the floor of
  `/us mana`, and the floor is above zero. The absolute values are tiny (15 mp5 = 2.3 spell
  damage). RankedBoost's mp5 0.84 ≈ the model at `high` (0.90).
- **Spell piercing, MythicSim (3.93, −41%).** The engines implement Forever's "piercing past zero"
  differently. SixtySim says it extrapolates from level 20–30 logs. ConquestCapped reports that for
  Frost it stops at zero (it would be worth ~0). The model keeps the cross-profile convention,
  which equals SixtySim. Low confidence either way.

## 7. AoE (measured only), a low-confidence regime

AoE comes in only when the Combat tab sees it. Example: solo, measured 45 s fights with 40 s gaps,
55% Blizzard, 20% Cone of Cold, 10% Arcane Explosion, 10% Frostbolt, 5% Ice Lance, Mage at 60.

| | Model | SixtySim 3 bosses (1/2/3 min) |
|---|---|---|
| D | 2826 | — |
| Spell piercing | 5.23 | 5.44 / 5.04 / 5.05 |
| 1% crit | 21.8 | 10.8 / 10.2 / 10.2 |
| 1% haste | 26–28 | 5.7 / 6.3 / 8.0 |
| Intellect | 0.45 (low) / 0.87 (high) | 0.24 / 0.86 / 0.85 |
| Frost damage | 0.88 | 1.00 |

Spell piercing matches, so D is right: Blizzard really is base-heavy at a 0.042 per-tick
coefficient. But crit and haste come out 2–4× SixtySim. Likely causes:
- Blizzard ticks may crit for 150% (no Ice Shards on periodic ticks).
- AoE is mana-bound in their fights.
- The Blizzard coefficient itself is uncertain.

**Flagged as open; AoE weights should not be trusted** until a measurement or a source settles the
Blizzard tick crit and coefficient.

## 8. Raid boss versus solo leveling

The same level-60 character (SP 600, crit 18.2%, hit 12%) under each encounter default, then
leveling characters. "%" columns are % damage per 1% of the stat, which removes the different D.

| Encounter | D | 1% crit (SP) | crit % | 1% hit (SP) | hit % | Int low / high | mp5 low / high | Spirit low / high | horizon of one bar |
|---|---|---|---|---|---|---|---|---|---|
| Raid boss, 150 s (60) | 1244 | 8.90 | 0.715 | 16.2 | 1.30 | 0.253 / 0.768 | 0.150 / 0.900 | 0.144 / 0.762 | 150 s, Evocation 75% |
| Dungeon pull, 40 s + 15 s (60) | 1321 | 9.35 | 0.707 | 0 (12% ≥ 6%) | 0 | 0.238 / 0.643 | 0.077 / 0.459 | 0.074 / 0.345 | 77 s (1.6 pulls per bar) |
| Solo, 25 s + 20 s (60) | 1252 | 8.59 | **0.686** | 0 (12% ≥ 4%) | 0 | 0.229 / 0.651 | 0.120 / 0.722 | 0.095 / 0.469 | 120 s (2.7 fights per bar) |
| Solo (60), no Precision, 2% hit | 1252 | 8.59 | 0.686 | 15.3 | 1.22 | same | same | same | same |
| Solo 7/0/44 deep Frost (60) | 1248 | 8.80 | 0.706 | 0 | 0 | 0.233 / 0.658 | 0.127 / 0.765 | 0.077 / 0.363 | 127 s |
| Solo level 45 (SP 180, crit 10%, 6% hit, Frostbite, Shatter, FoF) | 533 | 3.94 | 0.739 | 0 | 0 | 0.175 / 0.582 | 0.084 / 0.504 | 0.058 / 0.246 | 84 s |
| Solo level 30 (SP 60, crit 7%, Precision 2, no Shatter yet) | 233 | 2.17 | **0.935** | 0 (4% = cap) | 0 | 0.167 / 0.567 | 0.066 / 0.396 | 0.044 / 0.163 | 66 s, no Mage Armor yet |
| Same, 2% hit (Precision 1) | 233 | 2.17 | 0.935 | 2.49 | 1.07 | same | same | same | same |
| Same, **measured** 18 s fights + 45 s drinking | 233 | 2.17 | 0.935 | 0 | 0 | 0.171 / 0.597 | 0.128 / 0.770 | 0.088 / 0.428 | 128 s (2 fights per bar) |

How to read it:
- **Crit.** Per point of gear crit, solo is worth *slightly less* than raid (0.686% versus 0.715%).
  Frost Nova and Frostbite freezes put more casts behind Shatter's +50%, so they already crit, and
  Ice Lance's share grows. Raid bosses can't be frozen, but Shatter still reaches them through
  Fingers of Frost, so the gap is small. The big swing is before Shatter is talented: at level 30
  each 1% crit is worth 0.94% damage, because Ice Shards doubles crits and nothing yet dilutes
  them.
- **Hit.** Hit runs from 1.30% damage per 1% on a boss (a miss also loses its Winter's Chill stack
  and proc rolls) to **0 everywhere else at 60**: Precision's 6% already covers dungeon bosses (6%)
  and mobs your level (4%). Below 60, hit is worth about 1% of damage per 1% until 4%, then 0.
- **Intellect.** In spell-power terms it barely moves (0.23–0.25 low, 0.65–0.77 high). In raid it
  is pool plus Evocation over one long fight; solo it is one pool per 2–3 fights. What moves it in
  practice is **`manaW`**: leveling with drinking measures near "high" (0.03), raid bosses near
  "low". Played that way, Intellect is worth about 3× as much to a leveling Frost Mage (0.65) as to
  a raider (0.25), relative to spell power.
- **mp5.** mp5 follows the horizon. 1 mp5 buys 30 mana over a 150 s boss, 24 over a solo bar at
  60 (2.7 fights), and 13 at level 30 with 25 s fights. Measured long drinks raise it (0.77 at 45 s gaps).
  Classic's "Intellect for short fights, regen for long ones" falls out: mp5 per Intellect is
  1.17 on a raid boss, 1.11 solo at 60 and 0.70 at level 30 (default fights, high).
- **Spirit.** Full value on a raid boss with Mage Armor + Arcane Meditation (100% regen while
  casting) plus Evocation. At level 30, before Mage Armor, it is worth a fifth of Intellect, and it
  only grows with measured downtime. Icy Veins' leveling list puts Spirit above Intellect; the
  model doesn't, except with long measured gaps (§10).

## 9. The tier-list question

- Wowhead's tier list (Riyani, updated 21 Nov) rates Frost **B-tier, "the weakest of the Mage
  specs", "not in a bad spot"**. Fire and Arcane are A-tier.
- The comment ("Frost Mage is the highest-rated spec out of all the Mage specs. Not an opinion,
  just a fact", by YacobYam on that page) **is contradicted by both sims for raid damage**:
  - SixtySim, one boss: Frost #20 of 24 on 1 minute (945 DPS; Arcane #10 at 1055, Fire #14–15),
    #16 on 2–3 minutes.
  - MythicSim: #20 of 24 (857; Arcane 958, Fire 969).
- Frost does rank highest of the Mage specs only where its tools count: multi-target (SixtySim 3
  bosses: #10–11) and leveling/solo (mmonster rates it S for leveling).
- The comment most likely refers to a page or community rating, not damage. It doesn't affect the
  weights, which describe what helps a Frost Mage, not how Frost compares to Fire.

## 10. Open questions, uncertainties and confidence

| # | Item | Effect | Confidence |
|---|---|---|---|
| 1 | Ice Lance coefficient: 0.143 (SixtySim) versus 0.10 (fork); not in client data | D ±3% (Ice Lance is 8–14% of damage) | medium |
| 2 | Blizzard per-tick coefficient (0.042) and whether ticks get Ice Shards | AoE crit/haste 2–4× SixtySim (§7) | **low (AoE only)** |
| 3 | Mana constants: Spirit 0.125 mana/s per Spirit (Classic), Evocation split 50/50, burn 1.8·L mana/s, solo defaults T = 25 s / G = 20 s, Mage Armor half the time solo | Intellect/Spirit/mp5 ±30% before measurement; measured `fightLen`/`gap`/`care` take over | medium-low |
| 4 | Spell piercing past zero for Frost (SixtySim 2.28, MythicSim 3.93, ConquestCapped ~0) | pierce only | low |
| 5 | Frostbite freeze chance in Forever and how often Frost Nova shatters land solo | solo crit −3%, Ice Lance share | low (small effect) |
| 6 | Cone of Cold needs melee range; a boss that forbids it removes ~20% of damage | user override, or measured mix | measured fixes it |
| 7 | Wands and spell power (wowfdb/SixtySim "no"; Icy Veins "yes") | `wanddps` only | medium ("no") |
| 8 | Hit cap 17% (SixtySim) versus 16% (MythicSim) | last 1% of hit | medium (addon keeps 17) |
| 9 | Hit beyond the encounter's miss chance is zeroed only when `hitNow` already exceeds it. If `hitNow` is below 6% in a dungeon, `CappedGain` still counts item hit up to 17% (Caps knows only level) | slight overvaluation of hit in that corner | — |
| 10 | Intellect→crit uses `ratingPer(59.5, L)` (consistent with `GetChar`), while `Describe` and Fire use a flat 59.5 | tooltip text versus math, below 60 with `DB.scale` | — |
| 11 | Icy Veins ranks Spirit above Intellect for leveling; the model only does with long measured gaps | leveling Spirit | open |
| 12 | Overkill on dying mobs (solo crit is partly wasted on killing blows) | solo crit slightly overvalued | not modeled |

**Confidence overall:**
- Raid single-target: **high** for hit, crit, haste, school split and piercing, which sit within
  ~5% of two independent engines and agree with every qualitative guide.
- Leveling: **medium**. It is mechanics-derived, no sim covers leveling, and it is checked only
  against guide orderings.
- AoE: **low**.
- Mana stats: **medium-low** until the Combat tab measures them.

## 11. Detection and code outside PROFILES

- **[2] AUTO** (needed): `MAGE = { "arcane", "fire", "frost" }`. Use `false` for "arcane" if the
  sibling draft lands later. Most points decide: 18/0/33, 10/5/36, 7/0/44 and 0/13/38 all pick
  Frost. An Arcane-first leveler (wowhandbook's Arcane to 39) stays Arcane until the respec.
  Optional: make a talentless mage default to Frost (`class == "MAGE" and 3`); today it defaults to
  Fire.
- **[3] ORDER**: append `"frost"` after `"fire"` (and `"arcane"` before it).
- **[4] Combat tab**: WATCH entry `frost = { Fingers of Frost, Missile Barrage, Frigid Power }`, and
  `{ "Fingers of Frost", 0.15 }` added to the buff-note list in `Weights()`. Without these, the
  FoF uptime stays at its assumption.
- **[5] `c.ctx`** (recommended): `CalHook.Ctx` (set inside the Cal block) plus one line in
  `GetChar`, so `/us gear dungeon` or `solo` picks the encounter before 5 minutes of data exist. It
  must not return Cal.GearCtx's bare "solo" default, or a fresh level-60 raider gets solo weights.
- **[6] TALENT_CHECKS.MAGE**: candidate rows for Ice Shards, Shatter, Improved Cone of Cold and
  Arcane Meditation. Only add them after reading the live tooltips: a pattern that matches the
  wrong number rescales `c.t()`.
- **[7] INFO.frost**: Talents-tab text, drafted in the .lua.
- Nothing else. The `SCHOOLS` lists in the Cal block already have Frostbolt, Cone of Cold, Ice
  Lance, Blizzard (Frost) and Arcane Missiles / Arcane Explosion (Arcane). The Holy Smite off-hand
  and the wand fall into "other", which the profile treats as damage that doesn't scale.
- `Sets.For` matches the word "frost" in set names automatically.
- `check_locals.py`: +0 top-level locals.

## 12. Proposed regression test (`tests/runNN.lua`, next free number; coordinate with the sibling drafts)

Built like `run38.lua`: `H.set("MAGE", "Gnome", 60, 0, 600)`, `GetSpellCritChance = 18.2`, talents
through `H.talents` by exact name, gear lines giving 6% hit. In the harness `KnowsSpell` is always
false and `UnitPowerMax` may be absent, so the profile's level-60 and fallback paths are exercised.
The raid numbers below don't depend on the pool. It would assert:

1. **Loads and registers.** `A.PROFILES.frost` exists with `key == "frost"`, `class == "MAGE"`,
   `tree == 3`, `spSchool == 5`; `"frost"` is in ORDER; `A.Errs()` is empty.
2. **Detection.**
   - With the 18/0/33 talents (Arcane Meditation 3, Arcane Concentration 5, Missile Barrage 2,
     Arcane Subtlety 2, … plus the Frost list), `A.ActiveProfile()` returns `"frost"`.
   - With 0/31/20, it returns `"fire"`.
   - A manual `/us profile frost` sticks.
3. **The real weight path** (the footgun rule: not the model in isolation).
   - `A.Weights("frost", prof, A.GetChar(prof))` with `DB.manaCare = 0.005` gives:
     - `w.hitp ≈ 16.2 ± 0.6`
     - `w.critp ≈ 8.9 ± 0.4`
     - `w.haster × 10 ≈ 11.7 ± 0.6`
     - `w.sp_Frost ≈ 0.86 ± 0.02`, `w.sp_Arcane ≈ 0.14 ± 0.02`
     - `w.pierce ≈ 2.30 ± 0.15`
     - `D ≈ 1244 ± 40`
   - Band checks against the sims: `w.hitp / w.critp` in [1.6, 2.1]; `w.critp` in [8.0, 9.6].
4. **Every key on every path.** For each `ctx` in raid, dungeon and solo, with and without a
   `c.cal`, and at levels 8, 30 and 60 with partial builds (only Precision 2 + Ice Shards 5;
   no talents), all of `int spi mp5 critp critr hitp hitr haster pierce sp sp_Frost sp_Arcane` are
   finite and ≥ 0. With no Missile Barrage, `sp_Arcane == 0` and `sp_Frost == 1`.
5. **Encounter switches.** Call `prof.weights(c, 0.03)` directly with
   `c.cal = { ctx = "solo", fightLen = 25, gap = 20, b = 1 }`:
   - `w.hitp == 0` (12% ≥ 4%).
   - `w.mp5` is below the raid value.
   - Crit per % damage, `w.critp / (D/100)`, is below the raid value (Shatter dilution from
     freezes).
   - `c.cal = { ctx = "dungeon", b = 1 }` with `hitNow` 4 gives `w.hitp > 0`; with 6, `== 0`.
6. **The convention falls out.** `c.cal = { ctx = "raid", fightLen = 180, b = 1 }` gives
   `w.mp5 == 36 × manaW` (to 1e-9).
7. **Measured mix.** `c.cal.srcShare = { Blizzard = 0.55, ["Cone of Cold"] = 0.2, Frostbolt = 0.1,
   ["Arcane Explosion"] = 0.1, ["Ice Lance"] = 0.05 }, b = 1` gives D > 2× the default and
   `w.sp_Arcane > 0.1`, with no error. An unknown name (`Shoot`) lowers `w.pierce / p` below 0.185.
8. **Secret values.** Stub `issecretvalue = function() return true end` around `UnitPowerMax`: no
   throw, and the pool falls back.
9. **End to end through ItemValue.**
   - A wrist with `+16 Frost damage` outscores one with `+10 spell damage` (Icy Veins' item-budget
     point).
   - A ring with `+1% hit` scores ≈ 16 in the raid context and 0 in a solo context at 60.
   - A `+15 Arcane damage` item scores ≈ 0.14 × 15.
10. **Measured uptime.** `c.cal.buffs["Fingers of Frost"] = 0.30, b = 1` raises Frostbolt's crit
    extras: `w.critp` drops slightly (more dilution). This pins that `Uptime` is wired in.
