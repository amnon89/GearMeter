# Subtlety Rogue (`subtlety`, #236)

No draft existed; researched and built in one pass on 2026-12-03. Code: `PROFILES.subtlety` in
`GearMeter.lua`; test: `tests/run236-subtlety.lua`. Shape borrowed from Assassination (#234), kept standalone.

## 1. Sources (read 2026-12-03)

| # | Source | What it gave | Trust |
|---|---|---|---|
| S1 | wowforeverbislist.com/preraid/rogue/subtlety (WoWSims "Subtlety Hemo" preset, updated 2026-12-03) | the 12/8/31 build; EP per point: expertise 24.2 per 1% to 6.5%; hit 21.2 per 1% to 8%, 5.28 to 27%; Agility 1.93; crit 22.82 per 1%; haste 14.3 per 1%; Strength 1.1; AP 1; armor pen 0.33 | the only published numbers: the reference |
| S2 | warcraft.wiki.gg, Forever sections (Hemorrhage, Death Mark, Boot Knife, Serrated Blades, Ghostly Strike, Rupture, Backstab) | tooltip text, below | high for text; Rupture only at rank 1 |
| S3 | method.gg/wow-forever/class-guides/subtlety-rogue (rotation, talents, stats; patch 1.60.1, 30 Nov 2026) | Deathmark rotation: Garrote via Ghostly Strike, Slice and Dice with few points, Rupture, Death Mark at 5, Shank, Hemorrhage filler; Deadly + Instant Poison; Weapon Damage > Hit = Expertise > Agility > Crit | qualitative |
| S4 | forever-hub.com/en/guides/subtlety-rogue-guide (20 Nov 2026) | bleed rotation (Rupture at 5, Death Mark at 5, Eviscerate with spare points); bleeds ignore armor; Shank +15 Energy; raid rating B, "near the bottom of both simulations" | medium |
| S5 | news.blizzard.com Forever rogue deep dive | Serrated Blades now % armor; Hemorrhage and Ghostly Strike stronger with a dagger; Malice crit to poisons | high, "subject to change" |

S2 text: Hemorrhage 35 Energy, 100% weapon damage (145% with a dagger), 1 combo point; target takes 15% more
Rupture and Garrote damage for 15 sec. Ghostly Strike 40 Energy, 20 sec, 125% (180% main-hand dagger), 1 combo
point, next Garrote without Stealth. Serrated Blades: ignore 3/6/9% armor, Rupture +10/20/30%. Boot Knife: Shank
20%/rank to add 2 combo points. Death Mark: finisher, 25 Energy, 10 sec; stores 12% per combo point of your damage
(Garrote and Rupture twice) for 6 sec, released capped at 578 + 4% AP at 5 points (the page says the cap also
scales with crit). Rupture rank 1: 87 over 16 sec at 5 points; no AP coefficient given.

## 2. Model (per second, then weights by finite differences, as Fury and Assassination)

- Hit table: Fury's `tables`; armor (`arm`) as Assassination's, minus Serrated Blades' 3%/rank of what's left.
- White swings, both hands, Slice and Dice +20%; off hand x0.5 x(1 + 0.25 DWS); dual-wield +19% white miss.
- Energy: 10/s x haste (as Assassination, Icy Veins line) + Shank's net +1/s + the opening bar over the fight.
- Builder: Hemorrhage (normalized: dagger 1.7, else 2.4; x1.45 with a dagger), else Sinister Strike.
- Fixed every 20 sec with Ghostly Strike: Ghostly Strike (40) and Garrote (50 - 10 x Dirty Deeds, guess); Garrote
  gives 1 + Initiative/3 combo points.
- Finishers at 5 (Ruthlessness leaves 0.2/rank): Rupture every 16 sec, Death Mark every 10 sec with what's left,
  Eviscerate last; Slice and Dice at 2. A missed finisher keeps its points and costs Energy (cost / land).
  Solved by fixed-point iteration (8 rounds) on the finisher mix's average cost.
- Bleeds: Rupture (ranks guessed past rank 1, + 24% AP, TBC's) x Serrated Blades, Garrote (Classic ranks, + 18% AP)
  x Opportunity; both x (1 + 15% Hemorrhage debuff uptime); no armor, no crit. The last of each runs past the
  fight: x (1 - 8/T) Rupture, (1 - 9/T) Garrote.
- One weapon: off-hand DPS priced on a dual-wield copy (1.5 s off hand at 80% of the main hand's DPS).
- Death Mark: min(60% x 6 sec x (direct + 2 x bleed), cap x (1 + crit)).
- Poisons: Assassination's fitted values (Instant 15% AP, Deadly 6% AP a stack). Deadly Poison stacks: each
  application refreshes all, so 5 x (1 - e^(-12 rate)) less the ramp (2.5 / (rate x T)), not `min(5, 12 rate)`.

## 3. Reference and comparison (raid, level 60)

R: Human, 1400 AP, 28% crit, 6% hit (3 Precision + 3 gear), main hand dagger 45.6 DPS 1.7 s, off hand dagger
40.8 DPS 1.3 s, 12/8/31.

| per 1 AP | model | WoWSims (S1) | gap |
|---|---|---|---|
| 1% expertise | 26.5 | 24.2 | +9% |
| 1% hit | 25.2 | 21.2 | +19% |
| 1% crit | 19.7 | 22.82 | -14% |
| 1% haste | 18.8 | 14.3 | +31% |
| Agility | 1.70 | 1.93 | -12% |
| Strength | 1 | 1.1 | Blessing of Kings in the sim |

D = 2611. Damage at R: white 34%, Deadly Poison 18%, Rupture 14%, Instant Poison 10%, Garrote 9%, Hemorrhage 8%,
Ghostly Strike 4%, Death Mark 2.5%, Shank 1%. Combo points run out before Death Mark's cooldown (0.018/s), so
nothing reaches Eviscerate. Order matches S1: expertise > hit > crit > haste per 1%.

Gaps: haste is high because haste buys Energy (S1 may not model that for Subtlety; without it 11.8, -17%). Crit is
low because a quarter of the damage is bleeds that don't crit; with bleed crits it would be 24.8 (+9%), but no
source says Forever's bleeds crit.

## 4. Encounters

| ctx | T (s) | armor left | caps | source |
|---|---|---|---|---|
| raid (60) | 180 | 0.90 | 8 / 6.5 | T sourced (sim default); armor guess |
| dungeon | 40 | 0.70 | 6 / 6 | guesses |
| solo | 25 | 0.70 | 5 / 5 | guesses |

Context from `cal.ctx` only with `/gm contexts on`, else raid at 60 and solo below; a low-level "raid" is dungeon
pulls; measured fight length blends in with `Mix`. No mana. Level 30 (21 Subtlety points, Hemorrhage, no Death
Mark): hit > crit, main hand > off hand, all positive.

## 5. Wiring

`AUTO.ROGUE[3] = "subtlety"` (0 talents stay Combat), `ORDER` after combat, `INFO`, `WATCH` (Slice and Dice),
`SET_HINT` ("sub", "hemo", "dps"), Physical `SCHOOLS` rows (Hemorrhage, Ghostly Strike, Shank, Rupture, Garrote,
Ambush, Death Mark), Strength = 1 AP for any rogue in `Describe` (Assassination makes the same change).

## 6. Tolerance and open questions

Test tolerance: 20% on crit, hit, expertise and Agility against S1; haste 0.9x-1.4x (known gap).

1. Energy short of the fixed abilities (Ghostly Strike, Garrote, Slice and Dice, Rupture) at very low levels: builders
   drop to 0 but those are still counted (not reachable at the reference or at 30).
2. Rupture's and Garrote's level 60 values and AP coefficients (S2 gives rank 1 only).
3. Whether haste speeds Energy (one Icy Veins line; same as Assassination).
4. Death Mark's cap and crit; whether bleeds crit in Forever.
5. Coup de Grace and Blood Splatter (in the reference build; Forever text unread): not modeled.
Not modeled: Ambush/Premeditation openers, Backstab, Setup, Preparation/Vanish, armor penetration, weapon procs.
TALENT_CHECKS rows wait for the live tooltips.
