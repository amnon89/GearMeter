# Fury Warrior profile (`fury`): research and design draft

> Landed in #226 (`PROFILES.fury`). Differences from this draft: the hit table, fight length, Charge Rage, Rage from being hit and Whirlwind targets come from a per-encounter `enc` table (raid at 60 / solo below, measured fight length blended with `Mix`); the raid row gives this draft's numbers unchanged. The profile is named "Fury Warrior". TALENT_CHECKS rows and armor penetration are not done. See `QUEUE.md`.

Draft for review. The code is in `docs/profile-drafts/fury.lua`. Nothing in the
addon, the tests or the tools was changed. Research date: 26 Nov 2026 (live client
1.60.1.71139, after the Nov 16-23 hotfixes).

## 1. Summary

- **Approach:** a mechanics model of single-target, level 63 raid-boss damage.
  - It covers white swings with both hands, Bloodthirst, Whirlwind, Heroic Strike
    on spare Rage, Execute and Deep Wounds.
  - It runs on Forever's normalized Rage: Rage comes from landed swings and doubles
    on crits.
  - Every weight is a finite difference of that model, divided by the value of
    1 Attack Power, so weights are in AP units like the other melee profiles.
- **Talents:** read with `c.t("…")` using the Forever names, so a half-built tree
  works.
- **Levels:** works at every level. Below 60 it uses the same-level hit table,
  extra Rage from being hit, and the trained ability ranks.
- **Result** at the reference character (Str = 1, per 1%):
  - Crit 18.9, Expertise 14.9, Hit 13.8, Haste 8.5
  - Agility 0.96, AP 0.50
  - Main-hand DPS 3.6, off-hand DPS 2.4
- **Against MythicSim** (the most rigorous published set): hit, expertise and haste
  are within 5%. AP is +11% (Blessing of Kings, explained below). Crit is +32% at
  30% sheet crit and −11% at 37% sheet crit. The crit difference is the white-swing
  crit cap (section 6).

## 2. Sources

