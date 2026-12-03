# Retribution Paladin (`retribution`, #229)

No draft was queued before the build, so this file is the research and derivation behind
`PROFILES.retribution`, written alongside it. Client 1.60.1.71139. Research date 2026-12-03.

## 1. Sources

| Source | URL | Used for | Trust |
|---|---|---|---|
| ForeverDB talents | https://foreverdb.net/class/Paladin/talents | Every talent's text and ranks; armory builds: 12/8/31 is 66% of level 60 Retribution (2,118 characters) | High |
| ForeverDB Paladin PvE | https://foreverdb.net/class/Paladin/pve | Seal of Command sim at 60 (180 s, best gear): white 48%, Seal of Command 29%, Holy Strike 18%; weights per 1 AP: haste rating 2.49, Strength 2.4, crit rating 2.13; order Weapon DPS > Str > Hit > Crit > Agi; Holy Strike ranks; Judgement 10 s, ranged since 11 Nov | High (numbers), the SoC rate and 70% marked "Classic rule, speculation" by the site |
| SixtySim Retribution guide, stats, rotation | https://sixtysim.com/guides/paladin/retribution/stats/ (and /rotation/, /gear/) | 12/8/31 twisting (Seal of Righteousness + Seal of Fury via Unsealed Wrath), engine 86b6cf0, 28 Nov 2026: weights for 1/2/3 min, 1 and 3 bosses; damage shares; reference gear (Manual Crowd Pummeler 2.0 sec, crit 28.6%, hit 8.0%); SoR 0.12 sp per hit, Judgement 0.429, Holy Strike ~0.21 | High (numbers), "beta data, unverified until level 60 opens" |
| Forever Hub Retribution guide (20 Nov) | https://forever-hub.com/en/guides/retribution-paladin-guide | Seal of Command "about seven times a minute regardless of speed"; Champion of the Light 60% Int; 8% melee hit; Shockadin a few % behind | Medium |
| MythicSim Forever tier list | https://mythicsim.com/wow-forever/tier-list | 12/8/31 1,074 DPS; Shockadin 23/0/28 1,049 DPS (experimental) | Medium |
| wow-forever.gg, Icy Veins Forever | (403 / 404 to automated reads) | not used | - |

Where they disagree: ForeverDB's sim runs Seal of Command; SixtySim's runs Seal of Righteousness
twisted with Seal of Fury. They are different builds on the same 12/8/31 talents, so both are
right for their build; the profile has a branch for each (§3) and checks each against its own sim.

## 2. Mechanics (ForeverDB talent text, max rank)

- Seal of Command (1): 70% weapon damage as Holy; Judgement 48 Holy (93-101 on a stunned target).
- Vengeance (3): after a non-periodic crit, Physical and Holy damage +3% for 30 sec, 5 stacks.
- Champion of the Light (5): spell damage + 60% of Intellect; Hammer of Wrath 1 sec faster.
- Unsealed Wrath (1): swings store the active seal (3 stacks, 15 sec); a different seal consumes them.
- Two-Handed Weapon Specialization (3): Physical and Holy +6% (multiplies everything: no weight change).
- Sacred Arbiter (1): Holy Strike +20% and refreshes Judgement effects.
- Conviction (3): +6% crit (live sheet). Divine Strength (5, Holy): +10% Strength. Precision (3, Prot): +3% hit.
  Divine Intellect (5, Prot): +10% Intellect. Benediction, Sanctified Judgement: mana only.
- Holy Strike rank 8: 50% weapon damage + 81-105 Holy, 10 s cooldown. No Crusader Strike in Forever.
- Paladin Strength = 2 AP, Agility 19.77 per 1% crit, Intellect 54 per 1% crit (CRIT_PER.PALADIN).

## 3. Model

Unit: Attack Power. Each part of your damage has a share `s` and its own base:

- weapon parts (swings, Seal of Command, 75% of Holy Strike): `+1 AP` adds `s / (AP + 14 x wdps)`;
- Holy spell parts: `+1 spell damage` adds `s / (B x (L/60)^1.6 + sp)`, `B` = base / coefficient.

`D = 1 / sum(weapon)` (AP units), spell damage = `sum(spell) / sum(weapon)` AP. Weapon DPS = 14 AP.

| Part | weapon share | B (60) | crit bonus | table | source |
|---|---|---|---|---|---|
| white | 1 | - | 1.0 | melee | - |
| Seal of Command | 1 | - | 1.0 | melee | ForeverDB 70% weapon |
| Seal of Righteousness, Seal of Fury | 0 | 1700 | 1.0 | melee (procs on swings) | **fitted** to SixtySim spell damage = 4.2 AP |
| Holy Strike | 0.75 | 443 | 1.0 | melee | 93 Holy / 0.21 (SixtySim) |
| Judgement | 0 | 475 | 1.0 | ranged | 0.429 (SixtySim) |
| Hammer of Wrath | 0 | 1009 | 1.0 | ranged | 433 / 0.429 |
| Consecration | 0 | 1160 | 0.5 | spell | 384 / 0.33 (Classic) |
| Exorcism, Holy Wrath | 0 | 1245 | 0.5 | spell | guess |
| Holy Shock | 0 | 700 | 0.5 | spell | guess |

Crit bonus 1.0 on seals and Judgement: SixtySim's crit per 1% (23.4) is above its attack speed per
1% (18.1) although nearly all damage is swing-driven, which needs ~200% crits on most of it.

