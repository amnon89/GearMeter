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
