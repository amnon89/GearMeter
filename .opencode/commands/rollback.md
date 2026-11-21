---
description: Roll the live WoW Forever install of UpgradeScout back to the previously deployed version (verified by SHA-256)
---

Roll the live WoW Forever install of UpgradeScout back to an earlier deployed
build, using the backups `tools/deploy.ps1` keeps in
`%LOCALAPPDATA%\UpgradeScout\deploy-history`. Follow these steps exactly, in
order. Do not improvise other commands.

Arguments: `$ARGUMENTS`

- empty: restore the most recent backup that differs from what is installed
  (running `/rollback` twice therefore undoes the first rollback)
- `list`: run step 1 only, show its output, and stop
- a backup folder name (as shown by `list`): restore that backup; add
  `-To <name>` to every `rollback.ps1` command below

1. Show what is available:

   `powershell -NoProfile -ExecutionPolicy Bypass -File tools/rollback.ps1 -List`

2. Preview, writing nothing:

   `powershell -NoProfile -ExecutionPolicy Bypass -File tools/rollback.ps1 -DryRun`

   If it exits non-zero, show its output verbatim and STOP. Otherwise tell the
   user the **version being replaced** and the **version being restored**
   (the `replacing installed version:` and `restoring version:` lines) and the
   restored build's recorded commit.

3. Run the rollback:

   `powershell -NoProfile -ExecutionPolicy Bypass -File tools/rollback.ps1`

   This script and `tools/deploy.ps1` are the only things allowed to write
   into the AddOns folder. Do not copy, move, or delete files there any other
   way (no `Copy-Item`, `cp`, `robocopy`, or edits to files under
   `C:\Program Files (x86)\...`), even if the script fails. If it exits
   non-zero or prints any `MISMATCH`, report its output verbatim and stop.

4. Report to the user:
   - the version replaced and the version restored
   - the `manifest sha256` / `installed sha256` lines and the `-> MATCH`
     line for both `UpgradeScout.lua` and `UpgradeScout.toc`
   - the backup folder the replaced build was saved to (so this rollback can
     itself be reverted with `/rollback`)
   - a reminder: if WoW Forever is running, they need to type `/reload` in
     game. Do not try to detect, start, stop, or control the game.

5. Source repo: this command has not touched it, and must not. Run
   `git status --short` and show the output. Show the restored build's
   recorded commit from step 2/3 (`restored build's full commit:`) and, if it
   is known, `git log -1 --oneline <commit>`. If the manifest said `dirty`,
   say so: the restored build was deployed from uncommitted changes, so that
   commit is not an exact match for it. If the commit is `unknown`, say so.

   Then ask the user whether they also want the source changes reverted to
   match the restored build. Take **no** git action (no `git checkout`,
   `git restore`, `git reset`, `git revert`, `git stash`, no edits) unless the
   user explicitly approves, and if they do, propose the exact commands first.

This has nothing to do with wowsync. Do not touch any `.wowsync` folder or the
`wow-forever-sync` repo, and do not commit or push anything.
