# GearMeter agentic SDLC: clean-slate plan

Draft, 2026-12-01. Nothing here is applied yet.

## Where we are

- Product: `GearMeter.lua` (6.0k lines), `.toc`, README, docs, 97 test files.
- Process: about **15k tracked lines** (54k on disk with local state) across
  `tools/agent`, `.claude/agents`, launcher tests, 9 workflows, 2 GitHub Projects, and a
  296-line CLAUDE.md. More process than product, for one developer on one file.
- The real bottleneck is not code throughput. It is the one step only you can do: playing
  the build in game. The old process kept that step and built a poller, card state machine,
  validation lock and resume jobs around it.

## Principles

1. **Use built-in Claude Code and GitHub features before writing tooling.** Subagents,
   hooks, worktrees, `/code-review`, Issues, Actions. Custom code only where the product
   needs it (deploy with hash checks, the 200-local check).
2. **Fixed cost per task is the enemy.** Every agent cold start costs ~20k tokens before it
   does anything; every card has setup overhead. So: fewer agents per task, fewer, larger
   tasks.
3. **You are in the loop only for what only you can do:** decide what to build, and play it.
4. **Deterministic checks run in CI, not in a model.** Tests, the locals ceiling, crit and
   pipe checks, hash comparison.

## Keep, remove, archive

| Keep (product, unchanged) | Keep (product-adjacent) | Remove |
|---|---|---|
| `GearMeter.lua`, `.toc`, `README.md`, `docs/`, `Media/`, `art/`, `tests/` (minus launcher tests), `LICENSE`, `.pkgmeta`, `.luacheckrc` | `tools/deploy.ps1` and its helpers (`rollback.ps1`, `DeployHistory.ps1`, `SavedVarsBackup.ps1`, `ValidationLock.ps1`), `tools/ci/` (CI and release packaging use it), workflows `ci`, `release`, `deploy-local`, `rollback` | `.claude/agents/*`, `tools/agent/`, `tools/ops/`, `tools/gear.ps1`, `tests/test_launcher_*`, workflows `board-sync`, `merge`, `promote`, `review`, `stuck`, the card issue templates, both GitHub Projects, process sections of CLAUDE.md |

Before removal: tag `pre-cleanslate` so all of it is one `git checkout` away. Close the
Projects (don't delete); carry open cards over as plain issues.

## The new loop

```
Issue (you, one line)
  -> Spec                 Opus planning session, batched       [GATE 1: you pick order]
  -> Build                Sonnet session in a worktree; test first, then code
  -> Review               /code-review in-session; Opus review only for Hard tier
  -> CI                   ci.yml: suite + static checks, required to merge
  -> Merge                automerge.yml: label `reviewed` + green CI (no human)
  -> Release candidate    nightly pre-release, installed on the PC; opens/updates the
                          `in-game` issue: what changed + tick boxes from every PR
  -> In-game check        you play it and tick the boxes              [GATE 2]
  -> Release              last tick: bump .toc, tag, GitHub release, CurseForge (automatic)
```

**Intake.** GitHub Issues with labels instead of a Project board: `inbox`, `ready`, `hard`,
`in-game`, `needs-human`. You file a one-liner; nothing else is required from you.

**Spec.** One Opus session per batch (weekly, or when the inbox has 3+ items) turns inbox
issues into specs in the issue body: goal, acceptance criteria, files in scope, tier,
verification level (Full = visible in game; Light = not). It proposes an order. That
proposal is Gate 1.

**Build.** One session per issue, Sonnet medium, own worktree. It writes the failing test,
implements, runs the suite, opens the PR. No separate qa/scout/runner/reviewer agents for
normal work: they paid cold starts to re-learn what the build session already knew.
Hard-tier issues (scoring, weights, ParseItem, LinkAt, UNIT_COMBAT, new top-level locals)
run on Opus instead.

**Review.** `/code-review` in the build session, up to 3 fix rounds. Same finding twice =
stop and label the PR `needs-human` instead of grinding. Hard tier gets one Opus review.

**Dark slices** stay as a rule, used sparingly: split only when a feature can't fit one PR.
Each extra PR is a full fixed cost.

**In-game check, batched.** Merged work accumulates on main and you validate it together:
deploy main, play with one combined test plan (collected from the merged PRs' "how to check
in game" sections), then tag the release. One deploy, one play session, many changes. No
validation lock needed: there is one candidate at a time.

## Where you are required

| Gate | What | How often | Why only you |
|---|---|---|---|
| 1. Priority | approve the batch order from the spec session | per batch | product call |
| 2. In-game | tick the boxes in the `in-game` issue; the last tick releases | per release | only you can play |

Merges need no human: a bad change reaches only your PC (pre-releases never go to
CurseForge) and `git revert` undoes it. `needs-human` PRs are the exception.

You are **not** needed for: filling card fields, moving cards, merges, review rounds,
non-semantic conflicts, deploying the candidate, tagging or publishing the release.

Outside the gates you are pinged only for: a semantic merge conflict, a review loop that
failed twice, or a weights question that is really a product question.

## Token optimization

Ordered by expected saving.

1. **No poller, no headless workers, no per-card agent fan-out.** The old per-card shape
   (scout, qa, builder, reviewer, runner, architect) was ~6 cold starts, ~120k tokens of
   setup per card. New shape: one session per issue, plus at most one Opus review.
2. **CLAUDE.md under 80 lines.** It loads into every session and every subagent. Keep: what
   the addon is, the test command, the 200-local rule, the Hard-tier list, the gates. Move
   footguns and API limits to `docs/engineering.md`, referenced, read on demand.
3. **Map for the 6k-line file.** A generated index (`tools/map.py`: table/function -> line
   range) so a session reads 80 lines instead of grepping or reading 6,000.
4. **Quiet test output.** The suite prints only the count line and failures (a flag on
   `run_all.py`, or a PostToolUse hook that trims). A green run costs ~1 line.
5. **One model per session, no switches** (cache). Sonnet by default; Opus only for spec
   batches, Hard-tier builds, Hard-tier review.
6. **Short sessions.** One issue per session, closed at merge. A PR comment starts a fresh
   small session with the diff, not a resume of a stale transcript.
7. **Measure.** Log tokens and your touch count per issue during the pilot. Cut any step
   that costs more than it catches.

## Rollout

1. **Snapshot:** tag `pre-cleanslate`, close Projects, convert open cards to labeled issues.
2. **Remove** the process files in one PR (Light; suite unchanged).
3. **Add** lean CLAUDE.md, `docs/engineering.md`, labels, PR template, `tools/map.py`,
   quiet test mode, `automerge.yml` (branch protection and native auto-merge need GitHub
   Pro on a private repo, so a workflow merges `reviewed` PRs on green CI instead),
   `tools/release_check.py` + `ingame-check.yml` (the in-game issue and the stable release).
4. **Pilot** on 3 real issues (one Hard). Record tokens per issue and pings to you. Adjust.
5. **Extract** later, only if the lean version holds up: small enough to be a template,
   not a framework.

## Decided

- 2026-12-01: every PR merges on green CI + review approval (label `reviewed`); Amnon
  gates releases, not merges. Pre-releases stop going to CurseForge. The in-game check is
  a GitHub issue; ticking its last box releases automatically.