**Shares** (`mix`): command raid = ForeverDB (48/29/18 + Judgement 3, Consecration 2); righteous raid
= SixtySim's 1 boss 1 min log (white + Windfury 17.8, SoR 25.3, Seal of Fury 10.3, Judgement 13.8,
Consecration 9.2, Holy Strike 7.2, Hammer of Wrath 4.6, other 11.7: consumables and trinket procs).
Dungeon and solo rows are guesses (more Consecration on packs; no twisting solo). Measured
`cal.srcShare` replaces them by `cal.b` once half the damage is seen.

**Branch**: measured Seal of Righteousness + Seal of Fury vs Seal of Command damage (`b >= 0.3`), else
righteous when Seal of Command isn't taken, Holy Shock is (Shockadin, +10% Holy Shock share from
white), or the main hand is faster than 2.4 sec (`UnitAttackSpeed`). Talents alone can't split them.

**Crit** = `p x sum(s x CritMul(bonus, crit))` + Vengeance: the average bonus over `Tv` seconds when
crits come `k = 0.55 x crit` per sec (linear ramp to 5 stacks, then full), differentiated per 1% crit.
`Tv` = fight x chain (stacks carry through gaps under 30 s: dungeon 3 fights, solo 2).

**Hit**: melee + ranged parts against the encounter's melee miss; spell parts against the spell
miss; the item's hit past the melee cap counts through `softHit` (extra = spell - melee miss,
factor = spell part's share of the hit value). **Expertise**: melee parts against the dodge.
**Haste**: swings, Seal of Command, Seal of Righteousness, Seal of Fury.

**Mana** (holypaladin's horizon): `H = pulls x fight + (pulls-1) x gap`; Int 15 mana x Divine
Intellect, mp5 `H/5`, Spirit 0.125/s past the five-second rule and in gaps. Raid with a measured
180 s fight: mp5 = 36 x manaW exactly.

## 4. Checks at 60 (per 1 Attack Power)

### 4.1 Seal of Command vs ForeverDB (raid, 180 s)

Reference: 12/8/31, AP 1800 (raid-buffed, best gear), 80 dps 3.5 sec two-hander, crit 25%, hit 8%.

| Stat | ForeverDB | model | gap |
|---|---|---|---|
| haste rating | 2.49 | 2.48 | 0% |
| Strength | 2.4 | 2.2 | -8% (Blessing of Kings not modeled) |
| crit rating | 2.13 | 1.95 | -9% |
| weapon DPS | (first) | 14 | - |
| spell damage | - | 0.52 | - |

### 4.2 Seal of Righteousness twisting vs SixtySim (1 boss, 1 min)

SixtySim gives Strength = 1 and attack power 0.41, so AP = value / 0.41. Reference: AP 1300, Manual
Crowd Pummeler (46.7 dps, 2.0 sec), spell damage 200, crit 28.6%, hit 8% (5% gear + Precision).

| Stat | SixtySim | model | gap |
|---|---|---|---|
| expertise rating | 5.93 | 5.46 | -8% |
| haste rating | 4.41 | 4.50 | +2% |
| spell damage | 4.22 | 4.43 | +5% (fitted through B) |
| crit rating | 4.07 | 4.17 | +2% |
| Intellect | 3.20 | 4.19 | +31% |
| Agility | 2.76 | 2.98 | +8% |
| Strength | 2.44 | 2.20 | -10% (Kings) |
| hit rating past 8% | 1.71 (1 min), 1.03 (2 min) | 0.85 | -50% / -17% |

Gaps over 15%: **Intellect**: SixtySim's own Intellect (1.31) is below its own spell damage x 0.6 +
crit (1.73 x 0.6 + 23.4 / 54 = 1.47) before Divine Intellect's +10%; the model applies both.
**Hit past 8%**: only Consecration (and Exorcism) roll spell hit in the model; SixtySim's value moves
4.23-7.00 between fight lengths, so its hit is noisy. The order otherwise holds:
expertise > haste > spell damage > crit > Agility > Strength > hit past 8%.

### 4.3 Encounters and level 30

- Dungeon: Consecration 15% (command) / 22% (righteous): spell damage counts more; 6% hit, 5.6% dodge.
- Solo below 60: 5% hit, 5% dodge, 25 s fights; Vengeance makes crit count more.
- Level 30 Seal of Command (AP 400, 25 dps, crit 10%): hit rating 2.2 > Strength 2.0 > expertise 1.96 >
  haste 1.5 > crit 1.3 > Agility 0.9 > spell damage 0.6 > Intellect 0.4. All non-zero.

## 5. Open questions (confidence: medium for command, low-medium for righteous)

1. Seal of Righteousness / Seal of Fury base damage in Forever (B fitted, not derived).
2. Seal of Command's 7 PPM and 70% are the Classic rule; ForeverDB marks them speculation.
3. Whether seals and Judgement crit for 200% (inferred from SixtySim's crit vs haste).
4. Blessing of Kings (+10% stats) when buffed: Strength would read 2.4 AP.
5. TALENT_CHECKS rows use ForeverDB's paraphrased text; they stay "unverified" until read live.

## 6. Acceptance (player terms)

- A level 60 paladin with 12/8/31 on a slow two-hander sees haste rating > Strength > crit rating, and
  weapon DPS worth 14 Attack Power.
- The same paladin on a 2.0 sec weapon (or with Holy Shock, or measured Seal of Righteousness damage)
  sees spell damage worth about 4.4 Attack Power and Intellect about 4.
- A level 30 paladin leveling Seal of Command gets every stat non-zero, hit first.
