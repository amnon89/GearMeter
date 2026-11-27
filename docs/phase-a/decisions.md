# Phase A decisions (unattended run, 2026-11-27)

- Prompt named no step. Ran Task 1 (first in plan, cheapest). Tasks 3 and 9 not started.
- User-level `~/.claude/CLAUDE.md` did not exist; created with the Communication block.
- Repo `CLAUDE.md`: block appended. Added a 6th bullet (subagent return contract) to both copies, since Approach step 3 asks for it.
- Output style `colleague` created at `~/.claude/output-styles/colleague.md`; `"outputStyle": "colleague"` added to `~/.claude/settings.json` (JSON re-serialized, content otherwise unchanged).
- Backups: `~/.claude/backup-2026-11-27/settings.json.task1`, `repo-CLAUDE.md.task1`.
- Not verified: "Done when" (10-reply sample under 80 words) needs real sessions; output style takes effect next session.

## Task 3 (local LLM)
- Prompt again named no step; Task 1 already done, so ran Task 3.
- Audit: no ollama/ANTHROPIC_BASE_URL/ANTHROPIC_MODEL/LiteLLM/router hits in `~/.claude/settings.json`, `~/.claude.json`, `~/.claude/CLAUDE.md`, skills, shell profiles, env vars; `claude mcp list` shows only claude.ai Claude Docs; no repo `.claude/` or `.mcp.json`. Remaining "ollama" text in `~/.claude/cache` and `plugins/marketplaces` is changelog/marketplace listing, not config; left alone.
- Repo hits left alone (OpenCode/dev3 pipeline, out of scope): `opencode.json`, `.opencode/agents/local-worker.md`, `tools/board/board.json`, `tools/kpi_prices.json`, `tools/test_token_kpi.py`, `docs/dev3-pipeline-plan.md`. Strict "search returns nothing" is therefore only true for Claude Code configs, not the whole repo.
- Guard rule "Never delegate to local models" appended to user and repo CLAUDE.md. Backups: `user-CLAUDE.md.task3`, `repo-CLAUDE.md.task3`.
- Ollama autostart: only the Startup-folder shortcut existed (no service, no Run key, no scheduled task). Moved `Ollama.lnk` to `~/.claude/backup-2026-11-27/Ollama.lnk.removed-from-startup` (copy also kept as `.task3`). Left the running ollama process and install untouched. Restore by moving the shortcut back.
- Not verified: test delegation showing only Claude models in a session log (needs a live session). The `ollama` mention in the `dev3-pipeline-plan` is OpenCode's, not Claude Code's.

## Task 9 (token spend)
- Prompt named no step; Tasks 1 and 3 done, so ran Task 9.
- Data on disk starts 2026-11-21, not 11-13; analyzed 11-21..27 (100 session files). Mac logs absent. Gaps are stated in the analysis.
- Script `tools/ops/task9_analyze.py` (reads logs, writes `docs/phase-a/task9-data.json`); no log files modified or deleted. Ran Python with `-I`.
- Dollar figures are API list-price equivalents from `tools/kpi_prices.json` (plan is flat Max 5x); used as relative weight only.
- Not measurable from the logs: cap hits, subagent cold starts, compactions (0 recorded). Recommendations 10 covers logging them.
- Analysis and synthesis both done in this one session (Sonnet), not split to Opus for synthesis; the Opus-medium synthesis step is not done. Recommend a quick Opus review of `task9-recommendations.md` thresholds (caps, shift times are provisional starting values).
- Per-shift caps and the 23:00 offline start are judgment calls from 7 days of data.

## Task 9 synthesis (Opus · medium)
- Prompt named no step; Tasks 1, 3 and 9 all done. The only open item in the plan was Task 9's Opus synthesis pass, so I ran it on `task9-recommendations.md`.
- Backup: `docs/phase-a/backup/task9-recommendations.pre-opus.md`. Copying into `~/.claude/backup-2026-11-27/` was denied by the permission prompt, so the backup lives in the repo instead.
- Revisions: compaction saving cut to $12–20 (the cache reads it targets total only ~$27). Parallel cap reclassified as window protection (no token saving). Routing must be per session or subagent (a mid-session model switch loses the cache). Effort and Haiku savings recomputed. "35% of window" dropped. Offline shift moved to 01–06 and QA to 06–07, because interactive sessions run until ~01:00 on most nights.
- OpenCode default model → Sonnet flagged as the biggest lever but not applied (OpenCode is out of Phase A scope).
- `task9-analysis.md` not changed; its numbers were spot-checked against the data and price table.
