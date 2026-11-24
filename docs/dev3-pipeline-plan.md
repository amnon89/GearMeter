# dev-3.0 pipeline plan

Status: agreed design. Step 1 done and committed (2026-11-24). Step 2 (spike):
dev-3.0 installed and verified on 2026-11-24, findings under "### 2."; a few items
are still open or deferred (list at the end of that section). Findings that change steps 3-7 are
noted in those sections ("Note from step 2"). Step 3 done 2026-11-25 (uncommitted). Steps 4-9 not started. Written 2026-11-24 from the planning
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

| Tier | Order (route) |
|---|---|
| Hard | Claude Opus (Claude Code) → wait for reset (`blocked:quota`) |
| Medium | Claude Sonnet (Claude Code) → ChatGPT (OpenCode) → Gemini (dev-3.0 agent) → Grok (OpenCode)\* → Copilot Free (OpenCode) → wait |
| Easy | local Qwen (`qwen3-coder:30b` on Ollama, OpenCode) → Gemini (dev-3.0 agent) → Copilot Free (OpenCode) |

\* Grok has a vendor-announced OpenCode OAuth (SuperGrok) but it is unverified. If
it turns out to be API-key only, it is out.

**Corrected 2026-11-25 (step 3, by route):** Claude runs through **Claude Code** (the
dev-3.0 Claude agent), the official route for Pro. Claude through OpenCode
(`claude-agent/*`) is not a confirmed official route (Anthropic, 2026-04-04): it stays
for interactive use and is not a pipeline fallback. Gemini goes through dev-3.0's own
Gemini / Antigravity agents; the OpenCode community plugin `opencode-antigravity-auth`
is out (reported bans). ChatGPT, Grok and Copilot Free are tagged `unverified` in
`tools/board/board.json` until a real sign-in is tried. The machine-readable chains
are in that file.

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

**Spike setup (2026-11-24).** dev-3.0 v1.65.2 (`6d84e6b2`), unzipped to
`C:\Users\Amnon\dev-3.0`; CLI at `C:\Users\Amnon\.dev3.0\bin\dev3.exe` (the user
added it to PATH). Telemetry off: `~/.dev3.0/settings.json` has
`"telemetryDisabled": true` (verified). Smart App Control blocked the unsigned build
until it was turned off; after the first SmartScreen "Run anyway" the app starts with
SAC back on (user report). All tests ran on `C:\Users\Amnon\UpgradeScout-spike`: a
plain copy of the repo with `origin` removed, `core.autocrlf true`, and
`tools/deploy.ps1` / `rollback.ps1` renamed `*.DISABLED-in-spike` (committed there).
The probe agent is `C:\Users\Amnon\dev3-spike-tools\probe.ps1`; its log is
`probe.log` next to it. Nothing touched `UpgradeScout.lua`, the `.toc` or the game.

