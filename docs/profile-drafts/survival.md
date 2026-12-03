# Survival Hunter profile (`survival`): research and derivation

**Landed in #227** with mana moved to the per-encounter bar (see `QUEUE.md`, Landed). The rest of
this page is the draft as written.

Draft for `PROFILES.survival` (code in `survival.lua`, next to this file). Written 26 Nov 2026,
against the live game after the 25 Nov hotfixes (client 1.60.1, sims on clients 70707 / 71139).

**Short version.** Survival in Forever plays two ways. The S-tier raid build (0/20/31: Lone Wolf, a
slow two-hander) shoots and steps into melee for Raptor Strike, Mongoose Bite and Strider Kick.
About 60% of its damage is shots and 30–40% melee. The full-melee build (7/10/34, 16/11/24,
16/4/31) dual-wields with hawks, and about 70% of its damage is melee. The profile prices both from
one model. Your damage is split into shots, melee, pet, hawks and traps, and each stat moves its
own parts. The split comes from your talents and gear: how much of the melee kit you took, and
whether you dual-wield or took Summon Hawk. Once the damage meter has enough data, the measured
split is blended in. At level 60 with weave gear, the result is within 10% of MythicSim's simmed EP
for Agility, crit, Intellect, haste, ranged AP, item Attack Power and weapon damage. Expertise
(−31%), Strength and melee AP (+18%) and mp5 (+41%) differ, and each gap is explained below.

---

## 1. Sources (all read in full on 26 Nov 2026)

| # | Source | Date of the page | What it gave | Trust |
|---|---|---|---|---|
| S1 | MythicSim, Survival stat priority: https://mythicsim.com/wow-forever/stat-priority/survival-hunter | pinned 26 Nov 2026, engine a667dce84, client 70707, 10,000 iterations | **Numeric EP** for the 0/20/31 light weave. Melee-playstyle order. Caps. | High: the only published numeric weights |
| S2 | MythicSim, Survival pre-raid BiS: https://mythicsim.com/wow-forever/bis/survival-hunter | 26 Nov 2026 | Reference gear, talents (0/20/31 listed rank by rank), Night Elf | High |
| S3 | MythicSim, DPS tier list: https://mythicsim.com/wow-forever/tier-list | snapshot 26 Nov 2026 | Weave 1,392 DPS, melee 7/10/34 1,041 DPS (−25%). Changelog since 10–13 Nov: Raptor Strike crits at 2.69× with Predator's Edge 5/5 (the talent applies twice, 497 crits in logs), Windfury Totem procs from all main-hand melee abilities | High |
| S4 | MythicSim, stat priority (all specs): https://mythicsim.com/wow-forever/stat-priority | 26 Nov 2026 | Survival (weave): Agility > Crit > Intellect ≈ Expertise > Haste | High |
| S5 | SixtySim, Survival (weave): https://sixtysim.com/build/survival_weave/ | simulated 25–26 Nov 2026, engine 5a8f45e (WoWSims Forever) | **Damage breakdown by ability**, fully buffed character sheet, talent string `-00530501105-500250030050220151` | High for the breakdown |
| S6 | SixtySim, Survival (melee): https://sixtysim.com/build/survival_melee/ | same | Melee breakdown (16/11/24, dual wield, hawks), sheet, caps (8% specials, 27% dual-wield white, 6.4% expertise, 40% glancing at 69%, −3 crit vs bosses) | High |
| S7 | wowsims/forever fork (gunba/wow-forever-sim), `sim/hunter/*.go`: https://github.com/gunba/wow-forever-sim/tree/forever/sim/hunter | repo state 26 Nov 2026 | **Talent and ability mechanics from client data**: Predator's Edge, Savage Strikes, Expose Prey, Careful Aim (both APs), Lone Wolf ×1.2, Raptor, Mongoose, Strider Kick, Arcane / Serpent / Multi coefficients, trap scaling, Aspect of the Beast, hawk and pet inheritance | High for mechanics. Some ranks are per-rank guesses (it says so) |
| S8 | ConquestCapped, Survival guide, stats, talents, Hunter talents: https://conquestcapped.com/guides/wow-forever/wow-forever-survival-hunter-guide/ , …/wow-forever-survival-hunter-stat-priority/ , …/wow-forever-survival-hunter-talents/ , …/wow-forever-hunter-talents/ | all updated 26 Nov 2026 | Builds (raid 0/20/31 with a two-hander, dungeon 16/4/31), stat order, caps, talent values per rank (Lightning Reflexes 15%, Mortal Shots 30%, Lethal Attacks 5%, Improved Stings 20%, Expose Prey 10%), one more sim's breakdown (Auto 26%, Arcane 12%, Serpent 11%, white + Raptor 20%) | Medium-high: careful, but reports others' sims |
| S9 | Icy Veins, Survival guide / stats / talents / rotation / leveling: https://www.icy-veins.com/wow-forever/survival-hunter-melee-dps-pve-guide , …-stat-priority , …-spec-builds-talents , …-rotation-cooldowns-abilities , https://www.icy-veins.com/wow-forever/survival-hunter-leveling | stats 4 Nov; guide 24 Nov; rotation 20 Nov | Rotation, leveling route, racials. The stat page is the Beast Mastery page re-labelled ("weapon damage… Auto Shot") | Low for stats, medium for the leveling route |
| S10 | Blizzard, Forever hotfixes (all of November): https://worldofwarcraft.blizzard.com/en-us/news/24315281 | 6–25 Nov 2026 | No Survival tuning in November (see §2.6) | Authoritative |
| S11 | Wowhead Forever Survival guide: https://www.wowhead.com/forever/guide/classes/hunter/survival/overview-pve-dps | updated 20 Nov 2026 | Content renders client-side; nothing could be read | — |

