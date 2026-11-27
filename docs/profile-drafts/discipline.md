# Discipline Priest profile (`discipline`): research and design

The draft code is `docs/profile-drafts/discipline.lua`: the `PROFILES.discipline` entry, ready to drop in, plus the changes needed outside PROFILES (as comments). Research: 26–27 Nov 2026, Forever client build 1.60.1.71139.

---

## 1. Summary

- **Model:** a multi-spell healer in healing-power units, built like the Holy draft: `D = 1 / Σ sᵢ/(Bᵢ + HP)` with `Bᵢ = base/coefficient`, normalised so that **10 score = 1% more healing**. Shields count as healing.
- **What makes Disc its own model:**
  - Power Word: Shield is about 22% of dungeon healing, but its base is 928 / 0.1 = 9280 healing power. Shields hardly grow with gear, so healing power is worth about 30% less in % than for Holy: D ≈ 2820 against ≈ 1970. **+28 healing ≈ 1%** (Holy: +20).
  - Crit is worth more, through Divine Aegis, Inspiration and the Renewed Hope crit pool: **0.80** healing power per crit rating, against Holy's 0.63.
  - Spirit is worth less, because there is no Spiritual Guidance: **Intellect > Spirit** in every context. Most Disc guides agree.
- **Mana** uses the Holy draft's per-encounter horizon unchanged (section 6.5). A party row is added.
- **Measured spell mix** blends in. If the game's meter leaves shields out, the model's shield share is kept (section 4.6).

Reference result: level 60, 31/20/0, healing power 650, sheet crit 12%, "high" mana. Values are healing power per point; healing power = 1.

| Stat | Dungeon (default) | Raid | Party | Solo |
|---|---|---|---|---|
| mp5 | 1.11 | 1.26 | 0.55 | 0.49 |
| Intellect | 0.78 | 0.81 | 0.72 | 0.71 |
| Spirit | 0.50 | 0.46 | 0.27 | 0.27 |
| Crit rating | 0.80 | 0.91 | 0.59 | 0.50 |
| Haste rating | 0.43 | 0.50 | 0.38 | 0.34 |
| Stamina | 0.30 | 0.30 | 0.30 | 0.50 |
| 1 healing power in score | 0.355 | 0.339 | 0.362 | 0.324 |

---

## 2. Sources (read 26–27 Nov 2026)

