# Context-aware weights: solo, party, dungeon, raid

Status: plan, not started. Written 2026-11-26. Hard-tier: it changes scoring
for every profile, so it goes through Full verification (QA Mode 1 before the
code, Mode 2 after).

## The problem

The profiles compute weights from the character and its situation; they don't
store weight tables. But the situation is fixed to a raid. The places that
assume a raid:

| Assumption | Where (today) | Raid value | Solo / party reality |
|---|---|---|---|
| Target level | `MeleeCaps` / `RangedCaps` / `SpellCaps`, `SpellHitMul` (`UpgradeScout.lua:627-646`) | +3 at level 60: 8% melee, 17% spell | same level as you: 5% / 4% |
| Fight shape (mana) | `mp5 = manaW * 36` in every profile; `int = 15 * manaW` | a 3-minute window | 20-30 s fights, then drinking |
| Who gets hit | `TANK.mobLevels = 2`, `PROT` boss hit values | a dungeon/raid boss on the tank | solo: every mob hits you |
| Number of targets | single-target formulas | 1 boss | packs, AoE share |
| Buffs | sim checks include Kings and other raid buffs | full raid buffs | none |
| Freeze / stun works | Frost draft, Shatter | partly (Fingers of Frost) | on most mobs |

The sims (MythicSim, SixtySim, wowsims) only model raids: a level-63 boss for
about 2 minutes, plus a 5-target 1-minute variant. Nothing models solo play with
downtime. The sims stay useful as a check on the raid context only.

## What exists today (don't rebuild it)

- Contexts `solo`, `dungeon`, `raid` from `Context()` (`:3663`), from
  `IsInInstance()` only. Grouped play outdoors is counted as `solo`.
  Battlegrounds and arenas aren't recorded.
- Per character / profile / context storage `DB.cal[char][profile][ctx]`
  (`Store`, `:3673`). `s.time` is combat time only, start to end of each fight
  (`:3910`).
- `Cal.GearCtx(key)` (`:4086`) picks one context: the `/us gear` choice
  (`DB.gearFor[char]`), else the context with the most combat time. This is
  winner-take-all.
- Measurements already blended into the weights through
  `Mix(model, measured, b)`, with `b` from 0 at 5 min to 1 at 30 min (`:4096`):
  - spell share, per-school shares, pet share, heal-scaling share;
  - buff uptimes (Flurry, Heating Up, Lightning Shield, Shield Block);
  - mana care (`ManaScore` -> `cal.care`);
  - incoming swings and avoidance;
  - `fightLen`, which only Improved Stormstrike uses today, and `gap`.
- No ageing: old data never expires. `/us log reset` (`:4186`) clears the
  character by hand.

## The design

### 1. One encounter table, read by every profile

Add `Cal.ENC` (no new top-level local), a table of defaults per context. Pass the
resolved values in as `c.enc` from `GetChar`.

| Field | solo | party | dungeon | raid |
|---|---|---|---|---|
| `tgtLvl`: target level minus yours | 0 | 0 | +1 (bosses +2) | +3 (level 60 only) |
| `fight`: seconds per fight | 25 | 20 | 40 | 180 |
| `down`: seconds between fights | 20 | 10 | 15 | full bar each fight |
| `targets`: average targets hit | 1.3 | 2 | 3 | 1 |
| `buffs`: raid buffs present | no | no | no | yes |
| `hitsYou`: share of incoming swings on you (non-tank) | 1 | 0.4 | 0.1 | 0 |
| `cc`: freeze/stun works on the target | yes | yes | trash yes | no |

The numbers are first guesses. Measurements replace them (section 3).

Every formula that hard-codes one of these reads `c.enc` instead:
- the caps and `SpellHitMul`;
- the mana conversions (mp5, Intellect, Spirit), priced by how long one bar has
  to last given `fight` and `down`. The Holy Priest and Frost drafts already do
  this;
- the tank `mobLevels` and boss-hit values;
- AoE share;
- `buffs` (for example, Kings in the Strength value).

**Invariant:** the `raid` row at level 60 must reproduce today's weights
exactly. That's why `fight` is 180, which gives back the 36. The current suite
keeps passing unchanged against the raid context, and new tests cover the other
contexts.

### 2. A party context

Add `party`: in a group (`IsInGroup()`), not in an instance. Someone else tanks,
mobs die faster, and there are more targets. Existing `solo` data already holds
some grouped time and can't be split after the fact, so it is left as it is.

### 3. Measure the encounter, per context

Each measured value replaces its `Cal.ENC` default through the same
`Mix(default, measured, b)`:

