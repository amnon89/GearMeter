<!-- written 2026-11-27 08:14:22 +02:00 -->
Written: 2026-11-27 08:14:22 +02:00

# Handoff: UpgradeScout profile models

This file was written automatically at the time above. The static part was written at 08:13. The
"Live snapshot" sections below were captured when the file was written.

## Goal

Before the addon is published, add a weight model (`PROFILES` entry) for every viable class Ã—
role in WoW Forever.

## Decisions made so far

- **One model per class Ã— role.** A role is split only where stat weights really diverge. Race
  is a modifier inside a formula, not its own model.
- **Viability:** comes from research, recorded in `docs/profile-coverage.json` (29 models: 11
  existed before this work, 18 are new).
- **Weights must follow the context: solo, party, dungeon, raid.** The design is in
  `docs/context-weights-plan.md`, and none of it is implemented yet:
  - one table of defaults per context (`Cal.ENC`);
  - values measured from your own play replace the defaults;
  - weights are computed per context and blended by your recent combat-time share;
  - pinning a context, or binding an equipment set to one, overrides the blend.
- **New profiles follow the live `PROFILES.frost` pattern:**
  - per-encounter defaults;
  - mana priced on how long a bar lasts (a 180 s raid fight gives back the old `mp5 = 36 Ã—
    manaW`);
  - hit valued against each encounter's own miss chance.
- **Fresh mage** (no talents): stays Fire.
- **Parallel model agents:** at most 3 at a time. 6 to 8 at once hit the 5-hour usage limit
  every time.

## Where things are

**Worktree** `C:\Users\Amnon\.local\share\opencode\worktree\ea7eb2\frost-mage`, branch
`feat/frost-mage`, off `main` 9d2d58c. All new work is here.
- `UpgradeScout.lua`: `PROFILES.frost` is landed, with `INFO.frost`, `WATCH.frost`, `AUTO.MAGE =
  { false, "fire", "frost" }` and `"frost"` in `ORDER`.
- `tests/run73.lua` and `tests/run74.lua`: the Frost acceptance tests.
- **QA-verified:** `55/55 regression tests passed.` and `All clear.` (baseline 53/53).
- **QA SHA-256:**
  - `UpgradeScout.lua`: `74CDF99AE8BEDF45935CF18A3462BB30D301442E4DC2E434D57F7B3E89F9D61B`
  - `UpgradeScout.toc`: `7F800AF6A5C50656B7B31B6E393EEE4F214E1EF388D29FE503AAB7C9BFCBC226`
- **Not deployed:** `tools/deploy.ps1 -Task frost-mage` exited 2, because the validation lock is
  held by task `flurry-mw-tracking`. Don't delete the lock. Once it's released, run that command
  again from the worktree after checking the hashes still match.
- **The `.toc` is not bumped:** this is a task branch, so the bump happens on `main` at merge.
- **Nothing is committed.** Commits and merges need the user's approval.
- `docs/profile-drafts/`: every draft, plus `BRIEF.md` (the instructions every model agent
  follows) and `QUEUE.md` (the queue, session IDs, open decisions and needed revisions).

**Main checkout** `C:\Users\Amnon\UpgradeScout`: on branch `fix/flurry-mw-tracking`, with another
session's uncommitted work. Don't touch it. Copies of the docs there (`docs/profile-*`,
`docs/context-weights-plan.md`) are older; the worktree copies are current.

## How a draft lands (follow the Frost run)

1. Record the baseline: run `C:\Users\Amnon\AppData\Local\Programs\Python\Python312\python.exe
   tests/run_all.py` in the worktree.
2. QA Mode 1 writes acceptance tests from the draft's player-terms criteria. QA must not read the
   draft. Use the next free test numbers; 69 to 72 are taken on other branches, and 73 and 74 are
   Frost.
3. Review the draft against the live code:
   - check every talent name exists in `TREES`;
   - add `INFO.<key>` (required: the Talents and Math tabs throw without it);
   - add `WATCH.<key>`, the `AUTO` line and the `ORDER` entry.
4. Implement it, run the suite, then probe the real Lua numbers against the draft's table. The
   drafts were checked only with JavaScript ports.
5. QA Mode 2: one suite run, SHA-256 of both files, and the manual in-game test plan.
6. Check the hashes, then run `tools/deploy.ps1 -Task <id>`. Exit 2 means report it and stop.

Land one model at a time: they all edit the same `AUTO` / `ORDER` / `INFO` areas. Drafts that
touch shared code need extra care:
- `demonology`: a one-line `petInD` condition in `Weights()`;
- `survival`: the weapons mode;
- `holypriest` / `discipline` / `shadow`: `TREES.PRIEST` and `AUTO.PRIEST`;
- `holypaladin` / `protpaladin` / `retribution`: `TREES.PALADIN`.

## Unverified bug reports (from the holypriest draft, not fixed)

- `GetChar` may double-count healing for a saved set: `c.heal + d.heal + d.sp` at about line
  1656. Whether it does depends on how `ParseItem` splits "damage and healing" items.
- The Gnome Intellect bonus is in the wrong units for healing profiles. The effect is tiny.
- The measured raid fight length averages trash fights in with bosses.

## Next actions