| Source | URL | Date | Used for | Trust |
|---|---|---|---|---|
| ForeverDB, Priest talents | https://foreverdb.net/class/Priest/talents | client 71139, 26 Nov | All 18 Disc talent texts at max rank; armory splits (Disc 31/20/0 46%, 33/18/0 12%, 32/19/0 7.1%, 26/25/0 5.9%) | **High** (client) |
| ForeverDB, Priest PvE | https://foreverdb.net/class/Priest/pve | 26 Nov | Disc level-60 priority (PW:S > Penance > Renew > GH > Flash); "PW:S can now always overwrite an existing shield on a target without Weakened Soul"; Improved PW:S 7/14/20%; ForeverDB logs track APS (shield absorbs) separately | High |
| ForeverDB spells | https://foreverdb.net/spell/10901, /spell/1316995 | 71139 | PW:S ranks (44…928, Forever cut 1–2%); Penance rank 4 425 per bolt × 3, 385 mana; ranks at 30/40/50/60 | High (no coefficients shown) |
| wowforeverbuilder, Penance | https://wowforeverbuilder.com/classes/priest/spells/penance/ | — | Penance per bolt 133/208/279/425, **coefficient 0.19 per bolt** | Medium-high (matches SixtySim and the Oct-9 nerf thread: 3 × 0.19 = 0.57, a 2-sec channel) |
| US forums, PW:S scaling | https://us.forums.blizzard.com/en/wow/t/power-word-shield-needs-at-least-50-spell-power-scaling-in-wow-forever/2423211 | Nov | **PW:S coefficient 10%** ("500 spell power adds only 50 to a 928 shield") | Medium (player post, consistent with Classic's 0.1) |
| ConquestCapped, Disc guide / talents / stats | https://conquestcapped.com/guides/wow-forever/wow-forever-discipline-priest-guide/ (and `-talents/`, `-stat-priority/`) | 17 Nov | Builds 31/20/0 (raid) and 33/18/0 (dungeon); Soul Warding −4 s and −15%; Renewed Hope +10% crit and −5 s Weakened Soul; Divine Aegis 15% up to 1200; Twin Disciplines on PW:S, Renew, Penance, Holy Nova; Mental Agility −10% on instants; order HP > Int > Spi ≈ mp5 > crit; Spirit with Meditation 0.31 mp5 while casting | Medium-high |
| **SixtySim, Disc healer and stat weights** | https://sixtysim.com/guides/priest/discipline/ and `/stats/` | 26 Nov, engine 5a8f45e | **Published weights** (see section 7). Their rules: no overheal, shields count in full, nobody takes damage, Inspiration scores 0. Divine Aegis = 5.1% of healing. Forever's **low-rank rule** (Heal rank 2 keeps none of your healing power at 60, rank 3 a quarter) | **High for structure, medium for mana** (wowsims engine with client data, raid-only, no damage intake) |
| wowhandbook, Priest stats | https://wowhandbook.com/classes/priest/stat-priority/ | client 71139 | Disc weights: crit 9.8 per 1%, mp5 0.4, Int 0.2, Spirit 0.15, Sta 0.1 | Low-medium (no method shown) |
| Forever Sixty, Disc | https://foreversixty.gg/guides/priest/discipline | 17 Nov | Weights mp5 1.00, Int 0.43, HP 0.43, Spi 0.36, crit 0.27 (a mana-limited sim) | Low-medium |
| ForeverDB healer sim, Disc | https://foreverdb.net/sim/priest/discipline | 26 Nov | 180 s raid-tank profile, solo build: weights negative or noise (Int −5.8, mp5 −7.7) | **Not used** (noise, and the wrong build) |
| MythicSim | https://mythicsim.com/wow-forever/bis/discipline-priest, `/stat-priority` | engine a667dce | Healer HPS uses overheal from level-30 logs; **no Disc stat weights published** (the stat-priority page lists damage specs only) | Context only |
| Icy Veins, Disc stats | https://www.icy-veins.com/wow-forever/discipline-priest-healer-pve-stat-priority | 22 Nov | Order HP > mp5 > Int > Spirit > crit; regen `(12.5 + Spi/4) × 0.5` while casting with Meditation | Medium |
| Wowhead, Disc stats | https://www.wowhead.com/forever/guide/classes/priest/discipline/stat-priority-pve-healer | 30 Oct | HP > Int > Spirit > crit (pre-launch, speculative); the page body doesn't render, so taken from the search snippet | Medium-low |
| Wowhead, Disc talents | https://www.wowhead.com/forever/guide/classes/priest/discipline/talent-builds-pve-healer | 23 Nov | Page body doesn't render; not used | — |
| wowfdb / foreverwow / aotc.gg | wowfdb.com/classes/priest/discipline/, foreverwow.com/class-guides/priest/discipline/, aotc.gg/forever/priest/discipline | Nov | Orders: HP > Int > mp5 > Spi > crit; HP > Spi > Int > mp5; usage HP > Int > SP > Spi | Low (orders only) |
| HealerStatWeights Forever (CurseForge) | https://www.curseforge.com/wow/addons/healerstatweights-forever | 22 Nov | Reads effective healing per spell from Blizzard's meter and prices Divine Aegis, which suggests the meter shows shields | Medium (indirect) |
| warcraft.wiki.gg, Enum.DamageMeterType; ClassicAPI Totals.cpp | https://warcraft.wiki.gg/wiki/Enum.DamageMeterType | — | `Absorbs = 4` is its own type; retail stores HealingDone as "HealingAndAbsorbs" | Medium |

**November hotfixes:** no Disc numbers changed. Penance's nerf was a beta change (8–9 Oct: coefficient 0.285 → 0.19 per bolt). Power Infusion was fixed on 9 Nov (it faded early on others). Dark Inspiration no longer stacks from several priests (16 Nov). None of these moves a weight.

---

## 3. Where sources disagree

