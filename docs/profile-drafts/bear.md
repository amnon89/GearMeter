# Feral Bear tank (`bear`): landed (#231)

Profile: `PROFILES.bear` in `GearMeter.lua`. Test: `tests/run231-bear.lua`. The 27 Nov draft stopped
before research; this file replaces it. Research fetched 3 Dec 2026 (client 1.60.1); the sources
section below is the raw research, kept as found.

## Model

Your score = (1 - a) x (% more threat) + a x (% more effective health), x 1000, a = `/gm tank` (45%
default, as Protection Warrior). 10 points = 1% of your score.

**Threat** (per second, at the encounter's hit table, from the front: miss 8 / dodge 6.5 / parry 14 vs 63):
- One paw swing = 2.5 x (weapon DPS + AP / 14) (Method). Everything swing-based scales with it, so
  weapon DPS = 14 AP exactly (Method: 2.68 / 0.19 = 14.1).
- White swings, of which a share (raid 0.6, dungeon/solo 0.5; guess, Rage-limited) are Mauls:
  +128 at 60 (Classic rank 7, guess), x1.75 threat (wowsims), Savage Fury +5%/rank.
- Primal Bite: swing + 42, x3 threat (ForeverDB text, wowsims), every 6 s (guess).
- Lacerate, the filler every 3 s: hit 10% weapon damage a stack x 5 stacks, bleed 20 a stack over
  15 s (ForeverDB), x10/3 threat (wowsims). Stacks take 15 s to build: share x (1 - 15 / 2T), so a
  measured short fight lowers it. Bleed: flat, no crit, no hit.
- Swipe (dungeon 0.8 of GCDs, solo 0.2): 83 at 60 + 0.07 AP (guess), x1.75, up to 3 targets,
  Feral Instinct +10%/rank.
- Flat: Demoralizing Roar, Faerie Fire, Rage-gain threat, 1.5 x level a second (guess).
- Hit = 1% of everything that can miss / land chance. Expertise = hit x (dodge left + parry left),
  i.e. 2x hit from the front. Crit = CritMul(1 + 0.1 x Natural Instinct), x1.1 with Blood Frenzy 2/2
  (Rage for Mauls; guess). Haste = swings only (white, Maul).
- No mana in Bear Form: Intellect, Spirit, mp5 = 0. The mana-bar rule doesn't apply (as fury).

**Survival:** Stamina = HP per Sta x (1 + 4% Heart of the Wild a rank) x Tauren 5% / health.
Armor: the game's `GetArmorEffectiveness` (fallback `ArmorDR`) at level + 3; item armor x4.6 in
Dire Bear (40+), x2.8 Bear Form (10-39, Classic value: guess), Agility's 2 armor unmultiplied.
Out of form the sheet's armor is scaled by the multiplier. Dodge at 0.15 of on-paper (a dodge costs
Rage; Method EP -0.07). Defense: below 440 at 60 worth 15 Stamina (wowsims warrior weight, as
protection/protpaladin); past it 0.04% dodge + 0.04% miss + Thick Hide's 2 base armor per point.

## Comparison (reference: 60 Tauren, AP 1800, 45 weapon DPS, 20% crit, 5% hit, 15% dodge, 8500 HP, 12000 armor in Dire Bear)

| Threat, per AP | Model | Method | Gap |
|---|---|---|---|
| Strength | 2.00 | 2.2 | -9% (Method includes Kings-like buffs) |
| Weapon DPS | 14.0 | 14.1 | 0% |
| 1% hit | 35.3 | 40.3 | -12% |
| 1% expertise | 70.6 | 78.5 | -10% |
| 1% crit | 28.8 | 24.1 | +19% |
| 1% haste | 11.1 | 14.9 | -25% (Rage from faster swings only partly counted) |

| Combined, per Stamina | Model | Method |
|---|---|---|
| Strength | 0.53 | 0.41 |
| Agility | 0.50 | 0.33 |
| Attack Power | 0.27 | 0.19 |
| Item armor | 0.14 | 0.20 |
| Defense (past cap) | 0.15 | 0.44 |
| 1% dodge | 1.14 | -0.07 |

