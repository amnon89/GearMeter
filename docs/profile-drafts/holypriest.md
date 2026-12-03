# Holy Priest profile (`holypriest`): research and design

> Landed in #222 (`PROFILES.holypriest`). Differences from this draft: raid at 60 / solo below as the default context (frost pattern), measured fight/gap blended with `Mix`, and Forever's low-rank rule applied (Heal rank 4 keeps 55% at 60). See `QUEUE.md`.

The draft code is `docs/profile-drafts/holypriest.lua`. It contains the `PROFILES.holypriest` entry, written to drop in as is, plus the changes needed outside PROFILES, as comments.

Research was done on 26 Nov 2026. Game data comes from the Forever client, build 1.60.1.71139, through ForeverDB.

---

## 1. Summary

**How the model works**
- Holy is scored as a multi-spell healer.
- Each spell's base heal and coefficient comes from the Forever client.
- These form a healing base `D = 1 / Σ shareᵢ / (baseᵢ/coefᵢ + healing power)`. With one spell this is the existing shaman formula.
- Everything is in healing-power units, then normalised so that **10 score = 1% more healing**, the same scale as `PROFILES.healing`.

**What changed from the first draft: mana pricing**
- Mana stats are no longer priced on a fixed fight length.
- They are priced over the **horizon**, the time one full mana bar has to last:
  - a raid boss
  - a few dungeon pulls with short resets between them
  - a couple of solo fights
- The measured `c.cal.fightLen` and `c.cal.gap` replace the defaults when the Combat tab has data.

**Results** (level-60 pre-raid Holy, 18/33/0, healing power 650, "high" mana setting):

| Stat | Raid | Dungeon |
| --- | --- | --- |
| Healing power | 1 | 1 |
| mp5 | 1.27 | 1.12 |
| Spirit | 0.72 | 0.75 |
| Intellect | 0.74 | 0.74 |
| Crit rating | 0.63 | 0.63 |
| Haste rating | 0.49 | 0.49 |
| Stamina | 0.30 | 0.30 |

At the "medium" mana setting, Spirit stays clearly above Intellect. That is because Spiritual Guidance's 0.25 doesn't depend on mana.

**How it compares with published lists**
- It agrees exactly with Icy Veins' order (healing power, then mp5, Spirit, Intellect, crit) for dungeons.
- It agrees with ConquestCapped on Spirit ≥ Intellect.
- It sits between those and the Wowhead / Warcraft Tavern order (Intellect above mp5 and Spirit) for raids. Section 6.4 explains each gap.

---

## 2. Sources (all read on 26 Nov 2026)

| Source | URL | Page date | Used for | Trust |
| --- | --- | --- | --- | --- |
| ForeverDB, Priest talents | https://foreverdb.net/class/Priest/talents | data build 1.60.1.71139 (26 Nov) | All 52 talent names, tree order, max-rank text; armory build stats (Holy 18/33/0 = 30% of tracked level 60 Holy) | **High**: read from the client |
| ForeverDB, Priest PvE guide | https://foreverdb.net/class/Priest/pve | 26 Nov 2026 | Holy level 60 priority (PoM > Renew > GH > Heal > Flash); stat list; coefficient changes vs Classic | High for data, medium for advice |
| ForeverDB spell pages | https://foreverdb.net/spell/2060 (GH), /2054 (Heal), /2061 (Flash), /139 (Renew), /596 (PoH), /401859 (PoM), /2050 (Lesser Heal) | build 71139 | Every rank's level, base heal and coefficient, Forever vs Classic; PoM mana costs | **High** |
| Icy Veins, Holy guide | https://www.icy-veins.com/wow-forever/holy-priest-healer-pve-guide | updated 22 Nov 2026 | Racials, kit overview | Medium (still names "Binding Heal") |
| Icy Veins, stat priority | https://www.icy-veins.com/wow-forever/holy-priest-healer-pve-stat-priority | 4 Nov 2026 | Order HP > MP5 > Spirit > Int > Crit; regen formula `12.5 + Spirit/4` per 2 s, Meditation × 0.5; 59.2 Int per 1% | Medium-high |
| Icy Veins, talents | https://www.icy-veins.com/wow-forever/holy-priest-healer-pve-spec-builds-talents | 4 Nov 2026 | Core build (PoM, Improved Healing, Spiritual Healing, Meditation, Litany) | Medium |
| Forever Hub, Priest guide | https://forever-hub.com/en/guides/klasse-priest | 20 Nov 2026 | Tree order and point counts (18/17/17), recommended builds (Holy raid 18/33/0 string), PoM tooltip formula `298 + Healing × 0.429` | High for the build strings |
| Forever Hub, Holy guide | https://forever-hub.com/en/guides/holy-priest-guide | 20 Nov 2026 | Heal priority, Litany 10% at 2/2, Holy Binding replacing Binding Heal, "guides disagree on Int/Spirit/mp5" | Medium-high |
| ConquestCapped, Holy stat priority | https://conquestcapped.com/guides/wow-forever/wow-forever-holy-priest-stat-priority/ | 17 Nov 2026 | HP > Spirit > mp5 > Int > Crit > Sta; per-point table (1 Spirit = 0.25 heal + 0.31 mp5 casting / 0.63 not casting); content-dependent order | **Medium-high**: shows its arithmetic |
| ConquestCapped, Holy talents | https://conquestcapped.com/guides/wow-forever/wow-forever-holy-priest-talents/ | 17 Nov 2026 | Litany 5%/10% per rank (some guides say 20%) | Medium-high |
| Wowhead, Holy stat priority | https://www.wowhead.com/forever/guide/classes/priest/holy/stat-priority-pve-healer | 31 Oct 2026 | HP > Int > mp5 > Spirit > Crit > Sta (from the search snippet; the page body would not render) | Medium-low (pre-launch, mentions Binding Heal) |
| Wowhead, healer tier list | https://www.wowhead.com/forever/guide/classes/tier-lists/healer-pve-rankings | 21 Nov 2026 | Holy A-tier, PoM/Litany mana efficiency | Context only |
| Warcraft Tavern, Holy guide | https://www.warcrafttavern.com/forever/guides/holy-priest | undated (build image "Oct 15 patch") | HP > Int > MP5 > Spirit > Crit; 18/33/0 | Medium-low (old) |
| Overgear, Holy guide | https://overgear.com/guides/wow-forever/holy-priest-how-to-play | 9 Nov 2026 | HP > Int > Mp5 > Spirit > Crit | Low (no reasoning) |
| stillsixty, Holy guide | https://www.stillsixty.com/classes/priest/holy | checked 21 Nov 2026 | Raid/dungeon: HP > Spirit > Int > Crit > Sta; leveling: Spirit > Int > SP | Medium |
| METAMMO, Holy talents | https://metammo.com/wow-forever/classes/priest/holy | client 1.60.1.71037 | Per-rank values: SG 5/10/15/20/25%, Spiritual Healing 3/7/10%, Divine Fury 0.1 s/rank, Improved Renew 5%/rank | High (client) |
| StatRat, mana regeneration | https://statrat.info/mechanics/mana-regeneration/ and /mechanics/class-regeneration | checked 4 Nov 2026 | Meditation 17/33/50% from the client trait curve; 5-second rule from the last mana spend | High |
| Wowhead, Meditation spell | https://www.wowhead.com/forever/spell=14521/meditation | patch 1.60.1 | Trait values 17/33/50 | High |
| Blizzard hotfix log | https://news.blizzard.com/en-us/article/24315281/wow-forever-hotfixes-november-23-2026 (the page now covers 6–25 Nov) | 25 Nov 2026 | No Holy number changes in November (only a Holy Nova unlearn fix, 10 Nov) | High |