| # | Source | Date | What it gave | Trust |
|---|---|---|---|---|
| S1 | MythicSim Fury stat priority, https://mythicsim.com/wow-forever/stat-priority/warrior | pinned 24 Nov 2026 (engine a667dce84, client 1.60.1.70707) | Numeric EP (Str = 1, per rating point): Exp 1.53, Hit 1.33, Crit 1.02, Haste 0.87, Agi 0.80, AP 0.45, ArP 0.19. Caps: 8% / 27% DW / 6.5% exp. Measured on 17/32/2 with full raid buffs; the page says "being measured again" on 18/31/2. | **Highest.** Forever-specific engine, explicit method and error bars, open source. |
| S2 | MythicSim tier list and Warrior pages, https://mythicsim.com/wow-forever/tier-list, https://mythicsim.com/wow-forever/warrior | 26 Nov 2026 | Reference build 18/31/2 at about 1,001 DPS; weapon specializations replaced by Weaponmaster; Improved Battle Shout baseline. | High |
| S3 | MythicSim pre-raid BiS talents (search extract of https://mythicsim.com/wow-forever/bis/warrior) | Nov 2026 | Exact 18/31/2 ranks (see section 5). | High |
| S4 | MythicSim Forever engine source, https://github.com/sage3648/mythicsim-forever-engine (`src/classes/warrior/talents/{flurry,unbridled_wrath,reckless_swings,weaponmaster,deep_wounds,enrage,blood_craze,bloodthrill}.rs`, `spells/{bloodthirst,whirlwind,execute,death_wish}.rs`, `prepare/{talent_ranks,trees_20261104,spell_data}.rs`) | main, read 26 Nov 2026 | Forever rules with combat-log evidence. Every white swing spends a Flurry charge whatever its outcome. Flurry is 10/20/30% over 3 ranks. Improved Whirlwind is −1/−2 s and +15/30% to the closest target. Reckless Swings: 4 charges × 5 Rage, 15 s cooldown, 25% base health. Unbridled Wrath and Reckless Swings proc from HS/Cleave since 16 Nov. Execute is 600 + 15/Rage with no AP. Deep Wounds uses the weapon's average base damage (no AP) and ignores armor. Bloodthirst is 45% AP + 48. | High |
| S5 | wowsims/forever, https://github.com/wowsims/forever: `sim/warrior/talents_fury.go`, `sim/core/rage.go`, `sim/core/target.go`, `sim/core/spell_outcome.go` | master, read 26 Nov 2026 | Rage: 3.46 × weapon speed per main-hand hit, 4.5 for a two-hander, off hand halved, crit +100%, DWS off-hand Rage multiplier. Hit table: miss 5% + 0.2% per skill point over 10, +19% when dual-wielding. Dodge 5% + 0.1%/pt. Glancing 10% + 2%/level-step (40% vs 63) at 0.55–0.75 damage. Crit suppression 0.2%/skill point (3% vs 63). | High (S4 started as a port of it) |
| S6 | WoW Handbook Warrior talent reference, https://wowhandbook.com/talents/warrior | client 1.60.1.71139, page updated 25 Nov 2026 | Max-rank values for every talent: Cruelty 5%, Unbridled Wrath 60% for 1 Rage, Furious Precision +10% off-hand hit, DWS +25% OH damage and +50% OH Rage, Flurry 30%, Improved Whirlwind −2 s/+30%, Impale +20% ability crit bonus, Deep Wounds 60%, Improved Heroic Strike −3, Improved Execute −5, Death Wish 20%, Enrage 10%, Weaponmaster 5%/15%/5%. | High for talent text |
| S7 | WoW Handbook Fury BiS and weights, https://wowhandbook.com/bis/warrior/fury | client 1.60.1.71037 | Weights (AP = 1): Crit 40.88/1%, Hit 22.9/1%, Agi 2.25, Str 2.2, Sta 0.4, Weapon DPS 14. Pre-raid sheet: Str +142, Agi +104, AP +68, crit +8.5%, hit +6.8%. | Low for weights (a generic formula with no method given; the same 14/DPS for every weapon); good for the gear sheet |
| S8 | Mobalytics Fury guide, https://mobalytics.gg/wow-forever/classes/fury-warrior-guide | undated | Pre-raid EP (AP = 1, per rating point): MH DPS 10.66, hit to 8% 4.16, crit 3.33, OH DPS 3.24, Agi 2.67, hit past 8% 2.59, haste 2.38, Str 2.20, exp 1.75, ArP 0.39. White crit cap formula using 4.8% suppression. | **Low-medium.** The page returns HTTP 403 to fetches, so these numbers come from the search-engine extract only. No method is given, and the 4.8% suppression is the Classic value, not Forever's 3%. |
| S9 | Icy Veins Fury stat priority, https://www.icy-veins.com/wow-forever/fury-warrior-melee-dps-pve-stat-priority | updated 4 Nov 2026 | Order: Weapon DPS > Hit > Expertise > Crit > Strength. 27% DW cap, 6.5% expertise, normalized Rage, crit doubles Rage, 20 Agi per 1% crit, Str = 2 AP. | Medium (no numbers) |
| S10 | Icy Veins talents and rotation, https://www.icy-veins.com/wow-forever/fury-warrior-melee-dps-pve-spec-builds-talents, https://www.icy-veins.com/wow-forever/fury-warrior-melee-dps-pve-rotation-cooldowns-abilities | 16 Nov 2026 | 18/31/0 build. Priority WW > BT > Execute > Reckless Swings > Berserker Rage > (Overpower, Rend, Hamstring) > HS above 65 Rage. HS replaces the swing and costs its Rage. | Medium-high |
| S11 | Icy Veins DB spell pages, https://db.icy-veins.com/wow-forever/spells/{23894,23584,1323963,12319,12322,16493,12834,12320,12328,1310315,1680,1290261,12317} | read 26 Nov 2026 | Tooltips: Bloodthirst rank 4 is 45% AP + 48 and 30 Rage. Whirlwind 25 Rage, 10 s cooldown. Flurry changed from 5% to 10% per rank in build 70755. Improved Whirlwind replaced Raging Blows. | High |
| S12 | Blizzard, WoW: Forever Hotfixes, https://news.blizzard.com/en-us/article/24315281/wow-forever-hotfixes-november-16-2026 (and the 19/20/23 updates of the same post) | 16-23 Nov 2026 | Windfury Totem extra attacks now generate Rage, respect armor and have an internal cooldown. Unbridled Wrath and Reckless Swings now proc from Cleave and HS. "Fixed an issue where Flurry stacks were consumed by Cleave or Heroic Strike." From Nov 13, only the main-hand strike of Whirlwind and Mutilate can proc Windfury. | Authoritative for intent |
| S13 | ConquestCapped Fury guide, https://conquestcapped.com/guides/wow-forever/wow-forever-fury-warrior-guide | updated 24 Nov 2026 | Hit to 8% > Crit > Expertise to 6.5% > Str > Agi > Haste. Ability crits at 220% (Impale). Expertise only on rare items. | Medium (no numbers) |
| S14 | mmonster Fury guide, https://mmonster.co/wow-forever/guides/warrior/fury | updated 24 Nov 2026 | Caps 8% / 27% at 63 and 5% / 24% at the same level. "A queued Heroic Strike no longer raises your off-hand hit chance." Racials (Oct 26): Human +1% crit, Dwarf +1% hit, Orc no crit racial. | Medium |
| S15 | Wowhead Forever Fury guide, https://www.wowhead.com/forever/guide/classes/warrior/fury/overview-pve-dps | updated 22 Nov 2026 | **Not usable:** the guide body is rendered by JavaScript and the fetch returned only the page shell. | n/a |

Sites the brief named that I could not use:
- **SixtySim and Warcraft Tavern:** nothing Fury-specific with numbers turned up in
  search. Warcraft Tavern's general stats page only covers the basics.
- **wowforeversim.com:** pre-beta data from 15 Sep 2026 and no published Fury
  weights, so it is not used.

### Where sources disagree

1. **Heroic Strike and Flurry.**
   - Blizzard (S12) says HS and Cleave no longer consume Flurry stacks.
   - The MythicSim engine comment (S4) cites logs from 17 Nov showing one charge
     spent per HS/Cleave cast. wowsims (S5) models one per cast too.
   - The user's brief follows Blizzard.
   - Effect on this model: none worth measuring. Flurry uptime comes from white
     swings, and an HS takes a white swing's place, so both readings spend the same
     number of charges per main-hand swing to within a few percent.
2. **Crit vs hit.**
   - MythicSim: crit ≈ hit (1.07×).
   - Mobalytics: 1.12×. WoW Handbook: 1.79×.
   - Section 6 explains the spread: it depends on how close each reference is to
     the white crit cap.
3. **Expertise.**
   - MythicSim puts expertise top (15.3 Str per 1%). Mobalytics puts it below hit
     past the cap (8.0).
   - Mechanically, 1% expertise removes 1% dodge from every white and yellow attack
     of both hands, so it is strictly better than hit past 8%.
   - I side with MythicSim. Mobalytics most likely assumed 5% dodge or rated
     expertise from pre-launch data.
4. **Weapon DPS.**
   - WoW Handbook: 14 AP per DPS for any weapon. Mobalytics: MH 10.66, OH 3.24.
     MythicSim publishes none.
   - The model gives MH 7.25 and OH 4.9 (section 4.7).
5. **Crit suppression vs a level 63 boss.**
   - Mobalytics uses 4.8% (the Classic value). The wowsims/MythicSim tables use 3%
     (0.2% per skill point × 15). I use 3%.

## 3. Mechanics (Forever, level 60, level 63 boss, attacking from behind)

**Hit table**
- Abilities miss 8% and are dodged 6.5%; neither glances.
- White swings while dual-wielding miss 27% (8 + 19). Furious Precision 3/3 adds 10%
  hit to the off hand only, so off-hand white swings miss 17% and Whirlwind's
  off-hand strike misses 0% once you have 8% hit.
- 40% of white swings glance for 55–75% damage, so 35% is lost on average.
- 3% crit suppression.
- Against same-level mobs while leveling: 5% miss (24% white when dual-wielding),
  5% dodge, 10% glancing at about 95% damage, no suppression.

**White crit cap.** A white swing can't crit past 100% − miss − dodge − glancing. With
6.8% hit and no expertise, the main-hand room is 33.3% effective, which is about 36.3%
on the character sheet. The off hand (Furious Precision) has about 10% more room.

**Rage** (normalized)
- Main hand: 3.46 × weapon speed per landed swing (× 4.5/3.46 for a two-hander).
- Off hand: half that, × (1 + 10% per DWS rank).
- A crit doubles it. Glancing swings count as landed.
- So white Rage per second is 3.46 × attack-speed multiplier × (land + crit),
  whatever the weapon speed.
- Unbridled Wrath: 12% per rank for +1 Rage per landed weapon swing; HS and Cleave
  count since 16 Nov.
- Anger Management: 1 Rage per 3 s. Bloodrage: about 20 per 60 s.
- Reckless Swings: 20 Rage per 15 s for 25% of base health.

**Spending.**
- Bloodthirst: 30 Rage every 6 s. Whirlwind: 25 Rage every 8 s with Improved
  Whirlwind 2/2.
- Heroic Strike: 15 − 3 Rage, plus the Rage of the main-hand swing it replaces.
  Rank 9 adds +157 and uses the yellow table.
- Execute (last 20%): 12.5 Rage after Improved Execute 2/2, plus all remaining Rage,
  for 600 + 15 per extra Rage. It does not scale with AP.

**Damage**
- Bloodthirst: 45% AP + 48, with no weapon term.
- Whirlwind (Forever): a normalized strike with each weapon, AP/14 × 2.4 (3.3 for a
  two-hander) plus the weapon's average damage. The off-hand strike carries the
  off-hand multiplier. The closest target takes +30%.
- Off-hand damage: 50% × (1 + 5% per DWS rank).
- Ability crits deal 200% + 10% per Impale rank. White crits deal 200%.
- Deep Wounds: each crit adds 20% per rank of that hand's average base weapon damage
  (no AP) to a rolling 12 s bleed that ignores armor.
- Flurry: +10% attack speed per rank for 3 swings after a crit. Every white swing
  spends a charge whatever the outcome. Uptime is about 1 − (1 − crit)^3, which is
  0.61 at the reference.

**Not modeled**
- Death Wish, Enrage, Recklessness and Two-Handed Weapon Specialization multiply
  everything. They don't change the ratios, so they are left out.
- Windfury Totem depends on the party; its extra attacks now make Rage (Nov 16).
- Weaponmaster: Arms row 5, not in the 18/31 build.

**Racials** (S14). Human +1% crit (flat), Dwarf +1% hit, which GetChar already counts.
No weapon-skill or expertise racials. Skyborne +2% haste is flat. None of these
changes the weight formulas.

## 4. Model and derivation

`PROFILES.fury.model(i)` returns damage per second before armor for an input table `i`
built from `c` by `PROFILES.fury.input(c)`. `weights(c)` evaluates the model at the
live character, then again with one input raised at a time:

- AP + 10
- main-hand DPS + 1, off-hand DPS + 1
- crit + 1%
- hit + 1%, evaluated just below the 8% cap
- expertise + 1%, evaluated just below 6.5%
- haste × 1.01

Each weight = Δdamage / (Δdamage per 1 AP). D = damage / (damage per 1 AP), so D/100
is the score per +1% damage, the same convention as `meleeBase` profiles.

Finite differences were chosen over closed-form derivatives on purpose. The Rage
feedback (more swings → more Rage → more Heroic Strikes, or more Bloodthirsts when
Rage-starved) and the crit cap are kinks a closed form would have to special-case.
The model is one function, so every path is the path the weights actually run, which
avoids the "early return" footgun in CLAUDE.md.

### 4.1 Strength and AP
- Str = 2 AP exactly. This is Warrior game data (S9, Warcraft Tavern), so `str = 2`
  and `ap = 1`.
- MythicSim's AP/Str = 0.45 corresponds to Str = 2.22 AP. That is Blessing of Kings
  (+10% Strength) in their raid buffs.
- The addon reads AP off the sheet, and Kings isn't a talent, so the model leaves it
  out. This is an open item.

### 4.2 Crit (`critp`, per 1% on the sheet)
Sum of:
1. **Direct damage:** +1% of each white swing below its crit room, +1.2% of each
   ability hit (Impale 2/2).
2. **Deep Wounds:** about 4.9% of damage at the reference, which grows linearly with
   crit rate.
3. **Flurry:** uptime rises by 3(1 − c)² per unit of crit, which means more swings.
4. **Rage:** each white crit doubles that swing's Rage. The model turns that Rage into
   extra Heroic Strikes, or into Execute in the last 20%.

At the reference the shares of crit's value are roughly 60% direct, 11% Deep Wounds,
9% Flurry and 20% Rage. Past the white crit cap, terms 1, 3 and 4 shrink sharply for
the main hand.

Agility = crit/20 + 2 × `ARMOR_W`. This uses the existing `CRIT_PER.WARRIOR.agi = 20`
and `agiCrit = 20`, unscaled, like every other profile.

### 4.3 Hit (`hitp`, per 1% below 8%)
- Abilities: two-roll yellow table, so +1% of ability damage × (1 + crit bonus).
- White swings of both hands: +1% each.
- More landed crits: more Deep Wounds.
- More landed swings: more Rage and Unbridled Wrath procs, spent on Heroic Strike.
- Furious Precision is **not** in `hitNow`: it only touches the off hand, and the 8%
  cap is for main-hand abilities.

**Soft band (`softHit`, a function).** Past 8% only white swings gain.
- With Furious Precision 3/3 both hands gain up to 17%, so the band is
  `extra = 19 − 10·FP/3 = 9`.
- `factor` = white-only gain / below-cap gain, which is 0.58 at the reference.
  Mobalytics' hit-past-cap ratio is 2.59/4.16 = 0.62, which matches.
- Between 17% and 27% only the main hand gains. That band isn't expressed (the
  addon supports one band); hit that high is unrealistic before raids.