Order matches Method per point (Sta > Str > Agi > AP) and per 1% (expertise > hit > crit > haste).
The threat side sits ~30% heavier than Method's single table: Method doesn't state its blend;
ours is the tank default 45/55. Armor is ~30% under Method: `ArmorDR`'s fallback uses the TBC
constant (K = 7285 vs 63); the issue's 17,265 cap implies Classic's K = 5755, which gives 0.175.
In game `GetArmorEffectiveness` decides. Defense: Method's 0.44 sits between our past-cap 0.15 and
below-cap 15; Icy Veins and Warcraft Tavern put the 440 cap first, so the cap rule stays.

Level 30 solo (Bear Form x2.8, Lacerate, no Primal Bite): every weight > 0, Sta > Str > AP,
expertise = 2x hit, weapon DPS 12-14 AP (Swipe is AP only).

## Encounters

| | fight | targets | Maul share | Lacerate | Swipe | miss/dodge/parry | def cap |
|---|---|---|---|---|---|---|---|
| raid | 180 s | 1 | 0.6 | 1 | 0 | 8 / 6.5 / 14 (sourced) | 440 (sourced) |
| dungeon | 40 s | 3 | 0.5 | 0.3 | 0.8 | 6 / 5.5 / 5.5 (as protpaladin) | 440 |
| solo | 25 s | 1.2 | 0.5 | 0.5 | 0.2 | 5 / 5 / 5 | 0 |

All rates are guesses except the boss table. Context: `cal.ctx` with `/gm contexts on`, else raid
at 60 and solo below; measured fight length blended with `Mix(.., cal.b)`.

## Open items

- Primal Bite cooldown, Maul/Swipe bases, Lacerate's per-stack split: not in any read source.
- Bear Form's x2.8 below 40 is Classic's.
- `ArmorDR` fallback constant (shared helper; affects protection and protpaladin tests).
- TALENT_CHECKS rows (Thick Hide, Heart of the Wild, Natural Instinct): read the live tooltips first.
- Feral Combat skill has no item stat key.
- Form IDs (5 Bear, 8 Dire Bear, 1 Cat) are the Classic client's; the spell-name fallback covers a change.

---

## Sources: WoW Forever Feral Bear Tank research (fetched 2026-12-03, patch 1.60.1)

## 1. Stat weights / priority
**Method (best numbers)** https://www.method.gg/wow-forever/class-guides/feral-tank-druid/bis-gear-and-stats  (Patch 1.60.1, updated 1 Dec 2026, author Perseis). Confidence: medium-high (published EP table, but one combined table, no threat/survival split).
EP (as listed): Str 0.42, Agi 0.34, Sta 1.02, AP 0.19, Hit(+1%) 7.66, Crit(+1%) 4.58, Haste(+1%) 2.83, Expertise(+1%) 14.91, Feral Skill(+1) 2.18, Weapon DPS(+1) 2.68, Weapon Dmg(+1) 1.19, ArmorPen(+1) 0.08, Armor/Bonus Armor(+1) 0.20, Unscaled Armor(+1) 0.04, Defense Rating(+1) 0.45, Dodge(+1%) -0.07, Health(+1) 0.08.
Method summary: Offense = Weapon DPS, Expertise, Hit, then Str; Feral Skill decent, Crit good, Haste mediocre. Defense = Stamina and Armor strongest; Defense skill "reasonable with Thick Hide"; Agility decent; Dodge not a priority beyond big on-use trinkets.

**MythicSim** https://mythicsim.com/wow-forever/stat-priority (updated 3 Dec 2026, engine a667dce84, client 1.60.1.71139): Feral (Bear) order "Expertise > Hit > Strength > Crit > Agility ..." (truncated by fetch). No numeric weights. Threat-oriented.

