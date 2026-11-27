
# Claude Code Operating Model — Execution Plan
 · 
## Summary
Nine changes turn Claude Code into a quota-aware, mostly self-running dev setup for UpgradeScout. Setup should cost roughly 0.5–0.9M tokens one time. Nothing gets executed until you say go, and each task gets approved on its own.
Scope and assumptions
Harness: Claude Code only (CLI and cloud sessions). OpenClaw, Codex and OpenCode are left alone.
Plan: Claude Max 5x. Limits are a rolling 5-hour window plus a weekly cap, so the weekly cap is the real constraint.
Repo: amnon89/UpgradeScout (private, MIT, Lua WoW addon) plus one GitHub Project board for it.
"Deploy" means publishing a GitHub Release: an addon zip plus release notes, the same thing you already send friends. The build is also copied into the UpgradeScout folder in the PC's WoW AddOns directory, then wowsync sync updates the Mac.
Machine: Windows PC amnon-pc (Ollama installed). There's also a MacBook.
How to read token estimates: they cover fresh input plus output for the setup work, with cache reads left out. Opus uses quota noticeably faster than Sonnet for the same tokens, which is why each task names the model it should be executed with.
## Token budget
Tasks 6, 4 and 7 cost the most to set up, and 7 is the only one with a large recurring cost. Tasks 1, 2, 8 and 9 should pay for themselves within about a week.
#
 | Task
 | One-time setup (est.)
 | Recurring cost (est.)
 | Execute with
 | 
1
 | Colleague tone, talk less
 | 15–25k
 | Saves output tokens
 | Sonnet · low
 | 
2
 | Model + effort routing
 | 40–70k
 | Saves; biggest lever
 | Opus · medium (design), Sonnet · low (files)
 | 
3
 | Stop using local LLM
 | 20–40k
 | None
 | Sonnet · medium
 | 
4
 | 24h shifts + online/offline modes
 | 80–140k
 | The shifts themselves, capped by a daily budget
 | Opus · medium
 | 
5
 | Board tracking + iPhone push
 | 70–120k
 | 1–3k per status change by an agent; Actions cost 0 tokens
 | Sonnet · medium
 | 
6
 | Auto review + merge + deploy
 | 120–200k
 | ~25–80k per PR (1–2 review–fix cycles; 5-cycle cap)
 | Sonnet · medium; Opus · high for the review rubric only
 | 
7
 | Recurring agentic QA
 | 80–150k
 | Nightly 40–80k, weekly deep pass 120–200k
 | Sonnet · medium
 | 
8
 | Suggest new sessions
 | 20–35k
 | ~0 (a script, not a model)
 | Sonnet · low
 | 
9
 | Token spend investigation
 | 60–120k
 | Monthly re-run 20–40k
 | Sonnet · medium; log crunching runs in code
 | 
 | Total
 | ~505–900k
 |  |  | 
These are planning estimates. Task 9 replaces them with real numbers from your last 2 weeks before tasks 4 and 7 get sized for good.
## Execution order
Each phase starts once the previous phase's gate is met. Task 9 runs early because its data sets the routing matrix (2), the session thresholds (8), and the shift times and caps (4). Task 7's test harness moves up into phase C because Task 6's CI needs it. Total time: about 3–5 working sessions of yours, with most of phases C and D able to run offline.
Run settings per step. Every step runs in local Claude Code on amnon-pc, in a fresh session per phase. Until Task 2 creates the named agents, the main session does the work itself.
Phase
 | Step
 | Agent
 | Model
 | Effort
 | 
A
 | 1 · Tone rule
 | Main session
 | Sonnet
 | low
 | 
A
 | 3 · Drop local LLM (audit configs, disable Ollama auto-start)
 | Main session
 | Sonnet
 | medium
 | 
A
 | 9 · Token audit: scripts and analysis
 | Main session
 | Sonnet
 | medium
 | 
