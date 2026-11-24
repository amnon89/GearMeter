# dev-3.0 pipeline plan

Status: agreed design. Step 1 done and committed (2026-11-24). Next: step 2,
which starts with the user installing dev-3.0. Steps 3-9 not started. Written 2026-11-24 from the planning
session with the user. This file is the source of truth for the work below; update
it when a step is finished or a decision changes.

dev-3.0: https://dev3.h0x91b.com/ · repo https://github.com/h0x91b/dev-3.0 ·
agent support matrix:
https://github.com/h0x91b/dev-3.0/blob/main/agent-support-matrix.md

## Goals

1. Experiment with dev-3.0 as the board and task host for UpgradeScout.
2. Run addon tasks at different stages in parallel (for example, one waiting for
   UX review while another is in validation), each in its own git worktree.
3. Route work by complexity tier (Easy / Medium / Hard) to cheaper or stronger
   models, as AGENTS.md already does.
4. Keep working when a vendor's subscription quota runs out, by falling back to
   another vendor's subscription.
5. If the pilot succeeds: replace subagent delegation with card delegation.

## Fixed decisions

- **PC only.** dev-3.0 runs on the Windows PC. No Mac setup for now.
- **Subscriptions only. No API balance with any vendor.** Claude Pro (already used
  through OpenCode on top of Claude Code; keep that route), plus free tiers.
  Therefore **no LLM proxy** (LiteLLM or our own): a proxy needs API keys, and
  subscriptions only work through each vendor's own sign-in. Fallback happens at
  agent level instead: the task is relaunched with another vendor's agent.
- **No model in the control layer.** Card moves on failure, unblocking and
  fallback selection are done by hooks and scripts, never by an LLM, so they keep
  working when every vendor is out of tokens.
- **WIP commits on task branches are allowed** (approved by the user). Never on
  `main`. Commits and pushes to `main` still need explicit user approval.
- **Telemetry off** in dev-3.0 (`DEV3_TELEMETRY=off` or Settings → System →
  Telemetry).
- Sessions are kept short. A switch of vendor costs a full re-read of the context;
  we accept that because it lets work continue.

## Board

Pipeline:

    Inbox → Triage → Work → AI Review → UX Review → Validation → Merge → Done

Side columns:

| Column | Meaning | Who clears it |
|---|---|---|
| Blocked | label `blocked:deps` (a dependency isn't merged), `blocked:children` (parent waiting for its children), `blocked:quota` (out of tokens; note records vendor and reset time) | the unblock script |
| Has Questions | needs an answer | the user, or the parent for spec questions (later) |
| Stalled | an agent exited without leaving its column through an allowed exit | the user |

- **Tier is a card label** (`tier:easy` / `tier:medium` / `tier:hard`), set in
  Triage. There is one Work column; its launcher reads the label.
- **Allowed exits** per column live in a board config file
  (`tools/board/board.json`, name to be confirmed). Example: Work → AI Review,
  Has Questions, Blocked.
- **Validation** = deployed to the live game for in-game testing, before merge.
  At most one card is in Validation at a time, enforced by a lock (step 1).
- To answer a question: write the answer in a note and drag the card to Work.

## Rules for agents (go into AGENTS.md in step 3)

Apply to the top-level agent a column launches (lead / architect / their
per-vendor equivalents), never to subagents.

1. **Leave the launch column through an allowed exit**, on success and on
   failure. Blocked or failing → Has Questions with `dev3 attention`, then exit.
2. **Checkpoint protocol.** `.task/checkpoint.md` in the task branch holds: goal,
   acceptance criteria, plan steps marked done / in progress / to do, files
   touched, last `X/Y regression tests passed` line, last WIP commit SHA, next
   action.
   - Mark a step in progress before starting it.
   - When it's done, mark it done and make a WIP commit (code and checkpoint in
     the same commit).
   - On resume: check that the checkpoint's SHA matches `git log`. Uncommitted
     changes belong to the step marked in progress: inspect that diff or redo the
     step.
   - Write a short `dev3 note` at each stage exit for the board.
   - Read the checkpoint first at session start. dev-3.0 injects recent notes
     into Claude Code sessions only, not OpenCode ones.
   - `.task/` is removed at merge.