- Without Furious Precision: `extra = 19`, `factor` ≈ 0.55.

### 4.4 Expertise (`expp`, per 1% below 6.5%)
Same as hit, plus Whirlwind's off-hand strike and the off-hand white swings, whose
miss is already low. It removes dodge from everything, so it comes out slightly above
hit. This matches MythicSim (1.53 vs 1.33 EP per rating point).

### 4.5 Haste (`haster`)
- +1% attack speed: +1% white damage, and Deep Wounds from white crits.
- +1% white Rage, which goes to Heroic Strike.
- Abilities don't gain, which is why haste is about 60% of hit.

### 4.6 Rage balance (what makes hit/crit/haste worth Rage)
At the reference:
- Generated: 9.38 Rage/s.
- Bloodthirst + Whirlwind cost: 8.13 Rage/s.
- Spare: 1.26 Rage/s, which becomes 0.047 Heroic Strikes/s outside Execute (about
  one every 21 s) plus Execute.

Rage-starved (spare < 0, common while leveling): Bloodthirst and Whirlwind get pressed
proportionally less, so marginal Rage is worth about one Bloodthirst per 30 Rage. The
finite difference picks this up automatically.

At the Heroic Strike ceiling (one per swing, only with a two-hander while leveling),
extra Rage is worth only its Execute share.