| Question | A | B | Used | Why |
|---|---|---|---|---|
| Int vs Spirit | CC, Wowhead, wowfdb, aotc: Int > Spirit | foreverwow: Spirit > Int; IV: mp5 > Int > Spirit | The model decides: **Int > Spirit** everywhere | No Spiritual Guidance for Disc; Spirit's regen half is the same as Holy's |
| mp5 rank | IV: 2nd; ForeverSixty: 1st | CC: about equal to Spirit; Wowhead: unlisted | mp5 is first per point at high mana care | Every source agrees mp5 > Spirit per point (CC: 1 mp5 ≈ 3 Spirit while casting) |
| Crit | wowhandbook: 2nd; CC: "worth more to Disc than any other healer" | IV, CC lists: last | Crit rating 0.80 (dungeon), above Int at medium mana | DA + Inspiration + Renewed Hope; SixtySim's per-1% crit is reproduced (section 7) |
| Penance rank 1 base | ForeverDB talent text 126 | wowforeverbuilder 133, wowfdb 134 | 133 | Two sources out of three; it changes D at 30 by under 1% |
| Twin Disciplines on Penance (a channel) | CC, SixtySim: yes | the talent text says "instant cast spells" | Yes (PW:S, Renew, Penance) | Two independent sources; ±5% on one share barely moves anything |
| PW:S coefficient | Forum: 10% | no client figure published | 0.1 | Classic's value and the forum's arithmetic agree; open question 1 |

---

## 4. Mechanics (Forever)

### 4.1 Talents priced (reference 31/20/0, ConquestCapped's raid build)

- **Discipline:** TD 5, MS 5, Meditation 3, IPWS 3, IF 1, SW 1, MA 3, Penance 1, RH 5, DA 3, PI 1.
- **Holy:** Holy Specialization 5, Divine Fury 5, Inspiration 3, Improved Renew 3, Improved Healing 3, Blessed Recovery 1.

| Talent | Forever value | Used as |
|---|---|---|
| Improved Power Word: Shield (3) | +7/14/20% absorb | PW:S share (linear 20%·r/3, because `c.t` can be fractional) |
| Twin Disciplines (5) | +5% to instants | PW:S, Renew and Penance shares |
| Soul Warding (1) | PW:S −4 s cooldown, −15% mana | PW:S share × (0.9 + 0.1·SW); PW:S cost |
| Renewed Hope (5) | +10% crit on Flash/LH/Heal/GH/Penance on a target with Weakened Soul; −5 s Weakened Soul per heal | crit (+2%/rank × `ws`); more shields: rate `1 + 0.5·r·n/15` |
| Divine Aegis (3) | non-periodic crits shield 15% of the heal (cap 1200) | crit bonus +0.075·r·daEff |
| Penance (1) | 3 bolts, 19% each, 12 s cooldown | a spell in the mix from 30 |
| Meditation (3) | 17/33/50% regen while casting | Spirit, in combat |
| Mental Strength (5) | +10% Intellect | Intellect multiplier |
| Mental Agility (3) | −10% Smite, Holy Fire, instants | PW:S and Renew cost |
| Improved Healing (Holy, 3) | −15% LH/Heal/GH/Penance/PoM | cost |
| Improved Renew (Holy, 3) | +15% Renew | Renew share |
| Divine Fury (Holy, 5) | −0.5 s Heal/GH | main-heal share |
| Inspiration (Holy, 3) | non-periodic crit: +25% armor for 15 s | crit (tank damage avoided) |
| Holy Specialization (Holy, 5) | +5% Holy crit | already in the sheet crit (`spSchool = 2`) |
| Spirit Tap (Shadow, leveling) | ×2 Spirit 15 s after kills | Spirit, uptime measured (WATCH) |

**Not priced (with reasons):**
- Inner Focus: one free spell plus 25% crit per 3 min. A flat mana gain that doesn't change any per-point weight.
- Power Infusion: a uniform ×1.2 for 15 s, which cancels.
- Power in Light, Holy Precision, Wand Specialization: damage.
- Silent Resolve, Martyrdom, Improved Inner Fire, Improved Mana Burn: no healing.
- **Grace is not in Forever's tree.**
- **Divine Spirit** is now a trainer spell at 30 (no longer a talent). It is a flat +Spirit buff, so it raises your totals but not what one more point of Spirit is worth. Human's +10% Spirit is applied by `Weights()`.

### 4.2 Spells

| Spell | Ranks (level: base) | Coefficient | Own base B at 60 |
|---|---|---|---|
| Power Word: Shield | 6:44 … 60:928 (10 ranks) | 0.1 (open question 1) | 9280 |
| Penance (per bolt, ×3) | 30:133, 40:208, 50:279, 60:425 | 0.19 per bolt | 2237 |
| Renew | as Holy (60: 830) | 1.0 | 830 |
| Greater Heal | as Holy (60: 1960) | 0.857 | 2287 |
| Flash Heal | as Holy (56: 825) | 0.429 | 1923 |
| Prayer of Healing | as Holy (60: 583) | 0.286 | 2038 |
| Heal / Lesser Heal | as Holy | 0.857 / 0.429–0.714 | (main heal before 40 / 16) |