3. **Unrelated bugs:** file a new card in Inbox with the repro and where it was
   seen. Don't fix it. Search existing cards for duplicates first. At most 3 new
   bug cards per session. A bug card is not a child: it doesn't block the current
   card and doesn't count against the depth limit or the child cap.
4. **Questions** are marked either `question:spec` (the parent can answer) or
   `question:user` (needs a decision from the user). Phase 1: all go to the user.

## Fallback order

| Tier | Order |
|---|---|
| Hard | Claude (Opus) → wait for reset (`blocked:quota`) |
| Medium | Claude (Sonnet) → ChatGPT → Gemini → Grok\* → Copilot Free → wait |
| Easy | local Qwen (`qwen3-coder:30b` on Ollama) → Gemini → Copilot Free |

\* Only if Grok has a subscription sign-in route usable from OpenCode. If it is
API-key only, it is out.

- Qwen is never a fallback for Medium: Medium edits `UpgradeScout.lua`, and Qwen
  once truncated the whole file. Easy tasks never edit `UpgradeScout.lua` or
  `UpgradeScout.toc`.
- **Account state is global** (`tools/board/accounts.json`, name to be
  confirmed): vendor → `exhausted_until`. When Claude is marked out, every launch
  (new, resumed, next stage) skips it until the reset. Tasks running on a fallback
  switch back at their **next stage**, not mid-stage. A Pro reset can be days
  away (weekly limit).
- Reset time sources: the vendor's error message; dev-3.0's Claude rate-limit
  tracking; otherwise re-check periodically.
- **Per-vendor agent sets.** A lead on ChatGPT needs its subagents (qa,
  sonnet-worker, explore) on ChatGPT too. Generate each vendor's OpenCode agent
  definitions from one template so prompts don't drift.
- Free-tier limits change often. Record the current ones in step 2.

## How an out-of-tokens failure is detected

The model can't move its own card when it's out of tokens, so the move is done by
code that keeps running:

- **Claude Code `StopFailure` hook**: a shell command Claude Code runs itself when
  a usage limit ends a turn. dev-3.0 already uses it (moves the card to Has
  Questions). Ours marks the vendor exhausted, sets `blocked:quota`, moves the
  card to Blocked and updates the checkpoint. Step 2 must confirm which move wins.
- **OpenCode plugin**: JavaScript in the OpenCode process, reacts to a
  rate-limit session error, does the same.
- **Launch wrapper**: catches any abnormal process exit.
- Verified (Anthropic API errors docs): errors can arrive **mid-stream** after an
  HTTP 200. The realistic risk is a limit hit between requests of a longer task,
  after files were edited. The checkpoint protocol handles that case.

## Session reuse vs fresh start

The launcher resumes the old session only if all of these hold. Otherwise it
starts a fresh session from the checkpoint.

- same vendor and model (the cache belongs to one model);
- time since the session's last request is below that vendor's cache lifetime
  minus a margin (e.g. under 4 min for a 5-min lifetime);
- the session is under a size limit (keeps sessions short).

Cache lifetimes are config values per vendor, measured in step 2 for **every**
vendor in the chains.

## Card delegation (phase 2, only if the pilot succeeds)

1. The parent (lead / architect) writes complete specs and creates one child card
   per spec, with a tier label, branched from the **parent's branch**. It sets
   `blocked:children` on itself, moves to Blocked and exits.
2. Children go Work → AI Review → merge **into the parent branch**. Never into
   `main`, never to Validation.
3. When the last child finishes, the unblock script moves the parent to Work. It
   starts (fresh or warm, per the rule above), reads its checkpoint, and does the
   final review of the combined diff (Hard tier). Only the parent goes on to UX
   Review → Validation → Merge.

Kept as subagents: `explore` and `local-worker` lookups (too small to be worth a
card). QA Mode 1 → implementation → QA Mode 2 become cards with dependencies (QA
must not see the implementation; separate cards enforce that).

Guardrails:

- depth limit: children can't create children (or at most one more level);
- at most 5 children per parent;
- children that edit `UpgradeScout.lua` run one after another (`depends_on`).
  Only children that touch different files run in parallel;
- `depends_on: [card ids]` in the board config, unless dev-3.0 has native
  dependencies;
- `token_kpi.py` sums a parent and all its children, so we can see whether card
  delegation is actually cheaper than subagents.

## Implementation steps

