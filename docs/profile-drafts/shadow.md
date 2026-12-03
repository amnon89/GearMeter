# Shadow Priest profile: research and design (draft)

> Landed in #224 (`PROFILES.shadow`). Differences from this draft: mana is priced over how long one mana bar lasts in the encounter (frost pattern: an `enc` table, raid at 60 / solo below, measured fight/gap blended with `Mix`) instead of a fixed 3-minute window; the run-dry check is per fight (raid 180 s gives the draft's numbers unchanged); hit uses the encounter's miss chance; a priest with no talents picks Shadow; TREES.PRIEST came from #245. TALENT_CHECKS rows and the GetChar sheet fields (items 4 and 6) are not done. See `QUEUE.md`.

Profile key `shadow`, class `PRIEST`, tree 3. The code is in `docs/profile-drafts/shadow.lua`.
I researched this on 26 Nov 2026, against Forever client build 1.60.1.71139 and the hotfixes up to 25 Nov.

## 1. Sources

I read every page below in full (webfetch or the raw HTML), not just the search snippets.
"Read" means 26 Nov 2026. Trust is my own rating, and the reasons are in §1.1.

| Source | URL | Page date | What it gave | Trust |
|---|---|---|---|---|
| ForeverDB, talent calculator | https://foreverdb.net/class/Priest/talents | data from client 1.60.1.71139, extracted 26 Nov 2026 | All 52 talent names, ranks, tiers and Forever values; tree order Discipline / Holy / Shadow Magic; armory build splits (13/3/35 12%, 13/0/38 11%, 14/3/34 11%, 15/3/33 8%) | High (client data) |
| ForeverDB, builds | https://foreverdb.net/class/Priest/builds | checked on 1.60.1.71091 | Leveling, dungeon and PvP builds at 20/30/40/50/60. The level-60 dungeon build is 9/0/42 (no Meditation) | High for talent text, medium for build choices |
| ForeverDB, PvE guide | https://foreverdb.net/class/Priest/pve | updated 26 Nov 2026 (71139) | Simulator notes: 60 = MF 48% / MB 20% / SW:P 16%; SW:P up only 53%; wand 4%; "drop Mind Blast" | High for data, low for the sim conclusions |
| ForeverDB, Shadow sim | https://foreverdb.net/sim/priest/shadow | 26 Nov 2026 | 277.3 DPS; weights (SP = 1): crit rating 0.21, hit rating 1.39, Int 3.85, Spirit 0.42, haste rating 0.43; build "Shadow Dungeon DPS for Level 60"; pre-raid gear list | See §6 |
| ForeverDB, sim method | https://foreverdb.net/sim | 26 Nov 2026 | 180 s fight vs a level-63 boss, raid buffs, "Crits deal 150% (spells)", spell miss table with a 1% floor | Medium |
| ForeverDB, priest stats | https://foreverdb.net/stats/priest | client 71139 | Base mana by level (1376 at 60), Int per 1% spell crit by level (59.5 at 60, 26.9 at 30), 10 hit / 14 crit / 10 haste rating per 1%. Spirit regen "isn't in the client" | High |
| ForeverDB, spell pages | https://foreverdb.net/spell/18807, /10894, /10947, /19280, /1309636, /10797 | client 71139 | Base damage of every rank of MF, SW:P, MB, DP, SW:D and Starshards, Forever vs Classic; DP cooldown 24 s | High |
| Icy Veins Forever DB | https://db.icy-veins.com/wow-forever/spells/10894 (and 10947, 18807, 19280, 1309595, 1309633, 1309635, 1309636, 15473, 14521, 1326159, 10797, 19312, 15407) | client 1.60.1.70532+ | Mana costs, cast times, cooldowns, per-tick coefficients, and the **"Periodic Can Crit"** flag on SW:P, MF, DP and Starshards; Shadowform's 4 effects; Meditation rank-1 text 17% | High (client data) |
| Icy Veins, Shadow guide | https://www.icy-veins.com/wow-forever/shadow-priest-ranged-dps-pve-guide | updated 18 Nov 2026 | Forever changes, racials, "only Spell Damage or Shadow Damage matter" | High |
| Icy Veins, stats page | https://www.icy-veins.com/wow-forever/shadow-priest-ranged-dps-pve-stat-priority | 4 Nov 2026 | Priority Hit (17%) > SP > Crit > Pierce > Spirit; coefficients; miss table with **no 1% floor** (17% at +3, 6% at +2, 4% same level); haste does not touch DoTs or channels; 1 pierce = 0.185% | High for mechanics; the Int crit figure (54) is wrong, the client says 59.5 |
| Icy Veins, talents | https://www.icy-veins.com/wow-forever/shadow-priest-ranged-dps-pve-spec-builds-talents | 4 Nov 2026 | The two core picks are Shadowform and Meditation; the flex talents | High |
| Icy Veins, rotation | https://www.icy-veins.com/wow-forever/shadow-priest-ranged-dps-pve-rotation-cooldowns-abilities | changelog 17 Nov 2026 | Priority SW:P > DP > MB > SW:D > VE > MF; never clip MF; "at max level Mana is not a problem" (with Meditation) | High |
| SixtySim (wowsims/forever) | https://sixtysim.com/guides/priest/shadow/stats, …/talents, …/rotation, …/gear, …/shadow | 26 Nov 2026, engine 5a8f45e, client 71091 + hotfixes to 25 Nov | Weights for 6 fights; build 14/0/37 (no Meditation); casts/min and damage shares; **mana: 4,928 spent and 2,933 gained per minute**; ticks crit; no 1% hit floor; pierce details | High (open-source sim, publishes its method and numbers) |
| MythicSim | https://mythicsim.com/wow-forever/stat-priority/shadow-priest, https://mythicsim.com/wow-forever/priest | engine a667dce, client 70707, pinned 26 Nov 2026 | 17/0/34, ~2 min: hit rating 1.19, crit rating 0.91, haste rating 0.65, Int 0.26, Spirit/mp5 0; cap 16% (1% floor) | Medium-high (client 70707 predates some fixes) |
| DistillNote | https://distillnote.com/classes/priest/shadow/stats | sim run 22 Nov 2026 | L60, 2 min, in DPS units: crit 6.76/1%, hit 5.62/1%, haste −1.07/1%, SP 0.482, Int 0.128; Spirit/mp5 0 | Medium (engine undisclosed) |
| Wowhead Forever | https://www.wowhead.com/forever/guide/classes/priest/shadow/stat-priority-pve-dps | updated 25 Nov 2026 | Order Hit (17%) > Crit > SP > Int > Spirit; regen formula Spirit/4 + 12.5 per 2 s | Medium (order only; its Int-per-crit figure, 59.2, is Classic's) |
| systematic.gg forum post | https://systematic.gg/forums/priest/t/level-60-priest-gearing-in-wow-forever-… | search snippet only | Hit 11.1/1%, crit 11.0/1%, haste 4.95/1%, pierce 2.06, Int 0.22 | Low (unknown sim; I didn't open the page) |
| Blizzard hotfixes | https://news.blizzard.com/en-us/article/24315281/wow-2026-11-10 (the running Nov 2026 list) | 9–25 Nov 2026 | Priest: VE heals 10% (caster +100%) from 16 Nov; Dark Inspiration no longer stacks across priests (16 Nov) and now grants the right % from Mind Flay (23 Nov); Twilight Focus works in Shadowform (11 Nov); Fear Ward no longer breaks Shadowform (9 Nov). No coefficient, cost or damage changes | High |
| LFCarry | https://lfcarry.com/guides/wow-forever-priest | updated 21 Nov 2026 | 15 Oct notes: DP cooldown 24 s, VE cooldown 30 s; Mental Strength capped at 10% | Medium |
| Forever Hub | https://forever-hub.com/en/guides/klasse-priest | 20 Nov 2026 | Tree sizes (18/17/17). No weights | Low relevance |

