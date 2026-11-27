# INCOMPLETE: Balance Druid (`balance`) research notes

**Status: stopped at the user's request on 2026-11-27, partway through research.** There is no
derivation, comparison table or final profile yet. `balance.lua` holds only a skeleton and the
proposed rows outside `PROFILES`. The next agent should resume from "Next steps".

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

## Code facts gathered (UpgradeScout.lua)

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