1. Keep 3 model agents running from `QUEUE.md`. `protpaladin` and `retribution` start after
   `holypaladin` finishes, because they need its `TREES.PALADIN`.
2. When a result comes in: mark it drafted in `QUEUE.md`, record any new open decision there,
   and start the next queued model.
3. Ask the user the open decisions in `QUEUE.md`.
4. After the drafts: either build phase 1 of `context-weights-plan.md`, or land drafts one at a
   time. The user decides which comes first.

## Live snapshot: queue (`docs/profile-drafts/QUEUE.md`)

# Profile model queue

Three drafts run at a time, to stay under the 5-hour usage limit (raised from two on 2026-11-27). Each agent follows `BRIEF.md`.
When a draft finishes, the next one in the queue starts. The session IDs belong to agents that
were already launched once and stopped on the limit before writing anything; resume them
instead of starting new ones.

| # | Key | Model | Status | Session |
|---|---|---|---|---|
| 1 | arcane | Arcane Mage | drafted | ses_de5bdaf7affeuO8Do69mXL7w8k |
| 2 | demonology | Demonology Warlock | drafted | ses_de5bd9632ffed2ugXhGna3t9w9 |
| 3 | discipline | Discipline Priest | drafted | ses_de5bdc9a7ffeGuGUPRneu6K2B9 |
| 4 | holypaladin | Holy Paladin (owns TREES.PALADIN) | running | ses_de5bd7f30ffeDZB4ttbl1Zu5up |
| 5 | protpaladin | Protection Paladin | queued, after holypaladin | ses_de5bd62b5ffeepBnmJ6tQFymZ4 |
| 6 | retribution | Retribution Paladin (+ Shockadin branch) | queued, after holypaladin | ses_de5bd49b0ffeqxO8XX7ki7G2Mg |
| 7 | balance | Balance Druid | running | ses_de45dfcfeffeEqCFzuGIcNa4Kh |
| 8 | bear | Feral Bear tank | running | ses_de45cd4daffertn7joG1VwWfw0 |
| 9 | restodruid | Restoration Druid | queued | new |
| 10 | arms | Arms Warrior | queued | new |
| 11 | assassination | Assassination Rogue | queued | new |
| 12 | subtlety | Subtlety Rogue | queued | new |

## Revisions needed before landing

The drafts below predate the per-encounter rule in `BRIEF.md`. They still price mana on the
fixed 3-minute window, so each needs a revision pass before it lands:

- survival
- fury
- shadow

Other fixes found by later drafts:

- holypriest: it prices Heal rank 4 at its full coefficient at 60. SixtySim and ForeverSixty
  report a Forever rule that cuts low ranks' share of healing power, so healing power is slightly
  overvalued. Found by the discipline draft.

## Open decisions

- **Default context with no data.** The healer drafts (holypriest, discipline) default to
  dungeon. The brief, frost, arcane and demonology default to raid at 60 and solo below it.
  Pick one rule.
- **Party row.** discipline and arcane add a `party` encounter row. It only takes effect once
  the party context exists (phase 2 of the context-weights plan).
- **Priest with no talents (levels 1-9):** Holy or Shadow.

## Landed

- frost: in `UpgradeScout.lua` on `feat/frost-mage`, QA-verified 55/55. Its validation deploy is
  waiting on the flurry task's lock.


## Live snapshot: draft files

```
arcane.lua              22100 bytes  2026-11-27 08:05
arcane.md               32200 bytes  2026-11-27 08:07
BRIEF.md                 5549 bytes  2026-11-27 01:47
demonology.lua          25023 bytes  2026-11-27 08:08
demonology.md           29195 bytes  2026-11-27 08:10
discipline.lua          22344 bytes  2026-11-27 08:09
discipline.md           28650 bytes  2026-11-27 08:11
frost.lua               18272 bytes  2026-11-26 18:33
frost.md                40940 bytes  2026-11-26 18:37
fury.lua                20201 bytes  2026-11-26 17:07
fury.md                 32695 bytes  2026-11-26 17:10
holypriest.lua          20957 bytes  2026-11-26 18:30
holypriest.md           39390 bytes  2026-11-26 18:33
QUEUE.md                 2431 bytes  2026-11-27 08:13
shadow.lua              20810 bytes  2026-11-26 17:11
shadow.md               33760 bytes  2026-11-26 17:14
survival.lua            16040 bytes  2026-11-26 17:06
survival.md             36073 bytes  2026-11-26 17:10
```

## Live snapshot: git (worktree)

```
branch: feat/frost-mage
HEAD:   9d2d58c Remove the one-spell on-screen readout (/us track, Settings row, counter frame); clear its saved values at login (0.27.0)
 M UpgradeScout.lua
?? docs/context-weights-plan.md
?? docs/profile-coverage.json
?? docs/profile-drafts/
?? tests/run73.lua
?? tests/run74.lua
```

## Live snapshot: shipped-file hashes and validation lock

```
74CDF99AE8BEDF45935CF18A3462BB30D301442E4DC2E434D57F7B3E89F9D61B  UpgradeScout.lua
7F800AF6A5C50656B7B31B6E393EEE4F214E1EF388D29FE503AAB7C9BFCBC226  UpgradeScout.toc
validation.lock: none
```
