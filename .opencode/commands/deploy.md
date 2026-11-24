---
description: Run the tests, then install UpgradeScout.lua + .toc into the live WoW Forever AddOns folder and verify by SHA-256
---

Deploy the current working copy of UpgradeScout to the live WoW Forever install.
Follow these steps exactly, in order. Do not improvise other commands.

1. Run the test suite:

   `C:\Users\Amnon\AppData\Local\Programs\Python\Python312\python.exe tests/run_all.py`

   If it exits non-zero, or the output does not end with `All clear.`, STOP.
   Show the failure output verbatim and do not run step 2. Nothing gets copied.

2. Only if step 1 passed, check the branch (`git rev-parse --abbrev-ref HEAD`) and
   run the deploy script in the form that matches it:

   - On `main`:
     `powershell -NoProfile -ExecutionPolicy Bypass -File tools/deploy.ps1`
   - On any other branch (a task branch or worktree), only the Validation path. Take
     the id from the task (`DEV3_TASK_SEQ`, or ask the user if it is not set):
     `powershell -NoProfile -ExecutionPolicy Bypass -File tools/deploy.ps1 -Task <id>`
     Never the plain form there, and don't bump `.toc`.
   - **Exit code 2** means another task holds the validation lock (the output names
     it). That is not a failure to fix: report it and stop. Never delete the lock
     file by hand.

   This script is the only thing allowed to write into the AddOns folder.
   Do not copy, move, or delete files there any other way (no `Copy-Item`,
   `cp`, `robocopy`, or edits to files under `C:\Program Files (x86)\...`),
   even if the script fails. If it fails, report its output and stop.

3. Report to the user:
   - the `.toc` version that was installed
   - the source and installed SHA-256 hash for both `UpgradeScout.lua` and
     `UpgradeScout.toc`, and whether each one matched
   - the `backed up installed version ...` line, if any (the previous build
     is kept in `%LOCALAPPDATA%\UpgradeScout\deploy-history`; `/rollback`
     restores it)
   - a reminder: if WoW Forever is running, they need to type `/reload` in game.
     Do not try to detect, start, stop, or control the game.

This has nothing to do with wowsync. Do not touch any `.wowsync` folder or the
`wow-forever-sync` repo, and do not commit or push anything.