---

## 3. Where the sources disagree, and which one I trust

| Question | Says A | Says B | Used | Why |
| --- | --- | --- | --- | --- |
| Binding Heal or Holy Binding? | Wowhead, Icy Veins intro, METAMMO: a "Binding Heal" spell | ForeverDB client, Forever Hub, ConquestCapped, LFCarry: the tier-4 **Holy Binding** talent (Flash Heal on another heals you 50%) | Holy Binding | The client data (build 71139) has no Binding Heal talent; the pages that name it were written before launch |
| Litany of Light refund | Some guides: 20% | Live tooltip (ConquestCapped, Forever Hub, ForeverDB): 5% / 10% of base cost | 10% at 2/2 | Client tooltip |
| Spirit regen constant | Icy Veins: 12.5 | ConquestCapped: "about 13" | 12.5 (only the per-Spirit 0.25 matters for weights) | The constant cancels out of every weight |
| Int vs Spirit vs mp5 | Wowhead, Warcraft Tavern, Overgear, ForeverDB: Int > mp5 > Spirit | Icy Veins: mp5 > Spirit > Int; ConquestCapped: Spirit > mp5 > Int; stillsixty: Spirit > Int | The model decides (section 6) | Forever Hub says so explicitly: "Guides don't agree on the order of Intellect, Spirit and mana per 5 seconds" |
| Holy raid build filler points | Forever Hub raid string: Twilight Focus 1, Holy Reach 2, Improved Renew 0 | ForeverDB's most-played 18/33/0: Improved Renew 3/3 | ForeverDB's build is the reference | It is what people actually run (armory data); the difference only moves Renew's share |
| PoH rank at 60 | ForeverDB lists both rank 4 (567–599) and rank 5 (631–667) at level 60 | Classic: rank 5 is a book drop | Rank 4 | Conservative; PoH is 7% of the mix, so it hardly matters |

---

## 4. Mechanics (Forever)

### 4.1 Talents that the model prices (Holy tree unless marked)

| Talent | Ranks | Per rank (Forever) | Used as |
| --- | --- | --- | --- |
| Holy Specialization | 5 | +1% crit, Holy spells | Already on the sheet's Holy crit (`spSchool = 2`) |
| Divine Fury | 5 | −0.1 s cast on Heal / Greater Heal (and Smite / Holy Fire) | Heal and GH share × 3 / (3 − 0.1r) |
| Improved Renew | 3 | +5% Renew | Renew share |
| Twin Disciplines (Disc) | 5 | +1% damage and healing of instants | Renew and PoM share |
| Holy Binding | 1 | Flash Heal on another heals you 50% | Flash share × (1 + 0.5 × 0.25 useful) |
| Prayer of Mending | 1 | Bouncing heal, 0.429 per heal | Enables PoM in the mix (level 40+) |
| Inspiration | 3 | Non-periodic crit: target armor +8/16/25% for 15 s | Crit value (section 5.3) |
| Improved Healing | 3 | −5% cost: Lesser Heal, Heal, GH, Penance, PoM | Mana efficiency |
| Litany of Light | 2 | Refund 5% of base cost if the previous heal was different | Mana efficiency |
| Spiritual Guidance | 5 | +5% of Spirit as healing (+1.6% as damage) | Spirit value |
| Spiritual Healing | 3 | +3/7/10% healing | Cancels (it multiplies every heal) |
| Meditation (Disc) | 3 | 17/33/50% of regen while casting | Spirit in-combat regen |
| Mental Strength (Disc) | 5 | +2% Intellect | Intellect multiplier |
| Spirit Tap (Shadow) | 5 | ×2 Spirit 15 s after kills, 50% regen while casting | Leveling builds only, small |