### 4.3 Absorbs and Weakened Soul
- A shield can't crit and doesn't feed Divine Aegis.
- With Renewed Hope, every direct heal on the shielded target cuts 5 s off Weakened Soul. With about 4 heals on the tank per 15 s, the tank could be re-shielded every ~6 s. The model assumes half those openings are used (shield share ×1.67 at 5/5 against 0/5).
- **Overwriting:** Blizzard's change lets a new PW:S replace a still-standing shield on a target without Weakened Soul. Pre-shielding is therefore safe, but the unused part of the old shield is lost. That only lowers the shield's *effective* share, which is what the share table describes (and what measured data replaces). It needs no separate term. Divine Grace (Human) removes Weakened Soul once per 10 min: negligible.

### 4.4 Crit
- Heals crit for 150%, and Renew can crit.
- Divine Aegis adds 15% of the crit heal (1.5 × 15% = 22.5% of a normal heal) as a 12 s shield. This applies to non-periodic crits only.
- Renewed Hope's +10% applies to Flash, LH, Heal, GH and Penance (not PoH) on a target with Weakened Soul.
- Inner Focus's +25% is ignored.

### 4.5 Mana regeneration
Same as the Holy draft:
- Spirit regenerates `12.5 + Spirit/4` per 2 s, which is 0.125 mana per second per point, in full past the five-second rule.
- Meditation keeps 17/33/50% of it while casting.
- mp5 always ticks.
- Intellect gives 15 mana.

Icy Veins and ConquestCapped quote the same formula. It is Classic's formula and isn't in the client.

### 4.6 Does the game expose absorbs to the addon?
- **The combat log does,** but addons can't read it. ForeverDB's uploaded logs report APS separately.
- **The built-in meter has `Enum.DamageMeterType.Absorbs = 4`.** Retail's meter stores HealingDone as "HealingAndAbsorbs" (ClassicAPI's reimplementation of the retail rules). HealerStatWeights Forever prices Divine Aegis from the meter. So PW:S and Divine Aegis probably appear under HealingDone by spell name, but this is **unverified on Forever**.
- **How the addon reads it:** `HealType()` takes the first enum key containing "heal" in `pairs()` order, which is HealingDone or Hps. Both probably carry the same spell totals.
- **The profile is robust either way:**
  - If `healShare` contains "Power Word: Shield", the measured mix is used in full.
  - If it doesn't, the model's shield share is kept and only the split among the other heals is measured.
  - Divine Aegis is excluded from the shares, because it is a by-product of crits.
- Outside change 9 makes HealType explicit and adds Absorbs if needed.

### 4.7 Racials
- Human: Spirit ×1.1 in `Weights()`.
- Gnome: Expansive Mind, Intellect bonus in `Weights()`.
- Undead: Dark Sacrifice, negligible.

Nothing else is stat-related.

---

## 5. Code study (what the profile relies on)

- **From `GetChar`:** `c.level, c.heal` (GetSpellBonusHealing), `c.crit` (the Holy school crit, `spSchool = 2`), `c.armor`, `c.t`, `c.cal`.
- **Fields of `c.cal`:** `ctx, b, fightLen, gap, healShare[name], healScales, buffs`.
- **No new stat key** and no new top-level local.
- `healParts(c)` returns `D, own` for TabCharacter.
- `INFO.discipline` is required (outside change 6).
- **`Weights()` afterwards:** no school remix (`w.sp = 0`), Human ×1.1 on Spirit, Gnome Intellect, overrides.
- The Holy draft's TREES.PRIEST is reused unchanged (its 18 Disc names match the client list).
- The context comes from `cal.ctx`, else `c.ctx` (the future Cal.ENC), else a non-auto `CalHook.Ctx("discipline")` pick, else **dungeon**.
- `/us gear` accepts only solo, dungeon and raid today. The `party` row is ready for phase 2 of the context plan.

---

## 6. Derivation

### 6.1 Healing base D
`D = 1/Σ sᵢ/(Bᵢ+HP)`, with shares `sᵢ` of effective healing. Talents scale each share relative to the reference ranks the table describes, so at 31/20/0 the shares are exactly the table's. Spells without a rank at your level drop out, and the rest are renormalised.