Searched but nothing numeric: Method.gg, Mobalytics, ForeverDB, leprestore, YouTube. SixtySim has no
stat weights: its build pages carry only breakdowns, and its JS bundle has no weights.

### Where sources disagree, and which I trust

| Question | Disagreement | Taken | Why |
|---|---|---|---|
| Melee share of the weave | SixtySim: 39.7% (Raptor 11.8, white 7.8, Strider 7.1, Windfury 5.9, Mongoose 5.7, Lacerating 1.4). MythicSim's AP vs RAP weights imply ~27%. ConquestCapped's sim: "white + Raptor 20%", ~30% with the rest | **0.33** of all damage (0.36 of your own) | Between the two engines. Measured play replaces it (§4.2) |
| Aspect of the Beast | Icy Veins: +30% melee attack speed. Sim (client 69893) and a MythicSim user video: +110 melee AP. The 30% is the Deadly Aspects "Quick Strikes" proc | Not priced (a flat buff) | Client data |
| Lightning Reflexes per rank | Sim: 2%. ConquestCapped: 15% at 5/5, unchanged from Classic. The addon's `TALENT_CHECKS` expects 15 | **3% a rank** | Two sources plus the live-tooltip check in the addon, which rescales the rank if the game says otherwise |
| Icy Veins stat order | "Weapon damage first (Auto Shot)…" | Ignored for numbers | It is the Beast Mastery page |
| Hit cap | 8% (MythicSim, ConquestCapped). SixtySim's engine uses 7.8% for specials. "Some guides use 9%" | 8% (`MeleeCaps`) | Matches the existing profiles. `/us hitcap` changes it |
| Two-hander or dual wield | Weave: two-hander (MythicSim, SixtySim and ConquestCapped all agree). Melee: dual wield (MythicSim 7/10/34, SixtySim 16/11/24). Icy Veins says dual wield for both | Read from the gear: off-hand weapon equipped → dual wield | The layout comparison prices both |

---

## 2. Mechanics (what the model is built from)

### 2.1 Stats
- **Agility**: 1 melee AP, 2 ranged AP, crit at 53 per 1% at 60 (vanilla rate, as in `CRIT_PER.HUNTER`).
  It is multiplied by Lightning Reflexes (+3% a rank) and, in raids, by Kings (+10%). The
  addon prices unbuffed, as every profile does.