- a column can launch our script as its agent;
  - **Verified: yes.** Settings → Agents → New Agent: any Base Command, "Which CLI is
    this" left on Unknown, preset Additional Arguments `-NoProfile -ExecutionPolicy
    Bypass -File <script>`. Unknown CLI means no lifecycle hooks, no session resume,
    no dev3 protocol: fine for our wrapper.
  - Surprising: dev-3.0 appends `-- '<description>'` to the command, so the script
    must read raw `$args` (a `param()` block fails with "parameter name '' is
    ambiguous", exit 1). It runs with `DEV3_TASK_ID`, `DEV3_TASK_SEQ`,
    `DEV3_TASK_TITLE`, `DEV3_PROJECT_PATH`, `DEV3_WORKTREE_PATH`,
    `DEV3_BRANCH_NAME`, `DEV3_PANE_ID` and dev-3.0's `bin` first on PATH.
  - A script that exits non-zero: dev-3.0 itself moves the card to Has Questions and
    leaves the last output and "Process exited with code N" in the card.
  - Custom columns (Project Settings → Custom Columns) have a "Column Agent" (harness,
    model, mode, account, prompt); the harness list includes custom agents.
    `dev3 config` key `builtinColumnAgents` does the same for built-in columns
    (`{agentId, configId, prompt}` keyed by status).
- moving a card by CLI starts the target column's agent;
  - **Verified: partly, and it differs by column.**
  - `dev3 task move --task seq:4 --status <custom column id>` from a plain shell only
    set `customColumnId` (status stays `todo`) and logged an event "To Do → Stalled".
    The column agent did **not** start (no process, no `probe.log`, no approval).
    Custom columns are addressed by id (`bb5b6ba6`), not by name; the error lists the
    ids.
  - **Dragging in the UI did not start it either** (2026-11-24, 3 cards: one blocked
    by a dependency, two plain; prompt empty, then filled). Each drag only logged
    "To Do → Stalled"; `probe.log` kept its single earlier "probe start". The saved
    config was right (`.dev3/board/board.json` `customColumns[].agentConfig` = ScriptProbe
    agent and config ids). Cause unknown (the toggle says "Auto-spawn an agent when a task
    enters this column"); the cards show a manual **Run** button.
  - **The card's Run button does start the column agent** (user clicked it on "stalled
    test": `probe.log` 20:56:23, args `-- stalled test`, the probe moved the card to Your
    Review, `Agent is Working → Your Review` in `dev3 events`). So a column agent is
    launched by **Run**, not by the drag, on this build. **Do not rely on a column agent
    launching by itself**; launch explicitly (card **Run**, `--start-after`, or a task
    move from a worktree with approval). Whether a script can press Run: not found in
    the CLI (`task move --status in-progress` from a plain shell had no agent flags).
  - **Skipped on purpose:** a plain-shell `task move --status in-progress` on a card in
    a custom column would launch the project's default agent, and `--agent` is refused
    from a plain shell. The user reports **Claude stays the default even after the
    default was changed to ScriptProbe** (Settings → Agents), so that test would have
    spent Claude tokens. Surprising and unexplained; every launch must therefore pass
    the agent explicitly (the worktree + `--agent/--config` path, with approval).
  - `--status in-progress` from a plain shell with `--agent/--config` is refused (exit
    3: only "when starting ANOTHER task: run from your worktree").
  - From inside another task's worktree, `dev3 task move --task seq:4 --status
    in-progress --agent <id> --config <id> --reason "..."` blocks printing "Still
    waiting for the user's answer in the dev-3.0 app (N min)..." (documented: exit 10 if
    declined, blocks up to 10 min). The user answered in the UI within about 2 min and
    the task then started on ScriptProbe (`probe.log` 20:14:58, args `-- spike child A`).
    So **an agent that starts another task needs a human answer**; the help mentions an
    "unattended auto-approval" mode, not found yet.
  - **Re-test 21:02-21:12 (seq:7):** the task started at 21:03:40 (`probe.log`), about 1
    min after the request, and `dev3 approvals list` showed nothing pending afterwards.
    **The CLI call never returned**: it kept printing "Still waiting for the user's
    answer ... (N min)" until the 10 min timeout killed it (also in the first test,
    5 min). A script that delegates this way must run the call in the background with
    its own timeout and treat "task has left To Do" (`dev3 task show --json`) as success.
  - **Re-test 3 (21:42, seq:9) explains the approval.** The app shows an "AI agent
    request" dialog ("Agent wants to start this task", asked by task #3, the agent's
    `--reason`, agent/model/mode pickers preset to the `--agent/--config` given, buttons
    Decline / Launch) with a countdown **"Starts on its own in 0:43"**. If nobody touches
    it, it launches by itself after about a minute with the suggested agent: this is why
    the first two tests started without a click. **Any interaction cancels the
    countdown**: it then reads "Waiting for your answer" and `dev3 approvals list --json`
    shows `"autoApproveAt": null, "heldByUser": true`. `dev3 approvals list [--json]`
    (read-only) shows pending requests with an AUTO-APPROVES column. **Decline** returns
    **exit 10** at once: "User declined the launch request. The task stays where it
    was and no agent was started." So unattended delegation works only if the user does
    not touch the dialog; a user who is present and looks at it must click Launch.
    Countdown length and whether it is a setting: not found (about 60 s observed).
  - A card with a dead agent dragged back to Agent is Working (or moved there by
    `task move`) does **not** relaunch its agent; the sidebar shows it under
    "Waiting". Moving to To Do is a **reset** (deletes the worktree and branch after a
    confirmation dialog). So "answer a question, drag the card to Work" does not
    restart the agent by itself **when the agent process has exited** (our script
    agents, a crashed CLI).
  - **A live Claude Code session resumes by itself when the question is answered**
    (re-test 2026-11-24, task #11, cheap Claude preset on the user's Pro account):
    21:51 started, 21:53 `Agent is Working → Has Questions` (the agent moved itself and
    set an overview), 21:55 the user answered in the task and the card went
    `Has Questions → Agent is Working` with no drag, then `→ Your Review` at turn end.
    The mechanism is the per-worktree hooks (`UserPromptSubmit`, `Stop`; see the
    StopFailure bullet). The earlier "stuck" card was a finished script, not a waiting
    session. For the plan: Hard/Medium tasks on Claude Code behave as the board
    expects; our script wrapper and OpenCode (no dev-3.0 hooks) do not, so the wrapper
    must itself exit after moving a card to Has Questions and be relaunched
    (`--start-after`, **Run**, or a delegated start) when the answer arrives.
- a script can read a card's labels; `dev3 task create` sets the base branch,
  labels and starting column;
  - **Verified: reading yes, creating only partly.** `dev3 task show --json` has
    `labelIds` (ids, not names; map with `dev3 label list`), `baseBranch`, `branch`,
    `status`, `customColumnId`, `dependencies`, `startAfter`, `origin`, `epic`.
    `dev3 tasks list --label <id> --json --status <s>` filters.
  - `dev3 task create` has **no** `--label`, `--status` or base-branch flag: a card is
    always created in To Do on the project's `defaultBaseBranch` (`dev3 config`), or
    `--branch <ref>` / `--worktree`. Labels are a second call: `dev3 label create
    "name"` then `dev3 label add <id> --task seq:N`.
  - Title: the UI New Task dialog has no title field (first line of the description);
    CLI has `--title`.
- exact `dev3 task move` / `dev3 note` / `dev3 attention` / `dev3 task list`
  (search) syntax;
  - **Verified: yes** (`dev3 --help`, `dev3 task <sub> --help`, 2026-11-24):
    - `dev3 task move [<id>] --status <todo|in-progress|user-questions|review-by-ai|review-by-user|review-by-colleague|completed|cancelled|<custom id>> [--if-status <s>] [--if-status-not <s>] [--tolerate-app-offline] [--reason <text>] [--force]`.
      `--if-status` makes a conditional move; `--tolerate-app-offline` exits 0 when the
      app is not running. `completed` / `cancelled` ask the user (exit 6 / 22 if
      declined).
    - `dev3 note add "text" [--task <id>]`, `dev3 note list|show|recent|delete`.
    - `dev3 attention "reason" [--task <id>]` only **lights a red badge** on the card;
      it does not move it. `dev3 attention --clear`. Plan rule 1 ("Has Questions with
      `dev3 attention`") must be "move to `user-questions`, then `attention`".
    - `dev3 tasks list [--open] [--json] [--status <s>] [--label <id>] [--priority P0,P1] [--sort priority|seq] [--limit n] [--offset n]`.
      **No text search.** Duplicate check = list `--json` and match titles ourselves;
      `dev3 conversations search "<q>"` only covers completed/cancelled tasks.
    - Task ids: full id, 8-char prefix, `seq:<N>`, or `seq:<project>/<N>`.
    - `dev3 events [--from <id|cursor|duration>] [--project <ref>|all] [--json]` is a
      cross-task feed of notes and column moves with a cursor: usable for the unblock
      script instead of polling `tasks list`.
    - Stderr quirk: informational lines (for example "Depends on: seq:4.") go to
      stderr, so PowerShell shows them as errors under `2>&1`; scripts must check
      `$LASTEXITCODE`, not stderr.
- native dependencies or parent/child links, if any;
  - **Verified: yes, both exist.**
  - `--depends-on seq:A[,seq:B]` (create / update; `--no-depends-on`): the card shows
    "To Do (blocked by #4)" and `task show --json` has `dependencies.state: blocked`.
    It only orders and warns: nothing starts by itself; starting a blocked card warns
    but is allowed; a cycle is refused. It is unblocked when the dependency is
    Completed (child B stayed blocked while #4 sat in Your Review).
  - `--start-after seq:N [--until completed|merged] [--agent id --config id]`: keeps
    the card in To Do and **starts it by itself** when that task finishes, checked
    every 30 s (cancelled or deleted prerequisite: starts nothing, flags the card).
    Run inside a task the start asks the user first; outside one it starts directly.
    **Not yet run.**
  - Parent link: a task created from inside a task records it ("Created by"), joins
    its epic, and `dev3 tasks list --children-of seq:N` lists the children. Epics:
    `dev3 epic create|list|update|archive`.
- scheduled or recurring runs (for the unblock timer); fallback is a Windows
  scheduled task;
  - **Verified from help only, not run:** `dev3 automations create --name ... --prompt
    ... --rrule "FREQ=DAILY;BYHOUR=9"`, `list|show|update|delete|run`. An automation
    creates a task (an agent run); it is not a way to run a script. For the unblock
    timer, `--start-after` (30 s check) or `dev3 events` plus a Windows scheduled
    task is still the plan.
- whether our `StopFailure` hook or dev-3.0's own move wins;
  - **Not decidable without a real usage limit (unverified), but the setup is now
    known (read-only, 2026-11-24, task #11).** dev-3.0 installed no hooks in
    `~/.claude/settings.json`; it writes them **per worktree** at launch of a Claude task
    into `<worktree>\.claude\settings.local.json` (12 KB, keys `hooks` + `permissions`),
    excluded from git through `.git/info/exclude`. Hook events, all calling
    `"C:/Users/Amnon/dev-3.0/Resources/app/cli/dev3.exe" hook <name>`: `SessionStart`
    (claude-session-start), `UserPromptSubmit` (claude-prompt), `PreToolUse`,
    `PostToolUse`, `PostToolUseFailure`, `SubagentStop`, `TeammateIdle`, `Notification`
    (claude-pre-tool / -post-tool / -post-tool-failed), `PermissionRequest`
    (claude-permission), `Stop` (`claude-turn-ended --stop-target review-by-user`),
    `SessionEnd` (claude-turn-ended) and **`StopFailure` (claude-stop-failure)**.
    So **dev-3.0 already has a StopFailure hook**; what it does to the card was not
    observed (release notes: moves to Has Questions). Claude Code runs the hooks from
    all settings layers (user, project, local) for an event **in parallel, with no
    order** (Claude Code behaviour, not tested here), so ours would not replace
    dev-3.0's: both would fire. Design consequence for step 5: make ours idempotent and
    "last writer wins" on purpose: put it in the repo's tracked `.claude/settings.json`
    (or the user's), have it sleep a few seconds, then `dev3 task move --status <blocked
    column id> --if-status-not <blocked column id>`, and rely on `blocked:quota` plus
    the account file as the real source of truth, not on the column. Forcing a limit to
    watch the race is not worth burning a Pro window; verify at the pilot's forced
    out-of-tokens run (step 8).
  - Also: the `Stop` hook moves the card to Your Review at the end of each turn
    (`--stop-target review-by-user`), and `UserPromptSubmit` is what moves a card from
    Has Questions back to Agent is Working when you type an answer.
- `opencode run` exits non-zero on a rate limit;
  - **Partly.** `opencode-cli.exe` v2.3.2 (bundled with the desktop app at
    `%LOCALAPPDATA%\Programs\ai.opencode.desktop\resources\opencode-cli.exe`, **not on
    PATH**; there is no `opencode` command) exits **1** with "Error: Model
    unavailable: nonexistent/model" for an unusable model. A real rate-limit exit code
    was not forced. Measure: run `opencode-cli.exe run -m <provider/model> "hi"`
    after exhausting a free tier and read `$LASTEXITCODE` and stderr.
- resuming a specific OpenCode session from a script (`--session <id>`);
  - **Verified from `run --help`:** `--session, -s <id>` "continue, or create if it
    does not exist", plus `--continue`, `--fork`, `--model provider/model#variant`,
    `--agent`, `--format json`, `--title`, `--archived`, `--worktree`. The wrapper can
    assign its own session ids. Resume itself not exercised.
