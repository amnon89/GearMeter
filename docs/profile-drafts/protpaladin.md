# Protection Paladin profile (`protpaladin`)

Researched and built in one pass on 3 Dec 2026 (#228); there was no earlier draft. The profile lives in
`GearMeter.lua` (`PROFILES.protpaladin`) and `tests/run102-protpaladin.lua` checks the numbers below in the
real Lua harness. Every value the math uses is in `PROFILES.protpaladin.K`, marked sourced or guess.

## 1. Sources (read 3 Dec 2026)

| Source | URL | Used for | Trust |
| --- | --- | --- | --- |
| ForeverDB talents (client 1.60.1.71139, extracted 1 Dec) | https://foreverdb.net/class/Paladin/talents | All 17 Protection talents at max rank; armory builds (0/35/16 is 55% of 1,642 level 60 Protection paladins) | High |
| ForeverDB Paladin PvE guide (updated 3 Dec) | https://foreverdb.net/class/Paladin/pve | Seal of Fury 35 Holy a swing at 58; Holy Strike rank 8 = 50% weapon + 81-105 Holy; Righteous Fury "Holy attacks build 90% more threat"; Consecration from 20 | High (data), medium (advice) |
| SixtySim Protection stats and talents (28 Nov, engine 86b6cf0) | https://sixtysim.com/guides/paladin/protection/stats/ | Threat weights per point (Strength = 1): expertise 5.21, spell damage 3.34, Holy damage 3.22, crit rating 2.41, haste rating 2.10, Agility 1.29, hit rating 1.24, AP 0.42, Intellect 0.13; boss table 8% / 6.5% dodge / 14% parry / 17% spell; coefficients: Seal of Fury 0.1, Judgement 0.429, Holy Strike ~0.21, Consecration 0.042 a tick; 2 Nov changes (Holy Shield to row 5, Shieldsworn) | High for numbers, but "beta data", and its build is a 25/1/25 threat hybrid |
| MythicSim engine | github.com/sage3648/mythicsim-forever-engine (`talents/protection.rs`, `spells/strikes.rs`, `docs/mechanics.md`) | Righteous Fury multiplies Holy-school threat; Holy Shield rank 4: 221 damage, 240 mana, 30% block; Shieldsworn fires Holy Shield with no charge spent; block value = shield + Strength x 0.05 | High (code), partial read |
| Icy Veins, wow-forever.gg | (403 to the fetcher) | not read | - |

**Disagreements.** Righteous Fury: ForeverDB "+90% Holy threat" vs SixtySim's Holy at ~250% and white at ~133%: the ratio
is the same 1.9, so the model uses 1.9 on Holy and 1 on white (a multiplier on everything doesn't move weights).
Builds: SixtySim's best threat build has 1 Protection point; the armory says players run 0/35/16. The profile is
for the armory build. ForeverDB still lists Improved Seal of Fury, which SixtySim says was removed on 2 Nov; not used.

## 2. Mechanics used

- **Threat sources** (each with Righteous Fury x1.9 if Holy): white hits (physical), Seal of Fury on each landed
  swing (0.6 x level + 0.1 SP; the swing must land and the seal makes its own spell roll), Holy Strike (50% x normalized weapon + 1.55 x level + 0.21 SP, every 10 s, 6 s with
  Shieldsworn, +10% a rank Iron Creed), Holy Shield on each block (3.68 x level + 0.05 SP, x1.2 threat, 4 charges a
  10 s, plus one free proc per Holy Strike with Shieldsworn), Consecration (6.4 x level + 0.336 SP over 8 s, up to 4
  targets), Judgement (2.0 x level + 0.429 SP, every 10 - Improved Judgement s, Swift Judgement once a minute).
- **Reckoning:** 8% a rank chance of an extra swing per block, at most one per 1.5 s.
- **Hit:** swings, Holy Strike and Judgement miss a level 63 boss 8%; Holy Shield, Consecration and the seal 17%.
  The item cap is 8% and hit from 8 to 17% keeps only the spells' share of its value (`softHit`).
- **Expertise:** 1% off the boss's dodge (6.5%) and parry (14%, from the front); cap 6.5%, as for warriors.
- **Block:** chance = sheet block + 30% x Holy Shield uptime, capped at what avoidance leaves. +1% block adds
  Holy Shield procs (until charges run out) and Reckoning swings.
- **Survival:** as `PROFILES.protection` (Stamina, armor, avoidance, block value on blocked hits), with avoidance
  at half value (warrior: a quarter, for rage), Toughness as +2% item armor a rank, and Holy Shield in place of
  Shield Block. Defense below 440 at 60: 15 Stamina a point (the warrior's wowsims weight, reused).
- **Mana** (`need`): one bar over the encounter's horizon, in spell damage (1 mana = manaW spell damage), times the
  share of spending that Shield Specialization's refunds (2% max mana a rank per block, once per 3 s) leave uncovered.

## 3. Reference character and results

Level 60, 0/35/16 (Redoubt 5, Precision 3, Sacred Duty 2, Templar's Bulwark 1, Shield Specialization 2, Toughness 3,
Swift Judgement 1, Improved Righteous Fury 3, Anticipation 5, Holy Shield 1, Reckoning 5, Iron Creed 3, Shieldsworn 1;
Deflection 5, Improved Judgement 2, Conviction 3, Sanctified Judgement 3, Pursuit of Justice 2, Sacred Arbiter 1), Human,
AP 800, Holy spell damage 150, weapon 45 DPS, crit 15%, hit 8%, block 25% (value 120), dodge 10%, parry 8%, 7000 health,
7000 armor, no mana data, `/gm mana` medium (0.015).

Threat weights per 1 spell damage:

| Encounter | TPS | need | expertise r | crit r | haste r | Agility | hit r (under 8%) | Strength | AP | Int | mp5 | block r |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Raid (180 s) | 572 | 0.11 | 1.78 | 0.63 | 0.40 | 0.31 | 1.86 | 0.60 | 0.30 | 0.07 | 0.06 | 1.69 |
| Dungeon (3 mobs) | 982 | 0.11 | 1.13 | 0.54 | 0.39 | 0.24 | 1.67 | 0.53 | 0.26 | 0.08 | 0.05 | 0 (charges full) |
| Solo | 644 | 0 | 1.53 | 0.73 | 0.48 | 0.34 | 1.71 | 0.69 | 0.34 | 0.07 | 0 | 2.35 |
| Level 30 solo | 162 | 0.30 | 1.36 | 0.68 | 0.47 | 0.31 | 1.69 | 0.65 | 0.32 | 0.13 | 0.06 | 3.14 |

Threat shares at raid: Holy Shield 33%, white 20%, Holy Strike 16%, Consecration 15%, Judgement 9%, seal 6%
(SixtySim's Horde 10/31/10: Holy Shield 18.7%). Dungeon: Consecration rises to 28%.

Score (45% survival, x 1000; 10 = 1%), raid: Defense under 440 9.6, Stamina 0.64, hit rating 0.63, expertise
rating 0.56, spell damage 0.37, Agility 0.30, crit rating 0.23, Strength 0.23, dodge rating 0.22, haste rating 0.15,
block value 0.15, AP 0.11. Level 30 solo (300 AP, 30 SP, 1600 health): Stamina 2.8, hit 1.4, expertise 1.2,
spell damage 0.84, Strength 0.60, crit 0.57.

## 4. Comparison with SixtySim (per 1 spell damage)

| Stat | Model (raid) | SixtySim (1 boss, 1 min) | Gap |
| --- | --- | --- | --- |
| Expertise rating | 1.78 | 1.56 | +14% |
| Crit rating | 0.63 | 0.72 | -13% |
| Agility | 0.31 | 0.39 | -21% |
| Haste rating | 0.40 | 0.63 | -36% |
| Hit rating past 8% (spells only) | 0.89 | 0.37 | +140% |
| Strength | 0.60 | 0.30 | +100% |
| Attack Power | 0.30 | 0.13 | +140% |
| Intellect | 0.07 | 0.04 | small either way |

Same order for expertise > spell damage > crit > haste > Agility > Attack Power. Gaps over 15%, and why:

- **Strength and AP ~2x.** SixtySim's build (25/1/25) gets far more of its threat from Holy spells (Holy Shock 16% of its
  value, Vengeance, Consecrated Ground) and has no Reckoning or Shieldsworn swings; the armory build here does. Running
  the model on a 25/1/25 stand-in (no Holy Shock, which isn't modeled) moves haste closer but leaves AP at ~0.3, so part of the gap is in the
  guessed Holy bases (Holy Shield's 0.05 share, Consecration's 384). Open item 1.
- **Haste -36%.** Haste here speeds swings and the seal only; every spell is on a cooldown. SixtySim also counts
  cast speed on a GCD-bound filler rotation the armory build doesn't have.
- **Hit past 8% +140%.** The model's spells are half its threat (Holy Shield, Consecration); SixtySim's build has
  less spell threat that can miss. It only applies between 8% and 17%.
- **Agility -22%.** Crit from Agility is melee only here (Intellect gives the spells' crit).

The test checks expertise, crit and Agility within 25% and the order above.

## 5. Encounter defaults (for Cal.ENC)

| Context | fight | gap | pulls | out5 | targets | swing (s) | Consecration up | miss / dodge / parry / spell | defense cap |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| raid | 180 | 0 | 1 | 0.05 | 1 | 2.0 | 0.9 | 8 / 6.5 / 14 / 17 (sourced) | 440 |
| dungeon | 40 | 20 | 3 | 0.10 | 3 | 2.0 | 0.9 | 6 / 5.5 / 5.5 / 6 | 440 |
| solo | 25 | 25 | 2 | 0.30 | 1.3 | 2.0 | 0.3 | 5 / 5 / 5 / 4 | none |

All guesses except the raid boss table. With no data: raid at 60, solo below (frost's `ctxFor`). Measured fight
length and gap blend in by `cal.b`; a measured 180 s raid fight with no Shield Specialization gives mp5 = 36 x manaW
spell damage exactly.

## 6. Decisions taken

- **Shield-wearing Holy paladin** (the #119 question): a shield alone is not tanking; a shield plus Righteous Fury up
  is, from any tree. In combat the buff can be hidden: the last seen state stands, so the profile doesn't flip mid-fight.
- **Tank mix default 45**, as the Protection Warrior (sims weigh threat a little over survival).
- **Holy Strike counts as Holy** in full (the client names it a Holy attack; MythicSim runs it on the melee table).

## 7. Open items and confidence (medium)

1. Holy Shield's spell damage share (0.05, classic's) and Consecration's base (384 over 8 s): not found in a Forever
   source. They set how much spell damage beats Strength. Check: a Holy Shield proc's damage at two spell damage values.
2. Whether Holy Strike's weapon part is Holy (assumed) or physical: physical would lower AP by ~25%.
3. TALENT_CHECKS rows for Protection talents: need the live tooltips read first, as for the other new profiles.
4. Templar's Bulwark, Divine Protection, Lay on Hands, Redoubt's procs, magic damage: not modeled.

## 8. Acceptance (tests/run102-protpaladin.lua)

A level 60 paladin in 0/35/16 gets the Protection Paladin profile; so does any paladin with a shield and Righteous
Fury up; a Holy paladin with a shield and no Righteous Fury keeps Holy. On a raid boss the §3 numbers hold within 5%,
SixtySim's expertise, crit and Agility within 25% and its order. Defense below 440 = 15 Stamina. A level 30 solo
character gets non-zero weights with Stamina > spell damage > Attack Power. Talents and Math tabs open.
