# Ops plan — Phase A (Tasks 1, 3, 9)

Source: "Claude Code Operating Model — Execution Plan" (Claude Doc, 2026-11-27). This file holds only what Phase A needs.

Scope: Claude Code only (CLI + cloud sessions). OpenClaw, Codex, OpenCode are left alone. Plan: Claude Max 5x. Repo: amnon89/UpgradeScout. Machine: amnon-pc (Windows); a MacBook also exists.

## Task 1 — Talk like a colleague, talk less (Sonnet · low)

Approach:
1. Add a `## Communication` block to user-level `~/.claude/CLAUDE.md`, and copy it into this repo's `CLAUDE.md` so cloud sessions see it too.
2. Create a custom output style `colleague` in `~/.claude/output-styles/` and make it the default.
3. Give subagents a one-line return contract: result, files touched, blockers. Nothing else.

Rule text:

```markdown
## Communication
- Talk to me like a peer engineer. Plain words, no pleasantries, no apologies.
- Lead with the result or the question. 1–3 sentences by default.
- No step-by-step narration, no recap of what you did unless I ask.
- Bullets only for real lists. No headers in chat replies.
- When you need me: one line saying what you need and why, plus your recommended default.
```

Done when: a sample of 10 replies from a normal session averages under 80 words, and nothing in them recaps work.

## Task 3 — Stop using the local LLM (Sonnet · medium)

Approach:
1. Audit every place Ollama can be wired into Claude Code on amnon-pc:
    - `~/.claude/settings.json` and project `.claude/settings.json` — `env` entries like `ANTHROPIC_BASE_URL` / `ANTHROPIC_MODEL` pointing at a proxy
    - MCP servers (`claude mcp list`, `.mcp.json`) that wrap Ollama
    - Subagent files, hooks, slash commands and CLAUDE.md lines that say "use local model"
    - Shell profile env vars and proxies (LiteLLM, claude-code-router)
2. Remove or disable each hit. Back up first to `~/.claude/backup-2026-11-27/`.
3. Add a guard rule to CLAUDE.md: "Never delegate to local models."
4. Decided: stop the Ollama service from auto-starting on Windows. Keep it installed.

Out of scope: `opencode.json` / `AGENTS.md` in this repo (OpenCode config) — do not touch.

Done when: searching Claude Code configs for "ollama" returns nothing, and a test delegation shows only Claude models in the session log.

## Task 9 — Investigate token spend (analysis: Sonnet · medium; synthesis: Opus · medium)

Data: `~/.claude/projects/*.jsonl` on this PC for 2026-11-13 to 2026-11-27. Mac logs are not available yet — note the gap, don't guess. Crunch numbers in scripts, not in context.

Questions it answers:

| Question | Likely lever |
| --- | --- |
| How much runs on Opus that Sonnet could do? | Task 2 routing |
| How big is fixed overhead per turn (MCP tool schemas, CLAUDE.md, memory)? | Trim MCP servers, shorten CLAUDE.md |
| Which tool results are huge (whole-file reads, test logs)? | Scoped reads, log tails |
| How long do sessions run, and how often do they compact? | Task 8 thresholds |
| How many subagents start cold and re-explore? | Better briefs, fewer spawns |
| Cache hit rate, and what breaks it? | Stable prompts, fewer mid-session config edits |
| Which hours and days are idle vs. capped? | Task 4 shift times |

Deliverables: `docs/phase-a/task9-analysis.md` (spend by model, project, hour and tool) and `docs/phase-a/task9-recommendations.md` (top 10 fixes ranked by tokens saved per week; per-shift caps N cards / M PRs; shift window times, Israel time; Task 8 context threshold; routing-matrix changes).

Draft routing matrix to check against the data:

| Action | Model | Effort |
| --- | --- | --- |
| Find files, grep, read logs, summarize | Haiku | low |
| Run tests, lint, package, gh/board updates | Haiku | low |
| Implement a scoped change with tests | Sonnet | medium |
| Debug a failing test or regression | Sonnet | high |
| PR review (routine) | Sonnet | medium |
| Profile math / stat-weight research | Opus | high |
| Architecture, planning, risky-PR review | Opus | medium–high |

Draft shift rhythm (Israel time): 07–12 online, 12–17 online, 17–22 online or offline, 22–03 offline (board cards, PRs), 03–07 offline (QA, summary).

## Mode for this run

Offline: don't ask questions. Make the reasonable call, log it in `docs/phase-a/decisions.md`, keep going. Never delete data; back up before changing a file.
