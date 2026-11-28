# Phase B decisions (2026-11-27)

## Done
- Task 2 matrix: scout/runner Haiku low, builder/reviewer Sonnet medium, debugger Sonnet high, researcher Opus high; main session Sonnet. Agents in `~/.claude/agents/`, each with model, effort, tools and the one-line return contract.
- Delegation rule appended to `~/.claude/CLAUDE.md` and repo `CLAUDE.md` (matrix summary, escalate after two failed attempts, escalation log command, one card per session).
- `~/.claude/settings.json`: `model: sonnet`, `statusLine`, hooks UserPromptSubmit (nudge), SessionStart (handoff loader, startup|clear), SubagentStart and PreCompact (event log).
- Task 8: `~/.claude/ops/ops.py` (stdlib only, zero model tokens): statusline, nudge, session-start, log, hookevent, report. Events go to `~/.claude/ops/events.jsonl`, escalations to `~/.claude/escalations.log`.
- Backups in `~/.claude/backup-2026-11-27/*.phaseb`.

## Verified
- Status line, nudge and report run against a real 3.4 MB transcript; all four triggers, the offline 200k hard stop, handoff load (+ rename to handoff.used.md) and both logs run against a synthetic transcript; the exact configured hook command lines run from the shell.

## Not verified
- Hooks firing inside a live Claude Code session (settings load at next session start); SubagentStart/PreCompact payload field names (assumed `agent_type`, `trigger`).
- Agent frontmatter `effort:` honored by this Claude Code version.
- Done-when metrics (70% Haiku/Sonnet subagent tokens, handoff resume quality) need a day of use; measure with `ops.py report 1`.
- Mac not configured; `~/.claude/mode` is not written yet (Task 4), so mode is always online unless `CLAUDE_MODE=offline`.

## Judgment calls
- Matrix drafted on Sonnet, not Opus medium; architecture fixed at Opus medium, high reserved for researcher. Re-review with Opus if wanted.
- Design drafted and approved in chat before any file was written.
- Card switch = prompt mentions `card N` or `DEV-N` different from the first seen; no board integration yet.
- Long task = previous turn lasted 20+ min. Context nudge re-fires each +25k. Compaction trigger counts `compact_boundary` entries.
- "Session tokens" = fresh input + cache writes + output (cache reads excluded). Window size taken from the status JSON, else 200k (1M if context exceeds 200k or model says 1m).
- Handoff is loaded only on startup/clear, only if under 48h old, then renamed to `handoff.used.md`. `.claude/handoff.md` is not gitignored; add it if wanted.
- No commits made; repo `CLAUDE.md` edit is uncommitted.
