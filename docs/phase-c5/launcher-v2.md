# Phase C.5 v2: local board launcher

Status: proposed 2026-11-28 (architect). Replaces `launcher-design.md` (v1), which assumed hosted GitHub Actions. v1 stays as the reference for details marked "as v1".

## 0. What changed from v1, and why

| v1 | v2 | Why (Amnon's call) |
|---|---|---|
| Hosted Actions run claim, run, review, merge | A **poller** and a **worker** on the always-on PC | No minutes quota to get stuck on |
| Ready + label `agent:go` triggers | **Ready alone** triggers; the poller polls the board every 60–120 s | Dragging is the only action |
| Auto-merge after reviewer APPROVE | **Amnon merges** by dragging to Done, after testing in game | He tests every player-visible card |
| Plan approval for epics, optional | **Straight through**; agents ask (Blocked + question) only when it's really his call | Trust the architect |
| Models fixed per role | Card fields win; the role matrix is only the fallback. Hard tier always Opus | The planner's estimate decides |
| Unattended runs on the PC rejected (D6) | Runs as `gearmeter-agent`, a low-privilege user (`agent-user-setup.md`) | Isolation instead of the cloud |
| Git-ref CAS lock across hosts | One poller process, local lock file | Single host now |

## 1. Columns

| Column | Starts work? | Who moves cards in |
|---|---|---|
| Backlog | no | Amnon, planner (epic children) |
| Triage | no | new issues; the architect when it needs Amnon |
| **Ready** | **yes, the only trigger** | Amnon |
| In progress | — | poller |
| Blocked | no | poller (question in a comment) |
| Awaiting approval | no | poller |
| Testing | deploys the card's branch; the poller labels it `deployed` while that build is installed and verified | Amnon |
| Done | merges | Amnon |

Rules: Backlog → Ready directly is fine. A card with missing fields gets an architect **plan stage** first (tier, verification level, model, effort, scope, acceptance test), then runs. Answering a Blocked card = comment, then drag to Ready. Rework = comment on the card, drag it from Awaiting approval or Testing back to Ready; the next run gets the comment. Dragging a card out of In progress **stops its run** (the worker kills the process) and keeps the branch. An open PR holds its card's scope lock only while the card's Status is not in `lock_release_statuses` (default Blocked, Backlog, Triage), so a parked card does not stall others.

Won't do: move the card to the **Won't do** Status, or close its issue as **Not planned** on GitHub (from any column, including Ready, Blocked and In progress). Either way the poller leaves the board as if the card never existed: it stops a running run, closes the card's agent PR and deletes its branch, drops its worktree, base bundle and run state (which releases its scope lock), closes the issue as not planned if it is still open, sets Status to Won't do, and removes the card from every other card's Depends on. A card that was Blocked only on dependencies goes back to Ready once none are left; otherwise its why names the dependencies still open. Each step is idempotent: later ticks change nothing, and a failed step is retried next tick. The poller never claims an item whose issue is closed or whose item is archived, whatever its Status says.

## 2. Pipelines

The card's verification level picks one. Every stage is a separate `claude -p` run with that stage's agent, model and effort.

| Level | Stages |
|---|---|
| Light (docs, tooling, refactors, tests) | builder (+ regression test) → script verify → reviewer ↔ builder, ≤5 rounds → script proof run |
| Full (player-visible) | **qa** writes failing tests → script confirms **red** → builder → script verify **green** → review rounds ≤5 → proof run + SHA-256 of `.lua`/`.toc` → reviewer writes the in-game plan |
| Hard (CLAUDE.md Hard tier) | as Full, but the architect (Opus) implements and does the final review |

TDD is enforced by script, not trust: the qa commit must fail the suite, the head must pass, and the builder's diff may not touch qa's test files (a violation fails the stage). Escalation as CLAUDE.md: two failed attempts in a row → one tier up, logged with `ops.py log escalation`; two more → Blocked.

End state: Awaiting approval, with the PR link, the in-game plan (Full/Hard) and the hashes. Light cards may go straight to Done.

## 3. Processes

**Poller** (runs as Amnon; holds the GitHub token; the only thing that pushes, opens PRs, writes the board or deploys). Each tick, one board read, then:

1. Ready cards: lint (as v1 §4.2 minus labels and shifts), order, check caps and scope locks, claim (Status → In progress, ledger line), write a job for the worker.
2. In progress: collect finished stages, push the branch, start the next stage or move the card. A card dragged elsewhere → tell the worker to stop it.
3. Testing: deploy that card's branch with `tools/deploy.ps1 -Task <id>` (no `.toc` bump). One card at a time; a second one waits with a comment (deploy.ps1's validation lock, exit 2). The poller (read-only on the lock and the install) puts a `deployed` label on the card while the lock names it, the deploy record, the installed file and the branch tip on origin all carry the same hash, and removes it with one comment naming the failed condition when that stops being true.
4. Done (newly dropped): update the branch if behind, re-run the suite, merge, bump the `.toc` patch on main in one commit, close the issue.
5. Render the pinned status issue; once a day, the digest.