### 4.7 Weapon DPS (`wdps`, `ohdps`)
Main hand 7.25 AP per DPS, off hand 4.9.

- **Main hand:** 1 DPS reaches only main-hand white swings, the main-hand Whirlwind
  strike, Heroic Strike and main-hand Deep Wounds.
- **AP** reaches all of those plus the off hand and Bloodthirst. Bloodthirst is 26% of
  damage and is pure AP.
- So the main hand is worth well under the usual 14.
- **Off hand:** 0.625 damage multiplier, but its own Whirlwind strike and Deep Wounds.
  Deep Wounds uses base weapon damage, so off-hand Deep Wounds doesn't take the 50%
  off-hand penalty.
- **No off-hand weapon held** (a two-hander, or one weapon alone, at level 20+):
  `ohdps = wdps × off-hand multiplier × 1.08`. That is the reference ratio, so `Pair`
  can still price a dual-wield layout.

### 4.8 Other keys
- `sta` 0.15, `armor` = `ARMOR_W`, `spi` 0.02 (out-of-combat regen). The same
  judgement calls `combat` and `enhancement` make.
- `int`, `mp5`, `sp` and `pierce` are 0.
- Armor penetration isn't a parser key (see section 9).

### 4.9 Damage breakdown at the reference (model)

| Part | Share |
|---|---|
| Main-hand white | 23.8% |
| Off-hand white | 18.3% |
| Bloodthirst | 25.7% |
| Whirlwind | 20.8% |
| Heroic Strike | 5.5% |
| Execute | 1.2% |
| Deep Wounds | 4.9% |

