# GearMeter — notes for whoever (or whatever) works on this next

A World of Warcraft Forever addon. On an item's tooltip, it scores whether
that item is an upgrade for your character's spec, using a per-spec weight
model checked against published sim weights, refined by your own measured
play where the game actually lets an addon measure anything (it mostly
doesn't — see "What the game won't give an addon" below).

Single source file: `GearMeter.lua`, plus `GearMeter.toc` and
`README.md` (the player-facing docs — read that one for what the addon
actually does; this file is for editing the code).

## Before changing anything

1. Read `GearMeter.lua`'s relevant section. It's one big file organized
   into tables (`Cal`, `Sets`, `Pair`, `Doll`, `PROFILES`) — grep for the
   table name, not the whole file.
2. Make the change.
3. Add a regression test in `tests/` that would have caught the bug or
   proves the feature (see "Testing" below). Don't skip this — several
   real bugs this project hit were architectural footguns (see "Known
   footguns") that only a test catches before a player does.
4. Run `python3 tests/run_all.py`. It must pass clean.
5. Bump the version in `GearMeter.toc` — interactive sessions only. Board
   card runs (`agent/<n>-<slug>` branches) never bump it; the poller bumps it
   at merge.
6. Update `README.md` if player-visible behavior changed.

## The 200-local ceiling (read this before adding a top-level `local`)

Lua 5.1 (what WoW's client embeds) caps a chunk's main function at **200
local variables**. This file is close to it on purpose — it's been hit
twice already. `tests/check_locals.py` counts them and exits non-zero
(treated as a test failure by `run_all.py`) once you're past 190, as an
early-warning gate well before the real ceiling.

**Do not add a new top-level `local`** for a new feature. Instead hang it
off one of the existing tables the way the file already does:

```lua
-- wrong: a new top-level local
local function MyNewThing() ... end

-- right: hung off an existing table
function Cal.MyNewThing() ... end
```

`Cal`, `Sets`, `Pair`, and `Doll` are the existing grouping tables. If none
fits, that's a sign the feature needs its own `do ... end` block that
declares exactly one new top-level local (a table) and defines everything
else as fields on it — see how `Pair` or `Cal.Track` are structured for the
pattern.

If `check_locals.py` ever reports you're *over* 200, the file won't load in
game at all — not a bug report, a dead addon until fixed.

## Windows (the PC)

Run Python as `C:\Users\Amnon\AppData\Local\Programs\Python\Python312\python.exe`,
not `python3`/`python`/`py`: the first two resolve to 3.15 (no `lupa` wheel) or the
Store stub. Python 3.12 there has `lupa`.

Board card runs execute as the `gearmeter-agent` Windows user, which can't
read Amnon's profile. Its Python is
`C:\Users\gearmeter-agent\AppData\Local\Programs\Python\Python312\python.exe`
(3.12.10, `lupa` 2.8).

## Testing

```
python3 tests/run_all.py
```

Rebuilds a test harness from the live `GearMeter.lua` (via
`tests/build.py`, which appends a block of test-only exports — `__EC_ALL()`
— to a copy of the source, never to the shipped file) and runs every
`tests/run*.lua` against it with a real Lua interpreter, plus the three
static checks (`check_locals.py`, `check_crit.py`, `check_pipes.py`).

Needs `python3` and the `lupa` package (`pip install --break-system-packages
lupa`). **Use a real Lua runtime** (`lupa.LuaRuntime()`, the default — Lua
5.4/5.5), not `lupa.lua51`. `lupa.lua51` silently tolerated a chunk over the
200-local ceiling in testing once; the real client's Lua 5.1 does not, and
that gap hid a real compile-blocking bug for a while.

`tests/harness.lua` is a minimal mock of the WoW API (`CreateFrame`,
tooltip scanning, talent/trait API, container API, etc.) — extend it when a
test needs something it doesn't stub yet, rather than reaching for the real
game's globals.

When fixing a reported bug, write the regression test to reproduce the
*exact* reported item/scenario where practical (see `tests/run50.lua` for
the Dog Training Gloves case) — a test that only exercises a simplified
version of the bug is easy to satisfy without actually fixing the reported
case.

## Known footguns (already paid for once; don't reintroduce)

- **Random-suffix items**: `GetItemInfo(id)` on a bare numeric item ID
  returns the *base* item, losing any random suffix (e.g. "...of the
  Channeler"). Always resolve the real link from the item's location first:
  `LinkAt` in `GearMeter.lua` decodes the location bits itself and calls
  the container/inventory link APIs. Don't use
  `EquipmentManager_UnpackLocation` — it's Wrath FrameXML and doesn't exist
  on this client; relying on it once lost every set item in your bags.
  `GetItemInfo` is a last-resort fallback only.
- **Install verification by file size**: two different `.toc` versions were
  once byte-identical in size. Compare installs by **content hash**
  (`sha256sum`), never size or mtime alone.
- **A weight function that returns early**: `Improved Stormstrike` was
  priced at zero for the live DPS/Enhancement profile for an entire session
  because its pricing code lived after a `return` in a code path the DPS
  branch never reached (the pricing only existed in the tank-threat
  branch). When adding pricing for something that should apply to a
  profile, make sure the code is actually on a path that profile executes
  — add a test that calls the real weight function for that profile, not
  just the model in isolation.
- **Declaring a cache key after the cache that reads it**: `gearGen` was
  once declared *after* the per-profile cache that closed over it, making
  gear-change invalidation a silent no-op. Declare state right before the
  thing that captures it, with a comment saying why the ordering matters.
- **Conditional/situational stat lines**: a tooltip line like `+30 Attack
  Power against Beasts`, `+10 Spell Power against Undead`, or `+5 Agility
  while in Westfall` is real but not true on every pull. The parser
  (`ParseItem` in `GearMeter.lua`, `COND_SUFFIX` table) strips the
  qualifier clause and routes the value into `st._cond` (disclosed, never
  scored) instead of the plain stat — this has to stay general (any stat,
  any qualifier wording), not special-cased per item. See `tests/run50.lua`.

## What the game won't give an addon

WoW Forever (the modern engine running Classic-era content) **blocks
`COMBAT_LOG_EVENT_UNFILTERED` from addons entirely** — it's not filtered,
it's forbidden, and registering for it raises a UI popup. There is no
per-swing combat log available to this addon, full stop.

The only thing still available is `UNIT_COMBAT`, a plain unit event
(`RegisterUnitEvent(frame, "UNIT_COMBAT", "player", "target")`) that
reports DODGE/PARRY/BLOCK/MISS/WOUND outcomes for the player and target,
with **no spell name attached**. All of the addon's avoidance/crit/hit
measurement (`Cal.Avoid`, the Combat tab's "what actually hit you"
section) is built on this one event. Attributing a specific proc (e.g.
which Windfury swing was which) means correlating `UNIT_COMBAT` timing
against `UNIT_SPELLCAST_SUCCEEDED` — unconfirmed whether this is reliable
enough in practice; `Cal.Trace` exists to gather evidence on that, not as
a finished feature.

Aggregate damage-by-spell is readable via `C_DamageMeter.GetCombatSessionSourceFromType`
(see `Cal.Probe`), which is how the addon gets per-spell damage totals
without a combat log.

Don't propose a feature that assumes a real combat log is available here.
It isn't, and won't be.

## Relationship to `wowsync`: none

This repo is the addon's **source**, and it is entirely separate from
`wowsync.sh` / `wowsync.ps1` (a different tool, in a different private
GitHub repo — `wow-forever-sync` — that syncs the *installed* WTF/AddOns
folders between the player's two machines). Different GitHub repo,
different local folder, different purpose. Don't put this repo's files
inside `.wowsync/`, don't point this repo's origin at `wow-forever-sync`,
and don't treat "push this repo" and "run a sync" as related steps — they
aren't. Installing a built version onto a machine for actual play is a
separate concern from committing source here.

Local folder convention: `~/dev/wow/forever/GearMeter` on the Mac; on
the PC, a plain sibling of wowsync's local repo folder (not inside it) —
e.g. `C:\Users\Amnon\GearMeter`.

## Hard tier

Work in these areas goes to the architect (Opus) only. Every other agent
stops and reports instead of changing them:

- `Cal.*` scoring, `Sets`, `Pair`, `PROFILES` weights
- a new top-level `local`, or restructuring the `do ... end` blocks
- `ParseItem`, `COND_SUFFIX`, random-suffix handling, the `LinkAt`
  location-to-link flow
- anything touching `UNIT_COMBAT` / `Cal.Avoid` / `Cal.Trace` / `Cal.Probe`
- judgment about what the WoW Forever API allows
- the final review of any delegated change before commit

## Agent SDLC is meant to be generic

The agent workflow here (board cards, poller, agent roles in `.claude/agents/`,
tiers, verification levels, review rounds, deploy gates; code in `tools/agent/`,
`tools/ci/`) is planned to be extracted into a standalone open-source project.
When changing it, write process rules in product-neutral terms ("a human can
observe the change in the running product"). Product context (WoW, /reload,
`GearMeter.lua`, the API limits) belongs in a separate product doc that the
primary doc references, not in the process rules. Prefer config over hard-coded
paths and names in `tools/agent/`.

## Verification, review rounds, deploy

- **Baseline first.** Before any change, record the exact
  `X/Y regression tests passed.` line and which static checks fail.
- **Review-fix rounds: up to 5.** One round = implement or fix, run the
  suite, review. Stop at reviewer APPROVE plus `All clear.`. A round where
  the same test failure or the same review finding comes back is a *failed
  attempt*; two failed attempts in a row escalate one tier immediately, even
  before round 5. Round 5 without approval also escalates. Log every
  escalation (command under Delegation).
- **Tool errors are separate:** the same action (an Edit, a command) failing
  twice means stop and report the exact call and error; no third variation,
  no riskier workaround.
- **Proof is one independent run** (runner) against the final files. Read
  the counts, never the exit code alone: Y = baseline + tests added, X = Y,
  output ends `All clear.`. If the suite can't run, the task is NOT VERIFIED.
- **Level, stated with a reason:** *Full* for anything the player sees or
  feels and any Hard-tier change: qa writes failing acceptance tests before
  implementation; runner records SHA-256 of `GearMeter.lua` and
  `GearMeter.toc`; reviewer writes the in-game test plan. *Light* when the
  player sees no difference and the suite already defines correct behavior
  (refactors, cleanup, tests, docs, tooling). When in doubt, Full.
- **Deploy** only through `tools/deploy.ps1` (directly or via the
  deploy-local workflow), never by copying into AddOns. Only on `All clear.`
  with hashes matching the verified run. On a task branch only
  `-Task <id>`, no `.toc` bump there. Exit code 2 = another task holds the
  validation lock: report and stop, never delete the lock. On a deploy
  failure or hash MISMATCH, report verbatim and stop.
- **PR description:** every PR, human or agent, says *what* changed (player-visible effect or
  "none: dark slice"), *how* (the approach and the files that matter), and *why* (the card,
  bug or decision behind it). Add the verification level, the count line, and anything a
  reviewer should look at first. A PR that only says "Closes #N" isn't ready for review.
- **Bot identity:** the poller acts as `gearmeterbot`, so agent PRs and comments come from it and
  Amnon can formally approve them. Owner-authored cards are claimable; a bot-authored card only
  with label `owner-ok` applied by the owner (checked on the issue timeline).
- **Merge conflicts:** when a PR conflicts with main, try to resolve it before asking: merge main
  into the branch (never rebase a pushed branch, never force-push), keep both sides' intent, run
  the full suite, push fast-forward. Stop and ask the human only when the conflict is semantic
  (both sides changed the same behaviour incompatibly, or a test from one side fails against the
  other), with the file, the hunk, both intents and a recommended default. Product-code conflicts
  follow the tier of the code they touch.
- **Who files cards:** the human files cards anywhere. Of the agents, only the architect files
  or promotes cards: it fills every planning field, runs `board.py check-cards` until the card is
  clean, then moves it to Backlog or Ready. Any other agent that finds work files it to Triage
  with the planning fields blank and says so in its report; it never moves a card out of Triage.
- **Merging:** dragging a card to Done is the merge approval. With `merge_on_done: true` in
  `tools/agent/poller.json`, the poller runs `tools/ci/cli.py merge-gate <pr> --done` from its own
  checkout and squash-merges on `merge`; protected paths, weight, schema and CI rules still block
  (card -> Blocked + PR comment). `merge.yml` stays the shift:auto + review-APPROVE path.
- **Testing column = validation deploy** (`tools/agent/poller_testing.py`): dragging a card with an open
  agent PR to Testing fast-forwards the card worktree to the PR head, runs the full suite (needs
  `X/Y regression tests passed.` with X = Y and `All clear.`), records SHA-256 of `<addon>.lua`/`.toc` (addon name = the worktree's single root `*.toc`),
  runs `tools/deploy.ps1 -Task <n>` and posts the `.toc` version and per-file MATCH lines on the issue;
  the deployed source hashes must equal the verified ones. Exit 2 (lock held by another task) -> Blocked
  naming the holder; the lock is never deleted. Ready / Won't do -> `-Release -Task <n>`; Done -> the
  merge path above, then `-PostMerge -Task <n>` from `postmerge_repo` (a separate clean main checkout;
  unset = skipped with one line). Never passes `-Destination`. Not run while the poller is paused;
  suite/deploy capped by `testing_timeout_s`.
  A PR that changes `tools/deploy*` or `tools/*.ps1` is never deployed this way. Deploys only where
  `poller.json` has `testing_deploy: true`, an existing writable `wow_addons_dir`, and the owner's
  `deploy_lock_path` / `deploy_history_dir` / `deploy_savedvars_dir` (passed as `-LockPath` /
  `-HistoryDir` / `-SavedVarsHistoryDir`; the deploy runs as the agent user). Anything missing ->
  one line + Blocked. None of these are set in the shipped `poller.json` (`testing_deploy` is off).
- **Comments after a run finishes** (`tools/agent/poller_resume.py`): an owner comment on an Awaiting
  approval / Blocked / Testing card with an open agent PR goes to the card's last builder session
  (`cs["last_session"]`): peer send if it is live, else a headless `claude --resume` worker job (agent
  user, card worktree, same model, `comment_budget_usd`/`comment_max_turns` caps, MAX_SEND_TRIES retries);
  the answer is posted back as a poller comment. Read-only unless the comment starts with `/fix`: then it
  may edit and commit, and the poller pushes to the card's own agent branch only if the suite passes.
  Resumed sessions never push, merge or deploy themselves. An unclaimed resume job is dropped after
  `resume_claim_timeout_s`; every attempt's cost is ledgered (`comment_resume_attempt`). A gone worktree or transcript gets one line.
- Never commit or push without the user's explicit approval. One exception:
  the board poller may push `agent/<n>-<slug>` branches and open PRs without
  asking, and it merges (merge commit) an agent PR that passes all gates:
  reviewer APPROVE, runner proof, CI green. It escalates to Amnon (Awaiting
  approval, one comment with the reason) instead when: the card is tier hard
  or labeled `risk:high`/`plan-approval`; the diff touches `GearMeter.toc`
  or deploy scripts, or files outside the card's Scope; the diff touches
  `GearMeter.lua` and the card's level is not `light`, is unreadable, or its
  tier is hard (a Light, non-hard card touching it auto-merges only after a
  reviewer APPROVE on Opus, the architect's model; if the approving review ran
  on a lower model, the poller runs one more review round on Opus first, same
  strictness); the
  reviewer wrote an `ESCALATE: <reason>` line; or CI or the merge fails twice.
  Dragging an escalated card to Done stays the manual merge override.

## Communication
- Talk to me like a peer engineer. Plain words, no pleasantries, no apologies.
- Lead with the result or the question. 1–3 sentences by default.
- No step-by-step narration, no recap of what you did unless I ask.
- Bullets only for real lists. No headers in chat replies.
- When you need me: one line saying what you need and why, plus your recommended default.
- An action you can perform but that needs my approval (commit, push, card to Done, merge): ask, and on my yes do it yourself; never hand it back to me as a step. An action you can't perform (tool, guard or permission limit): give me the exact command in a fenced block, plus where to run it and why.
- Subagents return one line: result, files touched, blockers. Nothing else.
- Never delegate to local models (Ollama or any local LLM). Claude models only.

## Delegation
Delegate by matrix. Escalate one tier only after a failed attempt, and log the escalation.
- Matrix: scout/runner = Haiku low (batch one investigation per brief; ~20k cold start each); builder = Sonnet medium; qa = Sonnet medium (acceptance tests before implementation); debugger = Sonnet high; reviewer = Sonnet medium; researcher = Opus high (profile math, stat weights). Main session = Sonnet medium; Opus only for planning, chosen at session start, never switched mid-session (cache loss).
- Escalate (Haiku→Sonnet→Opus) only after two failed attempts; log with: C:/Users/Amnon/AppData/Local/Programs/Python/Python312/python.exe -I C:/Users/Amnon/.claude/ops/ops.py log escalation "<from>-><to> <reason>"
- Brief every delegation with file paths and the acceptance test. Effort is medium by default; high only for debugging and profile math.
- One board card per session. When a hook nudge appears, tell the user in one line to start fresh and write the handoff to ~/.claude/ops/handoffs/<repo>.md, the path the nudge names (goal, state, next step, key files; under 200 words). Not .claude/handoff.md in the checkout, because background sessions cannot write there.