Every step is tooling. Nothing changes in the game before the pilot's Validation
stage. Leave unrelated uncommitted work in the tree untouched.

### 1. Validation lock and deploy changes (independent of dev-3.0)

**Status: done 2026-11-24.** `tools/ValidationLock.ps1`,
`tools/SavedVarsBackup.ps1`, `tools/deploy.ps1` modes, `tools/deploy_tests/*.ps1`
(run by `tools/test_deploy_rollback.ps1`: 258/258), AGENTS.md "Deploying" section.
Choices beyond the contract: `-DryRun` always exits 0 and prints "a real run
would be REFUSED (exit 2)"; branch and argument errors (exit 1) are checked
before the lock (exit 2); if the post-merge lock release fails after a verified
install, it exits 1 and the lock stays.
Follow-up (same day, 272/272): an **unreadable** lock file last written 5+ min ago
(`$Script:ValidationLockStaleSeconds = 300`) is stale. `Request-`/`Remove-ValidationLock`
and every deploy replace it automatically (`Clear-StaleValidationLock`), and the
deploy prints "removed a stale unreadable lock file". A **readable** lock never
expires; refusal messages show how long it has been held ("held for 3 days").

- `deploy.ps1 -Task <id>`: create the lock atomically outside the repo
  (`%LOCALAPPDATA%\UpgradeScout\validation.lock`, `CreateNew` semantics). It
  records the task id, branch and SHA-256 of `UpgradeScout.lua` and
  `UpgradeScout.toc`. If another task holds the lock, refuse and name that task.
- Release the lock on merge or reject (explicit command, e.g. `-Release`).
- A validation deploy stamps a temporary `.toc` version (e.g. `0.26.7-t12`). The
  real version bump happens once, at merge.
- Back up the addon's SavedVariables file(s) before every deploy.
- After a merge, deploy `main` again so the live game matches `main`.
  `/rollback` keeps working.
- Tests for all of the above, in `tools/test_deploy_rollback.ps1`.
- AGENTS.md: deploy from a task branch only through the Validation path. The
  existing auto-deploy rule keeps its hash checks.

#### Step 1 interface contract

All three files run on Windows PowerShell 5.1. Variables are case-insensitive
(`$task` is `$Task`), and a function that returns a one-element array returns the
bare element, so callers wrap list results in `@()`. The two helpers are
dot-sourced and self-contained: they never call or redefine a function from
`DeployHistory.ps1` or `deploy.ps1` (`Get-Sha256`, `Get-TocVersion`,
`Write-JsonFile`, `Read-JsonFile`, `Test-PathUnder`, `Get-SafeName`, `Fail`, ...).
Private helpers get a prefix (`VLock-*`, `SVBak-*`). JSON is written as UTF-8
without a BOM. Hashes are lowercase hex SHA-256.

**Default locations.** Everything derives from deploy.ps1's `-HistoryDir`
(default `%LOCALAPPDATA%\UpgradeScout\deploy-history`), so a test that passes a
sandbox `-HistoryDir` can never reach the real files:

| What | Default |
|---|---|
| lock file | `<parent of HistoryDir>\validation.lock` = `%LOCALAPPDATA%\UpgradeScout\validation.lock` |
| SavedVariables backups | `<parent of HistoryDir>\savedvars-history` |
| WTF folder | derived from `-Destination` by `Get-WtfDir` (below) |

##### `tools/ValidationLock.ps1` (dot-sourced)

`$Script:ValidationLockDefaultPath = Join-Path $env:LOCALAPPDATA 'UpgradeScout\validation.lock'`

Lock file: JSON
`{ task, branch, files: { "UpgradeScout.lua": sha, "UpgradeScout.toc": sha }, acquiredAt, updatedAt }`
(timestamps `(Get-Date).ToString('o')`). `files` are the hashes of the **repo
source** files (the unstamped `.toc`).

- `Test-ValidationTaskId([string]$Task)` → `[bool]`. Valid ids match
  `^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$` (the id ends up in a `.toc` version).
- `Get-ValidationLock([string]$LockPath = $Script:ValidationLockDefaultPath)` →
  `$null` if no lock file, else
  `[pscustomobject]@{ Task; Branch; Files; AcquiredAt; UpdatedAt; Path; Corrupt }`.
  A file that exists but doesn't parse or has no `task` gives `Corrupt = $true`
  and `Task = $null` (also the case for a file another process is still writing).