Flat damage (Bloodthirst's +48, Heroic Strike's +157, Execute) is 4%; that is
`other()`. This is in line with a Classic Fury breakdown shifted toward Whirlwind,
which in Forever swings both weapons and comes back every 8 s.

## 5. Reference character and comparison

**Reference character R**
- Level 60 Human, MythicSim's 18/31/2 (S3):
  - Arms: Improved Heroic Strike 3, Improved Rend 3, Improved Tactical Mastery 3,
    Improved Overpower 2, Anger Management 1, Deep Wounds 3, Spearing Strike 1,
    Impale 2.
  - Fury: Cruelty 5, Unbridled Wrath 5, Furious Precision 3, Enrage 3, DWS 5,
    Reckless Swings 1, Improved Execute 2, Death Wish 1, Improved Whirlwind 2,
    Flurry 3, Bloodthirst 1.
  - Protection: Improved Bloodrage 2.
- Pre-raid BiS (WoW Handbook sheet S7: +142 Str, +104 Agi, +68 AP, +8.5% crit,
  +6.8% hit) with raid buffs. Assumed sheet:
  - AP 1700
  - main hand 47 DPS, 2.7 s; off hand 44 DPS, 2.6 s
  - hit 6.8%, expertise 0%, crit 30%
  - target level 63 boss
- Model output: D = 2352, so 1% damage = 23.5 score.

**Weights normalized to Strength = 1** (Str = 2 AP in the model).
- 1% stats are per 1% (10 rating; crit is 14 rating).
- Published sets are converted with their own Strength: MythicSim per-rating EP ×
  10 (×14 for crit); Mobalytics and Handbook ÷ 2.2.

| Stat | **Model, R (30% crit)** | Model, R at 34% crit | Model, R at 37% crit | MythicSim S1 | Mobalytics S8 | WoW Handbook S7 | Model vs MythicSim at R |
|---|---|---|---|---|---|---|---|
| Strength | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 | — |
| Attack Power | 0.50 | 0.50 | 0.50 | 0.45 | 0.455 | 0.455 | +11% |
| Agility | 0.96 | 0.91 | 0.64 | 0.80 | 1.21 | 1.02 | +20% |
| Crit 1% | 18.9 | 18.0 | 12.7 | 14.3 | 21.2 | 18.6 | **+32%** |
| Hit 1% (to 8%) | 13.8 | 13.6 | 16.7 | 13.3 | 18.9 | 10.4 | +4% |
| Hit 1% (8–17%, white only) | 8.0 | 7.6 | 7.3 | — (reference below cap) | 11.8 | — | — |
| Expertise 1% | 14.9 | 14.6 | 17.7 | 15.3 | 8.0 | — | −3% |
| Haste 1% | 8.5 | 8.6 | 8.6 | 8.7 | 10.8 | — | −3% |
| Main-hand DPS | 3.62 | 3.72 | 3.78 | — | 4.85 | 6.36 (any weapon) | — |
| Off-hand DPS | 2.44 | 2.50 | 2.55 | — | 1.47 | 6.36 (any weapon) | — |
| Stamina | 0.075 | | | — | — | 0.18 | — |