Dungeon reference, HP 650:

| Spell | s | B+HP | s/(B+HP) |
|---|---|---|---|
| PW:S | 0.22 | 9930 | 2.22e-5 |
| Penance | 0.16 | 2887 | 5.54e-5 |
| Renew | 0.18 | 1480 | 12.16e-5 |
| Greater Heal | 0.30 | 2937 | 10.21e-5 |
| Flash Heal | 0.08 | 2573 | 3.11e-5 |
| PoH | 0.06 | 2688 | 2.23e-5 |
| **Sum** | 1 | | 35.48e-5 → **D = 2819** |

Shares by context (G, judgment from the priority lists):

| | PW:S | Penance | Renew | main | Flash | PoH |
|---|---|---|---|---|---|---|
| raid (tank) | .20 | .14 | .12 | .42 | .08 | .04 |
| dungeon | .22 | .16 | .18 | .30 | .08 | .06 |
| party | .30 | .10 | .25 | .15 | .15 | .05 |
| solo (self) | .45 | .10 | .25 | .05 | .15 | 0 |

Sensitivity: if PW:S really scaled at 0.3, D would drop about 9%, to ≈ 2555. PW:S share 0.22 → 0.35 raises D about 8%.

### 6.2 Healing power and spell power
- `heal = healScales` (1 for a priest).
- `sp*` = 0. A "+X Spell Power" line is counted through `heal`.

### 6.3 Crit
`critPct = D/100 · [ s_RH · CritMul(bD, crit + 2·RH·ws) + s_PoH · CritMul(bD, crit) + s_Renew · CritMul(bR, crit) ] + Inspiration`

- `bD = 0.5·critEff + 0.075·DA·daEff = 0.3 + 0.18 = 0.48` (critEff 0.6, daEff 0.8).
- `bR = 0.3`.
- RH adds 7 points of crit at dungeon `ws` 0.7.
- **Inspiration** uses the Holy draft's formula: `D · 0.01·n(1−q)^(n−1) · armorSaved · tank · phys · s_direct`, with n = 6 heals per 15 s (Penance bolts count) and the tank at 110 armor per level against mobs 2 levels up.
- Dungeon result: 1% crit = 8.9 direct + 2.3 Inspiration = **11.2 healing power**. Crit rating is 11.2 / 14 = **0.80**, and Intellect's crit part is 11.2 / 59.5 = 0.19.
- Without DA, crit rating drops to 0.61. Without Inspiration, it drops to 0.64.
- Unlike the Holy draft, where `CritMul` divides by the gross 0.5, here it divides by the effective bonus (output = H(1 + q·b)). That is slightly more correct, and the difference is under 2%.

### 6.4 Mana efficiency
`cost = 1 − Σ (mana share_i · saving_i)`, where:
- the mana share is `sᵢ·mpeᵢ / Σ`;
- the PW:S saving is `1 − (1 − 0.15)(1 − 0.10) = 0.235`;
- Renew 0.10; GH, Heal, LH and Penance 0.15.

Dungeon: cost 0.86, so `mana = manaW / 0.86`.

### 6.5 Horizon and mana stats (the Holy draft's, unchanged)
- `H = pulls·fight + (pulls − 1)·gap`. `pulls` shrinks toward 1 as the gap grows from 20 to 60 s (drinking).
- Measured `fightLen` and `gap` are blended with `Mix(default, measured, cal.b)`, as the brief asks (the Holy draft replaces them outright).
- Per point over H:
  - Intellect: 15 × 1.1 mana, plus its crit part.
  - mp5: H/5 mana.
  - Spirit: `0.125 × [pulls·fight·(out5 + (1 − out5)·med)·tap + (pulls − 1)·max(gap − 3, 0)]` mana, plus 0.05.
- **Raid with a measured 180 s fight: H = 180, so mp5 = 36 × mana.** That is the old `manaW × 36` times the efficiency factor 1/cost.

I didn't find a reason to change the horizon for Disc. It describes the encounter, not the spec. Disc's cheaper spells are in `cost`.

### 6.6 Haste, Stamina, armor
- **Haste:** `D/100 · 0.5 · (castShare + 0.3·(1 − castShare)) · (1 − 0.5·min(manaW/0.03, 1)) / ratingPer(10)`. Instants only gain through the GCD. Reference: 0.43 (high), 0.64 (medium).
- **Stamina:** 0.3. Solo it is 0.5 and armor counts in full (you are the one being hit) (G).