A
 | 9 · Top-10 fixes, shift caps, thresholds
 | Main session
 | Opus
 | medium
 | 
B
 | 2 · Design the routing matrix
 | Main session
 | Opus
 | medium
 | 
B
 | 2 · Write agent files and rules
 | Main session
 | Sonnet
 | low
 | 
B
 | 8 · Status line, hook, handoff note
 | Main session
 | Sonnet
 | low
 | 
C
 | 5 · Board rework + board-sync workflow
 | builder
 | Sonnet
 | medium
 | 
C
 | 5 · Push channels (Claude app, ntfy)
 | builder
 | Sonnet
 | low
 | 
C
 | 7a · Test harness: WoW API mocks + golden tests
 | builder
 | Sonnet
 | medium
 | 
C
 | 6 · Review rubric
 | researcher
 | Opus
 | high
 | 
C
 | 6 · CI, review–fix loop, merge gate, release, rollback workflows
 | builder
 | Sonnet
 | medium
 | 
C
 | 6 · CurseForge + local deploy (self-hosted runner, wowsync)
 | builder
 | Sonnet
 | medium
 | 
D
 | 4 · Shift design and offline/online rules
 | Main session
 | Opus
 | medium
 | 
D
 | 4 · Scheduled shift tasks, /offline and /online commands
 | builder
 | Sonnet
 | low
 | 
D
 | 7 · Nightly and weekly QA agents
 | builder
 | Sonnet
 | medium
 | 
Any
 | Failing step or debugging
 | debugger
 | Sonnet
 | high
 | 
Any
 | Searching files and reading logs
 | scout
 | Haiku
 | low
 | 
## Task 1 — Talk like a colleague, talk less
Outcome: every Claude Code agent, including subagents and cloud sessions, writes to you the way a senior teammate writes in Slack: short, direct, no recaps. Est. 15–25k tokens · Sonnet · low.
Approach
Add a ## Communication block to user-level ~/.claude/CLAUDE.md, copied into the repo's CLAUDE.md so cloud sessions see it too.
Create a custom output style colleague in ~/.claude/output-styles/ and make it the default. Output styles reshape the system prompt, which makes them stronger than a CLAUDE.md line.
Give subagents a one-line return contract: result, files touched, blockers. Nothing else.
Draft rule
Done when: a sample of 10 replies from a normal session averages under 80 words, and nothing in them recaps work. 
Depends on: nothing. This is the quickest win, so it goes first.
## Task 2 — Pick model + effort per action
Outcome: the orchestrator stays on Opus only for decisions. Every delegated action runs on the cheapest model and effort that can do it well. Est. 40–70k tokens · Opus · medium for the design, Sonnet · low to write the files.
Routing matrix (draft, tuned with Task 9 data)
Action
 | Model
 | Effort
 | Why
 | 
Find files, grep, read logs, summarize
 | Haiku
 | low
 | Mechanical; returns a conclusion, not dumps
 | 
Run tests, lint, package, gh/board updates
 | Haiku
 | low
 | Deterministic tool use
 | 
Implement a scoped change with tests
 | Sonnet
 | medium
 | Best quality per token for code
 | 
Debug a failing test or regression
 | Sonnet
 | high
 | Needs reasoning, but scoped
 | 
PR review (routine)
 | Sonnet
 | medium
 | Checklist-driven
 | 
Profile math / stat-weight research
 | Opus
 | high
 | Correctness is the product; sim users will check it
 | 
Architecture, planning, risky-PR review
 | Opus
 | medium–high
 | Rare, high leverage
 | 