**Order at R:** Crit > Expertise > Hit > Haste > MH DPS > OH DPS > Str ≈ Agi > AP (in
per-1%/per-point terms). Past about 36% sheet crit it becomes Expertise > Hit > Crit,
which is MythicSim's order.

**Best published set: MythicSim.** It is Forever-specific, simulated and documented.
Against it, the model is within 5% on hit, expertise and haste, high on crit and
Agility, and +11% on AP for a known reason.

## 6. Gaps over 15%, explained

**MythicSim, crit +32% and Agility +20%** (Agility is crit/20, so it is the same gap).
- The model's crit weight has a cliff at the white crit cap: 18.9 at 30% sheet crit,
  18.0 at 34%, 12.7 at 37%.
- MythicSim's reference has full raid buffs and consumables. With the BiS gear's
  +8.5%, Cruelty 5, Berserker Stance 3, Human 1, Agility (×1.1 Kings), Leader of the
  Pack and a crit food or elixir, I estimate 33–37% sheet crit. That sits right at
  the cap.
- MythicSim measures with ± perturbations around the reference. Straddling the cliff
  gives a value between the two sides, and their 14.3 is exactly that.
- It is also ±4% noise, measured on the older 17/32/2. That build had one fewer
  Arms point, and the model gives 16.0 on a build without Impale/Deep Wounds.
- MythicSim itself labels the weights "being measured again".
- The other two published sets (Mobalytics 21.2, Handbook 18.6) bracket the model's
  18.9.
- Because the model takes the live sheet crit, a player below the cap gets the higher
  value and a player above it gets the lower. That is the right behaviour, so I did
  **not** tune crit toward MythicSim.

**MythicSim, AP +11%.** Blessing of Kings. With Kings up, Strength is really 2.2 AP and
the model undervalues Strength by 10% relative to AP and every other stat. See open
item O3.

**Mobalytics:** MH DPS −25%, OH DPS +66%, hit (to 8%) −27%, hit past cap −32%,
expertise +86%, haste −22%, Agility −21%.
- No method is published, and the page could not be fetched (403).
- Its crit-cap formula uses Classic's 4.8% suppression, a sign of Classic-derived
  assumptions.
- Its expertise (1.75 per rating) below hit past the cap (2.59) is mechanically
  impossible under Forever's tables: expertise removes dodge from both hands' white
  and yellow attacks.
- It likely predates the 16 Nov hotfixes, which made Heroic Strike feed Unbridled
  Wrath and Reckless Swings.
- MH 10.66 / OH 3.24 would mean the off hand barely contributes. That contradicts
  DWS 5/5 (+25% damage), Whirlwind's Forever off-hand strike and off-hand Deep Wounds.
- Treated as a sanity range, not a target.