- `Request-ValidationLock([string]$Task, [string]$Branch, $Hashes, [string]$LockPath = default)`
  → `[pscustomobject]@{ Acquired; New; Holder; Message }`.
  `$Hashes` is an IDictionary or pscustomobject keyed by file name.
  - No lock: creates the parent folder if needed, then creates the file with
    `[IO.File]::Open($LockPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)`
    and writes the JSON. `Acquired = $true; New = $true`. If `CreateNew` fails
    because the file appeared meanwhile, fall through to the "exists" cases.
  - Held by the same task (case-insensitive): rewrites `branch`, `files`,
    `updatedAt`; keeps `acquiredAt`. `Acquired = $true; New = $false`.
  - Held by another task: `Acquired = $false`, `Holder` = that lock, `Message`
    names it, e.g. `validation lock is held by task 't7' (branch 'task/t7', since 2026-11-24T10:00:00...)`.
  - Corrupt: `Acquired = $false`, `Message` says the lock file at `<path>` is
    unreadable and must be inspected and deleted by hand.
  - Invalid task id: throws. Other I/O errors: throw.
- `Remove-ValidationLock([string]$Task, [string]$LockPath = default)` →
  `[pscustomobject]@{ Released; WasHeld; Holder; Message }`.
  No lock: `Released = $false; WasHeld = $false`. Held by `$Task`: deletes it,
  `Released = $true; WasHeld = $true`. Held by another task or corrupt:
  `Released = $false; WasHeld = $true`, file untouched, `Message` names the holder
  (or says delete by hand).
- `Format-ValidationLockHolder($Lock)` → the `task '<id>' (branch '<b>', since <acquiredAt>)` string.

##### `tools/SavedVarsBackup.ps1` (dot-sourced)

`$Script:SavedVarsKeep = 20`

- `Get-WtfDir([string]$Destination)` → string or `$null`. For
  `<root>\Interface\AddOns\UpgradeScout` returns `<root>\WTF`. Returns `$null`
  unless the parent folder is named `AddOns` and its parent `Interface`
  (case-insensitive). Pure path logic: reads nothing.
- `Get-SavedVarsFiles([string]$WtfDir, [string]$AddonName = 'UpgradeScout')` →
  sorted full paths of every existing file matching
  `<WtfDir>\Account\*\SavedVariables\<AddonName>.lua` and `.lua.bak`, and
  `<WtfDir>\Account\*\*\*\SavedVariables\<AddonName>.lua` and `.lua.bak`
  (per-character). `@()` if `$WtfDir` is empty or doesn't exist. Read-only.
