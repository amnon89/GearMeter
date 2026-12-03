# Arms Warrior profile (`arms`): research and design

> Landed in #233 (`PROFILES.arms`, `tests/run233-arms.lua`). No separate draft existed: researched and built in one
> pass, on Fury's pattern (#226). Research date 3 Dec 2026, client 1.60.1.71139.

## 1. Summary

- Mechanics model of single-target damage per second before armor with a two-hander: white swings, Mortal Strike,
  Slam, Overpower, Spearing Strike, Rend, Heroic Strike on spare Rage, Execute below 20%, Deep Wounds, Weaponmaster
  (sword), Sweeping Strikes and Whirlwind on packs. Weights are finite differences over 1 Attack Power, like Fury.
- Rage is Forever's normalized Rage (wowsims `rage.go`: 3.46 x speed per landed main-hand swing, x 4.5/3.46 for a
  two-hander, doubled on a crit). It pays the abilities in priority order; short of Rage, the last ones drop.
- **Published weights exist** (the issue assumed none): MythicSim, SixtySim and ForeverDB. They disagree with
  each other by up to 2x (section 4).

## 2. Sources

| # | Source | Read | What it gave | Trust |
|---|---|---|---|---|
| S1 | MythicSim Arms stat priority, https://mythicsim.com/wow-forever/stat-priority/arms-warrior | 3 Dec 2026 | EP per rating point, Str = 1, 32/18/1, raid buffs, at the 8% hit cap: crit 1.15, expertise 1.10, Agility 0.87, haste 0.85, AP 0.45, ArP 0.22, hit 0 | Highest (open engine, error bars) |
| S2 | MythicSim BiS / hub, https://mythicsim.com/wow-forever/bis/arms-warrior, /warrior | 3 Dec 2026 | 32/18/1 ranks (test `REF`); 940 DPS, #12 of 24 | High |
| S3 | SixtySim Arms stats and rotation, https://sixtysim.com/guides/warrior/arms/stats/, /rotation/ | 3 Dec 2026 | 1 boss 1 min, 32/17/2, pre-raid: per point expertise 1.71, haste 1.09, crit 0.82, Agility 0.62, AP 0.45, hit 0.02 (at cap); 7.61 Str per main-hand DPS; crit 14.3 per 1% at 3 min. Shares: white 20.5, Windfury 17.2, Execute 17.2, MS 11.0, Overpower 9.8, Slam 5.9, Deep Wounds 4.4, Spearing 4.2, Rend 3.9, Weaponmaster 3.6. Rage 891 gained / 752 spent per minute. Priority Execute > Rend > Overpower > Slam (cast < 1.5 s) > MS > Spearing > Hamstring. Costs: Overpower 5, Slam 15, Spearing 15 / 20 s | High (numbers), "beta data" |
| S4 | ForeverDB, https://foreverdb.net/class/Warrior/pve, /talents | 3 Dec 2026 | 180 s sim per AP: Str 2.2, hit rating 1.76, crit rating 1.51; MS cooldown 6 s, Slam 15 s, Whirlwind 10 s; talent texts | Medium |
| S5 | WoW Handbook talents, https://wowhandbook.com/talents/warrior | 3 Dec 2026 | Max-rank texts: 2HWS 6%, Impale 20%, Bloodthrill 20%, Weaponmaster 5% / 15% / 5%, Improved Slam -5 s / -0.5 s / no swing delay, Improved Overpower +50%, Improved Rend 35%, MS "weapon damage plus 85" | High for text |
| S6 | wowsims/forever `sim/core/rage.go`, `sim/warrior/*.go`; MythicSim engine `prepare/rage.rs`, `talent_ranks.rs` | 3 Dec 2026 | Rage formula; Bloodthrill 10/20%; Overpower window from a dodge or Bloodthrill | High |

Not usable: Icy Veins (HTTP 403), ConquestCapped (no numbers).

## 3. Mechanics and assumptions

| Item | Value | Status |
|---|---|---|
| Mortal Strike | normalized weapon (3.3 x AP/14) + 160 at rank 4, 6 s, 30 Rage | cooldown sourced; +85 rank 1 sourced, ranks 2-4 and the cost Classic (guess) |
| Slam | weapon swing + 87, 15 Rage, 15 s - 2.5 s per Improved Slam rank; used only with Improved Slam; below 2/2 it holds the swing for its cast | cost/cooldown sourced, ranks Classic |
| Overpower | normalized weapon + 35, 5 Rage, can't be dodged, +25% crit per Improved Overpower rank, 5 s cooldown | cost sourced, cooldown/ranks Classic |
| Overpower offers | each dodge of yours, plus Bloodthrill 10% per rank per landed main-hand swing while Rend is up; rate 1 / (5 + e^(-5L)/L) for offers L per second | rule sourced (S6), formula derived |
| Spearing Strike | 75% normalized weapon, 15 Rage, 20 s | sourced |
| Rend | Classic ranks (147 over 21 s at 60), +35% at Improved Rend 3/3, ignores armor | guess |
| Windfury Totem (raid only) | +20% extra main-hand swings, which make Rage | in both sims' raids; rate Classic |
| Reckless Swings | 20 Rage per 15 s, on every cooldown (ForeverDB lists it first) | sourced cost, guess usage |
| Weaponmaster | sword: 1% per rank extra swing per landed hit; axe crit is on the sheet; mace armor ignore not modeled | sourced text |
| Two-Handed Weapon Spec, Enrage, Death Wish | multiply everything: left out | - |