**WoW Handbook:** hit −25% vs the model (theirs 10.4); weapon DPS 14 for any weapon.
- The page applies one formula to every spec ("Every item scores the sum of its stats
  times these weights"), with 14 per weapon DPS throughout.
- Their crit/hit ratio of 1.79 is higher than any simulation supports for a
  dual-wielder 20% short of the white hit cap.
- Not used for tuning.

**Weapon DPS (no simulated source).**
- The model's MH 7.25 AP/DPS is far below the generic 14. It follows directly from
  Bloodthirst (26% of damage) scaling with AP and nothing else, plus Execute and
  flat damage.
- Classic Fury sims gave main-hand DPS EP of roughly 4–5 Str, which is close to the
  model's 3.6–3.8.
- Medium-low confidence; this is the first thing to check against a MythicSim Quick
  Sim with weapon swaps.

## 7. Leveling (no published numbers to compare; model behaviour only)

| Case | D (score per 1% = D/100) | Crit 1% | Hit 1% | Exp 1% | Haste 1% | MH DPS | OH DPS | Agility |
|---|---|---|---|---|---|---|---|---|
| L40, two-hander (30 DPS, 3.5 s), 500 AP, 2% hit, 15% crit; UW 5, Bloodthirst, Reckless Swings, Improved Execute 2 | 773 | 9.4 AP | 10.3 AP | 10.3 AP | 6.6 AP | 8.1 AP | (4.4 if you switch) | 0.49 |
| L40, dual-wield 25/22 DPS, same plus FP 3 and DWS 5 | 757 | 9.4 | 9.9 | 10.3 | 6.1 | 5.4 | 3.6 | 0.49 |
| L20, two-hander 12 DPS, 150 AP, no talents | 387 | 4.0 | 4.4 | 4.4 | 3.7 | 14.0 | 7.6 | 0.22 |

- Same-level caps (5% / 5%; white 24% when dual-wielding) come from the existing
  `MeleeCaps`.
- At level 40 the two-hander build is slightly Rage-starved (−0.4 Rage/s with 1 Rage/s
  from being hit), so hit and crit carry Bloodthirst/Whirlwind value.
- Before Bloodthirst and Whirlwind, weapon DPS is the usual 14 AP and everything
  scales with white damage.
- Agility is worth little at low levels because D is small.
- The flat 20 Agility per 1% understates Agility below 60. Every profile shares this
  (open item O7).

## 8. Detection

- `AUTO.WARRIOR = { false, "fury", "protection" }`, so most points in Fury → `fury`.
- The no-talent fallback (`or 2`) already picks tree 2, so a fresh warrior gets `fury`.
- The existing line `if class == "WARRIOR" and ShieldEquipped() then key = "protection" end`
  keeps a shield-equipped warrior on Protection whatever the talents. Fury-prot
  (Fury talents with a shield) is therefore scored as Protection, which is right for
  a tank.
- No gear check is needed for two-handed Fury: the model handles a two-hander itself.
  The `"dual"` weapons layout already compares two-handers against one-hander
  pairs through `Pair`.
- `ORDER`: insert `"fury"` after `"protection"`.

## 9. Open items: code outside PROFILES

1. **New stat key (optional):** armor penetration.
   - MythicSim weights it at 0.19 EP; the parser has no pattern for it.
   - Proposed pattern: `{ "[Aa]rmor [Pp]enetration by (%d+)", "arp" }` and
     `{ "^%+(%d+) Armor Penetration", "arp" }`.
   - Weight: about 0.2 Str, which is roughly the 20% physical armor share × 1 armor ignored.
   - Not needed for the profile to work; flag only.
2. **Companion table entries** (all in existing tables, written out in `fury.lua`):
   - `TALENT_CHECKS.WARRIOR`: 7 rows.
   - `WATCH.fury`: Flurry and Enrage.
   - `INFO.fury`: Talents-tab text.
   - Fix `INFO.protection.notes[1]` ("Arms and Fury have no profile yet").
3. **AUTO and ORDER lines** as in section 8.
4. **Harness stubs a test will need:**
   - `UnitAttackSpeed("player")` returning two speeds. Without it the model uses
     2.6/2.5 (3.5 for a two-hander).
   - `C_Item.GetItemInfoInstant` or `GetItemInfoInstant`, returning
     `INVTYPE_2HWEAPON` for the two-hander path.
   - `KnowsSpell("Whirlwind")` true (C_Spell.GetSpellInfo + IsPlayerSpell stubs).
   - All three reads are pcall-guarded or optional, so a missing stub only changes
     numbers, never errors.
5. **`Weights()` notes row.** The `{ "Flurry", 0.6 }` row in `Weights()` hard-codes
   0.6 as "the model's" Flurry uptime. Fury's model uptime is 1 − (1 − crit)³ (0.61 at
   the reference, but 0.45–0.75 across gear), so the note can show a slightly wrong
   "model" figure. Suggest letting a profile report its own assumed uptime, e.g.
   through the third return value.

## 10. Open questions and uncertainties

**Top three**

- **U1, the crit cliff.** Crit is worth about a third less once sheet crit passes about
  36% (with 7% hit and no expertise; each 1% of hit or expertise moves the cap up 1%).
  - The weights are linear at the live point. A big crit item that carries you over
    the cap is overvalued for the part past it, and hit and expertise near the cap
    are slightly undervalued.
  - Hit/expertise items are capped by `CappedGain`; crit has no equivalent.
  - Confidence in crit: **medium.**