---

## 7. Comparison with published weights

Reference: level 60, 31/20/0, HP 650, sheet crit 12%, non-Human. Values are healing power per point.

| Stat | Model dungeon high | Model raid high | Model raid med | Model raid low (0.005) | SixtySim 1 min | SixtySim 2 min | SixtySim 3 min | wowhandbook | ForeverSixty (÷HP) |
|---|---|---|---|---|---|---|---|---|---|
| Healing power | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 |
| mp5 | 1.11 | 1.26 | 0.63 | 0.21 | 0.20 | 1.09 | 1.93 | 0.40 | 2.33 |
| Intellect | 0.78 | 0.81 | 0.52 | 0.33 | −2.91 (noise) | 0.91 | 1.73 | 0.20 | 1.00 |
| Spirit | 0.50 | 0.46 | 0.26 | 0.12 | 0.06 | −0.48 (noise) | 0.63 | 0.15 | 0.84 |
| Crit rating | 0.80 | 0.91 | 0.91 | 0.91 | 1.18 | 1.06 | 1.03 | 0.70 | 0.63 |
| Haste rating | 0.43 | 0.50 | 0.75 | 0.92 | 2.66 | 0.61 | 0.54 | — | — |

Orders: ConquestCapped HP > Int > Spi ≈ mp5 > crit. Icy Veins HP > mp5 > Int > Spi > crit. Wowhead HP > Int > Spi > crit. wowfdb HP > Int > mp5 > Spi > crit. The model (dungeon, per point) gives mp5 > HP > crit ≈ Int > Spirit > haste.

**Gaps over 15%, explained:**

1. **Crit vs SixtySim 1 min (−23%).** SixtySim counts no overheal and no shield waste, and its target never takes damage. Running the model on SixtySim's own terms (critEff 1, daEff 1, GH 84%, Penance 5%, Renew 11%, crit 18.8%, no Inspiration) gives **16.4 healing power per 1% crit against SixtySim's 16.5**. The structure matches, and the gap is the overheal assumption. Against the 2–3 min runs the model is within 12–14%.
2. **mp5 and Intellect vs SixtySim 3 min (mp5 1.93, Int 1.73).**
   - A 3-minute pre-raid sim runs dry, so mana is worth more than the addon's top `manaW` of 0.03 (it implies about 0.046).
   - The ratios are the fairer check. Spirit/mp5 is 0.33 for SixtySim against 0.37 in the model, which agrees. Int/mp5 is 0.90 against 0.64, which doesn't.
   - SixtySim's Intellect carries Kings and Arcane Intellect (+20% rather than +10%). Mana arriving from mp5 late in a fight also goes unspent in a sim, while Intellect's mana is spent first. The model counts all regen inside the horizon.
   - So in raid, Intellect may be about 25% under-weighted relative to mp5 (open question 3).
3. **SixtySim 1-min haste (2.66).** That is a fight where mana never limits. The model's "low" mana setting gives 0.92 because haste is halved for reactive overheal (Holy's K.haste). A sim with zero damage intake has no overheal, so that factor doesn't exist there.
4. **wowhandbook** (mana stats 0.15–0.4) corresponds to manaW ≈ 0.01, between low and medium. Its crit (0.70) is 13% under the model's dungeon value.
5. **ForeverSixty** (mp5 2.33) is a mana-starved fight. Its Spirit/mp5 ratio is 0.36, against the model's 0.37–0.45. Its crit of 0.63 has no Inspiration; the model without Inspiration gives 0.64.
6. **The ForeverDB sim** is not compared: its weights are negative noise, and it uses a solo build.

**Disc vs Holy** (both dungeon, high, in healing-power units):
- Spirit: 0.50 for Disc against 0.75 for Holy.
- Crit rating: 0.80 against 0.63.
- Intellect: 0.78 against 0.74.
- mp5: the same (1.11 against 1.12).
- 1 healing power: 0.355 score against 0.506.

---

## 8. Encounter contexts and leveling