**RankedBoost** https://rankedboost.com/world-of-warcraft/forever/build/druid/feral-combat-tank/ (published 16 Nov, updated 28 Nov 2026, build 1.60.1.71139). Weights (Sta=1.00): Defense 1.07 (flagged "original-game, unconfirmed for Forever"), Stamina 1.00, Dodge 0.49, Strength 0.40, Hit 0.40, Agility 0.34 (also flagged original-game). Low confidence (carried over from Classic).

**Icy Veins Forever** (search snippet only; page 403): https://www.icy-veins.com/wow-forever/feral-druid-melee-dps-and-tank-pve-stat-priority  mitigation: Armor > Defense (cap 440) > Stamina > Agility > Dodge. Threat: Weapon DPS > Expertise > Hit > Agility > Strength. Updated ~late Oct 2026.

**Warcraft Tavern** https://www.warcrafttavern.com/forever/guides/feral-druid/ (undated, pre-launch-ish): Defense (440 cap) > Dodge > Armor > Stamina; threat stats from cat list. Bears can't block or parry.

## 2. Talents (Forever values) — ForeverDB https://foreverdb.net/class/Druid/talents (undated, from game data; high confidence)
- Thick Hide (3 ranks, changed): in Bear/Cat/Dire Bear/Moonkin, +3 base Armor per level, plus 2.00 base Armor per defense skill point above 5x level. (Classic was +10% item armor.) Not an item-armor %.
- Feral Swiftness (2): +30% move speed in Cat, +4% dodge.
- Natural Reaction (5, new, tier 6, lvl 35+): +5% dodge, 100% chance +5 Rage per dodge. Method says NOT recommended (too deep/expensive); RankedBoost, Warcraft Tavern include it. DISAGREEMENT.
- Primal Bite (1, new, lvl 40): 100% normal damage + 42, "high threat". Sim: threat mult 3.
- Lacerate (1, new, lvl 25): bleed 20 dmg/15 sec (RankedBoost) + 10% weapon dmg per stack, 5 stacks. Sim: threat mult 10/3 on hit and ticks. Rage cost -3 from Shredding Attacks.
- Predatory Strikes (3): melee AP in Cat/Bear/Dire +150% of level (=90 AP at 60).
- Heart of the Wild (5, Resto, changed): +10% Int; +20% Stamina in Bear/Dire; +10% Str in Cat.
- Survival of the Fittest: not in ForeverDB data; no Forever source found (crit-immunity via Defense 440 instead).
- Ferocity (5): -5 Rage/Energy on Maul, Primal Bite, Swipe, Claw, Rake.
- Sharpened Claws (2): +6% crit in Bear/Dire/Cat.
- Savage Fury (2): +10% Claw, Rake, Shred, Maul, Swipe damage.
- Natural Instinct (2, new): +20% melee crit damage bonus; +25% of Int as spell healing.
- Leader of the Pack (1): +3% crit party/raid within 45 yd (Cat/Bear/Dire).
- Feral Instinct (3): +30% Swipe damage. Brutal Impact (2): Bash +1s stun, Bash CD -30s.
- Blood Frenzy (2): 100% +5 Rage on crit in bear forms.
- Furor (5, changed): 100% +10 Rage entering Bear.
- Rend and Tear (5, new): +15% melee dmg vs bleeding targets.
- Shredding Attacks (3): Shred -18 energy, Lacerate -3 rage.
- Feral Charge (1, new): Bear only, charge, immobilize+interrupt 4s.
- Shifting Power (1, new), Predatory Discipline (1, new): cat/hybrid.
Builds: RankedBoost tank 41 Feral / 10 Resto / 0 Balance (17 talents: Primal Bite, Lacerate, Feral Charge, Nat Reaction 5, Rend&Tear 5, Nat Instinct 2, Blood Frenzy 2, Savage Fury 2, Feral Instinct 3, Sharpened Claws 2, HotW 5, Pred Strikes 3, Ferocity 5, Furor 5, Shredding 3, Naturalist 5). Warcraft Tavern hybrid 9/37/5. Method: Mono-Bear, Hybrid Bear/Cat, Hybrid Variant (rank counts not given). Method notes Thick Hide "better than vanilla" given easy defense gear; Ferocity and Blood Frenzy slightly reduced in value; Furor moved into Feral tree.
Method talents page https://www.method.gg/wow-forever/class-guides/feral-tank-druid/talents (1 Dec 2026).