- **U2, the Rage economy.** About 20% of the value of hit, crit and haste is Rage, and
  it depends on these assumptions:
  - Reckless Swings used on 60% of cooldowns.
  - 20% of the fight in Execute range.
  - No Windfury Totem. Its extra attacks make Rage since 16 Nov: more spare Rage, so
    Rage is worth less and main-hand weapon/AP worth more.
  - No Rage from damage taken at 60 (raid DPS isn't hit); 1 Rage/s while leveling.
  - In a Windfury group, hit/crit/haste are likely overvalued by 5–10%.
  - Confidence: **medium.**
- **U3, weapon DPS and layouts.**
  - Main hand 7.25 / off hand 4.9 AP per DPS is derived, not confirmed by any
    Forever simulation.
  - Weapon speeds come from `UnitAttackSpeed` for the worn weapons, also when scoring
    a saved set.
  - A two-hander and a one-hander pair are priced with one weight table, the one for
    the current layout. Every dual profile has this limitation.
  - The off-hand weight when no off hand is held is a ratio approximation.
  - Confidence: **medium-low.**

**Others**

- **O1:** Flurry and Heroic Strike charge rule (Blizzard vs logs, section 2). Negligible
  effect.
- **O2:** Bloodthirst's base below rank 4. The +48 is scaled by level/60, an estimate;
  it is less than 1% of the weights.
- **O3:** Blessing of Kings. Strength is 10% undervalued when Kings is up. Could be fixed
  by a `strMul` that reads the aura; `Describe` already honours `strMul`.
- **O4:** Glancing (40% at 0.55–0.75) and suppression (3%) come from the wowsims tables.
  Blizzard hasn't published them. MythicSim uses the same and matches combat logs
  closely enough for its tier lists.
- **O5:** Multi-target play. Whirlwind hits 4 targets and Cleave replaces Heroic
  Strike, so dungeon AoE raises AP and weapon damage relative to hit. Not modeled;
  single target only.
- **O6:** Weaponmaster (Arms row 5) isn't priced: axe/polearm +5% crit and mace +15%
  armor ignored are flat, and sword gives extra attacks. Hybrid 31+ Arms builds would
  be in a future Arms profile.
- **O7:** Agility per crit is the flat 20 at every level (shared convention, `agiCrit`),
  while `GetChar` scales it with `ratingPer` for sets. This is a pre-existing
  inconsistency, not introduced here.
- **O8:** Two sources (Mobalytics, Wowhead) could not be read in full.

**Overall confidence**
- Order of hit, expertise, crit and haste: high.
- Hit, expertise and haste magnitudes: medium-high (within 5% of MythicSim).
- Crit: medium.
- Weapon DPS: medium-low.
- Leveling: medium-low (mechanics only, nothing to compare against).

## 11. Proposed regression test (`tests/run69.lua`; description only)

Build the harness as usual. Stubs:
- `UnitClass` → `WARRIOR`
- `UnitAttackSpeed` → `2.7, 2.6`
- `KnowsSpell("Whirlwind")` → true (C_Spell.GetSpellInfo + IsPlayerSpell)
- talents for the 18/31/2 build above

Build `c` by hand, or through `GetChar(PROFILES.fury)` with stubbed sheet values:
- level 60, ap 1700, wdps 47, ohdps 44, dualWield true
- hitNow 6.8, expNow 0, crit 30, `c.t` returning the 18/31/2 ranks, no `cal`

Then call the **real** `PROFILES.fury.weights(c, 0)` and assert:

1. **Every key is set:** every key in `STAT_ORDER` that the profile uses is a finite
   number (`str ap agi wdps ohdps critp critr hitp hitr expp expr haster sta armor`);
   no NaN or inf.
2. **Ranges at the reference:**
   - `ap/str == 0.5`
   - `critp/str` in [17, 21]
   - `expp/str` in [13.5, 16.5]
   - `hitp/str` in [12.5, 15.5]
   - `haster × ratingPer(10, 60) / str` in [7.5, 9.5]
   - `wdps` in [6.5, 8.0], `ohdps` in [4.3, 5.5]
   - `D` in [2200, 2500]
3. **Ordering:** `critp > expp > hitp > haster×10 > wdps > ohdps > str > agi > ap`.
4. **Crit cliff:** with `crit = 37`, `critp < hitp` and `critp/str < 14`, which is
   MythicSim's order (expertise > hit > crit).
5. **Soft hit:** `PROFILES.fury.softHit(c)` returns `extra == 9` and `factor` in
   [0.5, 0.65]. With Furious Precision 0, `extra == 19`. With `ohdps = 0` it returns nil.
6. **ItemValue wiring:** an item with +10 hit rating at `hitNow = 7.5` and hit cap 8
   is worth `0.5·hitp + 0.5·hitp·factor` (±1%). This proves the soft band runs on the
   Fury path.
7. **Other layouts and levels don't error:**
   - level 40, two-hander (`dualWield` false, `GetItemInfoInstant` → `INVTYPE_2HWEAPON`,
     `UnitAttackSpeed` → 3.5):
     - `wdps > 7`, `ohdps > 0`, `softHit` nil
   - level 20, no talents, Whirlwind unknown: `wdps == 14` (±0.1)
   - level 1, AP 0, no weapon: returns, `D >= 50`
8. **Partial builds:** with Bloodthirst rank 0, `hitp > 0` and `wdps` rises above its
   reference value (less of the damage is AP-only).
9. **Detection:** with `TreePoints` giving most points to Fury and no shield,
   `ActiveProfile()` returns `"fury"`. With a shield equipped it returns
   `"protection"`. With no talents it returns `"fury"`. `ORDER` contains `"fury"`
   right after `"protection"`.
10. **Locals:** `check_locals.py` reports the same top-level count as before the
    change (the profile adds none).