| Context | fight / gap / pulls / out5 | H (s) | S/G | mp5 | Spirit | Int | Crit rating |
|---|---|---|---|---|---|---|---|
| raid | 180 / 0 / 1 / 0.05 | 180 | G (180 = the old 36) | 1.26 | 0.46 | 0.81 | 0.91 |
| dungeon (default) | 40 / 20 / 3 / 0.15 | 160 | G | 1.11 | 0.50 | 0.78 | 0.80 |
| party | 20 / 10 / 3 / 0.25 | 80 | G (context plan) | 0.55 | 0.27 | 0.72 | 0.59 |
| solo | 25 / 25 / 2→1.875 / 0.30 | 69 | G | 0.49 | 0.27 | 0.71 | 0.50 |
| measured dungeon 55 s / 35 s, b = 1 | pulls 2.25 | 167.5 | measured | 1.17 | 0.53 | 0.78 | 0.80 |
| measured gap 90 s | pulls 1 | 40 | measured | 0.28 | — | — | — |

The other context fields (shares, tank, ws, n, mob, sta) are in the .lua. All are G.

Leveling (dungeon pattern, high mana; healing-power units):

| Level, build | D | 1 HP in score | mp5 | Int | Spirit | Crit rating | Mix |
|---|---|---|---|---|---|---|---|
| 10, no talents | 119 | 8.4 | 0.96 | 0.58 | 0.25 | 0.55 | LH .57, Renew .28, PW:S .15 |
| 20, TD5 / IPWS3 / Med1 | 312 | 3.2 | 0.96 | 0.51 | 0.31 | 0.24 | Heal .43, Renew .27, PW:S .17, Flash .14 |
| 30, 21/0/0 shield-and-Penance | 656 | 1.52 | 1.00 | 0.59 | 0.45 | 0.28 | Heal .31, Penance .20, Renew .19, PW:S .13 |
| 30, same, solo | 667 | 1.50 | 0.45 | 0.60 | 0.26 | 0.22 | PW:S .35, Renew .28, Flash .19 |
| 60, 31/20/0 | 2819 | 0.355 | 1.11 | 0.78 | 0.50 | 0.80 | section 6.1 |

At low levels shields are a small share, because without Renewed Hope and Soul Warding you shield less often. Healing power is worth far more per point. Meditation lifts Spirit sharply from 20 to 30.

Talent toggles at 60 (dungeon):
- DA 0 → crit 0.61.
- Inspiration 0 → crit 0.64.
- Meditation 0 → Spirit 0.28.
- Mental Strength 0 → Int 0.71.
- RH 0 → D 2590, crit 0.93.
- IPWS 0 → D 2744.
- Improved Healing 0 → mp5 1.03.

---

## 9. Detection

`AUTO.PRIEST = { "discipline", "holypriest", "shadow" }`, with TREES.PRIEST from the Holy draft (required).
- Every common Disc split (31/20, 33/18, 32/19, 26/25, 31/19) → discipline.
- Holy's 21/30 → holypriest.
- Ties go to tree 1.
- The 0-point fallback is the Holy draft's open decision (Holy or Shadow); Discipline isn't a candidate.

---

## 10. Changes outside PROFILES (also at the bottom of the .lua)

1. ORDER and AUTO.PRIEST: as the Holy draft.
2. TREES.PRIEST: the Holy draft's list, unchanged (required).
3. `CalHook.Ctx`: the Holy draft's one-liner (optional; without it the context falls back to dungeon).
4. TALENT_CHECKS.PRIEST: 5 more rows (IPWS 20, Mental Agility 10, Soul Warding 15, Renewed Hope 10, Divine Aegis 15).
5. **INFO.discipline (required)**: text in the .lua.
6. Cal WATCH: `discipline = { { "player", "Spirit Tap" } }`.
7. TabCharacter: use `prof.healNote` (Holy draft change 6; Disc supplies its own).
8. Optional: `SET_HINT.discipline = { "heal", "disc", "shield" }`.
9. Recommended: make `HealType()` use `M.HealingDone` explicitly, and add `M.Absorbs` into `s.heal` if HealingDone turns out to exclude shields (verify first, section 4.6).

No shared helper changes, no new stat key, no new top-level local.

## 11. Issues seen elsewhere (for the lead; not fixed)

1. **Holy draft, Heal rank 4 at 60.**
   - SixtySim and ForeverSixty report Forever's low-rank rule: at 60, Heal rank 2 keeps none of your healing power, rank 3 a quarter, and rank 4 "only part".
   - The Holy draft prices Heal rank 4 at its full 0.857 with a 15% share at 60, which overstates healing power's value a little.
   - The Disc draft uses no Heal at 40+.