- `Backup-SavedVars([string]$WtfDir, [string]$BackupRoot, [string]$Reason = 'deploy', [string]$AddonName = 'UpgradeScout')`
  → `[pscustomobject]@{ Path; Files; WtfDir; Message }`.
  - Throws if `$BackupRoot` is empty or inside `$WtfDir`.
  - No WTF folder or no files: `Path = $null; Files = @()`, creates nothing,
    `Message` says why.
  - Otherwise creates `<BackupRoot>\<yyyyMMdd-HHmmss>[-<n>]_<reason>\` (reason
    sanitised to `[A-Za-z0-9._-]`; `-2`, `-3`... on a same-second clash), copies
    each file to its path relative to `$WtfDir` (e.g.
    `Account\ALTONYP\SavedVariables\UpgradeScout.lua`), verifies every copy by
    SHA-256 (throws on mismatch), then writes `manifest.json`
    `{ timestamp, reason, wtfDir, files: { "<relative path>": sha } }`.
    `Files` = the relative paths.
  - Then prunes to the newest `$Script:SavedVarsKeep` backups (folders directly
    under `$BackupRoot` that have a `manifest.json`, newest by manifest
    timestamp, then name). Never touches any other folder.
- `Get-SavedVarsBackups([string]$BackupRoot)` → newest first,
  `[pscustomobject]@{ Name; Path; Manifest }`; `@()` if none.

Restoring a SavedVariables backup is manual in step 1 (copy the files back with
the game closed).

##### `tools/deploy.ps1` new parameters and modes

New parameters (existing `-Destination`, `-HistoryDir`, `-DryRun` unchanged):

    [string]$Task,
    [switch]$Release,
    [switch]$PostMerge,
    [string]$LockPath = '',            # '' -> <parent of HistoryDir>\validation.lock
    [string]$SavedVarsHistoryDir = '', # '' -> <parent of HistoryDir>\savedvars-history
    [string]$WtfDir = ''               # '' -> Get-WtfDir $Destination

deploy.ps1 dot-sources `DeployHistory.ps1`, `ValidationLock.ps1` and
`SavedVarsBackup.ps1` from `$PSScriptRoot`. Current branch:
`git -C $RepoRoot rev-parse --abbrev-ref HEAD`; `HEAD` (detached) or a git error
means "no branch".

Guards (exit 1): the lock's folder and `SavedVarsHistoryDir` must be outside the
AddOns folder and the repo, not under a wowsync path; `SavedVarsHistoryDir` must
not be inside `HistoryDir` or the WTF folder. Invalid combinations exit 1:
`-Release` with `-PostMerge`, `-Release` without `-Task`, a `-Task` that fails
`Test-ValidationTaskId`.

Exit codes: `0` done (or dry run, or nothing to release), `1` any failure,
**`2` refused because the validation lock is held by another task** (or is
corrupt). The board scripts use `2` to tell "wait" from "broken".

| Mode | Command | Behaviour |
|---|---|---|
| plain | (no new flags) | As today. If any lock is held: exit 2, name the holder, and say to finish with `-PostMerge -Task <id>` or `-Release -Task <id>`. |
| validation | `-Task <id>` | Branch must exist and not be `main` (else exit 1). Lock held by another task → exit 2. Deploys the working copy with the `.toc` version stamped **in the deployed copy only**: `<ver>-t<id>` when `<id>` is all digits, else `<ver>-<id>` (`0.26.9` + `12` → `0.26.9-t12`). The repo `.toc` is never written. No `## Version:` line → exit 1. |
| post-merge | `-PostMerge [-Task <id>]` | Branch must be `main` and the shipped files clean (`shippedFilesDirty` false), else exit 1. Deploys unstamped. Lock held by `<id>`: deploy, then release it after verification. Lock held by someone else, or held and no `-Task` → exit 2. No lock: deploy normally. If the lock's validated `UpgradeScout.lua` hash differs from main's, print a `note:` line (not an error). |
| release | `-Release -Task <id>` | Only `Remove-ValidationLock`. No backups, nothing written to the game. Released or nothing held → exit 0. Held by another / corrupt → exit 2. |

Order for the three installing modes:
guards → source files → lock check (`Get-ValidationLock`; refuse per table) →
SavedVariables backup (`Backup-SavedVars $WtfDir $SavedVarsHistoryDir <mode>`;
a throw → exit 1, nothing overwritten; no files found → print it and go on) →
addon backup (`Backup-Installed`, as today, reason = mode) → validation mode only:
`Request-ValidationLock` (not acquired → exit 2; nothing installed yet) → install
→ verify by SHA-256 → `Write-InstalledRecord` (version = the deployed, possibly
stamped version; via = `deploy` / `validation` / `post-merge`) → prune → post-merge
only: `Remove-ValidationLock`.

The SavedVariables backup runs on **every** installing deploy, including when
the addon files are already identical. The stamped `.toc` is built in memory
(only the `## Version:` value changes; every other byte is kept) and written
straight to the destination. "Would need a backup" and verification compare
against the stamped hash, and each file still prints one `-> MATCH` /
`-> MISMATCH` line. Output adds `  mode: ...`, `  branch: ...`, the stamped
version noted as "deployed copy only", and a `  saved variables: ...` line.

`-DryRun` works with every mode, writes nothing (no lock, no backups), and reports
the lock state, the stamped version, and the SavedVariables files it would back up.

rollback.ps1 is unchanged. Backups of stamped builds are ordinary backups, so
`/rollback` restores them by hash like any other.

##### Tests

`tools/test_deploy_rollback.ps1` also runs every `tools/deploy_tests/*.ps1` in a
child `powershell -NoProfile -ExecutionPolicy Bypass -File`. Each file builds
and deletes its own `%TEMP%` sandbox, never touches the real AddOns, WTF,
deploy history, savedvars history or lock path (it fingerprints the real lock path
and `savedvars-history` before and after, as the parent does for AddOns and
history), and ends by printing exactly one line `<pass>/<total> <name> checks passed.`
and exiting 0 or 1. The parent adds those counts to its total. A file that prints
no count line, or runs 0 checks, counts as one failure.