- **cache lifetime of every vendor in the chains** (Claude via Claude Code,
  ChatGPT, Gemini, Grok, Copilot, local Qwen = n/a);
  - **From vendor docs, 2026-11-24 (none measured by us):**

    | Vendor | Lifetime | Source |
    |---|---|---|
    | Claude via Claude Code, Pro/Max, within plan | main conversation **1 h**; subagents and compaction **5 min** | code.claude.com/docs/en/prompt-caching (undated) |
    | Claude via Claude Code on API key or after plan usage runs out | 5 min | same |
    | Claude via OpenCode | **unknown** (API default 5 min, 1 h opt-in) | platform.claude.com prompt-caching docs |
    | OpenAI / ChatGPT (GPT-5.6 and later) | 30 min default (API); the ChatGPT-sign-in route is **unknown** | developers.openai.com/api/docs/guides/prompt-caching |
    | Gemini implicit | **unknown** (no TTL stated); explicit 60 min default is from a sample notebook, not an official page | ai.google.dev/gemini-api/docs/caching |
    | Grok | **unknown**, "not guaranteed" | docs.x.ai prompt-caching |
    | Copilot | **unknown**, not documented | docs.github.com billing page |
    | local Qwen on Ollama | n/a | |

  - How we'd measure each "unknown": send the same long prompt twice with a gap of
    1, 5, 10, 30, 60 min, and read the cached-token field (Claude
    `cache_read_input_tokens`; OpenAI `input_tokens_details.cached_tokens`; Gemini
    `total_cached_tokens`; Grok `prompt_tokens_details.cached_tokens`). For Copilot no
    field is known: treat as 0 (always a fresh start) until shown otherwise.
  - Until measured, the config default is 4 min for every vendor except Claude Code
    main sessions (50 min).