Encounters (`enc`): raid 180 s, one level 63 boss, Windfury Totem (T sourced, rest guess); dungeon 40 s, level 62
mobs, two in reach (Sweeping Strikes, Whirlwind), Charge (guess); solo 25 s, your level, Charge, Rage from being
hit 1/s (guess, Fury's). Measured fight length blends in with `Mix`. No mana: Intellect, Spirit and mp5 are 0, so
the mana-bar rule doesn't apply.

## 4. Comparison at the reference

Reference R: Human 60, 1700 AP, 66 DPS two-handed axe 3.6 s, 8% hit, 30% crit, no expertise, 32/18/1. D = 3445.
Per 1%, Strength = 1. MythicSim has Blessing of Kings (Strength = 2.2 AP); the "model x 2/2.2" column removes it.

| Stat | Model | Model x 2/2.2 | MythicSim | gap | SixtySim (1 min) | ForeverDB |
|---|---|---|---|---|---|---|
| Crit | 19.2 | 17.5 | 16.1 | +9% | 11.4 (14.3 at 3 min) | 9.6 |
| Expertise | 7.2 | 6.6 | 11.0 | -40% | 17.1 | - |
| Haste | 10.8 | 9.8 | 8.5 | +15% | 10.9 | - |
| Agility (per point) | 0.97 | 0.88 | 0.87 | +1% | 0.62 | - |
| Attack Power (per point) | 0.50 | - | 0.45 | +11% (Kings) | 0.45 | 0.45 |
| Hit (below cap) | 22 | 20 | 0 at cap | n/a | 0.2 at cap | 8.0 |
| Main-hand DPS (AP) | 17.6 | - | - | - | 15.2 | - |

Gaps over 15%:
- **Expertise (-40% vs MythicSim, -60% vs SixtySim).** 1% expertise removes 15% of your dodges, and each dodge
  offers an Overpower (about 1,800 damage at 84% crit): the model loses 4 DPS of Overpower for 1% expertise. The
  sims' Overpower window is up 30% of the time (S3), which suggests offers often go unused there, so they lose
  less. Not resolved; tested against the model's own range.
- **Hit** isn't comparable: both sims are at the cap. Below it the model gives 1% of all damage plus the Rage.
- **SixtySim vs MythicSim** disagree on crit (0.82 vs 1.15 per point) and expertise (1.71 vs 1.10). SixtySim's
  1-minute fight is 17% Execute, which doesn't scale with Attack Power.

Rage: the model makes 8.6 Rage/s at R and spends 8.2 on the rotation, the rest on Heroic Strike. Without Windfury
Totem and with Reckless Swings at 60% it was short (7.0), which put crit at 21.7 and hit at 26.8. SixtySim reports
14.9 Rage/s gained, which the model can't reproduce from the published rules; it sides with "not Rage-bound".

## 5. How the weights move

- Dungeon: 6% / 6% caps, so hit is worth less; Sweeping Strikes and Whirlwind count.
- Solo below 60: 5% / 5%; Charge and being hit make Rage.
- Level 30 (21 Arms points, no Mortal Strike or Slam yet): all weights positive; weapon DPS about 16 AP, hit and
  crit about 13-14 Strength per 1%.
- Short of Rage (no Reckless Swings or Unbridled Wrath, 3% hit): Spearing Strike drops first, hit is worth more.

## 6. Acceptance (test `run233-arms.lua`)

- A level 60 warrior in 32/18/1 is picked as Arms; a shield switches to Protection; no talents stays Fury.
- At R: crit and haste within 20% of MythicSim, Agility and AP within 15% (after Kings); weapon DPS within -15/+25%
  of SixtySim's; per point crit > Strength > Agility > AP, crit first.
- Level 30 solo: non-zero, ordered weights.

## 7. Open

1. Forever's Mortal Strike cost and the Slam, Overpower and Rend ranks (Classic's used).
2. Expertise vs the sims (section 4).
3. Mace Weaponmaster (armor penetration has no stat key), TALENT_CHECKS rows (live tooltips first).