2. **`HealType()` is nondeterministic** (`pairs()` order; see 4.6).
3. **Inherited from the Holy draft:** gear-set `c.heal` adds `d.heal + d.sp` (double count), and the Gnome Intellect bonus is in the wrong units for normalised profiles.

---

## 12. Open questions and confidence

1. **PW:S coefficient (0.1) and whether it uses healing or spell damage.** This moves D by up to about 9% (section 6.1).
   - *Check:* the PW:S tooltip with and without a +healing item.
2. **The shield share and whether the meter reports absorbs.** The 0.22 dungeon share is a judgment.
   - *Check:* run `Cal.Probe` on the HealingDone type after a dungeon and look for "Power Word: Shield" and "Divine Aegis".
3. **Mana scale.** Int against mp5 in raids may be about 25% low compared with SixtySim; the horizon itself is the Holy draft's.
4. **Crit inputs:** critEff 0.6, daEff 0.8, `ws`, `n`, and tank armor. Divine Aegis may be based on effective rather than total healing.
5. Penance rank-1 base (126–134), and Twin Disciplines on Penance.

| Part | Confidence |
|---|---|
| Talent names and values, spell ranks (client) | High |
| Penance coefficient | Medium-high |
| PW:S coefficient | Medium |
| Structure (harmonic D, crit terms, horizon) | High |
| Healing power, crit | Medium-high (SixtySim reproduced on its own terms) |
| Int / Spirit / mp5 relative | Medium |
| Spell shares, absorb visibility | Medium-low |
| Haste | Low |

---

## 13. Proposed acceptance criteria (player terms; for QA to turn into a test, nothing written to `tests/`)

Use the real `Weights("discipline", PROFILES.discipline, c)` path. Reference character: Dwarf, level 60, 31/20/0, `c.heal = 650`, `c.crit = 12`, manaCare 0.03, no `c.cal`, no `/us gear`.

1. **Healing power.** A Disc priest at 60 sees +28 healing ≈ +1% (10 score): `w.heal ≈ 0.355 ± 0.01`. A Holy priest with the same numbers sees ≈ 0.506.
2. **Default (dungeon) ratios to `w.heal`, within ±0.05:**

   | mp5 | Int | Spirit | Crit rating | Haste rating | Stamina |
   |---|---|---|---|---|---|
   | 1.11 | 0.78 | 0.50 | 0.80 | 0.43 | 0.30 |

   `hitp`, `expp`, `sp` and `wanddps` are 0, and no weight is NaN or negative.
3. **Int vs Spirit.** For the same item in its "+18 Intellect" and "+18 Spirit" versions, the Disc priest prefers the Intellect one by about 5 score (non-Human), while a Holy priest scores them about even.
4. **Crit.** Disc values crit rating above Holy (0.80 against 0.63 per point, in healing power). With Divine Aegis at 0 it drops to about 0.61.
5. **Raid.** With the context forced to raid: `x.horizon == 180`, and `w.mp5 / w.heal ≈ 1.26`. A measured raid with `fightLen = 180, b = 1` gives `x.horizon == 180`, so `mp5 = 36 × manaW / x.cost`.
6. **Measured dungeon** (55 s fights, 35 s gaps, b = 1): `x.horizon ≈ 167.5`, `w.mp5/w.heal ≈ 1.17`, `w.spi/w.heal ≈ 0.53`. With a 90 s gap: `x.enc.pulls == 1`.
7. **Absorbs.**
   - `c.cal.healShare = { ["Greater Heal"] = 0.6, Renew = 0.4 }` with b = 1 and no shield entry: `x.shares["Power Word: Shield"]` stays at its model value (0.22).
   - The same plus `["Power Word: Shield"] = 0.5` (renormalised): the shield share becomes the measured one.
8. **Leveling.**
   - Level 10 with no talents: only Lesser Heal, Renew and PW:S, and `w.heal > 8`.
   - Level 30: Penance appears (with the talent) and no Greater Heal.
   - Level 40+: Greater Heal is the main heal and Heal is gone.
9. **Detection:** 31/20/0 → "discipline", 26/25/0 → "discipline", 21/30/0 → "holypriest".
10. `healParts` returns `D, own` with `0 ≤ own < D` and `D == x.D`. `INFO.discipline` exists. `check_locals.py` shows no new local.