Approach
Define named subagents in ~/.claude/agents/ (scout, runner, builder, debugger, reviewer, researcher), each with model: and effort set in its frontmatter.
Add a delegation rule to CLAUDE.md: "Delegate by matrix. Escalate one tier only after a failed attempt, and log the escalation."
Set the main session's default model to Sonnet. Switch to Opus with /model for planning blocks only.
Brief every delegation with its own context (file paths, acceptance test) so subagents don't re-explore cold.
Done when: in a 1-day sample, at least 70% of subagent tokens are on Haiku or Sonnet and no task quality regressions show up in review.
Depends on: Task 3 (local LLM out of the routing), and Task 9 for the tuning.
## Task 3 — Stop using the local LLM
Outcome: no Claude Code path routes work to Ollama. All work goes to Claude models through your Max plan. Est. 20–40k tokens · Sonnet · medium.
Approach
Audit every place Ollama can be wired in on amnon-pc and the Mac:
~/.claude/settings.json and project .claude/settings.json, looking for env entries like ANTHROPIC_BASE_URL or ANTHROPIC_MODEL that point at a proxy
MCP servers (claude mcp list, .mcp.json) that wrap Ollama
Subagent files, hooks, slash commands and CLAUDE.md lines that say "use local model"
Shell profile env vars and proxies (LiteLLM, claude-code-router)
Remove or disable each hit. Keep a backup at ~/.claude/backup-2026-11-27/.
Add a guard rule to CLAUDE.md: "Never delegate to local models."
Decided, part of this task: stop the Ollama service from auto-starting. That frees RAM/GPU for WoW.
Done when: grep -ri ollama across Claude configs returns nothing, and a test delegation shows only Claude models in the session log.
Needs from you: access to ~/.claude and the repo folder on amnon-pc. This conversation can't see ~/.claude yet.
## Task 4 — 24-hour execution shifts
Outcome: your weekly quota gets spent evenly across all 24 hours instead of piling up during your waking hours. Offline shifts run in the cloud, so amnon-pc can stay off. Est. 80–140k tokens · Opus · medium.
Why shifts help on Max 5x: usage resets every 5 hours, but the weekly cap is what actually binds. Idle 5-hour windows overnight are wasted capacity. Scheduling work into them, under a daily budget, gets more done per week without hitting the weekly wall on day 4.
Proposed rhythm (Israel time; final times set from your Task 9 data)
Window
 | Mode
 | Who drives
 | Typical work
 | 
07:00–12:00
 | Online
 | You + Claude
 | Planning, reviews, decisions queued overnight
 | 
12:00–17:00
 | Online
 | You + Claude
 | Feature work, profile research
 | 
17:00–22:00
 | Online or offline
 | Whatever you last set
 | Evening play/testing time
 | 
22:00–03:00
 | Offline
 | Cloud scheduled task
 | Ready cards from the board, PRs, auto-merge (Task 6)
 | 
03:00–07:00
 | Offline
 | Cloud scheduled task
 | QA pass (Task 7), docs, cleanup, morning summary
 | 
