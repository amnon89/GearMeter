# Balance Druid (`balance`): research notes and derivation

**Status: landed (#230), `PROFILES.balance` in `GearMeter.lua`, test `tests/run230-balance.lua`.**
Research stopped on 2026-11-27 and was finished on 2026-12-03; the derivation is at the end
("Derivation, 3 Dec"). Earlier sections are the 27 Nov notes, kept as found.

## Sources read (2026-11-27)

- Icy Veins, Balance guide (updated 16 Nov 2026), plus its stat page (4 Nov), talents page
  (4 Nov) and rotation page (4 Nov):
  https://www.icy-veins.com/wow-forever/balance-druid-ranged-dps-pve-guide
  - Stat priority: Hit (to 17%) > Crit > Spell Power > Intellect. The page says not to trust it
    until there is level 60 data.
  - Nature's Reach gives +4% hit, so 13% has to come from gear against a level 63 boss.
  - Vengeance raises the crit bonus. Crit also triggers Nature's Grace (cast speed). Nature's
    Majesty, Moonkin Form and Improved Moonfire add crit.
  - Haste is rare on gear. Skyborne has 2% from Wind Blessed, and is the best PvE race.
  - Spirit: half of it counts while casting only with Restoration's Meditation, which the
    standard build skips.
  - Rotation: keep Insect Swarm and Moonfire up, then Wrath and 2x Starfire. Each Wrath banks
    2 Eclipse charges that shorten Starfire's cast. Hurricane on 5+ targets. When low on mana,
    lean on Wrath.
  - Build: the essentials plus about 5 free points. The default puts them in Genesis. Swaps:
    Subtlety for threat, Reflection for mana.
  - The crit buff is now identical to Feral's Leader of the Pack: it matters for raid value
    only, not for personal weights.
- Warcraft Tavern, Druid class guide and Balance guide (Luxrah):
  https://www.warcrafttavern.com/forever/guides/druid/ and
  https://www.warcrafttavern.com/forever/guides/balance-druid/
  - Standard build is 41/0/10.
  - A crit does 200% with Vengeance.
  - DoTs can crit. Haste does not speed up DoT ticks. DoTs update dynamically, with no
    snapshotting.
  - Improved Wrath also cuts Wrath's mana cost.
  - Clearcasting is used on Starfire (Wrath can't consume it).
  - Moonglow no longer affects heals.
  - Omen of Clarity is baseline, and Moonkin Form doubles its proc chance.
  - Spirit counts out of combat and with Reflection or Innervate.
  - The 3% crit buff is Moonkin Aura, raid-wide.
- MythicSim, Balance stat priority (engine a667dce84, client 1.60.1.70707, 10,000 iterations,
  2-minute raid boss, raid buffs, **Moonkin 41/0/10**; the page notes the reference has since
  moved to 38/0/13 and the weights are "being measured again"):
  https://mythicsim.com/wow-forever/stat-priority/balance-druid
  - EP per point, Spell damage = 1: hit rating 1.12 (1% = 11 SP), haste rating 0.84 (1% = 8.4),
    crit rating 0.67 (1% = 9.4), Intellect 0.28, mp5 0.14, Spirit 0.00, Arcane SP 0.64,
    Nature SP 0.36.
  - Its hit cap is 16% ("never less than 1%"). That **disagrees** with
    `docs/profile-coverage.json` and the frost draft, which use a true 17%. Not resolved.
  - Tier list: Balance is #20 of 24 DPS specs, at 866 dps on the trinket-board baseline.
- MythicSim Druid hub (https://mythicsim.com/wow-forever/druid):
  - Genesis and Nature's Majesty are new.
  - Moonglow moves to row 2.
- MythicSim engine (github.com/sage3648/mythicsim-forever-engine, tree bacd7866):
  - `docs/mechanics.md`:
    - Moonkin Aura and Leader of the Pack are both 3% to every kind of crit, and only one counts.
    - Genesis is 2% a rank.
    - Starfire's base damage was raised by about 40% (2 Nov dev notes; live rows of 4 Nov).
      Rank 7 is 533 base +3.4 a level, 510-597 at level 66 per the tooltip. The ranks are
      113/154/201/277/372/471/533, at +1.8/2.1/2.2/2.5/3.0/3.2/3.4 a level.
    - **Eclipse banks its 2 charges only when a Wrath lands** (proc on harmful spell damage;
      tested on the beta), so a missed Wrath also loses 2 shortened Starfires. Hit is worth more
      than one cast.
  - `data/spells.jsonl` rows (rank-1 IDs; per-rank values not yet confirmed):
    - Insect Swarm rank 5 (24977): Nature, 12 s, a tick every 2 s, 31 a tick, SP coefficient
      0.158 a tick (0.948 total). Its second effect is -2% hit to the target.
    - Vengeance (16909): +20% crit bonus a rank on class mask 0x600207, which covers Wrath,
      Moonfire, Starfire, Entangling Roots, **Insect Swarm** and Hurricane. That makes +100% at
      5/5, so DoT crits get it too.
    - Improved Moonfire (16821): +2% damage and +2% crit to Moonfire, plus +2% periodic damage,
      a rank.
    - Moonfury (16896): +2% Nature and Arcane damage a rank. It multiplies everything, so it
      doesn't change what stats are worth.
    - Nature's Grace (16880/16886): a crit gives a 3 s buff, +10% cast speed, and -10 on
      spellmod 21 (GCD).
    - Nature's Reach (16819): +20% range. The row shows +4 melee and +4 spell hit at the rank-1
      ID. Its rank count is unverified; Icy Veins says 4% total.
    - Improved Wrath:
      - 16814: -100 ms Wrath cast and -50 on spellmod 14 (cost); that value looks odd.
      - 1248996 / 1302521: 50% chance on Wrath damage to restore 35 mana.
    - Moonglow (16845): -25 cost on a mask covering the damage spells. The rank count and
      whether the value is a percentage are unverified.
    - Improved Starfire (16850): -500 ms Starfire cast and a 15% stun proc. Another row, 24480,
      gives +3% Starfire crit. The rank structure is unverified.
    - Omen of Clarity (16864): 10 s internal cooldown, baseline.
    - Moonkin Aura (24907): +3% spell crit to the party or raid, 45 yd.
    - Eclipse (408248 talent, 408255 buff): 15 s buff, max 4 stacks, with effects 30/30/2/...
      Exact meaning unread.
    - Genesis (1223081): +1 a rank on spellmod 22 (periodic damage). MythicSim reads it as 2%
      a rank.
  - Engine files to read next: `src/classes/druid/prepare/balance.rs`,
    `src/classes/druid/talents/eclipse.rs`, `src/classes/druid/talents/natures_grace.rs`,
    `src/classes/druid/spells/{wrath,starfire,moonfire,insect_swarm}.rs`,
    `presets/druid/balance/default.apl.json`, `fixtures/levels/balance-druid-L30.request.json`,
    `tests/forever_balance_20261125.rs` (a 25 Nov change).

## Code facts gathered (GearMeter.lua)

- `TREES.DRUID` order: 1 = Balance, 2 = Feral, 3 = Restoration. Balance tree names: Improved
  Wrath, Genesis, Moonglow, Improved Moonfire, Nature's Majesty, Nature's Reach, Improved
  Entangling Roots, Nature's Splendor, Insect Swarm, Vengeance, Improved Starfire, Overgrowth,
  Nature's Grace, Eclipse, Moonfury, Moonkin Form.
- `AUTO.DRUID = { "feral", "feral", "feral" }` today. The no-talent fallback picks tree 2
  (Feral).
- `CRIT_PER.DRUID.int = 60`.
- `SCHOOLS`: `Wrath` is already under Nature. Missing: Moonfire, Starfire (Arcane), Insect
  Swarm and Hurricane (Nature).
- `spSchool`: use 7 (Arcane, the bigger share) or 4 (Nature). Recommend 7.
- `WATCH` has no druid entry. Candidates: Eclipse, Nature's Grace, Clearcasting.
- `INFO.feral` notes say "Assumes Cat Form damage, not Bear tanking."

## Model plan (not yet derived)

- Follow `PROFILES.frost`:
  - an `enc` table (raid / dungeon / solo, maybe party);
  - an `encounter(c)` function, using the same rule as frost: `cal.ctx`, else `c.ctx`, else raid
    at 60 and solo below;
  - a `parts(c, e)` function with per-spell shares and base/coefficient terms;
  - a `weights(c, manaW)` function.
- Spell parts: Wrath (Nature), Starfire (Arcane), Moonfire direct and DoT (Arcane), Insect Swarm
  (Nature DoT), Hurricane (Nature, AoE share).
- School split: start from MythicSim's 0.64 Arcane / 0.36 Nature at 41/0/10. Below 40 (no
  Eclipse or Moonkin) Wrath dominates and Nature is larger. `cal.schools` corrects it once
  measured.
- Crit: `CritMul(0.5 * (1 + 0.2 * Vengeance), crit + talent crit)` on every part. DoT ticks
  crit too, so there is no DoT exclusion, unlike old Classic. Nature's Grace adds haste on a
  crit, which adds about (cast share x 10% x the share of casts that follow a crit). Moonkin Aura
  is in the sheet crit already, so don't add it.
- Hit: against the encounter's miss chance. A miss on a direct spell loses the cast. A missed
  Wrath also loses 2 Eclipse-shortened Starfires, which is worth extra. A missed DoT costs one
  GCD to recast, not its whole damage (the affliction rule). `talentHit = c.t("Nature's Reach")`
  times the per-rank value, once the rank count is confirmed.
- Haste: casts only. The DoT share doesn't scale, so `haste ~ p * (1 - dotShare) - mana cost`.
- Mana: the frost method, the bar's duration in the encounter. Moonglow and Improved Wrath lower
  the rate; Omen of Clarity is a free Starfire about every 10 s or more. Spirit counts out of
  combat only, unless Reflection (Restoration tree, in the 10 points) or Meditation.
- Solo: no Eclipse or Moonkin while leveling. Wrath spam plus Moonfire, roots, 25 s fights and
  20 s of downtime. Spirit and mana matter more.
- Sanity check: target MythicSim's per-1% ratios (hit 11, haste 8.4, crit 9.4 SP), Int 0.28.

## Open questions

1. Per-rank values and rank counts for Nature's Reach, Moonglow, Improved Starfire, Improved
   Wrath and Eclipse.
2. Hit cap: 16% (MythicSim) vs 17% (coverage json, frost draft).
3. The Eclipse buff's exact effect: Starfire cast reduction, plus a crit bonus?
4. The MythicSim reference moved to 38/0/13 and its weights are being re-measured.

## Next steps

Read the engine files above. Derive the shares and coefficients, write the profile, then build
the comparison tables (raid, dungeon, solo, level 30) and the acceptance criteria.

## Derivation, 3 Dec (what landed)

### Sources added

- MythicSim engine, commit 89a501bf7 (3 Dec), read through the GitHub API:
  - `fixtures/mage/prepared-v2/production-balance-druid.{request,go-result}.json`: wowsims Go
    reference, 41/0/10 (`5532220115501351--505`), level 63 boss, 120 s, 3000 runs, 506 dps.
    Damage split: Starfire 54.6%, Moonfire DoT 13.1%, Moonfire hit 5.0%, Insect Swarm 15.0%,
    Wrath 12.2%. Misses 9.0% on every spell. Crit: Starfire 18.4%, Wrath 18.2%, Moonfire 28.6%
    (Improved Moonfire +5% a point). Nature's Grace up 27 s of 120 (23%, 10 procs, casts only);
    Eclipse up 88 s; Clearcasting 6 procs. Starfire 2.44 s a cast on average.
  - `src/classes/druid/prepare/balance.rs`, `talents/{eclipse,natures_grace}.rs`,
    `tests/forever_balance_20261125.rs`: Nature's Reach 2 ranks, 2% spell hit a rank; Nature's
    Majesty +2% crit a rank; Vengeance +20% crit bonus a rank on all damaging spells (DoTs too);
    Improved Moonfire +5% damage and crit a point; Genesis 2% periodic a rank; Moonglow cost %.
    25 Nov: Improved Wrath is Starlight Wrath (-0.1 s a rank on Wrath and Starfire, -10% Wrath
    cost a rank), Improved Starfire is 2 ranks of stun chance only, Eclipse adds 7/13/20% crit to
    Wrath and banks its charges only on a Wrath that lands, Moonfury's square is Dreamstate
    (the sim gives it nothing), Moonkin Form +10% Arcane and Nature damage. Board reference:
    38/0/13 (`5532220115201351--0553`).
- MythicSim stat priority page (pinned 3 Dec, 38/0/13, 2 min boss, 10,000 runs), per spell
  damage: hit rating 1.16 ±0.035, haste rating 1.00 ±0.039, crit rating 0.71 ±0.019, Intellect
  0.21, Arcane 0.62 / Nature 0.38, mp5 and Spirit 0. Hit cap 16% ("never less than 1%" to miss).
- SixtySim: no Balance page on 3 Dec.

### Open questions, settled

1. Rank counts: Nature's Reach 2 (4%), Improved Starfire 2 (stun only), Eclipse 3, Moonglow 3.
2. Hit cap: 16% against a raid boss. Base miss 17%, but a spell lands 99% at most. The profile's
   cap is the encounter's miss less 1 (dungeon 5%, solo 3%). Frost, Arcane and Shadow use the full
   miss chance (17%); that one point is theirs to revisit.
3. Eclipse: banks 2 charges per landed Wrath, each takes about 0.5 s off one Starfire.
4. The re-measured 38/0/13 weights are the ones above.

### Model

D = 1 / sum(share / (base/coef + spell power)), as frost. Base/coef at 60: Starfire 533/1.0,
Wrath 251/0.571 = 440, Moonfire 212/0.15 = 1413 on hit and 384/0.52 = 738 DoT, Insect Swarm
186/0.948 = 196, Hurricane 1340/0.333 = 4020 a target; lower levels by frost's Frostbolt fit.

- Haste: the time freed goes to the filler: p x (Starfire + Wrath + Hurricane share) / (share of
  the fight not spent on DoT recasts' global cooldowns), less the mana it costs.
- Crit: p x sum(share x CritMul(0.5 x (1 + 0.2 Vengeance), crit + spell's own bonus)) + Nature's
  Grace: 1% crit = 0.01 x casts/sec x 3 s x 10% haste, outside its measured uptime.
- Hit: p / land chance x (filler + 0.6 x DoT share + Eclipse/3 x Wrath share). A missed DoT costs
  its recast (about 60% of what the cast deals); a missed Wrath loses about 1 s of Starfire time
  as well, about as much as the Wrath.
- Mana: frost's one-bar horizon (raid 120 s, dungeon 40 s + 15, solo 25 s + 20). Rate 2 mana a
  level a second, Moonglow, Improved Wrath on Wrath, Omen (6.5%, doubled in Moonkin Form).
  Spirit 0.1 mana/sec a point, Reflection 5% a rank while casting. Intellect 15 mana + 1/60% crit,
  Heart of the Wild +4% a rank.

### Comparison (reference: Night Elf 60, 38/0/13, 600 spell damage, 20% crit, 8% hit, /gm mana low)

| per spell damage | model | MythicSim | |
|---|---|---|---|
| hit rating | 1.19 | 1.16 | +3% |
| haste rating | 0.87 | 1.00 | -13% (0.93 with mana at 0) |
| crit rating | 0.70 | 0.71 | -2% |
| Intellect | 0.29 | 0.21 | crit part 0.20; the rest is /gm mana low |
| Arcane share | 0.67 | 0.62 | |
| D | 1098 | about 1110 (866 dps / 0.779) | |

Test tolerance: hit, haste and crit rating within 15%, the Arcane share within 0.07, Intellect
0.15-0.32. Level 30 solo: Wrath leads, Nature's Reach's 4% is past the 3% cap.

### Not modeled

Dreamstate (Forever value unknown; the sim gives it 0), Innervate, Faerie Fire, Moonkin Aura's raid
value, Improved Starfire's stun, the 10% Moonkin Form and Genesis multipliers (they scale every
share alike or are in the fixture's split already), which rank you cast. TALENT_CHECKS rows wait for
the live tooltips.