- subscription sign-in routes for Gemini and Grok in OpenCode; current free-tier
  limits for each vendor;
  - **Verified from docs, 2026-11-24** (web research; sources inline). Not tested by
    signing in.
  - **Claude:** not listed in OpenCode's provider docs. Anthropic said (TechCrunch,
    2026-04-04) that subscription limits no longer cover third-party harnesses and that
    this violates its terms; VentureBeat later reported a partial reinstatement through
    the Agent SDK "with a catch" (page not readable, terms **unknown**). **Our
    "Claude Pro through OpenCode" route is not a confirmed official route.** Claude
    Code itself (as dev-3.0 runs it) is the official route.
  - **ChatGPT:** OpenCode `/connect` → OpenAI → "Sign in with ChatGPT" (Plus/Pro).
    OpenAI documents "Sign in with ChatGPT"; whether OpenCode is formally listed:
    unknown. Codex Plus limits per 5 h: 6-50 (GPT-6.2 Astra) to 350-3,000 (GPT-6 Luna)
    local messages; Pro has no 5 h limit; Free: Codex included, numbers unpublished
    (developers.openai.com/codex/pricing, undated).
  - **Gemini:** no first-party Google-account sign-in in OpenCode. Gemini CLI stopped
    serving free and AI Pro/Ultra users on 2026-06-18 (replaced by Antigravity CLI,
    developers.googleblog.com, 2026-05-19). Community plugin
    `opencode-antigravity-auth` signs in with a Google account, with reports of account
    suspensions: **ban risk, treat as out**. API key without billing: 250 requests/day,
    Flash only (geminicli.com quota page, updated 2026-06-18). Error `429
    RESOURCE_EXHAUSTED`; daily reset at midnight Pacific. dev-3.0 has its own "Gemini"
    and "Antigravity (agy)" agents that could be the supported route instead.
  - **Grok:** OpenCode `/connect` → xAI → "xAI Grok OAuth (SuperGrok Subscription)"
    (x.ai/news/grok-opencode, 2026-05-21). One GitHub issue says V2 lacked it
    (anomalyco/opencode#34778): unverified. Paid plans share one weekly pool; Build on
    Free is unknown (sources conflict). Numbers unpublished.
  - **Copilot Free:** OpenCode `/connect` → GitHub Copilot. 2,000 completions/month;
    chat credits amount unknown (docs.github.com, undated); community reports show 429
    `TooManyRequests`.
  - **Claude Pro limits:** 5 h session and weekly limits, no published numbers;
    over the limit it can switch to pay-as-you-go credits **if enabled**, which breaks
    "no API balance" (support.anthropic.com/en/articles/12429409): the user must check
    that "extra usage" is off. **User confirmed 2026-11-24: it is off.**
- whether dev-3.0's skills and hooks (written into `~/.config/opencode/skills/`,
  `~/.claude/skills/`, `.claude/settings.local.json`) conflict with ours.
  - **Verified: no conflict found so far (read-only).** At install (18:50:54) dev-3.0
    wrote nine skills (`ask-dev3`, `dev3`, `dev3-artifact`, `dev3-bug-hunter`,
    `dev3-coordinator`, `dev3-extensions`, `dev3-project-config`,
    `dev3-share-artifact`, `dev3-tmux`) into `~/.claude/skills`,
    `~/.config/opencode/skills` and `~/.agents/skills`. None overlaps our names. The
    `dev3` skill triggers only inside `~/.dev3.0/worktrees/` or `<project>/.dev3/worktrees/`
    and says it is "mandatory" there, so every task agent loads it.
  - It also rewrote `~/.claude/settings.json`: `permissions.allow` entries for
    `dev3.exe` subcommands (path `C:/Users/Amnon/dev-3.0/Resources/app/cli/dev3.exe`),
    a `sandbox` entry for `~/.dev3.0/sockets`, and three `autoMode` rule paragraphs
    about dev3 task lifecycle, git management and coordinator relay. This is the user's
    global Claude Code config: it applies to **all** Claude Code sessions, including ones
    outside dev-3.0. The allow rules name the app-bundle `dev3.exe`, so our
    `~/.dev3.0/bin/dev3.exe` calls are not covered by them.
  - No `.claude/settings.local.json` was written in the repo or the spike worktree
    (the task used a custom agent). The worktree has the repo's own tracked `.opencode/`
    only. Hook files for Claude tasks: **not yet checked** (needs a Claude task).
  - Project data: `.dev3/board/` (`board.json`, `README.md`, `.gitignore`) when "Keep
    a copy of the board" is on: JSON labels, custom columns, and `tasks/<seq>-<slug>.json`
    per task, self-ignored in git; `dev3 board export` writes it on demand.

