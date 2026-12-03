# Assassination Rogue (`assassination`, #234)

No draft existed; researched and built in one pass on 2026-12-03. Code: `PROFILES.assassination` in
`GearMeter.lua`; test: `tests/run234-assassination.lua`.

## 1. Sources (read 2026-12-03)

| # | Source | What it gave | Trust |
|---|---|---|---|
| S1 | wowforeverbislist.com/preraid/rogue/assassination (WoWSims "Asn Muti" preset) | the 31/19/1 build; EP per point: hit 28 per 1% to 8%, 6.97 per 1% to 27%; expertise 27.7 per 1% to 6.5%; Agility 2.06; crit 28.28 per 1%; haste 19.3 per 1%; Strength 1.1; Attack Power 1 | the only published numbers: the reference |
| S2 | method.gg/wow-forever/class-guides/assassination-rogue (patch 1.60.1, updated 1 Dec 2026) | priority Weapon Damage > Hit = Expertise > Agility > Crit > Strength; Deadly + Instant Poison; Mutilate, Slice and Dice, Shank, Eviscerate at 5 | qualitative |
| S3 | warcraft.wiki.gg Forever pages (Mutilate, Shank, Venom, Vile Poisons, Improved Poisons, Seal Fate, Malice, Lethality, Relentless Strikes, Ruthlessness, Improved Slice and Dice, Puncturing Wounds, Aggression, Flawless Execution, Efficient Strikes, Precision; rank 1 poisons) | talent and spell text | high for text; no max-rank poison numbers |
| S4 | icy-veins.com/wow-forever rogue guides (search snippet; the stat page returns 403) | haste generates Energy in Forever | medium: one line, "may change" |
| S5 | warcrafttavern.com/forever/guides/assassination-rogue | Venom +30% poison damage; Vile Poisons +20%; Agility = 1 AP, 29 per 1% crit | medium |

Key text (S3): Mutilate: both weapons, 90% weapon damage + 40 each, +20% on a poisoned target, 60 Energy,
2 combo points. Shank (24): off hand, 50% weapon damage, 5 Energy, +15 Energy, 10 s cooldown, can't miss.
Venom: Shank makes poisons +30% damage and +20% apply chance for 6 s. Vile Poisons +4%/rank damage.
Improved Poisons +2%/rank chance. Seal Fate 33%/rank extra combo point on a builder crit. Lethality
+10%/rank builder crit damage. Puncturing Wounds +5%/rank Mutilate crit. Relentless Strikes 4%/rank per
combo point for 25 Energy. Ruthlessness 20%/rank a combo point after a finisher. Aggression +5%/rank
Eviscerate and Sinister Strike. Flawless Execution: Eviscerate -15 Energy.

## 2. Model (per second, then weights by finite differences, as Fury)

- Hit table: Fury's `tables` (level 63 boss 8% / 6.5%, 40% glancing; level 62 mobs 6% / 6%; your level 5% / 5%).
- White swings: both hands, Slice and Dice +20% speed (1.12 value; Forever's tooltip unread), dual-wield
  +19% white miss, off hand x0.5 x(1 + 0.25 DWS).
- Energy: 10/s x haste (S4) + Shank's net +1/s + the opening bar (100 + 5 Vigor) over the fight.
  Builders x/s, combo points x * cpb; Slice and Dice refreshed at 2 points; the rest Eviscerates at 5
  (Ruthlessness leaves 0.2/rank behind, Relentless refunds 5 Energy per rank on a 5-point finisher).
- Mutilate with a dagger in the main hand and the talent, else Sinister Strike (rank table, Aggression,
  Efficient Strikes). Weapon strikes normalized (dagger 1.7, else 2.4).
- Eviscerate: 1.12 rank 9 average 958 at 5 points + 3% AP per point (TBC's; S3 says it scales).
- Poisons: Instant on the main hand (20% + 2%/rank Improved Poisons), Deadly on the off hand (30% + 2%/rank,
  5 stacks over 12 s); before 30 Instant on both. Venom 6 s of every 10. Nature: no armor.
- Physical damage x the encounter's armor factor (raid 0.9 under debuffs, mobs 0.7: guesses).

## 3. Fitted values (the open part)

Forever's poison coefficients are not published (S3's max-rank pages 404). Three values are fitted so the
reference lands on S1's crit and haste weights: Instant Poison 15% of AP per hit, Deadly Poison 6% of AP
per stack over 12 s, poison crits double. With poison crits at +50% crit drops to 22.6 (-20%).

## 4. Reference and comparison (raid, level 60)

R: Human, 1400 AP, 28% crit, 6% hit (3 Precision + 3 gear), Felstriker-like 45.6 DPS 1.7 s main hand,
40.8 DPS 1.3 s off-hand dagger, 31/19/1.

| per 1 AP | model | WoWSims (S1) | gap |
|---|---|---|---|
| 1% crit | 27.4 | 28.28 | -3% |
| 1% hit | 31.5 | 28 | +13% |
| 1% expertise | 31.8 | 27.7 | +15% |
| 1% haste | 21.5 | 19.3 | +11% |
| Agility | 1.96 | 2.06 | -5% |
| Strength | 1 | 1.1 | -9% (Blessing of Kings in the sim) |

D = 2712; poisons 41% of damage. Hit and expertise run high: the model has every ability and poison proc
riding the melee roll; WoWSims may roll poisons separately. White hit past 8% counts at about 0.45 of
hit (S1: 0.25).

## 5. Encounters

| ctx | T (s) | armor left | caps | source |
|---|---|---|---|---|
| raid (60) | 180 | 0.90 | 8 / 6.5 | T sourced (sim default); armor guess |
| dungeon | 40 | 0.70 | 6 / 6 | guesses |
| solo | 25 | 0.70 | 5 / 5 | guesses |

Context from `cal.ctx` only with `/gm contexts on`, else raid at 60 and solo below; a low-level "raid" is
dungeon pulls. Measured fight length blends in with `Mix`. No mana: Intellect, Spirit and mp5 are 0, so the
one-bar mana rule doesn't apply. Level 30 (21 points, no Mutilate): hit > crit > haste, main hand > off hand
> Agility > Strength, all positive.

## 6. Tolerance and open questions

Test tolerance: 15% on crit, hit, expertise, haste and Agility against S1.

1. Poison coefficients and whether poisons crit for double (fitted, §3): measure in game.
2. Haste speeding Energy (S4, one line). Without it haste falls to ~11 per 1% (S1 19.3).
3. Slice and Dice's Forever speed bonus; Eviscerate's Forever AP coefficient.
Not modeled: Rupture, Envenom, Cold Blood, Remorseless Attacks, Opportunity, armor penetration, weapon procs.
TALENT_CHECKS rows wait for the live tooltips.
