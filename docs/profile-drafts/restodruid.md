# Restoration Druid profile (`restodruid`)

Landed with #232 (3 Dec 2026). No draft preceded it; research and model were done in the build session.
Code: `PROFILES.restodruid` in `GearMeter.lua` (`python tools/map.py restodruid`). Test: `tests/run232-restodruid.lua`.

## 1. Sources (read 3 Dec 2026)

| Source | URL | Used for | Trust |
|---|---|---|---|
| ForeverDB Druid talents (client 1.60.1.71139, extracted 1 Dec) | https://foreverdb.net/class/Druid/talents | Restoration and Balance talent text; armory builds (11/0/40 30%, 18/0/33 24%, 16/0/35 9.5% of 1,017 level 60 Restoration druids) | High (client data) |
| ForeverDB Druid PvE | https://foreverdb.net/class/Druid/pve | Level 60 priority (Rejuvenation > Regrowth > Swiftmend > Healing Touch), "Rejuvenation can now crit"; says no sim exists | Medium |
| ForeverDB spell pages | https://foreverdb.net/spell/5185 (Healing Touch), /774 (Rejuvenation), /8936 (Regrowth), /740 (Tranquility), /18562 (Swiftmend) | Every rank's level, base heal, coefficient and mana | High |
| SixtySim Restoration guide, stats, rotation, talents (28 Nov, client 70707) | https://sixtysim.com/guides/druid/restoration/stats/ and siblings | Stat weights for 1/3 bosses x 1/2/3 min; spell mix; HoT crits; Bloom; Spirit regen 6.25 + Spi/8; Innervate 5x for 20 s; Tranquility 33.5% and Wild Growth 23.1% of healing power per target | High (numbers), single target, no overheal, runs dry at 2-3 min |
| SixtySim benchmark | https://sixtysim.com/build/resto_druid/ | Reference sheet: 917 healing, 18.75% crit, 356 Int, 328 Spirit, 8,304 mana, 70 mp5; 11/0/40 build | High |
| wow-forever.gg, Icy Veins Forever | (HTTP 403 to the fetcher) | not read | — |

Sources disagree on Reflection (talents page 50% at 3/3; PvE page 17% at rank 1, so the same) and Subtlety (no effect on weights).

## 2. Key mechanics (Forever)

- Healing Touch: coefficient 1.0 from rank 5; Naturalist 5/5 makes it 3.0 s. SixtySim casts rank 10 (1920 base, 755 mana), not rank 11 (2332, 840): the raid row uses rank 10 (`htDown = 1`).
- Rejuvenation: 0.2 of healing power a tick, 4 ticks over 12 s; Nature's Splendor makes it 15 s (5 ticks). Ticks crit.
- Regrowth: direct 0.286 (sourced) plus a HoT over 21 s (27 s with Nature's Splendor). The HoT's share isn't on ForeverDB; the model uses Classic's 0.1 a tick (guess). SixtySim's "keeps 92.5% of its healing power with Nature's Splendor" is not explained further.
- Swiftmend: heals for the whole Rejuvenation and leaves it ticking (Forever change): modeled as one more Rejuvenation's worth.
- Bloom: when Rejuvenation or Regrowth expires, heals for 100% of your Spirit. SixtySim: 3.1% of healing, no crit, no healing bonus.
- Living Spirit +5% Spirit a rank; Heart of the Wild +2% Intellect a rank; Reflection 1/6 of regen a rank while casting; Tranquil Spirit -2% a rank on Healing Touch and Tranquility; Gift of Nature +2% healing, Genesis +2% periodic healing, Improved Rejuvenation +5% a rank (these only matter to Bloom's share).

## 3. Model

As `PROFILES.holypriest`: shares s_i, bases b_i and coefficients c_i give `inv = sum s_i c_i / (b_i + c_i HP)`.
Bloom adds `bloom = sum over Rejuvenation, Regrowth of s_i x Spirit / (heal per cast x talent multiplier x average crit)`
per point of spell healing, so `D = (1 + bloom) / inv`. Spirit's Bloom value in healing power is `bloom / Spirit / inv`
(x Living Spirit). Crit: `D/100 x CritMul(0.5, crit) x critEff x (1 - Bloom share)`, critEff 0.6 (guess, as the other
healers). Haste: as holypriest (0.5 of throughput, halved as mana starts to limit you). Mana over one bar per encounter
(holypriest's horizon); Innervate adds 10 mana a Spirit point each time.

Reference (SixtySim's sheet, 11/0/40, raid, `/gm mana high`): D 2593, Bloom 2.6% of healing. Per healing power:
mp5 1.08, Spirit 0.92, haste rating 0.65, Intellect 0.60, crit rating 0.49, Stamina 0.30.

## 4. Comparison with SixtySim (1 boss, 3 min; crit vs 1 min)

SixtySim runs dry at 3 min (mp5 2.50) and counts no overhealing. With its assumptions put in (manaW = 2.50/36,
critEff 1):

| Stat | Model | SixtySim | Gap |
|---|---|---|---|
| mp5 | 2.50 | 2.50 | by construction |
| Spirit | 1.74 | 1.62 | +7% |
| Intellect | 1.31 | 1.39 | -6% |
| crit rating | 0.82 | 0.81 (1 min) / 0.70 (3 min) | +1% / +17% |
| haste rating | 0.65 | 2.43 (1 min) .. 0.28 (3 min) | inside the range |

Same order as SixtySim at 3 min: mp5 > Spirit > Intellect > healing power > crit. Tolerance used by the test: 15%.

## 5. Encounter defaults (for Cal.ENC)

| | fight | gap | pulls | out5 | Innervates | HT rank | mix (HT/Regrowth/Swiftmend/Rejuv/WG/Tranq) |
|---|---|---|---|---|---|---|---|
| raid | 180 (guess) | 0 | 1 | 0.05 | 1 (guess) | top - 1 (sourced) | 58.3/17.0/12.7/12.0 (sourced, SixtySim without Bloom) |
| dungeon | 40 | 20 | 3 | 0.15 | 0.5 | top | 30/18/12/22/15/3 (guess) |
| solo | 25 | 25 | 2 | 0.30 | 0 | top | 40/30/10/20 (guess) |

## 6. Top uncertainties

1. Regrowth's HoT share in Forever (Classic 0.7 over 21 s assumed).
2. Innervate's cooldown in Forever (one per raid bar assumed).
3. Dungeon and solo spell mixes (no sim covers them).

## 7. Acceptance (tests/run232-restodruid.lua)

- A level 60 11/0/40 druid gets `restodruid` automatically; Talents, Math and Character tabs open.
- With SixtySim's assumptions, Spirit, Intellect and crit within 15% and the same order; mp5 = 36 x manaW on a measured 180 s raid.
- A level 30 solo druid gets positive weights, healing power first, then Spirit, Intellect, mp5.