**Worker** (runs as `gearmeter-agent`, started at boot by the `GearMeter card run` task; holds only the Claude token). It takes jobs from `C:\agent\jobs\`, runs each stage in its own worktree under `C:\agent\GearMeter\wt\card-<n>`, commits locally, and writes `result.json` (RESULT line, usage, test output tail). It never pushes. Card runs pass `--strict-mcp-config` with an empty config and disallow `Task`, `WebFetch`, `WebSearch`, `mcp__*` (as v1 §4.2).

The poller fetches the worker's commits from the worktree path, so `gearmeter-agent` needs no GitHub credentials.

## 4. Failures and quota

As v1 §4.4, with these changes:
- Quota/rate limit: the card goes back to **Ready at the top of the queue**, attempt not counted, branch kept; all claiming pauses until the parsed reset time (or 60 min). The status issue shows the reset time.
- Poller or worker crash: on restart, the poller re-reads the board and the job folder; a job with no result and no live process counts as a failed attempt.
- PC reboot: both come back with the boot task (worker) and a logon task (poller).

## 5. Safety carried over from v1

Protected paths and "agents never edit their own gates" (§4.5), the test-deletion rule, owner-only input, the connectors guard (G24), per-card/day/week caps (D7 values), the 200k context stop and the whole-file read guard for `GearMeter.lua` (T12). Dropped: hosted-minutes caps, shifts, kill-switch repo variables. The kill switch is now a `pause` file the poller checks each tick, plus a pinned Control issue label for the phone.

## 6. Naming

New things that are hard to rename later use GearMeter: `gearmeter-agent`, `C:\agent\GearMeter`, task `GearMeter card run`, env `GM_CARD_RUN`, comment marker `<!-- gm-agent ... -->`, the agent user's Claude token label.

## 7. CLAUDE.md changes this needs (Amnon's OK)

- The poller may push `agent/<n>-<slug>` branches and open PRs without asking; merging needs his drag to Done.
- Agents don't bump `.toc`; the poller bumps it at merge.
- The agent user's Python path, for card runs.
- Fix the stale `EquipmentManager_UnpackLocation` footgun (v1 D9).

Status 2026-11-28: all four applied to CLAUDE.md with Amnon's OK (uncommitted). D9's other half, dropping the duplicated Communication/Delegation block, is **rejected**: card runs execute as `gearmeter-agent`, which cannot read Amnon's `~/.claude`, so the repo copy is the only one they see. Open for B3: the escalation log command points at `C:/Users/Amnon/.claude/ops/ops.py`, which the agent user can't run; the worker needs its own log target.

## 8. Build plan: bootstrap, then dog-food

Bootstrap here, with the normal matrix (architect plans, builder builds, reviewer reviews):

| # | Task | Done when |
|---|---|---|
| B0 | Spike: v1 A1–A4, A8, A11, plus: can `claude -p` run a repo agent (`--agent` or `--append-system-prompt` from `.claude/agents/*.md`)? Can the poller fetch from the worker's worktree? | `docs/phase-c5/spike.md`, each item verified or false with output |
| B1 | `tools/agent/policy.py`: lint, order, caps, classify, next attempt, TDD red/green check | ≥25 pure tests |
| B2 | `tools/agent/board.py`: one GraphQL read, field and status writes, fake transport | tests with no network |
| B3 | Worker + job/result handoff | fake `claude` end to end |
| B4 | Poller core: Ready → claim → Light pipeline → Awaiting approval, plus the progress channel (below) | one real throwaway card goes through |

Progress channel (Amnon, 2026-11-28): the worker streams `stream-json` and writes a per-job heartbeat (B3). The poller (B4) edits one marked progress comment per running card each tick (stage/round, model, elapsed, tokens vs budget, last steps, heartbeat age), mirrors a one-liner into a `Stage` text field, flags a card stalled after 10 min without heartbeat change, and shows poller/worker last-seen on the status issue. Edits are silent; @mentions only for Blocked, Awaiting approval, failure/escalation, quota pause. Stop: drag out of In progress (one card), `pause` label on the Control issue (claiming), `stop-all` label (kill every run).

After B4, every remaining piece goes on the board as a card: the Full/Hard pipelines, Testing deploy, Done merge + bump, review rounds, failure/escalation, quota pause, status issue, digest, epic planner, the GearMeter rename. Cards that edit `tools/agent/**` or other protected files get the architect's diff review on top of Amnon's approval.

## 9. Open decisions

| # | Decision | Recommended |
|---|---|---|
| O1 | Existing Phase C workflows | **Decided 2026-11-28:** keep only `ci.yml` on hosted (no Claude, a few minutes per PR, gives PRs a status check). Fold review, merge, board-sync, stuck, release, promote, rollback and deploy-local into the poller |
| O2 | Cards running at once | 2 to start, with scope locks |
| O3 | Repo rename timing | Rename the GitHub repo and local folder before B0. The addon rename (`.toc`, SavedVariables migration) is its own Full card later |