**Not priced:**
- Inner Focus (one free spell per 3 min).
- Holy Nova (tiny coefficient).
- Spirit of Redemption.
- Searing Light, Holy Reach, Twilight Focus, Spell Warding, Blessed Recovery.
- Penance and Power Infusion (Discipline's job).

**Reference build:** the most played Holy 18/33/0 on ForeverDB's armory.
- **Discipline:** Twin Disciplines 5, Mental Strength 5, Inner Focus 1, Improved PW:S 3, Meditation 3, Soul Warding 1.
- **Holy:** Improved Renew 3, Holy Specialization 5, Divine Fury 5, Holy Nova 1, Inspiration 3, Improved Healing 3, Holy Binding 1, Litany of Light 2, Spirit of Redemption 1, Spiritual Guidance 5, Spiritual Healing 3, Prayer of Mending 1.

### 4.2 Spells (Forever client, ForeverDB)

| Spell | Ranks (level: average base) | Coefficient | Notes |
| --- | --- | --- | --- |
| Lesser Heal | 1: 51, 4: 94, 10: 163 | 0.429 / 0.571 / 0.714 | Forever removed the low-level penalty (Classic 0.123–0.446) |
| Heal | 16: 270, 22: 375, 28: 523, 34: 651 | 0.857 at every rank | Rank 1 was 0.729 in Classic |
| Greater Heal | 40: 844, 46: 1099, 52: 1403, 58: 1782, 60: 1960 | 0.857 | Base cut about 6% vs Classic |
| Flash Heal | 20: 194 … 56: 825 (7 ranks) | 0.429 | Base cut about 7–15% |
| Renew | 8: 45 … 60: 830 (10 ranks), over 15 s | 0.2 per tick × 5 = 1.0 | Base cut up to 49%; now crits |
| Prayer of Healing | 30: 178, 40: 265, 50: 401, 60: 583 (rank 5: 649) | 0.286 per target | Base cut about 40%; 40 yd, target's party |
| Prayer of Mending | 40: 172, 50: 298, 60: 413 per heal | 0.429 | 210 / 305 / 390 mana; 5 jumps |

**What this means for weights**
- Forever cut base heals and kept or raised coefficients.
- So healing power is a bigger share of every heal than in Classic, and each point is worth more in %.
- At 60 with 650 healing power, healing power is about 33% of the average heal (650 / 1978).

### 4.3 Crit
- Heals crit for 150%. Renew can now crit (Blizzard notes, per ForeverDB).
- Forever has one crit chance for every attack type. Intellect gives 1% per 59.5 at 60 (CRIT_PER.PRIEST; Icy Veins says 59.2). The ratio scales with level through `ratingPer`.
- Crit rating is 14 per 1% at 60.
- Inspiration needs a non-periodic crit, so Renew crits don't count.
- Inner Focus adds +25% crit to one spell every 3 minutes. Not priced.

### 4.4 Mana regeneration
- Spirit regen is `12.5 + Spirit/4` mana every 2 s. It runs in full only 5 s after your last mana spend (the five-second rule).
- Meditation keeps 17/33/50% of it while you cast.
- mp5 always ticks.
- Intellect is 15 mana each.

**Limit:** ForeverDB notes that the regen formula isn't in the client. It is Classic's formula as quoted by Icy Veins and ConquestCapped. Nobody has published an in-game verification.

### 4.5 Racials
- **Human:** The Human Spirit +10% Spirit. `Weights()` already multiplies `w.spi` by 1.1, which correctly covers the Spiritual Guidance part as well. Divine Grace is an instant emergency heal on a 10 min cooldown; not a stat.
- **Gnome:** Expansive Mind +5% mana. `Weights()` already adds `15 × manaCare × 0.05` to Int; see section 10 for a unit quirk. Contingency Plan and Eureka! are cooldowns.
- **Undead:** Dark Sacrifice gives (440 + Spirit) mana every 10 min. That is +1 mana per Spirit per use, negligible.
- **Dwarf** (Desperate Prayer, Chastise), **Troll** (Hex of Weakness, Shadowguard), **Night Elf:** nothing stat-related for healing.

### 4.6 November 2026 hotfixes
- Nothing changes a Holy number. The only Holy item is "Holy Nova correctly unlearned" (10 Nov).
- Priest-wide items: Vampiric Embrace 20%→10% (16 Nov), Dark Inspiration fixes (16 and 23 Nov), Power Infusion persisting (9 Nov). None of them is Holy healing.
- Darkmoon Faire buffs and Fengus' Ferocity were halved (23 Nov). That changes your totals, not the weights.

---

## 5. What the code gives the profile (code study)

**`c` from `GetChar(prof, gear)`:**
- `c.level`
- `c.heal` = `GetSpellBonusHealing()`
- `c.sp` = `GetSpellBonusDamage(spSchool)`
- `c.crit` = the higher of `GetCritChance()` and `GetSpellCritChance(spSchool)`, when `unit == "spell power"`. With `spSchool = 2` this is the Holy crit, which includes Holy Specialization.
- `c.hp`, `c.armor`, `c.race`
- `c.t(name)` = talent rank, scaled by `talentFactor` if a checked talent's value changed
- `c.cal` = measured data for the context you gear for, or nil. Fields: `ctx`, `b` (blend 0–1), `fightLen` (average seconds per fight), `gap` (average seconds out of combat between fights, capped at 180 each, once 3 or more are recorded), `healShare[spell name]`, `healScales`, `buffs`, `care`, `manaScore`.

**Stat keys the parser emits**, all of them already existing:
- Primaries: `str agi sta int spi armor`.
- Healing and damage: `heal`, `sp`, `sp_<School>` (including `sp_Holy`). A "+X Spell Power" line emits both `sp` and `heal`.
- Mana and ratings: `mp5`, `critp critr hitp hitr haster expp expr pierce`, plus the tank keys and `wdps`.
- **The model needs no new stat key.**

**How fields are consumed:**
- `healing = true`: Sets name hints and the Character tab use `healParts`. Priority text says heals can't miss. The "spell damage only" explanation appears for `sp`.
- `healParts(c)` must return `D, own`. TabCharacter's stacked bar uses it.
- `pctLabel = "healing"`: tooltip % text.
- `intCrit`: the Describe text.
- `spSchool`: which school's bonus and crit GetChar reads.
- `defaultCaps`: hit 0 and exp 0 (heals never miss).
- `weapons = "caster"`.
- `unit = "spell power"`: GetChar reads the school crit, and the set-delta crit comes from Intellect.

**manaW:** `Weights()` passes `DB.manaCare` (0.005 low / 0.015 medium / 0.03 high, default 0.03) or the measured `cal.care`. It is "healing power per point of mana". Every profile uses it as `15 × manaW` for Int and `36 × manaW` for mp5 (a 3-minute window). `PROFILES.healing` uses 45.

**c.cal.healScales** is the measured share of healing that grows with gear. `HEAL_SCALE` only lists shaman sources (totems, Water Shield), so for a priest it is about 1. It multiplies the `heal` weight and Spiritual Guidance's part of Spirit.

---

## 6. The model, derived

### 6.1 Healing base D

Each spell heals `mᵢ (bᵢ + cᵢ·HP)`, where m is the spell's own multipliers. Let sᵢ be the share of total healing it provides.

One extra point of healing power adds the fraction `Σ sᵢ · cᵢ / (bᵢ + cᵢ HP) = Σ sᵢ / (Bᵢ + HP)` to total healing, with `Bᵢ = bᵢ / cᵢ`.

So `D = 1 / Σ sᵢ/(Bᵢ + HP)`:
- One point of healing power is `1/D` of your healing.
- A stat worth fraction g of healing is worth `g × D` healing power.
- Multipliers that hit every heal cancel, so Spiritual Healing doesn't matter. The existing `HealParts` puts its multipliers into the base, which slightly undervalues healing power for the shaman; see section 10.

**Shares (judgment, K.share)**

| Spell | Share | From level |
| --- | --- | --- |
| Greater Heal | 0.30 | 40 |
| Heal | 0.15 (0.45 before 40, as the main heal) | 16 |
| Lesser Heal | 0.45 (main heal) | below 16 |
| Flash Heal | 0.15 | 20 |
| Renew | 0.20 | 8 |
| Prayer of Mending | 0.12 | 40, talent |
| Prayer of Healing | 0.08 | 30 |

- These follow the ForeverDB and Forever Hub priority lists: PoM on cooldown, Renew on the tank, Greater Heal and Heal as the efficient heals, Flash for spikes, PoH for group damage.
- Talents move them: Divine Fury, Improved Renew, Twin Disciplines, Holy Binding.
- **Measured per-spell shares** (`c.cal.healShare`, effective healing) blend in by `cal.b`, once at least 30% of measured healing comes from these spells. This is how the profile follows a priest who really spams Flash, or never casts PoH.
- The highest rank at your level is used. Downranking (common in practice) would make healing power worth slightly more; see section 9.

**Reference D:** 60, 18/33/0, HP 650.

| Spell | Share after talents | B + HP | sᵢ / (B + HP) |
| --- | --- | --- | --- |
| Greater Heal r5 | 0.311 | 2287 + 650 | 1.060e-4 |
| Heal r4 | 0.156 | 760 + 650 | 1.105e-4 |
| Flash Heal r7 | 0.146 | 1923 + 650 | 0.567e-4 |
| Renew r10 | 0.209 | 830 + 650 | 1.412e-4 |
| Prayer of Mending r3 | 0.109 | 963 + 650 | 0.676e-4 |
| Prayer of Healing r4 | 0.069 | 2038 + 650 | 0.258e-4 |
| **Sum** | 1 | | **5.08e-4 → D ≈ 1970** |

With rank 4 PoH, as the code uses, D ≈ 1970. The figures below were worked with D = 1978, the rank-5 PoH value. That is 0.4% off, which is below the precision of anything here.

**Result:** +20 healing power ≈ +1.0% healing, which is 10 score.

### 6.2 Healing power and spell power
- `heal = scales` (1 unless measured lower).
- `sp = 0`, as are `sp_Holy` and the other schools: spell damage alone doesn't heal.
- A "+X Spell Power" line parses into both `sp` and `heal`, so it is counted fully through `heal`.
- A "healing … up to X and damage … up to Y" line counts X.

### 6.3 Crit
`critPct = D/100 × CritMul(0.5, crit) × critEff + Inspiration`

- `CritMul(0.5, crit)` is the +50% crit bonus, diluted by the crit you already have.
- `critEff = 0.6` is the share of a crit's extra healing that lands on missing health. This judgment is the guides' "crit often overheals" (ConquestCapped, Icy Veins) made explicit.
- **Inspiration:**
  - +1% crit raises the time the tank has the armor buff by `0.01 · n(1−q)^(n−1)`, with n = 4 direct heals on the tank per 15 s and q your crit.
  - The buff's +25% armor on a tank with 110 armor per level, against mobs 2 levels up, cuts physical damage by about 11% at 60.
  - That is weighted by tank share 0.6 × physical 0.9.
- At the reference (crit 12%):

| Part | Healing power per 1% crit |
| --- | --- |
| Direct | 19.78 × 0.4717 × 0.6 = **5.60** |
| Inspiration | 1978 × 0.0273 × 0.1095 × 0.54 = **3.19** |
| **Total** | **8.79**, so crit rating = 8.79 / 14 = **0.63**, Intellect's crit part = 8.79 / 59.5 = 0.148 |

Classic Holy theorycraft put 1% crit at about 7–10 healing, so the total is in that range.

### 6.4 Mana: the horizon (the new requirement)

**Units.** `manaW` keeps the addon's meaning: healing power per mana point. Cheaper heals make each point of mana heal more, so the profile uses `mana = manaW / cost`, where:

`cost = 1 − 0.05·Improved Healing·(share of LH/Heal/GH/PoM) − 0.05·Litany·0.6`

At the reference, cost = 0.854, so mana = 1.17 × manaW.

**What each stat adds to one full bar.** Over the horizon H:

| Stat | Mana per point over H |
| --- | --- |
| Intellect | 15 × Mental Strength multiplier (once: it's the pool) |
| mp5 | H / 5 |
| Spirit | 0.125 / s × [ pulls × fight × (out5 + (1 − out5) × Meditation) × Spirit Tap + (pulls − 1) × max(gap − 3, 0) ] |

In the Spirit row:
- 0.125 mana per second per point is `Spirit/4` per 2 s.
- In combat, Spirit regen is full only for the `out5` share of the time. Meditation keeps half of the rest at 3/3.
- In the gaps between pulls, regen is full once the five-second rule runs out (about 3 s into each gap).

**The horizon.** `H = pulls × fight + (pulls − 1) × gap`.

| Encounter (`K.enc`) | fight (s) | gap (s) | pulls per full bar | out5 | H (s) | Assumes |
| --- | --- | --- | --- | --- | --- | --- |
| **raid** | 180 | 0 | 1 | 0.05 | 180 | One boss pull with a full bar, constant casting. 180 s = the 3-minute window every other profile uses (mp5 = 36 × manaW) |
| **dungeon** (default with no data) | 40 | 20 | 3 | 0.15 | 160 | 5-man pull → short reset (loot, buff, the tank runs on) → pull; you drink after about three pulls |
| **solo** | 25 | 25 | 2 → 1.875 | 0.30 | 69 | Questing: short fights, long gaps, drinking every other fight or so |

**How the context is picked:**
1. `c.cal.ctx` when measured.
2. Else your `/us gear` choice, through a one-line `CalHook.Ctx` (outside change 4).
3. Else **dungeon**.

`Cal.GearCtx`'s own no-data fallback is "solo". It is ignored here, because "solo" is a guess and a healing profile with no data is far more likely to be healing a dungeon.

**Measured values:**
- `c.cal.fightLen` replaces `fight` (when above 5 s).
- `c.cal.gap` replaces `gap`.
- Long gaps mean you drink every fight, so the chain shortens: `pulls = 1 + (pulls₀ − 1) × clamp((60 − gap)/40, 0, 1)`. Gaps of 20 s or less chain fully; gaps of 60 s or more give one fight per bar.
- `pulls` and `out5` are not measured. They are the stated assumptions above.

**Reference results**, in healing power per point (multiply by 1000/D = 0.506 for score):

| Stat | Raid, high (0.03) | Raid, medium (0.015) | Dungeon, high | Dungeon, medium | Solo, high | Measured dungeon (fight 55 s, gap 35 s), high |
| --- | --- | --- | --- | --- | --- | --- |
| Horizon H | 180 s | 180 s | 160 s | 160 s | 69 s | 168 s |
| **mp5** | **1.27** | 0.63 | **1.12** | 0.56 | 0.48 | 1.18 |
| **Spirit** (non-Human) | **0.72** | 0.51 | **0.75** | 0.53 | 0.52 | 0.79 |
| … Spiritual Guidance part | 0.25 | 0.25 | 0.25 | 0.25 | 0.25 | 0.25 |
| … regen part | 0.42 | 0.21 | 0.45 | 0.23 | 0.22 | 0.49 |
| … drinking (constant) | 0.05 | 0.05 | 0.05 | 0.05 | 0.05 | 0.05 |
| **Intellect** | **0.74** | 0.45 | **0.74** | 0.45 | 0.74 | 0.74 |
| … mana part | 0.58 | 0.29 | 0.58 | 0.29 | 0.58 | 0.58 |
| … crit part | 0.16 | 0.16 | 0.16 | 0.16 | 0.16 | 0.16 |
| Human Spirit (× 1.1) | 0.79 | 0.56 | 0.83 | 0.58 | 0.57 | 0.87 |

**How the patterns differ:**
- Intellect is the same everywhere: one bar is one bar.
- mp5 grows with the horizon.
- Spirit grows with the horizon and with gap time. That is why it overtakes Intellect in dungeons with short resets, and why a long measured pull pattern pushes it up further.
- Solo questing (short fights, drinking often) makes Intellect the best mana stat.
- A measured raid where trash pulls dilute the average fight length (for example 75 s) gives mp5 0.53 and Spirit 0.47: Intellect-favoured. See open question 2.

### 6.5 Haste, Stamina, armor and the rest
- **Haste rating:** `D/100 × 0.5 × (1 − 0.5 × min(manaW/0.03, 1)) / ratingPer(10)`.
  - 1% haste is up to 1% more throughput.
  - It is halved for reactive overhealing, then cut further the more mana limits you (faster casts spend mana faster).
  - Reference: 0.49 (high), 0.74 (medium).
- **Stamina** 0.3 and **armor** ARMOR_W × 0.5: the same judgment calls as `PROFILES.healing`.
- **Zero:** `str agi ap wdps wanddps hit exp pierce sp*`. A wand's stats still count; only its DPS doesn't, because this is a healing profile.

### 6.6 Normalisation
Every weight is divided by D and multiplied by 1000. The function returns `w, 1000`, like the shaman healer and the tank profiles.

The optional third return value is diagnostics only: `{ horizon, enc, shares, D }`. `Weights()` reads only `x.model` / `x.spell` from it, and those stay nil.

---

## 7. Comparison with published priorities

Reference character:
- Level 60 Human Holy, 18/33/0, pre-raid.
- Healing power 650 (about 570 from gear plus Spiritual Guidance on about 330 Spirit).
- Intellect about 320, crit 12% on the sheet, 4000 health.
- `manaW` 0.03 ("high", the shipped default) and 0.015 ("medium").

Values are healing power per point.

| Stat | Model raid high | Model raid medium | Model dungeon high | Model dungeon medium | Icy Veins (4 Nov) | ConquestCapped (17 Nov) | Wowhead (31 Oct) | Warcraft Tavern | ForeverDB (26 Nov) | Overgear (9 Nov) | stillsixty (21 Nov) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Healing power | 1 | 1 | 1 | 1 | 1st | 1st | 1st | 1st | 1st | 1st | 1st |
| mp5 | 1.27 | 0.63 | 1.12 | 0.56 | 2nd | 3rd | 3rd | 3rd | 3rd | 3rd | — |
| Spirit | 0.72 (Human 0.79) | 0.51 | 0.75 (0.83) | 0.53 | 3rd | 2nd | 4th | 4th | 4th | 4th | 2nd |
| Intellect | 0.74 | 0.45 | 0.74 | 0.45 | 4th | 4th | 2nd | 2nd | 2nd | 2nd | 3rd |
| Crit rating | 0.63 | 0.63 | 0.63 | 0.63 | 5th | 5th | 5th | 5th | — | 5th | 4th |
| Haste rating | 0.49 | 0.74 | 0.49 | 0.74 | — | — | — | — | — | — | — |
| Stamina | 0.30 | 0.30 | 0.30 | 0.30 | — | 6th | 6th | — | 5th | — | 5th |

**Model order**
- **Raid, high:** mp5 > HP > Int ≈ Spirit > crit > haste > Sta.
- **Dungeon, high:** mp5 > HP > Spirit ≈ Int > crit. This is Icy Veins' order exactly, apart from per-point mp5.
- **Medium:** HP > haste > mp5 ≈ crit > Spirit > Int.

**Published lists are about gear, not points.** They rank what to look for on items. Pre-raid cloth carries about 2.2 healing per budget point but only about 0.4 mp5 (TBC-style budget; Forever's exact budget is unpublished). On that basis the model ranks:

> healing (2.2) > Intellect (0.74) ≈ Spirit (0.72–0.75) > crit (0.63) > mp5 (0.45–0.51)

ConquestCapped makes the same point ("mp5 is better point for point but rare on pre-raid gear").

**Each disagreement, explained:**

1. **mp5 above healing power per point.** No published list says this, because they rank stats for gear. Classic Holy theorycraft also had 1 mp5 ≈ 2 healing. ConquestCapped's own numbers say 1 mp5 ≈ 3 Spirit while casting. The model's ratio of mp5 to Spirit's regen part is 1.27 / 0.42 ≈ 3.0 in a raid. **Agrees.**
2. **Intellect above Spirit** (Wowhead, Warcraft Tavern, ForeverDB, Overgear). The model has them about equal in a raid at high mana care (0.74 vs 0.72) and has Spirit ahead everywhere else. The sources split because:
   - Intellect's 15 mana is a one-off. Spirit's mana grows with time. Forever's Meditation 3/3 (50%, against 15% in Classic) and Spiritual Guidance's 25% make Spirit stronger than any Classic-era list expects.
   - Wowhead's page (31 Oct) and Warcraft Tavern's (built on the 15 Oct patch) are pre-launch. Wowhead still describes Binding Heal. They weight Intellect's crit and pool for burst.
   - When mana matters less (medium), Spirit's Spiritual Guidance half doesn't shrink and Intellect's mana half does. Spirit then leads clearly (0.51 vs 0.45). This agrees with ConquestCapped, stillsixty and Icy Veins.
   - The model reproduces the "Int first" order only for short-horizon play: solo, or short pulls with drinking every fight.
3. **mp5 above Spirit** (Icy Veins, Wowhead, Warcraft Tavern, ForeverDB, Overgear). Per point the model agrees in every encounter. ConquestCapped and stillsixty put Spirit above mp5 because of item budget, which the model also agrees with.
4. **Crit last.** Every guide puts it after the mana stats. The model agrees at high mana care. At medium, crit rating (0.63) passes Intellect and Spirit, because crit's value doesn't depend on mana while theirs does. ConquestCapped's "tank healing: Healing Power, then crit" (Inspiration) points the same way. Without Inspiration, crit rating drops to 0.40.
5. **Haste** isn't in any list: haste rating on cloth healer gear is rare. The model's value is a judgment (section 6.5).

---

## 8. Leveling (the addon runs at every level)

| Level, build | D | 1 healing power in score | Weights in healing power (dungeon pattern, high) |
| --- | --- | --- | --- |
| 10, no talents (Lesser Heal r3 + Renew r1) | 101 | 9.9 | Int 0.58, critr 0.56, mp5 0.41 (solo pattern), Sta 0.30, Spirit 0.18 (solo) |
| 30, "Holy Healer with Holy Binding" (no Meditation, no Spiritual Guidance) | 508 | 1.97 | mp5 1.08, Int 0.59, critr 0.37, haste 0.30, Sta 0.30, Spirit 0.27 |
| 60, 18/33/0 | 1978 | 0.51 | see section 7 |

**What changes with level:**
- Healing power is worth far more per point at low levels, because base heals are tiny. Renew rank 1 is 45 healing with a 1.0 coefficient.
- Without Meditation and Spiritual Guidance (before level 30 to 35), Spirit is weak in combat. This matches Forever Hub ("the level 20 build has no Meditation, so Spirit's regeneration works mostly between casts").
- Solo leveling guides put Spirit first (stillsixty, mobalytics). That is for a damage-and-wand play style with Spirit Tap, which a healing profile doesn't score. See section 9 for the 0-point default.

---

## 9. Detection (AUTO / ActiveProfile)

**Required changes:**
- **Tree order in Forever** (client, ForeverDB talent calculator): 1 Discipline (18 talents), 2 Holy (17), 3 Shadow (17). Forever Hub's 18/17/17 split confirms it.
- `AUTO.PRIEST = { "discipline", "holypriest", "shadow" }`.
- **`TREES.PRIEST` is required.** `TreePoints` returns `{0,0,0}` for a class it doesn't know, so without it every priest falls to the 0-point default. The full 52-name list, in tree and talent order with Forever's exact names, is in `holypriest.lua`, item 3. It is the single copy for all three priest drafts; the Shadow draft's list is identical.
- `ORDER` gains `"discipline", "holypriest", "shadow"` at the end.

**What the existing loop then does:**
- Most points wins, and ties go to the lower tree.
- Results: 18/33/0, 17/34/0, 19/32/0 and the 21/30/0 hybrid → Holy. 31/20/0 and 34/17/0 Holy PvP → Discipline. Every Shadow build → Shadow.

**The 0-point default (levels 1–9): Holy (tree 2, today's fallback) or Shadow (tree 3, the Shadow draft's proposal)?** My view only; the decision is the user's.

- **For Shadow:**
  - A priest under 10 is almost always questing solo with Smite, Shadow Word: Pain and a wand. A damage profile describes that play.
  - Pre-10 items are mostly Intellect, Spirit and Stamina with a little spell power. A damage model values spell power on them for what the player actually does.
  - Most priests level as Shadow (ForeverDB armory: 258 of 475 level-60 priests are Shadow).
- **For Holy:**
  - The Holy model is well defined at levels 1–9: Lesser Heal and Renew from 8, with their real coefficients.
  - A planned healer doesn't see the profile flip from Shadow to Holy at level 10.
  - The Shadow model has nothing to price before level 4 except Smite, which its draft calls "rough".
- **My lean: Shadow.** At those levels the player does damage, and the profile changes at 10 anyway, once the first talent point shows the intent. Either choice works with this draft unchanged.

---

## 10. Changes needed outside PROFILES

These are also listed at the bottom of the .lua.

1. **ORDER**: append `"discipline", "holypriest", "shadow"`.
2. **AUTO.PRIEST** `= { "discipline", "holypriest", "shadow" }`. The 0-point fallback is the user's decision (section 9).
3. **TREES.PRIEST** (required), the full list in the .lua.
4. **`CalHook.Ctx = function(key) return Cal.GearCtx(key) end`**: one line in the Cal section, no new local. With it, a `/us gear raid` choice reaches the profile before any raid data exists. Without it, the profile falls back to dungeon.
5. **TALENT_CHECKS.PRIEST** (recommended), 11 entries in the .lua; merge with Shadow's. Divine Fury needs a "sec" case in `TalentValue()`, as Reverberation has.
6. **TabCharacter `prof.healNote`**: the "Where one heal comes from" note hard-codes Healing Wave for every healer.
7. Optional: `SET_HINT.holypriest = { "heal", "holy" }`, and Cal `WATCH.holypriest = { { "player", "Spirit Tap" } }`.

**No new stat key and no new top-level local.**

**HealParts.** The shaman's `HealParts` is one spell, and it folds multipliers into the base (`own = base × mul / coef`). That inflates the base by the multiplier, so healing power is slightly undervalued for a talented shaman: about 6–8% at Purification 5/5 plus Healing Way.

To generalise it, give `HealParts`' do-block a `Mix(spells, hp)` helper that computes the harmonic sum in section 6.1. Hang it off an existing table rather than adding a local, for example `CalHook` or a field on `PROFILES.healing`. Each healer then supplies its own share list.

I kept Holy self-contained (`PROFILES.holypriest.parts`) so this draft doesn't depend on that refactor. Discipline could call `PROFILES.holypriest.parts` with its own share table, but that would couple two profiles. A shared helper is cleaner.

---

## 11. Unrelated issues seen (not fixed; for the lead to file)

1. **Gear-set healing is double-counted.**
   - Where: `GetChar` with a `gear` set, `c.heal = c.heal + d.heal + d.sp`.
   - Why: `ParseItem` emits both `heal` and `sp` for "+X Spell Power" and for "damage and healing … up to X". A "healing up to X and damage up to Y" item becomes X + Y.
   - Effect: every healing profile (shaman too) overstates `c.heal` for a saved set that differs in spell-power items, which makes D too big and healing power slightly undervalued.
   - Likely fix: `c.heal + d.heal`.
2. **The Gnome Intellect bonus is in the wrong units for normalised profiles.**
   - Where: `Weights()` adds `15 × DB.manaCare × 0.05` after `prof.weights`.
   - Why: healing and tank profiles return weights already scaled to 1000/D, so the addition should be divided by D too.
   - Effect: about 3% of Intellect's weight, so harmless. The Shadow draft notes the same.
3. **The measured raid fight length is the mean across all fights**, so trash dilutes it.
   - A time-weighted mean (Σt² / Σt) would better describe "the fight that drains you".
   - This affects any profile that reads `fightLen`.

---

## 12. Open questions, uncertainties and confidence

1. **The mana scale and encounter pattern decide Spirit vs Intellect vs mp5.** This is the largest uncertainty. `manaW`'s range (0.005–0.03) is the addon's convention. Pulls per bar, out5 and the dungeon fight and gap defaults are judgment calls. Fight and gap get replaced by measurement; pulls and out5 never do.
   - *Check:* the Combat tab's average fight and gap for a few dungeon runs. Compare the gap with how often you actually drink.
2. **Raid fight length is diluted by trash** (section 11, item 3). With measured raid data, mp5 and Spirit may come out lower than a boss-only view.
3. **The crit value.** The overheal share (0.6) and the Inspiration inputs (4 heals per 15 s, tank armor 110 per level, tank share 0.6) are estimates. Inspiration is 36% of crit's value at the reference.
4. **Does `GetSpellBonusHealing()` include Spiritual Guidance?** If it doesn't, `c.heal` misses about 80 healing at 60, and D is 2–4% low. The Spirit weight is unaffected, because it prices Spiritual Guidance itself. A gear set's Spirit difference never reaches `c.heal` (`d` has no `spi`).
   - *Check:* `/run print(GetSpellBonusHealing())` with and without Divine Spirit.
5. **The spell mix and rank choice.** Shares are from priority lists, not logs (raid logs start 9 Dec). The highest rank is assumed; downranking Greater Heal or Heal would raise healing power's value by up to about 10%. Measured `healShare` corrects the mix but not the rank.
6. **Spirit regen formula and Meditation values.** These are Classic's, quoted by guides. The client doesn't contain the regen formula.
   - *Check:* `GetManaRegen()` casting vs not casting, with Meditation 3/3. The ratio should be 0.5.
7. **Haste efficiency** (0.5 × the mana-care factor) is a judgment. It barely matters while haste on healer cloth is rare.

| Part | Confidence |
| --- | --- |
| Spell data, talent names and tree order (client) | High |
| Structure (harmonic D, Spiritual Guidance, Meditation, horizon accounting) | High |
| Healing power and Spiritual Guidance weights | High |
| Crit | Medium |
| mp5, Spirit and Intellect relative to each other | Medium; they follow the encounter by design |
| Absolute mana scale | Medium-low (inherited convention) |
| Haste | Low |

---

## 13. Proposed regression test (`tests/runNN.lua`; described only)

Built through the normal harness (`__EC_ALL` exports). It calls the **real** `Weights("holypriest", PROFILES.holypriest, c)` path, not the model in isolation, so a priced talent can't hide behind an early return.

1. **Shape.**
   - `PROFILES.holypriest` exists: `class == "PRIEST"`, `tree == 2`, `healing == true`, `pctLabel == "healing"`, `spSchool == 2`.
   - `weights` returns `(w, 1000, x)`.
   - `hitp == 0`, `expp == 0`, `sp == 0`, `wanddps == 0`.
   - No weight is NaN or negative.
2. **Reference values.** Mock talents for ForeverDB's 18/33/0: Discipline `00500500133001`, Holy `03505103030121531`.
   - Set `c.level = 60`, `c.heal = 650`, `c.crit = 12`, race Dwarf (no racial scaling), `DB.manaCare = 0.03`, `DB.manaAuto = false`, `c.cal = nil`, no `/us gear`.
   - Dungeon default: `w.heal ≈ 0.506 ± 0.01`. Ratios to `w.heal`, within ±0.05: mp5 1.12, spi 0.75, int 0.74, critr 0.63, haster 0.49, sta 0.30.
3. **Encounter patterns.**
   - Force `CalHook.Ctx` to return `"raid", false`: `w.mp5 / w.heal ≈ 1.27` and `w.spi / w.heal ≈ 0.72`. Assert mp5(raid) > mp5(dungeon), Spirit(raid) < Spirit(dungeon), and `int` unchanged within 1%.
   - A `c.cal` with `ctx = "dungeon"`, `fightLen = 55`, `gap = 35`, `b = 1`: assert `x.horizon ≈ 167.5`, `w.mp5 / w.heal ≈ 1.18`, `w.spi / w.heal ≈ 0.79`. This proves the measured values are used.
   - `gap = 90`: assert `x.enc.pulls == 1` (drinking every fight), and mp5 below its value at gap 35.
4. **Medium mana.** `manaCare = 0.015`: assert `spi > int` and `critr > int`.
5. **Talents on the path.**
   - Spiritual Guidance 0: Spirit drops by exactly `0.25 × 1000 / D`.
   - Meditation 0: Spirit's regen part drops (dungeon: in-combat term ×0.15/0.575).
   - Inspiration 0: `critr` drops by about 36%.
   - Mental Strength 0: `int` drops by 1/1.1.
   - Improved Healing and Litany 0: mp5 drops by 1/1.17.
6. **Leveling.**
   - Level 10, no talents: `x.shares` has only Lesser Heal and Renew, `w.heal > 9`, all finite.
   - Level 30: no Greater Heal or PoM in `x.shares`.
   - Level 40 without the PoM talent: no PoM.
7. **Measured spell mix.** `c.cal.healShare = { Renew = 1 }` with `b = 1`: `x.D ≈ 830 + 650 = 1480`.
8. **healParts.** Returns `D, own` with `0 ≤ own < D`, and `D` equals `x.D`.
9. **Detection** (after `TREES.PRIEST` and `AUTO.PRIEST` are added):
   - 18/33/0 → `ActiveProfile()` returns `"holypriest"`.
   - 31/20/0 → `"discipline"`.
   - 21/30/0 → `"holypriest"`.
   - 0 points → whichever fallback the user picks.
10. **Item check.** One item with "+22 healing, +10 Spirit" scores above one with "+15 Intellect, +10 Stamina". A "+20 Spell Power" item scores the same as a "+20 healing" one.
11. **Static checks.** `check_locals.py` shows no new top-level local.
