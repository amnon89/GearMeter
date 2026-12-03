# GearMeter

A WoW Forever addon: on an item's tooltip, scores whether it's an upgrade for your spec,
using per-spec weights checked against published sims, refined by measured play.
Source: `GearMeter.lua` (one file), `GearMeter.toc`, `README.md` (player docs).
Reference, read when relevant: `docs/engineering.md` (navigation, 200-local rule,
footguns, API limits, install). Process rationale: `SDLC-PLAN.md`.

## Working on the code

- Find code with `python tools/map.py <Name>`, then read only that range. Never read
  `GearMeter.lua` whole.
- **No new top-level `local`** (Lua 5.1's 200-local cap; see `docs/engineering.md`). Hang
  new code off `Cal`, `Sets`, `Pair`, `Doll` or a table you add in one `do ... end` block.
- Every change gets a regression test in `tests/` that fails without it. Bugs: reproduce
  the exact reported item/scenario.
- Test: `python tests/run_all.py` (PC: the Python312 path in `docs/engineering.md`).
  Pass = `X/Y regression tests passed.` with X = Y, then `All clear.`
- Update `README.md` when player-visible behavior changes. Don't bump `.toc` in a PR; the
  version moves at release.

## Tiers

**Hard** (Opus builds it, Opus reviews it; label `hard`): `Cal.*` scoring, `Sets`, `Pair`,
`PROFILES` weights; a new top-level `local` or restructured `do` blocks; `ParseItem`,
`COND_SUFFIX`, random-suffix handling, `LinkAt`; anything on `UNIT_COMBAT` / `Cal.Avoid` /
`Cal.Trace` / `Cal.Probe`; judgment about what the WoW Forever API allows.
Everything else is normal: Sonnet, reviewed in the same session.

## Verification level (per PR)

- **Full**: Amnon can see the change in game after a `/reload`. Its PR has a "Check in
  game" list; those items become tick boxes in the in-game check issue.
- **Light**: he can't (tests, tooling, docs, refactors, dark slices: code with no caller
  or behind a setting that defaults off). No in-game items.
- Both merge the same way (step 5). Amnon gates releases, not merges.
- A dark slice that turns out reachable is mislabeled: make it Full. The PR that turns a
  feature on is Full and its test plan covers the dark slices it exposes.
- Split a feature only when it can't fit one PR; every PR has a fixed cost.

## Spec (planning an issue)

The spec session writes these into the issue body, then labels it `ready`:

- **Goal, acceptance criteria, files in scope, tier, level.**
- **`Run: <model> <effort>`**, the cheapest that will do it right:
  `haiku low` for docs, text and one-line fixes; `sonnet medium` by default;
  `opus high` for Hard tier and stat-weight or profile math.
- **Split** only when one PR can't hold it. Then create GitHub sub-issues under the parent
  (`gh issue create`, then `gh api repos/{owner}/{repo}/issues/<parent>/sub_issues
  -F sub_issue_id=$(gh api repos/{owner}/{repo}/issues/<child> --jq .id)`), one PR each, numbered in build order, each with its own
  `Run:` line. Every slice but the last lands dark; the last turns the feature on, is
  Full, and its check list covers the whole feature. Fold a slice too small to stand alone
  into the next. The parent closes when the last child merges.

## The loop

1. **Issue** (`inbox`): Amnon files a one-liner.
2. **Spec** (Opus, batched): writes goal, acceptance criteria, files in scope, tier,
   level into the issue; labels `ready`; proposes an order. Amnon approves the order.
3. **Build** (one session per issue, own worktree, branch `issue/<n>-<slug>`): first
   check the issue's `Run:` line against your own model; a mismatch means stop and say
   which model to start instead (a model can't change mid-session). An issue touching
   more than one area gets a short plan as an issue comment before any code, so a
   restarted session reads it instead of re-deriving it. Then failing test, code, suite.
4. **Review**: `/code-review` in the session, up to 3 fix rounds. The same finding or
   failure twice in a row: stop, label the PR `needs-human`, say why in one comment.
   Hard tier: one Opus review pass before merge.
5. **PR**: says what changed for the player (or "none: dark slice"), how, why (`Closes
   #n`), the level, the count line, and for Full a short `**Check in game**` list of
   `- [ ]` items Amnon can do in a minute each. Once the review approved (Opus for
   `hard`), add label `reviewed`: that label is the approval, and `automerge.yml` merges
   when CI is green. Never add it while a finding is open.
6. **Candidate** (nightly, `release.yml`): packages main as a GitHub pre-release and uploads
   it to CurseForge as Alpha (Amnon installs it with the CurseForge app on Alpha), and
   `tools/release_check.py` opens or updates the one `in-game` issue: what changed, plus
   every merged PR's checks as tick boxes, assigned to Amnon.
7. **In-game check** (Amnon): ticking the last box, or closing the issue as completed,
   runs `ingame-check.yml`: bumps `.toc` on the candidate commit, tags `vX.Y.0`, merges
   it back to main, publishes the release and uploads it to CurseForge as Beta (Release once the
   repo variable `CF_RELEASE_TYPE=release`; Amnon can also flip a file on its CurseForge
   page). A failed check:
   he comments `bug: ...` on the issue and `ingame-bug.yml` files it as a bug (`bug`,
   `inbox`). Other comments are just comments.

## Rules that are guards, not preferences

- Commit and push only on a branch, never to `main`. Merge only per step 5; tag only per
  step 7.
- Never deploy by copying into AddOns; Amnon installs builds with the CurseForge app, and the
  only scripted install is `tools/deploy.ps1` (run by hand). On a hash MISMATCH or
  deploy failure, report verbatim and stop.
- Merge conflicts: merge main into the branch (no rebase or force-push of a pushed
  branch), keep both intents, rerun the suite. Semantic conflict: `needs-human`.
- The same tool call failing twice: stop and report the call and error.
- No local models. Claude models only.

## Communication

Peer-engineer tone, result first, 1-3 sentences. One decision per message; when you need
Amnon, one line with what, why, and your recommended default.