**OpenCode agent in dev-3.0 (spike 2b, 2026-11-24, tasks #8 and an earlier failed one).**
- Setup that worked: custom agent, "Which CLI is this" = OpenCode, Base Command Override
  `C:\Users\Amnon\AppData\Local\Programs\ai.opencode.desktop\resources\opencode-cli.exe`
  (v2.3.2, SHA-256 `F2DE2C99...79468D`, **not on PATH**), Additional Arguments `mini
  --agent lead -m opencode/big-pickle` (one per row). dev-3.0 then runs `<exe> mini --agent
  lead -m ... --prompt '<task description + the whole dev3 protocol>'`, so the
  protocol text is injected into every OpenCode session through `--prompt`.
- The plain `opencode` command in v2.3.2 has **no `--agent` or `-m`** ("Unrecognized
  flag: --agent in command opencode", exit 1, the first try); `mini` and `run` have
  both. The repo's `opencode.json` already has `"default_agent": "lead"`. Free models are
  listed by `opencode-cli.exe models` (`opencode/big-pickle`, `...-free`).
- Result: the agent ran as `lead` on `opencode/big-pickle`, read `AGENTS.md` (first
  heading "## Windows (the PC)") and found `.opencode/agents/qa.md`, so **the repo's
  `AGENTS.md`, `opencode.json` and `.opencode/agents/` load inside a dev-3.0 worktree**.
  It moved the card to Has Questions itself (`dev3 task move --status user-questions`,
  22:38), the user's "yes" in the task chat resumed the same session
  (`Has Questions → Agent is Working` 22:44, then `→ Your Review`), and `git status` in
  the worktree stayed clean (no files edited, no commits, branch still `dev3/task-*`).
  **So the question/answer loop works for OpenCode too**, at least when the agent itself
  makes the moves; dev-3.0's session-start checklist (rename branch, overview, labels) was
  **ignored** (overview empty, no labels).
- **Permission prompts are invisible on the board.** `opencode.json` has `shell * ask`
  and no allow rule for the dev3 CLI, so the agent hung on `& "C:/Users/Amnon/dev-3.0/
  Resources/app/cli/dev3.exe" task move --status user-questions` (note: the **app-bundle**
  path, not `~\.dev3.0\bin`), and later on `Get-ChildItem -Force -Name
  "C:\Users\Amnon\.opencode"` (a directory outside the project). The card kept showing
  "Agent is Working" and the user saw the prompt only by opening the task. Fix used in the
  **spike copy only** (commit 7099110): allow rules for `dev3 *`, `~/.dev3.0/bin/dev3 *`,
  `C:\Users\Amnon\.dev3.0\bin\dev3.exe *`, `C:/Users/Amnon/dev-3.0/Resources/app/cli/dev3.exe *`
  and the two `& "..."` spellings. **Do not use `--auto`**: it approves everything not
  explicitly denied, and our `git commit` / `git push` / `git reset` rules are `ask`, not
  `deny`. For the real repo this belongs in step 3 (with the user's approval); step 4's
  wrapper needs a stall detector (no output or card movement for N minutes) because a
  waiting prompt looks like work.
- Not tested: `run` mode through a wrapper, the same task on Claude-through-OpenCode, and
  what happens on a rate limit.

**Still open in step 2** (needs the user, or tokens):
1. (Done: dragging into Stalled does not start the column agent; the card's **Run**
   button does. Still open: why the toggle does not auto-spawn, and whether a script
   can trigger Run: not tested, because a plain-shell move would launch the default
   agent, which stays Claude; see "Skipped on purpose" above.)
2. (Done: delegated starts auto-launch after a ~60 s countdown unless the user touches
   the dialog. Still open: whether the countdown length is a setting.)
3. (Mostly done: hook files read, StopFailure hook exists in dev-3.0's set, live-session
   question/answer verified. Still open: which move wins on a real usage limit; deferred
   to the pilot, step 8.)
4. `--start-after` firing, and an `automations` run: not exercised.
5. Real rate-limit exit code for `opencode-cli.exe run`; real cache-lifetime
   measurements; actual sign-in for Gemini/Grok.

### 3. Board config and AGENTS.md rules

**Note from step 2:** `dev3 attention` only lights a badge: rule 1 must say "move to
`user-questions`, then `dev3 attention`". Task ids in scripts: `seq:N`. Custom columns
(Blocked, Stalled, UX Review, Validation, Merge) are addressed by **id**, so the board
config maps names to ids per project. dev-3.0 already has built-ins: To Do, Agent is
Working (`in-progress`), Has Questions (`user-questions`), AI Review (`review-by-ai`,
needs `autoReviewEnabled`), Your Review (`review-by-user`), PR Review
(`review-by-colleague`), Completed. A non-zero exit of a column agent moves the card to
Has Questions by itself. dev-3.0 wrote allow rules and `autoMode` text into the user's
global `~/.claude/settings.json`. Task worktrees get the `dev3` skill. A plain copy of
the repo carries the real `origin`: the spike copy had it removed. The repo's working
files are CRLF with `core.autocrlf=false` (hidden by git's stat cache): check before
tasks start creating worktrees from commits.

**Status: done 2026-11-25 (not committed).** Decisions with the user: (1) CRLF/LF: add
`.gitattributes` (`* text=auto eol=lf`), no renormalize; (2) dev-3.0's edits to
`~/.claude/settings.json` stay, untouched, documented as dev-3.0-owned (Claude Code
only; our hang fix is the OpenCode allow rules, a separate thing); (3) fallback table
split by route (see "Fallback order").

What was found and done:
- CRLF/LF: the index is LF for 54 files; 43 working files (CLAUDE.md, LICENSE, most
  `tests/*`) are CRLF on disk; 3 index files are mixed (`.gitignore`, `tests/run51.lua`,
  `run54.lua`) and 2 are CRLF (`tests/build.py`, `run14.lua`). Task worktrees check out
  from the index, so they get LF. Plain `* text=auto` was tried first and rejected: on
  Windows it makes checkouts CRLF (git warned for 4 files), which would make a worktree's
  `UpgradeScout.lua` hash differ from main's. `eol=lf` produces no warning and no new
  `git status` entries. The 43 files and the 5 odd ones are left as they are.
- `tools/board/board.json`: columns with kind, dev-3.0 status or custom id, allowed
  exits, labels; tier chains with route and routeStatus; per-vendor cache windows
  (Claude Code main 3000 s documented; ChatGPT, Gemini, Grok 240 s unknown; Copilot and
  local Qwen 0). **Custom-column ids are `null`**: the real project is not registered in
  dev-3.0 yet and ids are generated by it. Custom columns are six, not five: Triage,
  UX Review, Validation, Merge, Blocked, Stalled (the step 2 note omitted Triage). Inbox =
  To Do, Work = Agent is Working, Done = Completed. dev-3.0's **Your Review** is kept as a
  non-pipeline column because its Stop hook parks every Claude card there at turn end.
- `tools/test_board_config.py` (54 checks, run with the Python 3.12 path): board
  consistency plus guards on AGENTS.md, lead.md, deploy.md and opencode.json. Not part of
  `tests/run_all.py`, so the 55/55 baseline is unchanged.
- AGENTS.md "Task pipeline (dev-3.0 board)": rules 1-8, including move to
  `user-questions` then `dev3 attention`, checkpoint protocol, WIP commits, Validation path,
  and never `--auto`.
- `opencode.json`: the spike's dev3 allow rules (commit 7099110), plus one for the new
  test. Left as `ask`: `deploy.ps1 -Task`, `-PostMerge`, `-Release` (they will prompt on a
  task branch, invisibly on the board, until the user decides to allow them).
- `.opencode/prompts/lead.md` Auto-deploy and `.opencode/commands/deploy.md`: branch rule.
- Not created yet: `accounts.json` (step 5), the Triage / UX Review / Validation / Merge
  launchers, the checkpoint file template. A session-size limit for warm reuse is not
  set (step 4).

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

**Note from step 2:** the wrapper is a custom agent whose command is `powershell
-NoProfile -ExecutionPolicy Bypass -File tools\run-agent.ps1`; dev-3.0 appends `--
'<description>'` and sets `DEV3_TASK_ID/SEQ/WORKTREE_PATH/BRANCH_NAME`, so read raw
`$args` and skip the `--`. The OpenCode CLI is `...\ai.opencode.desktop\resources\opencode-cli.exe`
(v2.3.2, not on PATH; the wrapper must use that path or a config value); `run --session
<id>` creates the session if it doesn't exist. Because a non-zero exit sends the card to
Has Questions by itself, "→ Stalled" must be an explicit `dev3 task move` before the
wrapper exits. A card whose agent died and is dragged back to Agent is Working does not
restart: the Work launcher must be started by the column agent or `--start-after`, not
by a drag. `dev3 task create` always lands in To Do and takes no labels; set `tier:*`
afterwards. For `depends_on` use native `--depends-on` (warns only, unblocks on
Completed). Starting another task from a task worktree needs a user answer; from a plain
shell `--agent` is refused.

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

**Note from step 2:** dev-3.0 already installs a `StopFailure` hook per Claude worktree
(`.claude/settings.local.json`, git-excluded); ours would run in parallel with it, so
make ours idempotent and last-writer-on-purpose (see step 2, StopFailure bullet). Which
move wins on a real limit is unverified; test it in the pilot. Exit code of `opencode-cli.exe run` on a real rate limit is unmeasured (1 for
an unusable model). Claude Pro may fall back to paid "extra usage" credits: the user
must confirm that is off, or "no API balance" is not true.

- Claude Code `StopFailure` hook and the OpenCode plugin, as described above.

### 6. Unblock script

**Note from step 2:** `dev3 events --from <cursor> --json` gives a cross-task feed of
moves and notes (use instead of polling). Native `--start-after seq:N --until
completed|merged` starts a card by itself, checked every 30 s, so `blocked:deps` may not
need a script at all (not yet exercised). A custom-column move from the CLI does not start
that column's agent.

- Runs when a card merges and on a timer.
- `blocked:deps` → Work when all dependencies are merged.
- `blocked:children` → Work when the last child has finished.
- `blocked:quota` → Work when an allowed account for the card's tier is
  available. Hard waits for Claude.

### 7. Per-vendor agent sets

**Note from step 2:** the fallback table needs two corrections. (1) Claude Pro through
OpenCode is not a confirmed official route (Anthropic, 2026-04-04); only Claude Code
(dev-3.0's Claude agent) is. (2) Gemini through a Google sign-in in OpenCode exists only
as a community plugin with reported bans; dev-3.0's own Gemini / Antigravity agents are the
alternative. Grok has a vendor-announced OpenCode OAuth (SuperGrok). dev-3.0's built-in
OpenCode agent is "Oh My OpenCode" (Opus/Sonnet/GPT presets), not our `lead`/`architect`.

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

**Idea from the user (2026-11-24):** dev-3.0's Settings let us edit the coordinator
(and reviewer) custom prompts. Extend the coordinator prompt with what AGENTS.md asks of
the architect (tier routing, spec-writing for children, final review), so the parent card
can be a dev-3.0 coordinator task (`--type coordinator`). To check in the pilot: how a
coordinator creates and starts child cards (starting another task needs the approval
dialog or its 60 s auto-launch, see step 2) and whether the edited prompt survives.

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