Daily budget: one-seventh of the weekly cap, about 60% online and 40% offline to start. Agents can't read the quota meter directly, so each offline shift is capped by a proxy: at most N board cards and M PRs per shift, with N and M set from Task 9.
Mode switch
You type /offline with an optional ETA (for example, /offline until 18:00), or /online. The command writes ~/.claude/mode and posts the mode to the board. /offline also fires the next shift right away.
A SessionStart hook reads the mode and loads the matching rule. Cloud scheduled shifts are always offline.
Offline rule (draft)
Online rule (draft)
Done when: a full 24h cycle runs, with overnight PRs and a morning summary waiting, and the week ends under the cap.
Depends on: Tasks 5 and 6 (offline work needs the board and safe merging), plus Task 9 for the times and caps.
## Task 5 — Board tracking + iPhone push
Outcome: the GitHub Project board always shows the true state of every task. Anything that needs you reaches your iPhone within minutes. Est. 70–120k tokens · Sonnet · medium.
Board design: one Project for UpgradeScout with Status = Backlog → Ready → In progress → In review → Blocked (needs Amnon) → Done, plus fields for Shift (online/offline), Model and Est. tokens.
Who moves cards
GitHub Actions (0 tokens): a board-sync workflow moves cards on events. A linked PR opening moves its card to In review, merging moves it to Done, failing CI twice moves it to Blocked.
Agents (1–3k each): a card goes to In progress when work starts and to Blocked when a pause rule fires, with the question added as a comment.
Stuck detector: a scheduled Action every 2h moves any card that's been In progress with no commit for 3h to Blocked.
Push to iPhone, two channels
Claude app push: cloud agents send a push notification through the Claude iOS app when they pause. No extra setup beyond notifications being on.
ntfy (free iOS app): for events no agent sees, like the stuck detector or a failed release. Actions post to a private ntfy topic, with a tap-through link to the card.
Notification rules: a push only fires for Blocked or a failed release. Pushes are batched, at most 1 per 30 min. Quiet hours run 00:00–07:00 by default. When you go offline with an ETA, they run until that ETA instead, and held pushes arrive as one digest when it hits. Urgent items always get through.
Done when: a test card walks through every status by itself, and a forced Blocked card reaches your phone in under 5 min.
Needs from you: the existing board (amnon89 Project #2), plus a fine-grained PAT with project scope stored as a repo secret. The default Actions token can't edit Projects.
## Task 6 — Review–fix cycles, merge and deploy
Outcome: PRs from offline shifts get reviewed, merged and released without you, but only when they pass every gate. Anything else waits on the board. Est. 120–200k tokens setup, then ~25–80k per PR for a typical 1–2 cycles, capped at ~250k by the 5-cycle limit · Sonnet · medium; Opus · high writes the review rubric once.
Pipeline
CI (0 tokens): luacheck, busted unit tests against WoW API mocks, a .toc interface-version check, and a packaging dry run.
Review–fix loop, run by two dedicated agents:
reviewer (Sonnet · medium, read-only, fixed rubric covering correctness, profile-math sanity, SavedVariables compatibility and tests added). It posts its findings as a PR review. PRs labeled risk:high get Opus.
fixer (Sonnet · medium, write access) is a separate agent that gets only the findings, not the reviewer's reasoning. It pushes fixes, CI re-runs, then reviewer reviews fresh.
The loop ends on APPROVE. After 5 cycles with no approval, the card moves to Blocked, the open findings are attached, and you get a push.
Both agents run through anthropics/claude-code-action on your Max plan, using a claude setup-token OAuth secret.
Merge gate: auto-merge (squash) only when CI is green, reviewer approved within 5 cycles, the PR is labeled shift:auto, and no protected paths are touched.
Release: a nightly job at 06:30 bundles everything merged since the last tag into one build, so you check one version per night rather than each PR. It builds the addon zip without dev files, writes release notes from PR titles, and publishes a GitHub pre-release. You promote it to a full release with one click, once friends' QA is done and after an in-game check. Deploy then copies the build into the UpgradeScout folder in the PC's WoW AddOns directory and runs wowsync sync, so the Mac gets it too. This step runs on amnon-pc through a self-hosted runner or a small local poller. If the PC is off, it catches up at the next boot.
Rollback: a revert workflow works at two levels. Partial: the release notes list each PR, you name the bad ones, and the workflow reverts just those PRs and cuts a new pre-release with the rest. Each PR declares "Depends on #N", so the workflow knows the chain: reverting a PR also reverts the PRs that depend on it, newest first, and tells you which ones it pulled. If a revert conflicts, the fixer agent opens a fix-forward PR instead. Full, when you can't tell which change broke it: the workflow re-publishes the previous zip from the latest stable release (the last one you promoted, never a pre-release) and marks the bad build as withdrawn. Every rollback copies the restored build into AddOns/UpgradeScout and runs wowsync sync the same way.
CurseForge: releases upload to CurseForge with the BigWigs packager. The tag decides the file type (CurseForge release types). Each nightly pre-release carries a -beta tag, so friends who opt into betas in the CurseForge app get it to QA. Promoting adds the plain version tag, which becomes a release that auto-updates for everyone. One-time setup: create the CurseForge project, add its project ID to the .toc, and store a CurseForge API token as a repo secret. CurseForge moderates new projects, so the first upload waits for approval.
Protected paths (always need you): only the license, CI/workflow files and secrets. An agent never edits its own gates.
Gated by evidence, not by you: stat weights and SavedVariables change in most PRs, so they auto-merge overnight once they pass stricter checks:
Stat weights: each changed weight cites its source in the PR (your combat-log data, or a current sim/guide), and the golden tests are updated. Any single weight moving more than ±15% (agreed starting value; adjust if needed) goes to Blocked instead.
SavedVariables schema: the PR includes a migration, plus a test that loads fixtures of today's saved files and upgrades them with no data lost. No migration means no merge.
The PR description lists every weight and schema change so you can skim them in the morning.
Platform note: branch protection isn't enforced on private repos on the GitHub Free plan. The merge gate therefore lives inside the workflow, which only calls gh pr merge when every check passes. You're on Free, so the workflow is the only lock. Workflow files are human-only, so agents can't loosen it.
Done when: an overnight PR passes all gates, merges, and shows up as a pre-release with notes, while a PR touching a protected path stays open and gets flagged on the board.
Depends on: Task 5 (Blocked routing), and Task 7's test harness for the CI step.
## Task 7 — Recurring agentic QA
Outcome: bugs and drift in profile math show up as board cards before you or your friends hit them in game. Est. 80–150k setup · nightly 40–80k · weekly 120–200k · Sonnet · medium.
Three layers
Layer
 | When
 | What it checks
 | Cost
 | 
CI
 | Every PR
 | Lint, unit tests, packaging
 | 0 tokens
 | 
Nightly QA agent
 | 03:00 offline shift
 | Full test run, review of the last 24h of merges, tooltip output snapshots per profile, regressions vs. your recorded combat-log data
 | 40–80k
 | 
Weekly deep QA
 | Sunday 03:00
 | Exploratory review, profile weights vs. current sim references, game-patch impact (ties into your existing patch watch)
 | 120–200k
 | 
First build step: a test harness, because UpgradeScout has no automated tests today as far as this plan knows. That means a WoW API mock layer (GetItemStats, tooltip hooks, UnitClass/spec) plus golden-file tests per profile. This is the biggest part of the setup cost, and Task 6's CI needs it too.
What QA can't do: run the real game client. Each pre-release therefore comes with a 5-minute in-game smoke checklist that QA writes for you.
Rule kept: your measured play data outranks researched baselines. QA flags disagreements but never "fixes" toward a guide.
Done when: a deliberately broken weight in a test branch gets caught by the nightly run and filed as a card with a repro.
## Task 8 — Suggest new sessions at the right time
Outcome: you get a one-line nudge to start fresh exactly when a long context starts costing more than it gives. A handoff note is ready, so the new session starts warm. Est. 20–35k tokens · Sonnet · low.
Triggers (any one fires the nudge)
Context passes 60% of the window (threshold to be tuned in Task 9)
You switch to a different board card
More than 2 auto-compactions in one session
A long-running task finishes
Approach
Add a status line that shows context % and session tokens, so you can see it at a glance.
A UserPromptSubmit hook (a script, 0 model tokens) reads the transcript size and adds the nudge when a trigger fires.
On a nudge, Claude writes .claude/handoff.md (goal, state, next step, key files, under 200 words), which the next session's SessionStart hook loads.
Rule: one board card per session. Offline shifts start a new session per card automatically.
Done when: in a normal day, sessions stay under the threshold and the handoff note is enough to resume without re-reading files.
## Task 9 — Investigate token spend
Outcome: a clear picture of where your last 2 weeks of tokens went, plus a ranked list of fixes with expected savings. Est. 60–120k tokens · Sonnet · medium. The number crunching runs in code, not in the model.
Data to collect
Local Claude Code session logs (~/.claude/projects/*.jsonl) from amnon-pc and the Mac, covering 2026-11-13 to 2026-11-27
ccusage exports: daily, per session, and 5-hour blocks (npx ccusage@latest blocks --json)
/context output from a typical session, which shows how much the system prompt, MCP tools and CLAUDE.md cost before you type anything
Cloud session usage, which doesn't show up in local logs, read from claude.ai
Questions it answers
Question
 | Likely lever
 | 
How much runs on Opus that Sonnet could do?
 | Task 2 routing
 | 
How big is fixed overhead per turn (MCP tool schemas, CLAUDE.md, memory)?
 | Trim MCP servers, shorten CLAUDE.md
 | 
Which tool results are huge (whole-file reads, test logs)?
 | Scoped reads, log tails
 | 
How long do sessions run, and how often do they compact?
 | Task 8 thresholds
 | 
How many subagents start cold and re-explore?
 | Better briefs, fewer spawns
 | 
Cache hit rate, and what breaks it?
 | Stable prompts, fewer mid-session config edits
 | 
Which hours and days are idle vs. capped?
 | Task 4 shift times
 | 
Deliverable: a Dashboard artifact with spend by model, project, hour and tool, plus the top 10 fixes ranked by tokens saved per week. It gets re-run monthly.
Needs from you: access to ~/.claude on both machines, or run the ccusage commands yourself and attach the output.
## Open questions
Deploy target: decided, both. A GitHub pre-release plus a local install: files are copied into AddOns/UpgradeScout on the PC, then wowsync sync updates the Mac. Nothing is committed into your wow-forever-sync AddOns folder (see Task 6).
Release promotion: pre-release + one-tap promote (proposed), or fully automatic releases to friends? Decided: two stages. Each nightly pre-release is tagged -beta, so it reaches friends on CurseForge for QA. It's also installed locally in your PC's AddOns folder and synced to the Mac with wowsync. One promote tags the plain version as a public release.
Ollama: decided. Disconnect it from Claude Code and stop it from auto-starting (Task 3).
Board: does an UpgradeScout Project board exist already, or should Task 5 create it? Decided: use the existing board, github.com/users/amnon89/projects/2. Task 5 may rename, add or restructure its statuses and columns to fit this design. It maps every existing item to the new statuses first, so nothing is lost.
GitHub plan: Free or Pro? This decides whether branch rulesets can back up the merge gate. Decided: Free. The workflow is the only merge gate.
Quiet hours: is 00:00–07:00 right for pushes? Decided: yes by default. When you go offline with an ETA, quiet hours instead run until that ETA.
Usage data: grant ~/.claude access on both machines, or run ccusage yourself and attach the output? Update: ~/.claude is a protected folder, so I can't be given access to it directly. Plan: you copy the logs out to a normal folder (commands in the comment thread), and I request access to that folder.
## Risks and guardrails
Risk
 | Guardrail
 | 
Offline shifts burn the weekly cap early
 | A per-shift ceiling (many cards per shift, up to N cards and M PRs, with N and M set from Task 9), daily budget, and the shift stops when a cap is hit
 | 
A bad auto-merge reaches friends
 | Pre-release only, protected paths, one-tap revert
 | 
Stat weights drift toward guides and away from your data
 | Weight changes need cited evidence and golden tests; jumps over ±15% go to Blocked; QA flags but never edits
 | 
Push fatigue
 | Blocked and failed releases only, batched, quiet hours
 | 
Cheaper models lower quality
 | One-tier escalation on failure, review on every PR, matrix tuned from Task 9
 | 
Agents act on text found in issues or PR comments
 | Only board cards you created or moved to Ready can be worked offline
 | 
