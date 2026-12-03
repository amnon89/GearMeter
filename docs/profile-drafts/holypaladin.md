# Landed (#225), numbers checked in Lua, 3 Dec 2026

The draft stopped on 27 Nov with numbers from a JS mirror. The profile now lives in `GearMeter.lua`
(`PROFILES.holypaladin`) and `tests/run99-holypaladin.lua` checks the numbers below in the real Lua
harness. The level 60 rows came out identical to the mirror's. Changes from `holypaladin.lua`:

- **Context with no data:** raid at 60, solo below (frost's `ctxFor`), not dungeon below 60. The
  measured context counts only with `/gm contexts on`. `CalHook.Ctx` was not added. This settles
  decision 7.2 the way the brief and the landed profiles do.
- **Light's Vigil** needs the Holy Shock talent as well as its own, because a Holy Shock sets it off.
- **Paladin with no talents** (levels 1-9): tree 3, Retribution, which has no profile yet (decision 7.1).
- The 0.03 manaW cap stays (decision 7.3): the addon-wide convention.

# Holy Paladin profile (`holypaladin`)

## 1. Sources (read 26–27 Nov 2026)

| Source | URL | Used for | Trust |
| --- | --- | --- | --- |
| ForeverDB talents (client 1.60.1.71139) | https://foreverdb.net/class/Paladin/talents | All 51 talent names in tree order, per-rank text, build strings, armory builds (Holy: 31/7/13 28%, 34/5/12 12%) | High |
| ForeverDB spell pages | /spell/635 (HL), /19750 (FoL), /1311606 and /20930 (HS), /1311595 and /1310911 (LV), /5923 (Holy Power), /20210 (Illumination), /1328548 (Oath), /1328550 (Boundless), /426065 (Infusion), /1310899 (Reverence), /20237, /20257, /20101, /20117, /1311074 | Ranks, bases, coefficients, talent values | High |
| ForeverDB Paladin PvE guide | https://foreverdb.net/class/Paladin/pve | Rotation card (no sim), Holy Light "most efficient" | Medium |
| wow-forever.gg class, Holy and changes pages | https://wow-forever.gg/classes/paladin/, /classes/paladin/holy/, /changes/paladin/ | Mana costs (FoL r1–r5, HS r1 160 / r4 325, LV 730/1000/1340), HS r2–r3 values, 3 Nov and 25 Nov hotfixes, 31/5/15 build, order HP > Int > Crit > Spi > mp5 | High (data), medium (advice) |
| Forever Hub Holy guide (20 Nov) | https://forever-hub.com/en/guides/holy-paladin-guide | Builds 31/8/12, 34/5/12, 32/7/12; FoL as main heal; order HP > Int > Spi > mp5 > crit | Medium-high |
| Icy Veins stats (4 Nov), rotation (4 Nov), leveling (16 Nov) | icy-veins.com/wow-forever/holy-paladin-healer-pve-stat-priority, …-rotation-cooldowns-abilities, …/holy-paladin-leveling | Order HP > Int > Spi > mp5 > crit; healing per mana FoL 5.75, HL 4.15, LV 4.44, HS 2.79 | Medium (it still says Holy Power adds crit chance, which is stale) |
| SixtySim Holy guide and stat weights (26 Nov, wowsims 5a8f45e, client 71091) | https://sixtysim.com/guides/paladin/holy/stats/ | Numeric weights for 1, 2 and 3 min fights; Holy Power 225%; HL r8 580 mana; LV r3 1340 mana; Spirit regen 6.25 + Spi/8 | High (numbers), but single target with no overheal |
| SixtySim party build | https://sixtysim.com/build/holy_party/ | Reference sheet: healing 586, crit 27.3%, Int 525, Spirit 228, mana 11,107, mp5 76; mix HL 55%, LV 36%, HS 8% | High |
| MythicSim engine docs and code | github.com/sage3648/mythicsim-forever-engine (`docs/mechanics.md`, `src/classes/paladin/prepare/talents/holy.rs`, `hotfix_113554.rs`) | Holy Power as a crit multiplier (150 → 225%); Oath 6.67/1.92/3.83 per level; LV 704 + 0.143 × HP per target, Healing Light and Illumination not applied to LV; logged overheal (HL 10%, group heals 24.6%); measured Shaman regen 6.25 + Spi/8 (the reference keeps 7.5 + Spi/10 for others) | High |
| Wowhead, ConquestCapped, fextralife (search snippets only) | wowhead.com/forever/guide/classes/paladin/holy/stat-priority-pve-healer and others | Order HP > Int > Crit > Spirit (Wowhead, CC); HP > Int > Spi = mp5 > Crit (fextralife) | Low-medium (pages not read in full) |

## 2. Key mechanics (Forever)

- **Holy Light:** coefficient 0.714 at every rank. Top trainer rank at 60 is r8 (level 54): 1151–1283 heal, 580 mana. Rank 9 is a book.
- **Flash of Light:** coefficient 0.429. Rank 6 (level 58): 286–320 heal, 140 mana.
- **Holy Shock:** talent, coefficient 0.429, 10 s cooldown. Ranks at levels 30, 40, 48, 56, healing 114, 156, 230, 320 for 160, 225, 275, 325 mana. The r3 cost of 275 is an estimate.
- **Light's Vigil:** party heal. At 60: 704 + 0.143 × healing power on each of 5 targets, 1340 mana, 1.5 s cast. It is set off by a Holy Shock. Healing Light and Illumination do not apply; Holy Power does. The r2 heal of 514 is an interpolation (guess).
- **Holy Power:** crit healing ×(1 + 0.1 a rank), so 5/5 makes crits heal 225%. SixtySim and MythicSim both read it this way. The alternative 175% reading is open.
- **Illumination:** each rank gives a 20% chance that a crit Holy Light, Flash of Light or Holy Shock returns 50% of its base cost.
- **Infusion of Light:** Flash of Light and Holy Shock crits take 0.5 s a rank off the next Holy Light.
- **Boundless Light:** +15% a rank Holy Shock crit on targets that are not your Oath target.
- **Oath of Light:** flat bonus of 6.67 / 1.92 / 3.83 × level to Holy Light / Flash of Light / Holy Shock on one target. Healing Light and crits multiply it. The 25 Nov hotfix raised its duration to 60 min.
- **Other healing talents:** Reverence 15/30%; Healing Light 4% a rank; Divine Intellect +2% Intellect a rank; Benediction −2% a rank on instants; Conviction +2% crit a rank (read live from the sheet).
- **Seal, Judgement and blessings:** Sanctified Judgement refunds 60% of the judged seal's cost; Blessing of Wisdom gives 40 mp5. These are flat and don't change weights.
- **Racials:** Human +10% Spirit (`Weights()` already applies it). Undead Cannibalize gives 7% mana every 2 s for 10 s, priced on Intellect per context. Touch of the Grave and Dwarf racials don't affect healing.
- **Intellect to crit:** the addon's `CRIT_PER.PALADIN.int` is 54; SixtySim uses 59.9. The shared table is left unchanged.

## 3. Reference character and results

Level 60, 31/5/15 build, healing power 650, crit 20%, non-Human. Mana pool and regen are fallback guesses: about 9,100 mana, regen 21/s while casting and 36/s otherwise. Weights are in healing power per point; multiply by 1000/D ≈ 0.49 for score.

| Encounter, mana care | D | mp5 | Intellect | Spirit | Crit rating | Haste rating | Stamina |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Raid 180 s, high (0.03) | 2048 | 1.22 | 0.88 | 0.31 | 1.11 | 0.51 | 0.30 |
| Raid, medium (0.015) | 2048 | 0.61 | 0.59 | 0.18 | 1.09 | 0.77 | 0.30 |
| Raid, low (0.005) | 2048 | 0.20 | 0.40 | 0.09 | 1.08 | 0.94 | 0.30 |
| Dungeon 40 s + 20 s × 3, high | 2093 | 1.08 | 0.87 | 0.40 | 1.09 | 0.52 | 0.30 |
| Party, high | 2093 | 0.71 | 0.86 | 0.30 | 1.06 | 0.52 | 0.30 |
| Solo, high | 1870 | 0.48 | 0.86 | 0.25 | 1.00 | 0.47 | 0.30 |
| Level 30, solo, high (healing 150, crit 8%, build below) | 435 | 0.43 | 0.56 | 0.23 | 0.32 | 0.26 | 0.30 |
| Level 30, dungeon, high (same) | 438 | 1.00 | 0.57 | 0.37 | 0.34 | 0.26 | 0.30 |
| Level 10, no talents, solo (healing 0, crit 5%) | 116 | 0.41 | 0.60 | 0.19 | 0.58 | 0.76 | 0.30 |

The level 30 and 10 rows were rerun in Lua with the solo default (the mirror's used dungeon and a
different level 30 build). Level 30 build: Spiritual Focus 5, Healing Light 3, Illumination 5, Divine
Favor 1, Holy Conduit 3, Holy Shock 1, Reverence 2, Divine Intellect 1. Below 60 a rating point buys
more %, so crit and haste rating per point are high at level 10.

In the raid case at high mana care, +1% crit is worth 15.5 healing power: 12.2 direct, 2.0 from Illumination, 1.4 from Infusion of Light.

**Talent effects** (raid, high mana care):
- Holy Power 0/5: crit rating falls from 1.11 to 0.64.
- Illumination 0/5: crit rating 0.97, mp5 1.09.
- Reverence 0/2: Spirit falls from 0.31 to 0.09.
- Divine Intellect 0/5: Intellect falls from 0.88 to 0.80.

**Checks:**
- Raid invariant: a measured 180 s raid fight with no cost talents gives mp5 = 36 × manaW exactly.
- Measured dungeon of 55 s fights with 35 s gaps: 2.25 pulls, the horizon is 167.5 s and mp5 is 1.13.
- A 90 s gap counts as one pull per bar: mp5 0.27.

## 4. Comparison with SixtySim

The model was set to SixtySim's setup: Holy Light only, healing 1074 (backed out of SixtySim's HPS), crit 21%, raid. A fully mana-bound fight was approximated by manaW = 0.07.