### 1.1 Where the sources disagree, and whose numbers I used

| Question | Says A | Says B | I used | Why |
|---|---|---|---|---|
| Do SW:P, MF and DP ticks crit? | Client flag "Periodic Can Crit" on all three; SixtySim: "Dot and channel ticks can crit" | ForeverDB's crit weight (0.21) only fits if just MB and SW:D crit | **They crit** | The client flag is primary data, and wowsims models it explicitly |
| Spell hit floor vs a +3 boss | Icy Veins, SixtySim: none, cap 17% | MythicSim, ForeverDB: 1% always misses, cap 16% | **17%** (the addon's `SpellCaps`, already) | Two sources each way; the addon already uses 17. The difference is 1% of hit at the cap |
| Int per 1% spell crit | Client (ForeverDB stats): 59.5 | Icy Veins: 54; Wowhead: 59.2 | **59.5** (also `CRIT_PER.PRIEST`) | Client table |
| Twin Disciplines on Mind Flay | Icy Veins DB lists TD under MF's "Modified By"; SixtySim says it applies to MF ticks | ForeverDB's talent text: SW:P, DP, SW:D | **Not on MF** | It's a near-uniform multiplier, so it barely moves the ratios (§7, low impact) |
| Is Shadow short of mana at 60? | Icy Veins, SixtySim, MythicSim, DistillNote: no (Int ≈ 0.26 SP) | ForeverDB: badly (Int 3.85, SW:P up 53%) | **The model works it out** from your own pool and regen (§4.3) | They disagree because the builds differ (Meditation or not), fights run 1–3 min, and consumables differ. No fixed number is right for everyone |
| SW:D cooldown | Client: 18 s | Icy Veins rotation page: "24-second" | **18 s** | Client data; SixtySim's 3.2 casts/min fits 18 s |

## 2. Mechanics summary (Forever)

**Talents** (exact names and Forever values, from the client):

| Tree | Talent | Value at max rank | Used in the model as |
|---|---|---|---|
| Shadow | Shadow Focus (5) | +5% hit with Shadow spells | `talentHit` = rank |
| | Improved Mind Blast (5) | −2.5 s MB cooldown (8 → 5.5) | MB rate |
| | Improved Shadow Word: Pain (2) | +6 s (18 → 24, one tick per rank) | SW:P duration |
| | Mind Flay (1) | teaches MF | filler |
| | Improved Mind Flay (2) | each tick +20% over the last (1, 1.2, 1.44: +21% per channel) | MF multiplier |
| | Dark Inspiration (5) | MB or a full MF: +15% Spirit for 10 s, for you and your party | Spirit multiplier (uptime 95%; SixtySim measures 99%) |
| | Shadow Weaving (3) | 100% chance: +2% Shadow damage from you, stacks to 5 | ~+9.5% |
| | Darkness (5) | +10% Shadow damage | multiplier |
| | Devouring Contagion (2) | DP −50% mana; spreads on death | DP cost |
| | Early Demise (2) | SW:D +30% crit at ≤20% health | ignored (≈0.5%, SixtySim) |
| | Spirit Tap (5) | +100% Spirit and 50% regen while casting for 15 s after a kill | leveling regen (uptime 35% below 60, 5% at 60) |
| | Shadowform (1) | +10% Shadow damage, Shadow spells cost −50%, crit bonus +100% (crits deal 200%), −15% physical damage taken | everything |
| | Vampiric Embrace, Silence, Shadow Reach, Blackout, Improved Psychic Scream | utility | no damage |
| Discipline | Twin Disciplines (5) | instants +5% | SW:P, DP, SW:D |
| | Mental Strength (5) | +10% Intellect (was 15% in beta) | `intMul` |
| | Meditation (3) | 17 / 33 / 50% of regen while casting | regen |
| | Mental Agility (3) | instants −10% mana | cost |
| | Wand Specialization (2) | +25% wand damage | wand |
| | Inner Focus | one free spell / 3 min | ignored (≈0.2%) |
| Holy | Spiritual Guidance (5) | spell damage + 8% of Spirit | `spi` += 0.016/rank |
| | Twilight Focus (3) | pushback protection | utility |

**Standard builds at 60:** 13/0/38 (TD5, MS5, Med3) is the most played on the armory. 15/3/33 adds Inner Focus, one point elsewhere, and Twilight Focus 3; Icy Veins' cookie-cutter is the same shape. ForeverDB's "dungeon" 9/0/42 skips Meditation, and so does SixtySim's tuned 14/0/37.

**Spells at 60** (client):

| Spell | Base | Coefficient | Cost (Shadowform) | Cast / CD |
|---|---|---|---|---|
| Mind Flay r6 | 390 / 3 s | 0.167 per tick, 0.5 per cast | 205 (102.5) | 3 s channel |
| Mind Blast r9 | 472–498 (485) | 0.429 | 350 (175) | 1.5 s, 8 s CD |
| SW:Pain r8 | 762 / 18 s (127 per 3 s) | 0.2 per tick, 1.2 per 18 s | 470 (235) | instant |
| Devouring Plague r6 | 848 / 24 s (106 per 3 s) | 0.1 per tick, 0.8 | 985 (246 with DC 2/2) | instant, 24 s CD |
| SW:Death r4 | 434–462 (448) | 0.43 | 340 (170) | instant, 18 s CD, 30% health backlash if it doesn't kill |
| Starshards r7 (Night Elf, Arcane) | 1800 / 6 s | 0.167 per tick, 1.0 | 350? (no Shadowform discount) | 6 s channel, 30 s CD |

Forever lowered every Shadow base damage against Classic and raised the coefficients (MF 0.15 → 0.167 per tick, SW:P 0.167 → 0.2). As a result, spell power matters more and the fixed base matters less.

**Rotation** (Icy Veins and SixtySim agree): keep SW:P up, DP on cooldown, MB on cooldown, SW:D on cooldown, Mind Flay channelled to the end in every gap. SixtySim's log targets at 60 (1 min): MF 13/min, MB 7.9, SW:P 3.2, DP 2.0, SW:D 3.2.

**Damage breakdown at 60:**

| Ability | Model (§5 reference) | SixtySim (1 min) | ForeverDB (180 s, mana-starved) |
|---|---|---|---|
| Mind Flay | 38.2% | 40.8% | 47.9% |
| Mind Blast | 22.1% | 20.9% | 19.8% |
| SW:Pain | 19.1% | 19.1% | 16.2% |
| Devouring Plague | 11.7% | 10.2% | 10.6% |
| SW:Death | 8.9% | 9.0% | 0 (not cast) |
| Wand | 0 | 0 | 5.6% |

The model's breakdown matches wowsims to within 2 points on every ability. That is the evidence that its time budget, base damage and coefficient sums (B and C) are right.

**Hit.** Shadow Focus 5/5 gives 5%, so 12% from gear caps you against bosses. Against your own level the miss chance is 4% (the addon's leveling cap), so Shadow Focus 4/5 already caps you there. Dungeon mobs (+2) need 6%, which the addon doesn't model for any spec.

**Crit.** In Shadowform, crits deal 200% on every Shadow spell, ticks included. Before 40, crits deal 150%.

**Haste.** It shortens MB's cast and the GCD only; DoT and MF tick intervals don't change (Icy Veins, SixtySim).

**Mana.** Shadowform halves the cost of everything. Meditation lets 50% of Spirit regen work while you cast. Spirit regen is (Spirit/4 + 12.5) per 2 s outside the 5-second rule (Wowhead and Icy Veins). It is server-side and unverified: ForeverDB says the client doesn't contain it.

**Racials.** I modelled three:
- **Night Elf:** Starshards (Arcane), about 13% of damage.
- **Gnome:** +5% Intellect.
- **Undead:** Dark Sacrifice, 1600 mana plus your Spirit per fight.

The addon already handles Human (+10% Spirit) and Dwarf (+1% hit). These are not modelled: Troll Berserking, Shadowguard (3 charges, procs when you're hit), and Touch of Weakness.

## 3. Code study notes (what the profile plugs into)

- **`GetChar` gives:**
  - `c.sp`: `GetSpellBonusDamage(spSchool)`. Shadow = 6, the same as Affliction.
  - `c.crit`: `GetSpellCritChance(6)`.
  - `c.hitNow`: Dwarf + `talentHit(c)` + item hit.
  - `c.rdps`: the wand's DPS from slot 18.
  - `c.gearDelta`: includes `int` for set comparisons.
  - `c.cal`: measured data, including `manaScore`, `b`, `buffs`, `schools`.
  - `c.t`: talent rank × the verified-change factor.
  - It has **no** max mana, regen or Spirit. The profile reads those itself (`Live`, guarded like the `num()` pattern) and lists a GetChar addition as optional item 6.
- **Parser keys this profile prices:** `sp`, `sp_Shadow`, `sp_Arcane`, `int`, `spi`, `mp5`, `critr`/`critp`, `hitr`/`hitp`, `haster`, `pierce`, `sta`, `armor`, and the wand through `wdps` in slot 18 (→ `w.wanddps`). The parser also emits `sp_Holy`; it is left unweighted on purpose, because Shadow casts no Holy spell. No new parser key is needed.
- **`manaW`** comes from `Weights`: `DB.manaCare` (default 0.03, "high"), or the measured `cal.care = 0.005 + 0.025 × manaScore`. Every caster prices Int as `15 × manaW` and mp5 as `36 × manaW`, meaning one mp5 is 36 mana, a 180-second horizon. The profile keeps that convention (T = 180).
- **`Weights` after `prof.weights`:**
  - Blends the `sp_<School>` shares with measured school shares. This is safe for priests today, because no priest spell is in `SCHOOLS`, so `cal.schools` stays nil.
  - Applies Human ×1.1 to Spirit and the Gnome Int add.
  - Applies overrides.
- **`ItemValue`** caps hit at `Caps()` → `SpellCaps` (17 at 60, 4 below), using `c.hitNow`.
- **Detection:**
  - `TreePoints` needs a `TREES.PRIEST` entry. Without one, every priest gets {0,0,0}.
  - `AUTO` has no PRIEST row.
  - The 0-points fallback picks tree 2.

## 4. The model and the derivation of each weight

All weights are in spell power units (`sp = 1`). The rotation is built per second of fight. Each ability `i` gets:
- a rate (casts per second),
- time used,
- base damage `B_i`,
- coefficient `C_i`, with multipliers applied: Shadowform, Darkness, Weaving, Twin Disciplines, Improved Mind Flay,
- mana per second.

MF fills whatever time the others leave. Without Mind Flay (below 20, or untalented), the wand fills it.

### 4.1 The damage base D

`Dsp = SP + ΣB / ΣC` is your spell damage expressed in spell power. It is the exact form of `casterBase(c, perLevel)`: here `ΣB/ΣC` is ≈ 862 at 60, about 14.4 per level, against the 7 the Elemental and Fire profiles use. That's because Shadow damage is mostly DoTs and channels with low coefficients per second.

`D = Dsp + (wand damage) / (damage per spell power)`, so the wand dilutes the percentage gains (as Feral's bleeds do). Score per 1% = D/100.

**Sanity check:** ForeverDB's sim gives 277.3 DPS and 0.206 DPS per SP, so D = 1345. The model on ForeverDB's setup (§5, column M3) gives D = 1357, within 1%. Wowsims' and MythicSim's implied D (≈1550 and ≈1630) are higher because their reference characters carry more spell power (consumables).

### 4.2 Each stat

- **sp = 1. sp_Shadow** = the Shadow share of ΣC (1.0; 0.915 for a Night Elf with Starshards). **sp_Arcane** = Starshards' share. Holy, Fire, Frost and Nature are 0.
- **Crit** (`critp`, per 1%) = `Dsp/100 × CritMul(bonus, crit)`, where bonus is 1.0 in Shadowform and 0.5 before it, and Starshards uses 0.5. Every Shadow spell crits, ticks included. `critr = critp / ratingPer(14)`.
- **Hit** (`hitp`) = `Dsp/100 × SpellHitMul(c) × (direct share + DoT share × k)`.
  - A missed MB, MF or SW:D loses the whole cast.
  - A missed SW:P or DP costs a recast: a GCD plus 1.5 s of uptime, about 0.4 of the DoT's damage.
  - When you're short of mana, a miss also wastes the mana, so k rises from 0.4 to 1 with the shortage f.
  - Result at the reference: factor 0.82 when not short. `hitr = hitp / ratingPer(10)`. Only counted up to the cap, by `ItemValue`.
- **Haste** (`haster`): 1% haste frees 1% of the time spent on hasteable casts (the MB cast plus the GCDs of SW:P, DP and SW:D: 39% of the time at 60). That time is filled with Mind Flay at its own damage rate, and halved at full mana shortage (time is not the limit then). That gives 3.6 SP per 1% at the reference.
- **Intellect** = `intMul × (15 × manaV + critPct / ratingPer(59.5, L))`.
  - `intMul` = Mental Strength (+2% per rank) × Gnome 1.05.
  - The crit part alone is 0.22 SP at the reference, which matches the 0.26 the three mana-comfortable sims measure.
- **Spirit** = `manaV × T/8 × DarkInspiration × perSpirit + Spiritual Guidance + 0.05`.
  - `perSpirit` = the share of Spirit regen that works in combat: Meditation (and Spirit Tap) while casting, plus 40% of the wand time outside the 5-second rule.
  - Undead get +1 mana per Spirit from Dark Sacrifice.
  - The 0.05 is the out-of-combat regen every caster profile adds.
- **mp5** = `manaV × T/5` = 36 × manaV.
- **Pierce** = `Dsp/100 × 0.185 × (1 − 0.9 × SW:P share)`.
  - 0.185% per point, from Icy Veins and the addon's other casters.
  - SW:P ticks meet only a tenth of the boss's resistance (SixtySim), so its share gets almost nothing.
- **Wand** (`wanddps`) = wand time ÷ damage per spell power. Wand time = no-Mind-Flay filler + mana shortfall (capped at 30%) + 8% for finishing mobs below 60.
- **Stamina** 0.1, **armor** half of `ARMOR_W`, as the other casters.

### 4.3 Mana: why ForeverDB says Int = 3.85, and how the model handles it

**The mechanism.** Over T = 180 s the rotation needs `demand = Σ mana per second × T`. At 60 that is 71.5 mana per second, 12,900 per fight. SixtySim's log shows 82 per second spent (4,928 a minute), which agrees.

Supply is:

```
S = max mana + T × (regen while casting [+ Spirit Tap]) + consumables (1500 at 60) + Dark Sacrifice
```

When S < demand you can't keep the rotation going. You wand, or let DoTs drop, and every extra mana point buys spell damage back. Its value is then `mFull = (Dsp − wand displaced) / S` per point of mana. That is roughly D/S: about 0.13 SP per mana at 60, 50 times the 0.003–0.005 a "low" setting gives.

ForeverDB's dungeon build (9/0/42) has **no Meditation**, so in combat only mp5 and Blessing of Wisdom refill you. On that build the model gives S ≈ 9,100 against a demand of 12,900. It is 30% short, so f = 1 and Int = 2.36. ForeverDB measured 3.85. Its sim also shows the symptoms of the same shortage: SW:P up 53%, wand 5.6% of damage, and "drop Mind Blast", which is the least mana-efficient spell.

With Meditation 3/3, ~230 Spirit and Dark Inspiration, regen while casting is 26–40 mana per second. The low end assumes only Meditation and Blessing of Wisdom; the high end is closer to what SixtySim's mana log implies. That moves the same character from "slightly short" to "15% spare".

**Does the addon's manaW reproduce it? No.** The global setting tops out at 0.03 ("high"), which gives Int = 15 × 1.1 × 0.03 + 0.22 = 0.72. It cannot reach 3.85, and it has no way of knowing that one priest is short and another isn't.

**What the profile does** (inside `Model`, nothing outside):
1. Reads the real pool (`UnitPowerMax`), regen while casting (`GetManaRegen()`'s second value, which includes Meditation, mp5 and buffs), and Spirit.
   - It guards against secret values and keeps the last clean reading.
   - It falls back to estimates when the API is missing.
   - For a gear set it adjusts the pool by the set's Intellect.
2. Computes the shortage `x = (demand − S) / demand` and turns it into `f`: 0 when there is ≥15% spare, 1 when ≥15% short, linear between. The ±15% is a stand-in for how much fight lengths vary.
3. If the Combat tab has measured your mana (`c.cal.manaScore`: ending mana, time spent low, refill), `f` is blended toward it by how much data there is (`cal.b`). Your own fights win.
4. `manaV = max(manaW, f × mFull)`. When you aren't short, the user's or measured global setting is used unchanged. When you are, the physical value takes over.

So the profile reproduces both camps. Meditation with healthy regen gives Int 0.31 (sims 0.26). No Meditation gives Int 2.36 (ForeverDB 3.85).

The remaining gap to ForeverDB has two parts:
- The model assumes a shortage cuts every spell evenly, at average damage per mana. In ForeverDB's priority list the marginal mana goes into SW:P and DP uptime, the most mana-efficient spells (about 8.7 damage per mana against an average of about 6.4). That is a ×1.36 gap: 2.36 × 1.36 ≈ 3.2.
- ForeverDB's pool is unknown. It uses Classic base stats for one race, and no Divine Spirit is listed.

## 5. Sanity check: reference character and comparison

**Reference (M1, the standard raid priest):**
- Level 60 Troll, 13/0/38: TD 5, MS 5, Med 3 / SF 5, IMB 5, ISWP 2, SR 2, MF 1, IMF 2, DI 5, VE 1, SW 3, Silence 1, DC 2, ED 2, Darkness 5, Shadowform 1, Blackout 1.
- Pre-raid gear (wowsims' set) with raid consumables:
  - Shadow spell power 600.
  - Spell crit 21% (SixtySim's pre-raid set shows 21.2%).
  - Hit 10% (5% gear + 5% Shadow Focus).
  - Intellect ≈ 300 (330 with Mental Strength), max mana 6,046.
  - Spirit 230.
  - Regen while casting 40 mana per second.
  - Wand 45 DPS.
- `manaW` = 0.005 ("low"), to compare with sims that score mana at ~0.

**Variants:**
- **M1-default:** M1 with the shipped default `manaW` = 0.03.
- **M2:** M1 with regen 26 per second (Meditation + Blessing of Wisdom only, from the fallback formula).
- **M3:** ForeverDB's setup: 9/0/42 (no Meditation, MS 4, Spirit Tap 5), SP 450, crit 12%, regen 6.6 per second (Blessing of Wisdom only).

All model numbers come from a line-for-line JS mirror of the Lua in `shadow.lua`, run on 26 Nov.

**Per point, spell power = 1:**

| Stat | M1 | M1-default | M2 | M3 | ForeverDB (9/0/42, 3 min) | SixtySim 1 boss 3 min (14/0/37) | SixtySim 1 min | MythicSim (17/0/34, 2 min) | DistillNote (2 min) | systematic.gg |
|---|---|---|---|---|---|---|---|---|---|---|
| Spell / Shadow power | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 |
| Hit rating | **1.29** | 1.29 | 1.47 | 1.41 | 1.39 | 1.11 | 0.88 | 1.19 | 1.17 | 1.11 |
| Crit rating | **0.86** | 0.86 | 0.86 | 0.84 | 0.21 | 0.92 | 0.91 | 0.91 | 1.00 | 0.79 |
| Haste rating | **0.36** | 0.36 | 0.25 | 0.16 | 0.43 | 0.37 | 0.10 | 0.65 | −0.22 | 0.50 |
| Intellect | **0.31** | 0.72 | 1.42 | 2.36 | 3.85 | 0.26 | 0.26 | 0.26 | 0.27 | 0.22 |
| Spirit | **0.11** | 0.44 | 0.97 | 0.57 | 0.42 | ~0 | ~0 | 0 | 0 | – |
| mp5 | **0.18** | 1.08 | 2.61 | 4.77 | – | ~0 (0.04 on 3 bosses) | – | 0 | 0 | – |
| Spell pierce | **2.24** | 2.24 | 2.24 | 2.02 | – | 2.53 | 2.56 | – | – | 2.06 |
| Wand DPS | 0 | 0 | 0.11 | 1.00 | (wand = 5.6% of damage) | – | – | – | – | – |
| 1% crit / hit / haste | 12.1 / 12.9 / 3.6 | | 12.1 / 14.7 / 2.5 | 11.7 / 14.1 / 1.6 | 2.9 / 13.9 / 4.3 | 12.9 / 11.1 / 3.7 | 12.8 / 8.9 / 1.0 | 13 / 12 / 6.5 | 14.0 / 11.7 / −2.2 | 11.0 / 11.1 / 5.0 |

The orders-only guides agree with M1:
- Icy Veins: Hit > SP > Crit > Pierce > Spirit.
- Wowhead: Hit > Crit > SP > Int > Spirit.

Per point, M1 gives Pierce 2.24 > Hit 1.29 > SP 1 > Crit 0.86. Per 1% (the way the guides compare), Hit 12.9 ≥ Crit 12.1 ≫ Haste 3.6.

### 5.1 Every gap over 15%, explained

**Hit**
- **M1 1.29 vs SixtySim 3 min 1.11 (+16%) and 1 min 0.88 (+47%).**
  - SixtySim's set uses Eye of the Beast, +7% hit for 20 s of each fight. That puts it nearer the cap on average, and a shorter fight means more of the fight under it. Their 1-minute number is lowest for exactly that reason.
  - The model has no hit trinket; its DoT-miss factor (0.4) is the other judgment call.
  - Against MythicSim, DistillNote and ForeverDB it is within 8–10%.

**Crit**
- **M1 0.86 vs ForeverDB 0.21 (+310%).** ForeverDB's simulator states "Crits deal 150% (spells)", and its crit value matches only MB and SW:D critting: 0.86 × 0.31 ≈ 0.27. The client flags SW:P, MF and DP as "Periodic Can Crit", and wowsims crits them. I treat ForeverDB's crit number as a sim limitation.
- Every other source is within −6% to −14%: 0.91, 0.92, 1.00, 0.79.

**Haste**
- **M1 0.36 vs MythicSim 0.65 (−45%), SixtySim 1 min 0.10 (+260%), DistillNote −0.22.** The sims scatter from negative to 0.65 because haste only shortens MB and the GCD, and whether the freed fraction of a second fits another Mind Flay is a quantization effect. Each engine and fight length rounds it differently (SixtySim explains this on its stats page).
- The model takes the unrounded expectation, 0.36, which sits on SixtySim's 3-minute value (0.37) and ForeverDB's (0.43).
- Haste is rare on cloth, so the stakes are small.

**Intellect**
- **M1 0.31 vs the sims' 0.26 (+19%).** The crit part (0.22) matches. The other 0.08 is the addon's "low" mana setting (0.005 × 15 × 1.1), which is never zero.
- **M1-default 0.72 (+180%).** This is the shipped default `manaCare` = 0.03 ("high"), which every caster profile uses until the Combat tab has measured you. The profile deliberately respects the user and measured setting when its own budget says you aren't short. The /us mana command and auto-measurement are the intended correction.
- **M2 1.42.** At 26 mana per second of regen the same character is 5% short over 3 minutes (f = 0.65). This is the true sensitivity: with Meditation, a pre-raid Shadow priest sits right on the mana edge on long fights. That edge is why the sims split. SixtySim's 1–3 minute fights have a Demonic Rune and Spellblasting potion, plus its gain rate, which implies ~29 mana per second of regen even without Meditation. ForeverDB's run has no Meditation, regen of about Blessing of Wisdom only, and no rune.
- **M3 2.36 vs ForeverDB 3.85 (−39%).** See §4.3: ForeverDB's marginal mana goes to its most efficient spells (DoT uptime); the model uses average efficiency. Its pool and regen are also undisclosed.

**Spirit**
- **M1 0.11 vs ~0.** The 0.05 out-of-combat constant (shared by every caster) plus the low `manaW` floor.
- **M3 0.57 vs ForeverDB 0.42 (+36%).** The model assumes 40% of wand time is spent outside the 5-second rule, a guess. ForeverDB's long continuous wand stretches may regenerate less than that, or more.

**mp5**
- **M1 0.18 vs ~0.** It follows `manaV`, the same story as Intellect.

**Pierce**
- **M1 2.24 vs SixtySim 2.53 (−11%), systematic 2.06 (+9%).** Within 15%.

### 5.2 Leveling (the addon runs at every level)

| Character | D | Crit/1% | Hit rating | Int | Spirit | mp5 | Wand DPS | Mana f |
|---|---|---|---|---|---|---|---|---|
| L40, Shadowform leveling build, SP 120, Spirit Tap, no Meditation | 555 | 4.8 | 0.85* | 1.97 | 1.06 | 4.4 | 1.28 | 1.0 |
| L20, Spirit Tap + Mind Flay, SP 20 | 171 | 0.7 | 0.65* | 1.17 | 0.66 | 2.7 | 2.11 | 1.0 |
| L8, SW:P and wand only | 113 | 0.1 | 0.28* | 0.28 | 0.05 | 0.54 | 14.6 | 0.03 |

\* Hit only counts up to the 4% leveling cap, so with Shadow Focus 4/5 it is worth nothing against same-level mobs.

The leveling picture matches the guides:
- Mana is the limit (Icy Veins: "Mana is a large concern while leveling"), so Intellect, Spirit and mp5 matter a lot.
- The wand is a big part of damage early (ForeverDB's sim: wand 5–10% of DPS at 20–39).
- Crit is weak before Shadowform, because crits deal 150% and the crit chance is low.

Below level 4 there is no Shadow spell yet, so a rough Smite-like base keeps the numbers finite.

## 6. Detection (AUTO / ActiveProfile)

- **Tree order** in the Forever client (ForeverDB calculator) is Discipline = 1, Holy = 2, Shadow Magic = 3, which matches the other drafts.
- **`AUTO.PRIEST = { "discipline", "holypriest", "shadow" }`.** The Holy draft proposes `{ "discipline", "holypriest", false }`; the third slot becomes `"shadow"`.
- **`TREES.PRIEST`** (52 names, listed in `shadow.lua` item 3) is **required**, and shared with the other priest drafts.
- **Every common Shadow split** (13/3/35, 13/0/38, 14/3/34, 15/3/33, 17/3/31, 9/0/42, 14/0/37) has the most points in tree 3.
- **Open decision:** with 0 points (levels 1–9) the fallback is tree 2 (Holy). I recommend `(class == "PRIEST" and 3)`, since sub-10 priests solo with damage spells. The Holy draft expects 2.

## 7. Open questions, uncertainties, confidence

1. **Mana regime (biggest).** The sims disagree 15× on Intellect, and the answer depends on regen while casting. That regen is server-side, so the client doesn't contain it (ForeverDB). The model resolves it from `GetManaRegen()` and measured `manaScore`, but in tests and on fallback paths it uses Wowhead's Classic formula. The 15% ramp, the 1500 consumable mana and the T = 180 horizon are judgment calls.
   *Confidence: medium on the mechanism, low on the exact Int in the 0.3–1.5 range.*
   *Check in game:* `/run print(GetManaRegen())` in Shadowform with Meditation 3/3, and the Combat tab's mana score after a few boss fights.
2. **Ticks critting.** The client flag and wowsims say yes; ForeverDB's sim says no. If ForeverDB is right, crit drops from 0.86 to about 0.27.
   *Confidence: high that they crit.*
   *Check:* a crit on an SW:P tick in the combat text.
3. **Spirit regen numbers and Dark Inspiration.** The 0.125 mana per Spirit per second and the 6.25 constant are Classic's. Blizzard fixed Dark Inspiration's Mind Flay percentage on 23 Nov; the model assumes the tooltip's 3% per rank.
4. **Haste's real value** (0.36 here; sims range from −0.22 to 0.65). *Low confidence, low stakes.*
5. **Twin Disciplines on Mind Flay** (client mask yes, talent text no). Under 1% effect on any weight.
6. **Starshards** for Night Elves: costs above rank 1 are Classic's. Icy Veins says the Alliance races are "effectively the same DPS-wise", yet the client's 1800-damage rank 7 makes Starshards ~13% of a Night Elf's damage. One of them is wrong; I followed the client.
7. **SW:D on cooldown.** SixtySim and Icy Veins use it on cooldown, but the 30% health backlash means some players hold it. At 9% of damage it barely moves the ratios.
8. **Hit floor** (17% vs 16%): unchanged addon-wide.
9. **Below 60:** the 8% wand-finishing share and the 35% Spirit Tap uptime are estimates; the Combat tab's buff uptime replaces the latter once item 5b is added.

**Overall confidence:**
- Spell power vs Shadow damage, crit and hit: high (within ~10–15% of three independent sims).
- Pierce: medium-high.
- Haste: low.
- Intellect, Spirit and mp5: medium. They follow the character's own mana situation by design, so they're only as good as the live regen reading.

## 8. Proposed regression test (describe only: `tests/runNN.lua`)

The test drives the real `PROFILES.shadow.weights` through `Weights()` and `GetChar()` from the harness exports (the "pricing behind an early return" footgun means testing the real function, not a copy).

1. **Reference raid priest.**
   - Harness setup:
     - `UnitClass` PRIEST, `UnitRace` Troll, level 60.
     - Talent API with the 13/0/38 build above.
     - `GetSpellBonusDamage(6)` = 600, `GetSpellCritChance(6)` = 21.
     - Items with 50 hit rating total.
     - `UnitPowerMax` = 6046, `GetManaRegen` → (20, 40), `UnitStat(…, 5)` → (230, 230).
     - A 45-DPS wand in slot 18.
     - `DB.manaCare` = 0.005, `DB.manaAuto` = false.
   - Assert:
     - `sp == 1`, `sp_Shadow == 1`
     - `hitr` in [1.15, 1.45], `critr` in [0.75, 0.97], `haster` in [0.2, 0.5]
     - `int` in [0.25, 0.40], `spi` < 0.2, `pierce` in [2.0, 2.5]
     - D in [1400, 1530]
     - every returned value is a finite number
2. **Mana-starved build.** Same, but Meditation 0, Spirit Tap 5, `GetManaRegen` casting = 6.6. Assert `int` > 1.8, `mp5` > 3, `wanddps` > 0.5 and `spi` > 0.4. This proves the mana model is on the path the profile actually runs.
3. **Measured mana wins.** Same as test 1 plus a `c.cal` with `manaScore = 1` and `b = 1` (through `CalHook`). Assert `int` > 1.
4. **Secret values.** `issecretvalue` returns true for everything after a first clean call. Assert no error, and the same weights as the clean call (last clean reading reused).
5. **No sheet API at all.** Unset `UnitPowerMax`, `GetManaRegen` and `UnitStat`. Assert finite weights, and `int` in [0.25, 2].
6. **Detection.** With `AUTO.PRIEST` and `TREES.PRIEST` added: 15/3/33 → `ActiveProfile()` returns `"shadow"`; 9/0/42 → `"shadow"`; 18/33/0 → `"holypriest"`.
7. **Leveling.**
   - Level 20 with Mind Flay and Shadow Focus 1, and 1% item hit: `hitr` > 0. With Shadow Focus 4, an item's hit adds 0 score (cap 4%).
   - Level 2 with nothing learned: D > 0, all weights finite.
   - Level 38 without Shadowform: `critp` is about half what it is with Shadowform at the same stats.
8. **Night Elf.** `KnowsSpell("Starshards")` true → `sp_Arcane` > 0.05 and `sp_Shadow` < 1. Score an item with "+20 Shadow damage" and one with "+20 spell damage". The Shadow item scores less for the Night Elf, and the same for a Troll.
9. **Item scoring.** A "+30 Shadow damage" item and a "+30 damage and healing" item score the same for a Troll. A "+30 Frost damage" item scores 0.
10. `check_locals.py` count is unchanged (no new top-level local). `run_all.py` already covers this.