## 3. Mechanics
- Per-point (Method): Str = 2 AP; Agi = 0.05% crit, 0.05% dodge, 2 armor (i.e. 20 Agi per 1% each); Stam = 10 HP; Int/Spirit irrelevant.
- Dire Bear armor: Method says gear armor x4.6 in Dire Bear Form ("Armor: damage reduction capped at 75%"). (Classic was x5.) Applies to gear armor per Method; Thick Hide adds base armor separately. Confidence: medium (single source; exact scope, i.e. all item armor vs base only, not confirmed; bonus armor weight 0.20 vs unscaled 0.04 hints bonus armor is scaled).
- Stamina in bear: +20% via Heart of the Wild (Forever); form base health bonus not found.
- Defense: Method: 1 skill = 0.04% fewer misses/dodges... and 0.04% fewer crits taken; soft cap 440 = crit immune (all sources agree 440 vs raid boss).
- Hit cap specials: 8% hard cap (Method). Expertise: soft cap 6.5% (dodge 0), hard cap 14% (parry 0). Expertise EXISTS in Forever. Nature's Reach ~4% hit (Tavern).
- Weapon DPS: paw damage = DPS x 2.5; 14 AP = +1 DPS.
- Feral Combat Skill: 1 = 0.04% less miss/dodge/parry, +0.04% crit.
- Crit: 2x damage.
- Rage: start 0 (10 with Furor), cap 100; from damage taken, Blood Frenzy, Natural Reaction, Furor, Enrage. Bear rage factor "EV-0037", no druid rage multiplier (wowsims code). Maul threshold: use Maul above 35 rage (Method).
- Threat multipliers (wowsims/forever sim/druid, no dates, code, high confidence): Maul 1.75, Swipe 1.75 (3 targets), Primal Bite 3.0, Lacerate 10/3 (~3.33). Bear form threat from spell 21178. Lacerate/Maul/Swipe/PB base damage and rage cost not in code (loaded from spell data). Mangle not mentioned in any Forever source (likely absent).
- Rotation (Method rotation page, 1 Dec 2026): ST: Lacerate if 5 stacks & <=3s left; Faerie Fire; Primal Bite on CD (top priority); Demoralizing Roar; Lacerate filler; Maul if rage>35. 3+ targets: FF, Dem Roar, Swipe, Maul. Prepull: Bear, Enrage, optional Wolfshead/Enraged Idol, Feral Charge.
- Bear weaving no longer viable (Tavern).

## 4. Boss DR / avoidance
No Forever source gave level-63 boss armor DR or miss/dodge per defense point beyond: 0.04% per defense point (Method), armor DR cap 75%. Boss armor DR formula not found. Not covered: dedicated Forever page.

## 5. Dungeons / leveling
Method: weaknesses = difficulty tanking >3 enemies, weak defensive CDs (Barkskin only; Frenzied Regeneration for dungeons/solo), often needs multiple gear sets; strengths flexible. Often off-tank. Frenzied Regen good for dungeons/open world. No leveling-specific bear content found (Method links to a separate Druid Leveling guide, not read).

## 6. Disagreements
- Natural Reaction: Method skip vs RankedBoost/Tavern take.
- Priority: Method/MythicSim threat-first (Expertise/Hit/Weapon DPS) vs Icy Veins/RankedBoost/Tavern defense-first (Defense/Armor/Stamina).
- Dodge: Method EP -0.07 vs RankedBoost 0.49 vs Tavern #2.
- Agi: Method 0.05% dodge per point; Classic-derived Agi weight in RankedBoost unconfirmed.
- Armor multiplier 4.6 (Method) vs Classic 5.

## Blockers
Icy Veins and Mobalytics returned 403. SixtySim, WoW Handbook, MythicSim engine code, Forever Hub, hotfix pages not read. Method and RankedBoost only published weights; no threat-vs-survival split exists.
