@CLAUDE.md

## Windows (the PC)

Run Python with this exact interpreter path, e.g.:

    C:\Users\Amnon\AppData\Local\Programs\Python\Python312\python.exe tests/run_all.py

Not `python3`, `python`, or `py`:

- `python3` / `python` resolve to Python 3.15, which has no `lupa` wheel, or to
  the Microsoft Store stub.
- The `py` launcher isn't on the PATH of OpenCode's shell.

Python 3.12 at that path has `lupa` installed. The permission allow rules in
`opencode.json` match this exact command text, so use it verbatim.

## Deploying: main vs task branches

`tools/deploy.ps1` is still the only way into the AddOns folder, and the
auto-deploy rule in the lead/architect prompt keeps every check it has: the QA
SHA-256 match after Full, `/deploy` after Light, "All clear." required, stop on a
deploy.ps1 failure or a hash MISMATCH. What changes is which form you run, which
depends on the branch:

- **On `main`:** the plain form, `tools/deploy.ps1` (through `/deploy` or
  directly after Full), as before.
- **On a task branch (any branch other than `main`, including a worktree):**
  only the Validation path, `tools/deploy.ps1 -Task <id>`. Never the plain form.
  It takes the validation lock (`%LOCALAPPDATA%\UpgradeScout\validation.lock`), so
  only one task is in the live game at a time, and it stamps the deployed `.toc`
  as `<version>-t<id>`. The repo `.toc` is not touched: don't bump the version on
  a task branch. The real bump happens once, on `main`, at merge.
- **Exit code 2** means another task holds the lock (the output names it). That is
  not a failure to fix: report it and stop (on the board: Blocked). Never delete
  the lock file by hand to get past it.
- **Merge:** after the merge to `main` and the version bump there,
  `tools/deploy.ps1 -PostMerge -Task <id>` redeploys `main` (unstamped) and
  releases the lock. It refuses unless the branch is `main` and the shipped files
  are committed.
- **Reject:** `tools/deploy.ps1 -Release -Task <id>` releases the lock, then
  `tools/deploy.ps1 -PostMerge` from `main` puts the live game back on `main`.
- Every installing deploy first backs up the addon's SavedVariables to
  `%LOCALAPPDATA%\UpgradeScout\savedvars-history` (newest 20 kept). Restoring
  one is manual, with the game closed.
- `/rollback` works as before. Stamped validation builds are ordinary backups.

## Task pipeline (dev-3.0 board)

Applies when a dev-3.0 card launched you (a task branch in a worktree, `DEV3_TASK_ID`
set). It applies to the top-level agent the column launches, never to subagents.
The design and the reasons are in `docs/dev3-pipeline-plan.md`; the columns, allowed
exits and tier chains are in `tools/board/board.json`.

1. **Leave the launch column through an allowed exit**, on success and on failure
   (`tools/board/board.json`, `columns.<name>.exits`). If you are blocked or
   failing: `dev3 task move --status user-questions`, then `dev3 attention "<why>"`,
   then stop. `dev3 attention` only lights a red badge on the card; it does not move
   it, so the move comes first. Task ids are `seq:<N>`. Custom columns (Blocked,
   Stalled, UX Review, Validation, Merge) are addressed by id, not name; the ids are
   in `board.json`. Check `$LASTEXITCODE`, not stderr: dev3 prints information to
   stderr.
2. **Checkpoint protocol.** `.task/checkpoint.md` in the task branch holds: goal,
   acceptance criteria, plan steps marked done / in progress / to do, files touched,
   the last `X/Y regression tests passed` line, the last WIP commit SHA, and the next
   action.
   - Read it first at session start. dev-3.0 injects recent notes into Claude Code
     sessions only, not OpenCode ones.
   - Mark a step in progress before starting it.
   - When it is done, mark it done and make a WIP commit (code and checkpoint in the
     same commit).
   - On resume, check that the checkpoint's SHA matches `git log`. Uncommitted
     changes belong to the step marked in progress: inspect that diff or redo the
     step.
   - Write a short `dev3 note add "<text>"` at each stage exit, for the board.
   - `.task/` is removed at merge. Never commit it to `main`.
3. **WIP commits are allowed on task branches** (approved). Never on `main`. A commit
   or push to `main` still needs explicit approval from the user. WIP commits stay
   local: do not push a task branch unless asked.
4. **Unrelated bugs:** do not fix them. Search the open cards for the same bug first
   (`dev3 tasks list --json`, match titles yourself; there is no text search), then
   file a new card with the repro and where it was seen. At most 3 new bug cards per
   session. A bug card is not a child: it does not block this card.
5. **Questions** are labelled `question:spec` (a parent can answer) or `question:user`
   (needs the user's decision). For now all go to the user.
6. **Starting another task** from a worktree needs the user's answer in the dev-3.0
   app (it auto-launches after about a minute if untouched). The call can print
   "Still waiting for the user's answer" until it times out even after the task has
   started: check `dev3 task show --json` for the card leaving To Do before retrying.
7. **Permission prompts are invisible on the board.** The card shows "Agent is
   Working" while OpenCode waits for an answer to a prompt. Do not run commands
   `opencode.json` does not allow when a task can't be answered. Never run OpenCode
   with `--auto`: it approves everything not explicitly denied, and the `git commit`,
   `git push` and `git reset` rules are `ask`, not `deny`.
8. **Validation** is the live game, before merge. From a task branch, deploy only with
   `tools/deploy.ps1 -Task <id>` (see "Deploying" above). Do not bump `.toc` on a task
   branch.

dev-3.0 itself owns the `dev3.exe` allow rules and `autoMode` text in the user's
`~/.claude/settings.json`. They affect Claude Code sessions only. Leave them alone.