# Phase C decisions (2026-11-27)

## Phase B live check
- Prompt hook fires live (a nudge state file exists for the session; the context nudge fired at 161k).
- Status line: not observed by the model (UI only). SubagentStart log: not observed (no `events.jsonl` yet; the first subagent was a general-purpose one launched after the settings loaded, and the file is absent, so the SubagentStart hook payload or event name may differ from the assumption; check next session).
- Named agents (scout, runner, ...) were NOT available: agents load at session start. The rubric ran as a general-purpose agent with model opus, effort high.

## Done (all uncommitted)
- `tools/ci/gates.py` (pure rules), `tools/ci/cli.py` (toc-check, package, weight-check, merge-gate, board-move, board-stuck, revert-plan, notify), `tools/ci/notify.sh`.
- `tests/test_ci_gates.py` (20 tests), wired into `tests/run_all.py`; run_all passes (57/57 + static checks). The test caught a real bug (a `lstrip("./")` stripped the dot of `.github/`, which would have let workflow edits past the protected-path gate).
- `docs/review-rubric.md` (Opus, high). Note it found `CLAUDE.md` stale: the code decodes item locations itself (`LinkAt`, UpgradeScout.lua ~1472), `EquipmentManager_UnpackLocation` does not exist on this client. Not fixed in CLAUDE.md (needs your OK). No golden tests exist yet; the rubric asks for one when a profile has none.
- `.github/workflows`: ci, board-sync, stuck, review (reviewer + fixer), merge (gate), release (nightly), promote, rollback, deploy-local; `.github/actions/notify`; `.pkgmeta`; `.luacheckrc`.
- `docs/phase-c/board-setup.md`: ordered runbook for the board work.

## Not done / not verified
- Board mapping and restructure (Task 5): `gh` not logged in. Nothing on the board was read or changed.
- Push channels: logic tested (quiet hours, 30-min batching, ETA override, urgent bypass); no ntfy push ever sent; no topic/secret exists.
- Task 7a: existing harness already had 57 regression tests; I added no golden-per-profile or SavedVariables fixture-loader tests yet (the rubric points at that gap).
- Every workflow: YAML parses (pyyaml) but none was linted with actionlint (not installed), run with `act`, or run on GitHub. `luacheck` is not installed locally. `claude-code-action@v1` inputs, `BigWigsMods/packager@v2` args and `gh` flags are from memory, unchecked.
- `deploy.ps1 -DryRun` runs from the repo; a real deploy and `wowsync` call were not run. `WOWSYNC_CMD` on the runner is unset; the wowsync folder was not found on this PC.
- Done-when scenarios (test card walks statuses; overnight PR merges; protected-path PR flagged) are only covered at the decision-logic level by unit tests.

## Judgment calls
- Weight-drift check is heuristic: numeric `name = value` lines moved >15% in the diff of UpgradeScout.lua (weights are literals inside functions; no schema). It reported nothing on the current 400-line diff against main.
- Reviewer verdict travels in the review body's first line (APPROVE / CHANGES_REQUESTED) because GITHUB_TOKEN cannot formally approve by default. Cycle count = verdict-bearing reviews.
- Security: review/board/merge workflows use `pull_request_target`/`workflow_run` (base-branch copy). The merge job freezes `tools/ci` before checking out the PR head and runs the frozen copy with `CI_ROOT`. Protected paths include `.github/`, `tools/ci/`, LICENSE, secrets/.env.
- Single `PROJECT_PAT` for everything (board, variables, pushes, releases) so pushes and releases re-trigger workflows; a leaked PAT is therefore broad. Split it later if wanted.
- Held-push state lives in repo variable `NOTIFY_STATE` (not secret); `QUIET_UNTIL` variable carries the /offline ETA (Task 4 should set it).
- Everything that publishes or merges is gated on repo variable `AUTOMATION_ENABLED == 'true'`, so merging these files changes nothing until you flip it.
- Full rollback publishes the restored stable zip as a normal (non-pre) release `<stable>-restore.<ts>`, since a rollback should reach everyone fast; change if you prefer a pre-release.
- Nightly cron is 04:30 UTC (06:30 Israel in winter, 07:30 in summer).
- Local deploy reuses the existing `tools/deploy.ps1` (backup + SHA-256 verify) instead of a new script.
- Rubric was written as an Opus general-purpose subagent because named agents were unavailable.
- Notifications (2026-11-28): GitHub is the alert surface for now. Blocked cards and failed releases file an issue that @-mentions the owner, authored by the Actions bot (GitHub does not notify you of your own activity, so never the PAT); delivery is the GitHub mobile app. Quiet hours and 30-minute batching still apply. ntfy is deferred, not removed: set the `NTFY_TOPIC` secret and notify.sh/cli.py use it instead. Revisit if GitHub pushes prove too slow or noisy. Less setup and friction was the reason.
- `PROJECT_PAT` is one classic token with `repo` + `project` scopes (fine-grained tokens cannot edit user-owned Projects).