| Stat | Model 1 min (manaW 0.005) | SixtySim 1 min | Model 2 min | SixtySim 2 min | Model 3 min | SixtySim 3 min |
| --- | --- | --- | --- | --- | --- | --- |
| Crit rating | 1.25 | 1.73 | 1.56 | 2.08 | 1.60 | 1.70 |
| Intellect | 0.45 | 0.69 | 1.74 | 2.34 | 1.75 | 1.87 |
| mp5 | 0.07 | 0.12 | 1.88 | 2.23 | 2.82 | 2.51 |
| Spirit | 0.06 | 0.02 | 0.44 | 0.51 | 0.64 | 0.58 |
| Haste rating | 1.45 | 2.07 | 0.79 | 0.75 | 0.79 | 0.75 |

**Within 15% at 3 min:** crit −6%, Intellect −6%, mp5 +12%, Spirit +10%, haste +5%.

**Larger gaps, and why:**
- **Crit at 1 and 2 min (−28%, −25%).** The model removes overheal from crit (counts 45–70% of a crit's extra); SixtySim heals itself with no overheal.
- **Haste at 1 min (−30%).** The model's haste efficiency is capped at 0.5 for reactive overhealing.
- **Intellect at 1 and 2 min (−35%, −26%).** The model has no "bar runs dry exactly at the end" effect, and inherits crit's overheal cut.

**The addon's mana scale vs SixtySim.** The addon's "high" setting is manaW 0.03; SixtySim's implied value is 0.07–0.09 healing power per mana when a fight is fully mana-bound. At the addon's settings, the mana stats come out about 2× below SixtySim. That is the addon-wide convention, inherited from the existing profiles.

**Published stat orders**, all ranking gear rather than per point:
- Icy Veins, Forever Hub: HP > Int > Spi > mp5 > crit.
- wow-forever.gg, Wowhead, ConquestCapped: HP > Int > Crit > Spi.

The model agrees that Spirit is the weakest mana stat (Reverence only keeps 30%), as SixtySim also says. Its per-point order (raid, high) is mp5 > crit rating > HP > Int > haste > Spirit.

## 5. Encounter defaults (all guesses, for Cal.ENC)

| Context | fight (s) | gap (s) | pulls per bar | out5 | duty | Mix HL / FoL / HS / LV |
| --- | --- | --- | --- | --- | --- | --- |
| raid | 180 | 0 | 1 | 0.05 | 0.85 | 45 / 38 / 7 / 10 |
| dungeon | 40 | 20 | 3 | 0.15 | 0.70 | 38 / 37 / 8 / 17 |
| party | 25 | 15 | 3 | 0.25 | 0.55 | 38 / 37 / 8 / 17 |
| solo | 25 | 25 | 2 | 0.40 | 0.40 | 45 / 45 / 10 / 0 |

With no data, the default is raid at 60 and solo below 60 (as landed; the draft had dungeon below 60, on the grounds that a Holy-specced leveler heals dungeons). `/gm contexts on` with `/gm gear dungeon` gives the dungeon row.

## 6. Main assumptions (K)

- **Oath target's share of each spell's healing:** HL 0.70, FoL 0.50, HS 0.10.
- **Useful share of a crit's extra (critEff):** HL 0.55, FoL 0.70, HS 0.65, LV 0.45. Based on MythicSim's logged overheal, scaled up for crits.
- **Haste efficiency:** `K.haste` 0.5, calibrated to SixtySim at 2–3 min.
- **Spirit regen:** 0.125 mana/s per Spirit.
- **Infusion of Light waste:** 25%, replaced by measured uptime once data exists.
- **Undead Cannibalize uses per bar:** solo 0.5, party 0.3, dungeon 0.2, raid 0.
- **Mana pool and regen fallbacks:** used when `UnitPowerMax` or `GetManaRegen` is absent or secret.

## 7. Decisions (settled at landing, see the top)

1. **0-point default for Paladin:** Retribution (tree 3, recommended) or the current tree-2 default, which is Protection.
2. **Context with no data below 60:** dungeon (this draft) or the brief's solo. Also align this with the Holy Priest draft, which uses dungeon at every level.
3. **The 0.03 cap on manaW:** keep it, or allow a higher "very high" setting for fully mana-bound raid healers. SixtySim implies about 0.07.

## 8. Top uncertainties

1. **Holy Power:** 225% (used) vs 175%. Check: compare a crit heal with a normal one in game.
2. **Spell mix:** guides say Flash of Light is the main heal; sims cast Holy Light. The measured heal mix fixes it once data exists.
3. **Paladin Spirit regen** (0.125 vs Classic's 0.1), and **Intellect per 1% crit** (54 vs 59.9). Check: `GetManaRegen()` and the character sheet.

## 9. Acceptance criteria (tests/run99-holypaladin.lua)

1. **Detection.** 31/5/15, 34/5/12, 32/7/12 and 33/18/0 pick `holypaladin`; most points in Protection or
   Retribution, or no points, pick no profile (those land in #228, #229). A level 20 all-Holy paladin
   picks `holypaladin`. `/gm profile holypaladin` works and the class list shows it.
2. **Reference character** (§3, level 60, 31/5/15, healing 650, crit 20%, no mana data, Dwarf):
   raid, horizon 180 s, D = 2048 (1%), and every §3 raid row within 5% for mp5, Intellect, Spirit,
   crit rating and haste rating at manaW 0.03 / 0.015 / 0.005. Hit, spell damage, Strength and
   Agility 0; Stamina 0.30. +1% crit = 12.2 direct + 2.0 Illumination (5%) + 1.4 Infusion (10%).
   Per-point order at raid/high: mp5 > crit rating > healing power > Intellect > haste > Spirit.
   Through `Weights()`, D = 1000 and healing power scores 1000/2048.
3. **SixtySim** (§4 setup, measured Holy Light only, healing 1074, crit 21%): at 3 min (manaW 0.07)
   crit rating, Intellect, mp5, Spirit and haste rating each within 15% of SixtySim's 1.70, 1.87,
   2.51, 0.58, 0.75, in SixtySim's order (mp5 > Int > crit > healing power > haste > Spirit). At
   1 min (0.005): haste > crit > healing power > Int > mp5, mp5 < 0.15, Spirit < 0.1. At 2 min
   (0.07): mp5, Int and crit above healing power, haste below it, Spirit below haste. The 1 and 2
   min gaps of §4 stay (overheal on crit, no "bar runs dry at the end").
4. **Level 30 solo** (build above, healing 150, crit 8%): every weight positive and finite, order
   healing power > Int > mp5 > crit rating > haste > Spirit, D = 435 (2%).
5. **Mana over one bar.** A measured 180 s raid fight with no cost talents gives mp5 = 36 x manaW
   exactly; with Illumination and Benediction, 36 x manaW / cost. Dungeon 55 s / 35 s: horizon
   167.5 s; 90 s gaps: 55 s.
6. **Encounters.** No data: raid at 60, solo below. Dungeon horizon 160 s, mp5 1.08, Spirit 0.40.
   Solo: shorter horizon and lower D (no Light's Vigil). Party row works (inert until a party
   context records fights). Contexts off: solo-filed data leaves a level 60 on raid. Unknown
   context -> solo.
7. **Talents** (§3): no Holy Power, crit rating 0.64; no Illumination, crit 0.97 and mp5 1.09; no
   Reverence, Spirit 0.09; no Divine Intellect, Intellect 0.80. No Holy Shock: no Holy Shock or
   Light's Vigil share. A measured heal mix replaces the default once 30% of the healing is in the
   four spells; Infusion of Light always up prices its crit part at 0; Undead Cannibalize raises
   Intellect solo.
8. **Class tables.** Plate is wearable from 40 (a note before), maces score, daggers don't. +22
   healing beats +30 Shadow damage, which scores 0.
9. **Robustness.** Every weight finite and >= 0 at levels 1, 10, 30, 45, 60, every context and
   manaW 0 / 0.005 / 0.03; secret mana bar and regen fall back to the level guess; Talents, Math and
   Character tabs open at 60 and 1 without errors, the Character tab shows the paladin heal note.