### 2. Install dev-3.0 and verify (spike, findings recorded in this file)

The user installs the Windows build (unsigned, SmartScreen warning). Telemetry
off. Then verify and record:

- a column can launch our script as its agent;
- moving a card by CLI starts the target column's agent;
- a script can read a card's labels; `dev3 task create` sets the base branch,
  labels and starting column;
- exact `dev3 task move` / `dev3 note` / `dev3 attention` / `dev3 task list`
  (search) syntax;
- native dependencies or parent/child links, if any;
- scheduled or recurring runs (for the unblock timer); fallback is a Windows
  scheduled task;
- whether our `StopFailure` hook or dev-3.0's own move wins;
- `opencode run` exits non-zero on a rate limit;
- resuming a specific OpenCode session from a script (`--session <id>`);
- **cache lifetime of every vendor in the chains** (Claude via Claude Code,
  ChatGPT, Gemini, Grok, Copilot, local Qwen = n/a);
- subscription sign-in routes for Gemini and Grok in OpenCode; current free-tier
  limits for each vendor;
- whether dev-3.0's skills and hooks (written into `~/.config/opencode/skills/`,
  `~/.claude/skills/`, `.claude/settings.local.json`) conflict with ours.

### 3. Board config and AGENTS.md rules

- Columns, allowed exits, tier chains, per-vendor cache lifetimes in
  `tools/board/`.
- AGENTS.md: the agent rules above, WIP commits on task branches, and the
  Validation path.
- `.opencode/prompts/lead.md` (shared by lead and architect), "Auto-deploy"
  section: it still says to run plain `tools/deploy.ps1`. Add the branch rule from
  AGENTS.md "Deploying: main vs task branches" (on a task branch only
  `deploy.ps1 -Task <id>`, exit 2 = lock held: report and stop; `-PostMerge` /
  `-Release` at merge/reject). Check `.opencode/commands/deploy.md` too. Left
  over from step 1, which was scoped to AGENTS.md only.

### 4. `tools/run-agent.ps1` (launch wrapper, the Work column's agent)

- Read the tier label and global account state, pick vendor and agent set.
- Refuse to start a card whose `depends_on` aren't merged → Blocked
  (`blocked:deps`).
- Warm-session reuse or fresh start (rules above). Record session id, vendor and
  last-request time.
- Run the stage non-interactively (`opencode run`), so the process always ends.
- After exit: if the card is still in its launch column → Stalled. If it's in a
  column that isn't an allowed exit → flag it. This also closes the Windows gap
  (no tmux, so no "No agent" mark when an agent exits cleanly).

### 5. Out-of-tokens detection

- Claude Code `StopFailure` hook and the OpenCode plugin, as described above.

### 6. Unblock script

- Runs when a card merges and on a timer.
- `blocked:deps` → Work when all dependencies are merged.
- `blocked:children` → Work when the last child has finished.
- `blocked:quota` → Work when an allowed account for the card's tier is
  available. Hard waits for Claude.

### 7. Per-vendor agent sets

- One template → OpenCode agent definitions per vendor (lead, architect, qa,
  sonnet-worker, explore, local-worker).

### 8. Pilot

- Three parallel tasks: one docs, one tests, one addon task taken through UX
  Review and Validation.
- One forced out-of-tokens run.
- One small parent card with two children, one depending on the other.
- One bug card filed during a pilot task.
- Record results, token KPI and problems in this file.

### 9. Card delegation (only if the pilot succeeds)

- Rewrite the delegation section of AGENTS.md and the lead / architect prompts
  per "Card delegation" above.

## Open risks

- dev-3.0's Windows build is new and "may still be rough".
- OpenCode in dev-3.0: no automatic status hooks (status goes through a skill);
  dev-3.0's own resume only reopens the most recent session.
- Validating a branch that changes the SavedVariables format, then rolling back,
  can break saved settings (hence the backup in step 1).
- Parallel tasks that all edit `UpgradeScout.lua` can conflict at merge, and the
  200-top-level-locals ceiling still applies. The final review before merge stays
  Hard tier.