| Field | Measured from | Status |
|---|---|---|
| `fight`, `down` | `fightLen`, `gap` | already recorded; wire them in |
| mana care | `ManaScore` | already used |
| `hitsYou` | incoming swings per fight (`Cal.Avoid`) | already recorded |
| `tgtLvl` effect | your miss / dodge / parry rate against the target, from `UNIT_COMBAT` on `target` | new |
| `targets` / AoE share | damage-meter share of AoE spells per context | new (partly in `srcShare`) |
| damage, pet and heal shares, uptimes | as today | already used |

Talent and spell mechanics (coefficients, crit multipliers, procs) are the same in
every context and stay modelled.

**Known risk:** `UNIT_COMBAT` on `target` reports every attacker's hits, not just
yours. Solo it is yours. In a group it is mixed, so outgoing miss rates are taken
from solo fights only, or only when you are the only attacker. The rest falls
back to the `tgtLvl` default.

### 4. Weights per context, blended by recent combat time

- Compute the weights once per context: `W[ctx] = prof.weights(c with enc[ctx])`.
- The score used for your worn gear is `sum over ctx of share[ctx] * W[ctx]`.
  Scores are linear in the weights, so this is the time-weighted average of the
  per-context item scores. One set of gear used everywhere gets its honest
  expected value. For example, hit at 60 is worth its raid value times your raid
  share.
- `share[ctx]` is combat time per context, weighted toward recent play.
  Exponential decay by combat time, with a half-life of about 10 hours (to be
  decided), and only data from your current level bracket. Your level-30 solo
  hours shouldn't decide your level-60 weights. This adds a level stamp and a
  decayed time per context to each store.
- With no data yet, a new character is 100% solo, which is correct. A context
  you've never played can't get a share. You reach it through an override.
- **Overrides win over the blend:**
  - `/us gear <ctx>` pins one context, as today.
  - New: binding an equipment set to a context (your raid set is scored for
    raid only). Combat time alone under-weights raids: a small share of hours,
    but high-value drops.
- Cache the weights per context through the existing per-profile cache. A gear
  change or a new fight invalidates all contexts.

### 5. Show it

- Tooltip and Character tab: "scored for 70% solo · 25% dungeon · 5% raid", or
  "pinned: raid".
- Combat tab: per-context measured `fight`, `down`, miss rate and AoE share,
  next to the defaults they replace.

## Phases

| # | Phase | Player-visible | Verification |
|---|---|---|---|
| 0 | Baseline: record the `X/Y regression tests passed` line; QA Mode 1 writes the acceptance tests | no | — |
| 1 | `Cal.ENC` + `c.enc`; profiles read it; raid row reproduces today's numbers exactly | yes: solo weights change | Full |
| 2 | `party` context | yes | Full |
| 3 | Wire `fightLen`/`gap` into mana; per-context miss rate; AoE share | yes | Full |
| 4 | Per-context weights + recency-weighted blend + set-to-context binding | yes | Full |
| 5 | Tooltip and tab display of the blend | yes | Full |
| 6 | Land the profile drafts (Survival, Fury, Shadow, Holy Priest, Frost) on top, then draft Discipline, Arcane, Demonology | yes | Full, one profile at a time |

Each phase gets its own `.toc` bump and deploy.

## Critical constraints

- **200-local ceiling:** everything hangs off `Cal` (`Cal.ENC`, `Cal.Share`,
  ...). No new top-level `local`. Run `check_locals.py` every phase.
- **Early-return footgun:** each profile must read `c.enc` on every path it
  executes. Tests call the real `weights()` for every profile in every context,
  not just the model in isolation.
- **Declare-before-capture:** any new cache key, such as a context generation
  counter, is declared before the cache that reads it.
- **No combat log:** every new measurement uses `UNIT_COMBAT`, the damage meter
  (`C_DamageMeter`) or `UNIT_SPELLCAST_SUCCEEDED` only.
- **Storage migration:** old `DB.cal` stores have no level stamp or decayed time.
  They're read as "current bracket, undecayed" once, and never crash a load.
- **Raid invariant:** the raid context at level 60 reproduces today's weights
  exactly. That's the regression anchor.

## Decisions needed

1. Four contexts (solo, party, dungeon, raid), or three with party merged into
   dungeon? Recommended: four.
2. Recency half-life (about 10 hours of combat time?) and what counts as the
   same level bracket (5 levels? reset at 60?).
3. Set-to-context binding: how to set it (a `/us` command, a Settings row, or
   both).
4. Should raid get an importance multiplier on top of its time share, or is the
   set binding / pin enough? Recommended: no multiplier, since the binding
   covers it.
5. The first-guess `Cal.ENC` numbers: accept them, or check them in game first
   (log a few solo, party and dungeon sessions on the current build)?