- **Strength**: 1 melee AP (hunter melee AP = Str + Agi + 2×level − 20). Ranged AP is unaffected.
- **Attack Power** on items feeds melee and ranged (wowsims: "every other attack power buff
  feeds both"). **Ranged AP** feeds only ranged.
- **Intellect**: 15 mana. With Careful Aim it adds 20% a rank as AP and RAP: 1 of each at 5/5.
- **Hit**: one number for shots and swings. Surefooted gives 1% a rank (3%). Dwarf gives +1%.
  The cap against a level-63 boss is 8% for shots and specials. Dual-wielded white swings need about 27%.
- **Expertise** (Forever rating, 10 per 1%): takes 1% off the boss's dodge. It does nothing for shots.
- **Crit**: one crit chance for everything. Bosses take 3 points off melee crit (SixtySim).
- **Haste rating**: melee and ranged attack speed. The Hunter GCD does not haste.

### 2.2 Talents that move stat values (Forever values, `c.t` names exact)
| Talent (tree) | Effect | Where priced |
|---|---|---|
| Predator's Edge (SV, 5) | Melee abilities (Raptor, Mongoose, Strider, Wing Clip, Lacerating): +6% crit damage a rank. Raptor Strike gets it twice (2.69× at 5/5, S3). Off-hand damage +10% a rank | crit bonus `bS`, off-hand `ohMul`, melee intent |
| Savage Strikes (SV, 2) | +2% crit a rank on the same abilities (S7, client effect 696821) | crit dilution on specials |
| Expose Prey (SV, 2) | 5% a rank of landed melee and ranged hits on your marked target lets you use Mongoose Bite | melee intent. Its effect is inside the measured shares |
| Strider Kick (SV, 1) | 100% normalized main-hand damage, 8 s cooldown | melee intent, normalized weapon share |
| Lacerating Strikes (SV, 1) | Mongoose Bite adds a bleed for 40% of its damage | part of the specials |
| Surefooted (SV, 3) | +1% hit a rank | `talentHit` |
| Lightning Reflexes (SV, 5) | +3% Agility a rank | Agility weight |
| Resourcefulness (SV, 2) | Traps and melee abilities cost 30% less a rank. Ability crits keep 50% regen for 30 s | mana multiplier |
| Clever Traps, Survivalist's Discipline (SV) | +15% fire-trap damage a rank; trap cooldown −20% a rank | trap share |
| Improved Tracking (SV, 5), Lone Wolf (MM, ×1.2 with no pet), Focused Fire (BM) | Flat multipliers on everything | cancel out of the % (not priced) |
| Lethal Attacks (MM, 5) | +1% crit a rank | already on the character sheet |
| Careful Aim (MM, 5) | 20% of Intellect a rank as AP and RAP | `int`, `intAP` |
| Mortal Shots (MM, 5) | +6% crit damage a rank on Auto Shot, Aimed, Multi, Arcane, Serpent Sting and Volley | crit bonus `bR` |
| Improved Stings (MM, 3) | Serpent Sting +6/13/20% | inside the shot mix |
| Summon Hawk (BM, 1) | Two hawks: 80% of your RAP as their AP, half your crit, your hit and expertise | hawk share, melee intent |
| Unleashed Fury (BM, 5) | Pet and hawks +3% a rank | pet and hawk shares |
| Deadly Aspects (BM, 5) | 2% a rank: Auto Shot → +30% ranged speed, or white swings → +30% melee speed | not priced (inside the measured shares) |

### 2.3 Ability coefficients (S7, level 60 ranks)
- **Auto Shot**: ranged weapon + RAP/14 × speed + ammo. Base = RAP + 14 × (ranged DPS + ammo DPS).
- **Multi-Shot**: normalized ranged weapon + ammo, 6 s cooldown (shared with Aimed). Same base.
- **Arcane Shot**: 217 + 10% RAP (Arcane, so armor doesn't reduce it). Base = 2170 + RAP.
- **Serpent Sting**: 555 + 15% RAP over 15 s. Ticks can crit (Mortal Shots applies). Base = 3700 + RAP.
- **Raptor Strike**: 70 + main-hand weapon damage (not normalized), 6 s cooldown, on next swing.
- **Mongoose Bite**: 57 + normalized main-hand, 5 s cooldown, needs a dodge or Expose Prey.
- **Strider Kick**: normalized main-hand, 8 s cooldown.
- **Immolation / Explosive Trap**: 690 + 13% of the higher of AP and RAP (MythicSim patch 147). Base ≈ 5308 + AP.
- **Hawk swing**: ~0.0815 × creature DPS + 0.0179 × your RAP (fitted). About two thirds of a swing
  scales, so the base is ≈ RAP + 700.
- **Pet**: 10% of the higher AP, 100% of your crit, 8% of your hit (S9, Method.gg, S7 pet.go).

### 2.4 Rotation and damage breakdown
**Weave, 0/20/31** (SixtySim, Orc, Arcanite Reaper, Deep Jungle Rifle, 1-minute fight, 1,322 DPS):
Auto Shot 23.0, Arcane 13.7, Raptor 11.8, Serpent 11.6, white 7.8, Strider 7.1, Multi 7.1,
Windfury Totem 5.9, Mongoose 5.7, sapper 1.8, Aimed 1.8, Lacerating 1.4, other 1.3 (%).
That is shots 57.2%, melee 39.7%, other 3.1%. Inside the shots: weapon-based 0.56, Arcane 0.24, Serpent 0.20.
Inside the melee: specials 0.66. Sheet: Agility 742, RAP 2,099, crit 33.0%, Int 189, ranged DPS 49.8.

**Melee, 16/11/24** (SixtySim, Night Elf, Sword of Zeal + Distracting Dagger, hawks, Lone Wolf,
1,046 DPS): white 31.4, Raptor 11.2, Windfury 10.3, Mongoose 7.9, Strider 6.4, Immolation Trap 6.2,
hawks 12.2 (4.5 + 3.8 + 3.9 for the dive), Serpent 2.8, Fiery Weapon 2.8, sapper 2.3, other 6.6.
That is melee 67%, hawks 12%, traps 6%, shots ~4%. Specials are 0.38 of the melee. Sheet: Agility 542,
AP 1,450, crit 28.2%, main hand 44.3 / off hand 46.9 DPS, hit 9.9%, expertise 1.5%.

The weave is MythicSim's reference and the fastest build (1,392 vs 1,041 melee, −25%; SixtySim −21%).
How well weaving holds up on raid bosses is untested. Raids open 9 December.

### 2.5 Caps
- Level 60 vs a level-63 boss: 8% hit, 6.5% expertise from behind (14% parry from the front),
  27% for dual-wield white swings.
- Leveling vs mobs your level: 5% miss, 5% dodge (`MeleeCaps`).

### 2.6 November hotfixes
No Survival talent or ability was tuned in November (S10). What did change:
- **10 Nov**: Arcane Shot and Summon Hawk cost 11% of base mana. Hawk melee damage +~80%.
- **13 Nov**: Windfury Totem procs from every melee ability's main-hand strike (Raptor, Mongoose,
  Strider included).
- **25 Nov**: pets could not crit with basic melee (fixed). Hawk fixes, including ~5% too little crit.

The "+5% for the weave after the 10–13 Nov hotfixes" in the brief is MythicSim's cumulative
reference change (1,288 → 1,354 DPS, +5.1%). It splits into the Windfury Totem change (+1.3%),
their Raptor Strike crit fix (+0.8%, a sim fix) and reference-gear swaps (~+3%). It is not a class buff.

### 2.7 Racials
Within ~1% of each other in both sims.
- **Dwarf**: +1% hit. Already in `GetChar`.
- **Human**: +1% crit (on the sheet).
- **Night Elf**: Elune's Light +10% crit on use. Highest Agility.
- **Windshaper Skyborne**: 2% haste.
- **Orc**: Blood Fury, and pet +5% (in the pet share).
- **Troll**: Berserking, and Beast Slaying (situational).

None needs code beyond what is there.

### 2.8 Leveling
The Survival core arrives late:
- Predator's Edge around level 25–31.
- Strider Kick at 30.
- Expose Prey 2/2 by 35.
- Lacerating Strikes last.

Before that, a "Survival" hunter is a ranged hunter with a pet who Raptor Strikes when the mob
reaches them (Icy Veins, leprestore). The pet is the largest single source early on. The talent
read handles this: with no melee talents, melee is 12% of your own damage and the pet's share is
the model's 0.38. Ability base damage climbs with rank. The model scales the Arcane, Serpent, trap
and Raptor flats by (level/60)^1.5, which fits the Arcane rank 3 and Serpent rank 4 values within 10%.

---

## 3. Code study notes (what the entry relies on)
- `c.ap` is melee AP (`UnitAttackPower`) and `c.rap` ranged AP.
- `c.wdps` / `c.ohdps` / `c.rdps` / `c.ammodps` come from slots 16 / 17 / 18 / 0.
- `c.dualWield` is `c.ohdps > 0`. `c.crit` comes from `GetCritChance`. `c.hitNow` includes Dwarf
  and `talentHit`. `c.cal` is the per-profile measurement (`srcShare`, `pet`, `b`).
- Parser keys used: str agi sta int spi armor ap rap hitp hitr critp critr expp expr haster mp5
  ammodps wdps (slot 17 → `ohdps`, slot 18 → `rangeddps`). **No new stat key is needed.**
  Armor penetration, which MythicSim weights at 0.13, has no parser key. See open items.
- `weapons = "dual"`:
  - `SlotsFor` scores a two-hander in 16, a one-hander in 16 or 17, an off hand in 17, and the
    ranged slot through `w.rangeddps`.
  - `SlotUsed` counts 17 unless a two-hander is on, and 18 for every Hunter.
  - `CompareItem`'s two-hander vs dual-wield layout comparison runs: it is skipped only for `"hunter"`.
  - `Pair.canDual` is true.

  `"hunter"` would be wrong here: it never scores slot 17 and skips the layout comparison.
- `softHit` may be a function (Enhancement does that). It must return nil when not dual wielding,
  because the function form bypasses ItemValue's own `c.dualWield` check.
- `Weights()` treats a third return value with a `model` key as the Enhancement spell share and
  prints a note. The draft's third value avoids that key on purpose.
- `Describe()` shows `2 × strMul` AP per Strength for every `"Attack Power"` profile except Combat.
  `strMul = 0.5` makes it say 1, which is correct for a hunter. `strMul` is read only there and in Feral.
- D and units: score is in "item Attack Power" (melee + ranged), so `ap = 1`. For each part i,
  the fraction of total damage one point of its attack power adds is share_i / base_i.
  f_AP = Σ over both APs. D = 1 / f_AP, and D / 100 is the score of +1% damage, the same
  convention as `PROFILES.beastmastery` (D = 1/u).

---

## 4. The model

### 4.1 Damage split
```
weave   = min(1, (Predator's Edge + 5·Strider Kick + 2.5·Expose Prey) / 15)  -- 0 = none, 1 = full melee kit
inMelee = dual wielding, or Summon Hawk taken
mf      = 0.12 + (inMelee ? 0.78 : 0.24) · weave     -- melee share of your OWN damage
pet  s  = 0.38·petMul / (0.38·petMul + 0.62·(1 + 0.4·weave))   -- 0 with Lone Wolf, below 10, or no Call Pet
hawks h = 0.106 · (1 + 0.03·Unleashed Fury)            -- if Summon Hawk
traps t = 0.025 · (1 + 0.15·Clever Traps) · (1 + 0.5·Survivalist's Discipline) · (0.4 + 0.6·weave)   -- from 16
misc    = 0.03 at 60 (sappers, procs), 0.01 below
own = 1 − s − h − t − misc;  melee m = own·mf;  shots r = own·(1 − mf)
```
Where the anchors come from:
- **0.36 for the weave** sits between SixtySim's 0.41 and the ~0.29 that MythicSim's AP weight implies.
- **0.90 for full melee** is SixtySim melee: 67.2 / (67.2 + ~5 shots + serpent).
- **0.12 with no melee talents** is a pet-tanked Raptor Strike.
- **Pet**: 0.38 is next to BM's 0.4 for a ranged hunter. More melee talents means more own damage.
- **Hawks**: 12.2% at Unleashed Fury 5/5 (SixtySim melee).
- **Traps**: 2.4% fire in SixtySim's weave (no Survivalist's Discipline); 6.2% in melee
  (Survivalist's Discipline 1, Clever Traps 2), where the model gives 4.9%.

### 4.2 The measured-share hook
`c.cal.srcShare` is the per-source share of total damage. The damage meter fills it, as the
Combat tab shows. The draft sums:
- `MELEE_SRC`: "Melee (white hits)", Raptor Strike, Mongoose Bite, Strider Kick, Lacerating
  Strikes, Wing Clip, Counterattack, Windfury Attack / Windfury Totem.
- `RANGED_SRC`: Auto Shot, Shoot, Arcane, Serpent, Multi, Aimed, Sniper, Volley.
- traps.
- anything named "Hawk" (guardians are stored as "<name> melee", the dive as "Summon Hawk").

Then:
- `mf ← Mix(mf, melee / (melee + shots), cal.b)`.
- hawks and traps are blended the same way.
- the pet ← `Mix(s, cal.pet, cal.b)`, exactly as in Beast Mastery.

`cal.b` reaches 1 at 30 minutes of combat (`FULL_TIME`), and nothing counts under 5 minutes. So
someone who weaves heavily or lightly, or turrets on a raid boss, ends up with their own split.
This settles the biggest uncertainty in the model (§7) per player. Measurements are stored under the
profile key, so an existing Survival hunter's data recorded under `beastmastery` does not carry over.

### 4.3 Elasticities: what one point of each attack power adds, as a fraction
```
Dauto = RAP + 14·(ranged DPS + ammo DPS)
eR  = 0.56/Dauto + 0.24/(2170·f + RAP) + 0.20/(3700·f + RAP)          -- shots (f = (L/60)^1.5)
eM  = (1 − ohF)/(AP + 14·MH DPS + 100·f) + ohF/(AP + 14·OH DPS + 100·f)   -- melee, off hand weighted
eH  = 1/(RAP + 700·f)                                                  -- hawks
eT  = 1/(5308·f + max(AP, RAP));  ePet = 0.1/(0.8·base of the higher AP)  -- traps and pet follow the higher AP
f_R = r·eR + h·eH (+ traps and pet if RAP ≥ AP);  f_M = m·eM (+ traps and pet if AP > RAP)
f_AP = f_R + f_M;   D = 1/f_AP;   p = D/100
```
`ohF` = 0.26 × off-hand multiplier when dual wielding (0.195 at Predator's Edge 5/5, where the
off hand does 75%). This fits SixtySim's white 31.4% with the off hand at about 40% of it.

### 4.4 Each weight
- `ap = 1` by definition. `rap = f_R/f_AP`. `str = f_M/f_AP` (1 Str = 1 melee AP).
- `agi = LR × [(f_M + 2·f_R)/f_AP + critPct/ratingPer(53, level)] + 2·ARMOR_W`.
  Through `ratingPer`, the Agility-to-crit rate climbs with level, as `CRIT_PER` says it should.
  Beast Mastery uses a flat 53.
- **crit**: `p × Σ share × CritMul(bonus, crit)`. The bonuses:
  - shots: 1 + 0.06·Mortal Shots.
  - specials: 0.45·PE² + 0.55·PE with PE = 1 + 0.06·rank, so Raptor gets it twice. Their
    dilution adds +2% a rank of Savage Strikes. Specials are 62% of melee with a two-hander and
    40% dual-wielding, scaled down while the kit is incomplete.
  - white swings and the pet: 1.
  - hawks: 0.5 × CritMul(1, crit/2), because they take half your crit.
- **hit**: `p × (r + m + h + 0.08·s) / (1 − miss)`, valued up to the cap by ItemValue.
  Dual-wield `softHit = { extra = 19, factor = white melee / hit-dependent }` (~0.47 in the melee
  reference), the same mechanism as Combat Rogue.
- **expertise**: `p × (m + h) / (1 − dodge)`, with dodge 6.5% at 60 and 5% below. Shots are not
  dodged. Hawks inherit your expertise.
- **haste**: `p × (0.35·r + (1 − spec)·m)`. Auto Shot is ~40% of shots, and some faster Auto Shots
  are lost to the walking in a weave, so 0.35. White swings are the non-special melee.
  Raptor replaces a swing, so specials are not counted.
- **Intellect**: `15·manaW·manaMul + 0.2·Careful Aim`, with `manaMul = max(0.4, 1.3 − 0.4·Resourcefulness)`.
  MythicSim's Int and mp5 weights say the weave is mana-bound: about 0.6 AP per 15 mana in a 2-minute
  fight. With the default `manaW` 0.03, 15·0.03·1.3 = 0.585 matches it. Resourcefulness builds (melee)
  barely run dry. `mp5 = 36·manaW·manaMul` and Spirit follow the house convention
  (Beast Mastery's lines, including Bestial Discipline).
- **main hand** `wdps`: melee share without the off hand × 14 × (1 + 0.15 × normalized specials) /
  main-hand base. Normalized Strider and Mongoose gain a little more per DPS from a slow weapon.
- **off hand** `ohdps`: off-hand white × 14 / base. It is priced even while you hold a two-hander,
  so the layout comparison can weigh a dual-wield pair against it.
- `rangeddps = ammodps = 0.56·r × 14 / Dauto / f_AP`. Arcane and Serpent don't use the weapon.
- **Stamina and armor**: 0.15 + 0.05·mf and ARMOR_W·(1 + mf), because melee takes hits. These are
  judgment calls, the same kind as the other profiles'.

There is no early return. `parts()` and `weights()` each have one path, and every talent the
model reads is read on it.

---

## 5. Sanity check: reference characters

### 5.1 Level 60 weave (the S-tier build): numbers and comparison
**Assumed character.** MythicSim's pre-raid BiS reference, 0/20/31 exactly as listed in S2, Night Elf,
Lone Wolf. Fully buffed sheet, as in SixtySim's weave sheet (S5):
- melee AP 1,300 (estimated from Agility 742 + Strength ~100 + level base 100 + Careful Aim 189
  + gear and buff AP ~170) and RAP 2,099.
- crit 33%, hit 7% (just under the cap, so hit has a value to show).
- main hand Arcanite Reaper at 53.8 DPS (3.8 speed), ranged 49.8 DPS (taken as 3.0 speed),
  ammo 17.5 DPS, `manaW` = 0.03 (the default).

**Model output** (D = 3,132; Agility = 2.316 score):

| Stat, per point | Model | MythicSim (raw, Kings in) | MythicSim, Kings removed | Gap vs Kings-removed |
|---|---|---|---|---|
| Agility | **1.000** | 1.000 | 1.000 | — |
| Crit rating | 0.769 | 0.771 | 0.848 | −9% |
| Intellect | 0.684 | 0.665 | 0.665 | +3% |
| Expertise rating | 0.471 | 0.623 | 0.685 | **−31%** |
| Haste rating | 0.442 | 0.413 | 0.454 | −3% |
| Mana per 5 | 0.606 | 0.392 | 0.431 | **+41%** |
| Ranged AP | 0.227 | 0.205 | 0.226 | 0% |
| Strength | 0.205 | 0.174 | 0.174 | **+18%** |
| Melee AP alone | 0.205 | 0.158 | 0.174 | **+18%** |
| Item "+Attack Power" (melee + ranged) | 0.432 | 0.363 | 0.400 | +8% |
| +1 damage on every weapon | 1.466 | 1.251 | 1.376 | +7% |
| Hit rating (below the cap) | 1.236 | 0 (reference is capped) | — | n/a |
| Main-hand DPS / ranged DPS (per 1 DPS) | 3.01 / 2.02 | — | — | — |

How the MythicSim columns are built:
- **Kings removed.** MythicSim's reference has the standard raid buffs, Blessing of Kings among
  them. That is visible in its own numbers: Strength 0.189 dps = melee AP 0.172 × 1.10 exactly.
  Kings scales Agility, Strength and Intellect, but not ratings or Attack Power. So every rating
  and AP weight normalized to its Agility reads ~10% low next to an unbuffed model. The fourth
  column divides MythicSim's Agility (and its Strength and Intellect) by 1.1.
- **Item "+Attack Power"**: MythicSim's "Attack power" is the melee stat only, while items feed
  both. The item row is AP + RAP (0.172 + 0.223 dps).
- **"Weapon damage"**: MythicSim's 1.36 dps per point only adds up as +1 damage on every weapon
  (main hand ≈ 3.9 melee AP → 0.67, ranged ≈ 0.70). The model's row is +1 damage on the 3.8 main
  hand plus +1 on the 3.0 ranged weapon.

Other published orders, ordinal only:
- **MythicSim** (S1): Agility > Crit > Int ≈ Expertise > Haste ≈ mp5 > RAP > Str > AP.
  Model: Agility > Crit > Int > mp5 > Expertise > Haste > AP item > RAP > Str. mp5 and expertise
  are the moves, both explained below.
- **ConquestCapped** (S8): weapon > hit to 8% > Agility > Int (with Careful Aim) > crit > AP > Str >
  Stamina. They list "crit" as % on items: 1% crit = 10.8 Agility in the model, so it agrees.
- **Icy Veins** (S9): weapon > hit > crit > Agility > AP. That is the BM page; not compared.

**Gaps over 15%, explained:**
1. **Expertise −31%.** The model prices expertise as melee share / (1 − dodge), which is the dodge
   mechanic. MythicSim's 0.62 EP implies an effective melee share of ~0.43. Its own melee-AP weight
   implies ~0.29. No single melee share satisfies both, so MythicSim's expertise carries something
   beyond the dodge it removes. Candidates:
   - (a) The light weave steps in at the boss's side or front, where its 14% parry also counts.
     MythicSim's page: "from the front its 14% parry counts too". Expertise then removes 2% of
     avoidance per 1%.
   - (b) A dodged Raptor or Strider loses its trip's GCD and walking time, not just its damage.
   - (c) Expose Prey and Windfury procs need landed hits.

   I kept the mechanic and did not fit a fudge factor. Expertise is rare on hunter gear.
   Calibration moves it with the melee share. It is flagged as open item O1.
2. **mp5 +41%.** This is a house convention. Every profile values 1 mp5 as 36 mana (about a
   3-minute fight). MythicSim's 2-minute fight gets 24 from it: 36/24 = 1.5, which is the whole
   gap. Intellect's mana part matches MythicSim (+3% overall), so the price of mana itself is right.
   `/us mana` and the measured mana score (`cal.care`) adjust both.
3. **Strength and melee AP +18%.** These follow the melee share. The model's 0.326 of all damage is
   above MythicSim's ~0.27 and below SixtySim's 0.40, which would give +50%. The two engines
   disagree by more than the model's gap. Measured shares settle it per player (§4.2).

Everything else is within 10%. Crit −9% is MythicSim's slightly higher crit return: its Raptor
share and Windfury crits. RAP 0%, haste −3% and Int +3% confirm the ranged side and the mana price.

### 5.2 Level 60 full melee (dual wield, hawks)
Inputs are SixtySim's 16/11/24 sheet (S6):
- AP 1,450, RAP ~1,250 (estimated), crit 28.2%, main hand 44.3, off hand 46.9, ranged 40 + 17.5 ammo.
- hit 9.9%, Lone Wolf, Summon Hawk, Unleashed Fury 5, Resourcefulness 0.

D = 2,321. The split is melee 0.72, shots 0.08, hawks 0.12, traps 0.05.

| Per point (Agility = 1) | Model | MythicSim melee order (5/11/35) |
|---|---|---|
| Expertise rating | 1.339 | 1st |
| Hit rating, below 8% / dual-wield white only past 8% | 1.371 / 0.642 | 2nd (≈ Agility) |
| Agility | 1.000 | ≈ |
| Crit rating | 0.786 | ≈ |
| Haste rating | 0.684 | ≈ |
| Intellect (Resourcefulness 0 / 2) | 1.016 / ~0.79 | below those |
| Item AP (melee + RAP) / Strength (= melee AP) | 0.641 / 0.502 | Str > AP (their AP is melee-only, = our Str) |
| Ranged AP | 0.139 | last |

The order matches, except Intellect with Resourcefulness 0, which is the mana price again.
MythicSim's 5/11/35 takes Resourcefulness, and with 2/2 the model puts Intellect at 0.79, under Agility.

### 5.3 Leveling (no sim exists; plausibility only)
| Case | Split | Agi | crit r. | hit r. | exp r. | AP item | RAP | Str | Int |
|---|---|---|---|---|---|---|---|---|---|
| Level 30, Predator's Edge 5, Strider Kick, Expose Prey 1, pet (AP 300, RAP 450, crit 12) | melee 0.21, shots 0.44, pet 0.33 | 1 | 0.89 | 0.94 | 0.30 | 0.47 | 0.29 | 0.19 | 0.28 |
| Level 20, no Survival talents yet, pet (AP 120, RAP 180) | melee 0.07, shots 0.52, pet 0.39 | 1 | 0.84 | 0.85 | 0.10 | 0.42 | 0.35 | 0.07 | 0.24 |

Early on, ranged and pet dominate and Strength and expertise are near worthless. Melee stats grow as
the kit arrives. Ratings use `ratingPer`, so they are worth more below 60 with `DB.scale` on (the
default), the same as every profile.

---

## 6. Detection (AUTO / ActiveProfile)
In the `ActiveProfile` do-block:
```lua
HUNTER  = { "beastmastery", "beastmastery", "survival" },   -- Marksmanship has no profile yet
```
- The most points decides the tree. All the Forever Survival builds put the most points in Survival:
  0/20/31, 7/10/34, 16/11/24, 16/4/31, 5/11/35, and the leveling rush to Strider Kick.
- Marksmanship-heavy builds (5/31/15, 5/33/13) still land on Beast Mastery, as today.
- No talents still defaults to tree 1.
- `TREES.HUNTER[3]` already lists all 18 Survival talents. The sim's tree sizes 16/16/18 match.
- ORDER: `"survival"` goes right after `"beastmastery"`, so `/us profile` and the class list show
  the Hunter profiles together.

---

## 7. Open questions, uncertainties, confidence
**Top uncertainties**
1. **The melee share of the weave.** It drives Strength, melee AP, expertise and main-hand DPS,
   and the two sims disagree (≈0.27 vs 0.40). How much players actually weave on a moving raid
   boss is unknown until 9 December. Mitigation: the measured-share hook.
2. **Expertise.** Mechanics-based, 31% under MythicSim (§5.1). Possible parry or trip-loss effects
   are unmodelled.
3. **Mana.** The weave is mana-bound in MythicSim. The model's Intellect and mp5 depend on `manaW`
   (default or measured) and on the Resourcefulness multiplier, which is a judgment
   (1.3 − 0.4 a rank).

**Smaller ones**
- Savage Strikes at 2% a rank: client effect via the sim. ConquestCapped only says "lower than Classic".
- Raptor Strike's double Predator's Edge: MythicSim measured it in logs, so it is reported as a bug
  and may be fixed. The model would then overvalue crit by ~3%.
- Hawk scaling is a fit (S7). Trap scaling is 13% (measured by MythicSim; server-side).
- The pet base 0.38 for a leveling Survival hunter is a guess next to BM's 0.4.
- The off-hand white share 0.26 × multiplier is inferred from one breakdown.
- Rank flats ∝ (level/60)^1.5 is a fit to two ranks.
- Kings and other raid buffs are not modelled, as in every profile.

**Confidence**
- Level 60 weave, Agility / crit / Intellect / haste / ranged AP / item AP / weapons: **medium-high**
  (within 10% of the only numeric sim).
- Strength / melee AP / expertise / mp5: **medium-low** (explained but real gaps).
- Full melee: **medium** (ordinal check only).
- Leveling: **low-medium** (no sim; mechanics-based).

---

## 8. Code outside PROFILES

| Needed? | What | Where |
|---|---|---|
| **Required** | AUTO: HUNTER tree 3 → `"survival"` | `ActiveProfile` do-block, ~line 1352 |
| **Required** | ORDER: insert `"survival"` after `"beastmastery"` | ~line 1329 |
| No | New stat key | — (all keys exist. Armor penetration, MythicSim 0.13 EP, has no parser pattern. Add `arp` only if Forever items show it) |
| No | New weapons mode | `"dual"` already scores 16, 17, 18 and runs the layout comparison |
| Cosmetic, recommended | Character tab "Where your damage comes from": `weapons ~= "hunter"` sends Survival to the generic Attack Power stack, which mislabels the split. Add `elseif prof.key == "survival"` drawing Shots / Melee / Pet / Hawks / Traps from `prof.parts(c, true)` | ~line 3320 |
| Cosmetic | Weights() calibration note "Melee share of your own damage": model vs measured, from the third return's `meleeModel` / `meleeMeasured` | `Weights`, ~line 1741 |
| Cosmetic | Cal `SCHOOLS.Physical` += "Strider Kick", "Lacerating Strikes", "Counterattack", "Summon Hawk" (they now show as "Other") | ~line 3632 |
| Optional | `TALENT_CHECKS.HUNTER` += Predator's Edge 30, Expose Prey 10, Savage Strikes 4. The patterns must be checked against the live tooltips | ~line 387 |
| Optional | Cal `WATCH.survival = { {"player","Rapid Fire"}, {"player","Quick Strikes"} }` | ~line 3651 |
| Cosmetic | Describe(): Agility text shows "+N melee AP" only; the 2× ranged AP is in the weight, not the text | Describe, ~line 1826 |
| Harness | `KnowsSpell` is always false in `tests/harness.lua` (`C_Spell.GetSpellInfo` returns nil). A pet test must stub `C_Spell.GetSpellInfo` for "Call Pet" to return a `spellID`, and `IsPlayerSpell` to return true | test-local stub, no harness change needed |

---

## 9. Proposed regression test (`tests/runNN.lua`), described, not written
The setup follows `run38.lua`: `H = dofile("./harness.lua")`, `A = __EC_ALL()`, items via `H.items`,
`H.equipped`, `H.talents`, `A.ResetTalents()` after changing talents.

1. **Setup.**
   - `H.set("HUNTER", "NightElf", 60, 1300, 0, 2099)` and `GetCritChance = function() return 33 end`.
   - Slot 16: an `INVTYPE_2HWEAPON` "Two-Handed Axes" with "(53.8 damage per second)".
   - Slot 18: an `INVTYPE_RANGEDRIGHT` gun with "(49.8 damage per second)".
   - Slot 0: ammo "Adds 17.5 damage per second".
   - Talents: MythicSim's 0/20/31 (Lethal Attacks 5, Improved Stings 3, Efficiency 1, Careful
     Aim 5, Lone Wolf 1, Trueshot Aura 1, Mortal Shots 4, Improved Tracking 5, Deflection 3,
     Savage Strikes 2, Clever Traps 2, Surefooted 3, Predator's Edge 5, Expose Prey 2,
     Survivalist's Discipline 2, Strider Kick 1, Lightning Reflexes 5, Lacerating Strikes 1).
2. **Detection.**
   - `A.ActiveProfile()` returns `"survival"`.
   - With 31/20/0 Beast Mastery talents, it returns `"beastmastery"`.
   - With no talents, it returns `"beastmastery"`.
3. **Real weight path** (the "early return" footgun): `c = A.GetChar(prof)`, then
   `w, D = A.Weights("survival", prof, c)` with `DB.manaCare` 0.03. Assert:
   - `w.ap == 1` and D > 0, every weight finite and ≥ 0.
   - normalized to Agility: crit rating in 0.65–0.88, Intellect 0.55–0.80, RAP 0.18–0.27,
     Strength 0.15–0.25, expertise rating 0.35–0.75, haste rating 0.33–0.55.
   - These bands bracket both the model and MythicSim, so a change outside them is a real change.
4. **Third return.** `prof.weights(c, 0.03)` returns a table with `melee` in 0.25–0.40 and **no
   `model` field** (guards the misleading Enhancement note).
5. **Measured hook.**
   - Set `c.cal = { b = 1, srcShare = { ["Auto Shot"] = 0.5, ["Raptor Strike"] = 0.1 } }`.
   - `prof.parts(c, true).mf` ≈ 1/6 (±0.01), `prof.parts(c, false).mf` ≈ 0.36.
   - The resulting `w.str` is lower than the model's.
6. **Dual wield.**
   - Equip a one-hand sword with 44.3 DPS in 16 and a dagger with 46.9 DPS in 17. Then
     `c.dualWield` is true, and `prof.softHit(c)` returns `extra = 19` with a factor in 0.3–0.6.
   - `A.ItemValue` of a "+10 Hit Rating" ring with `c.hitNow` at 9.9 is > 0.
   - Back on the two-hander, `softHit(c) == nil` and the same ring's hit part is 0.
7. **Layout.**
   - Holding the two-hander, `w.ohdps > 0`.
   - `A.CompareItem` on a one-hand weapon returns a result that is not `"silent"` (the layout
     comparison runs for `"dual"`).
8. **Pet.**
   - With Lone Wolf, `prof.petShare(c) == 0`.
   - Without Lone Wolf, and with `C_Spell.GetSpellInfo` stubbed to return `{ spellID = 883 }` for
     "Call Pet" and `IsPlayerSpell = function() return true end`, `petShare` is in 0.25–0.45.
9. **Leveling.**
   - Level 20, no talents, AP 120, RAP 180: expertise rating / hit rating < 0.2, Strength / Agility
     < 0.15, all finite.
   - A character with no weapons at all (wdps = rdps = 0) gives no NaN or inf.
10. **Describe.** A +10 Strength item's explanation reads "+10 Strength (+10 AP)" (`strMul = 0.5`).
    `Describe` isn't in `__EC_ALL`, so check it through `A.ExplainItem` or the tooltip lines
    from `A.CompareItem`.
11. `#A.Errs() == 0`.

`check_locals.py` should be unchanged by the drop-in. The entry adds no top-level local.
