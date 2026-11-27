# Task 9 — recommendations

Based on `task9-analysis.md` (7 days of PC data, 2026-11-21..27; $175 API-equivalent). Savings are rough estimates in API-equivalent $/week, used as a proxy for plan usage. Ranked by estimated saving. Savings overlap (e.g. #1 and #2 both shrink Opus cache reads), so they don't add up.

Revised 2026-11-27 by the Opus-medium synthesis pass; what changed and why is in "Synthesis review" at the bottom. The pre-review version is in `backup/task9-recommendations.pre-opus.md`.

Where Opus 5.5 spend actually goes ($153.6): cache writes $68 (44%), cache reads $43 (28%), output $42 (27%), uncached input ~$0. So context size, and how often it gets rewritten, drives spend more than output does.

## Top 10 fixes

| # | Fix | Est. saving / week | Basis |
| --- | --- | --- | --- |
| 1 | Default model Sonnet; Opus only for the Opus rows of the matrix. Decide per **session or subagent**, not per turn: switching model mid-session drops the cache and rewrites the whole context. Most of this lever sits in OpenCode's default model (`claude-agent/opus`). | $35–60 | 87% of Opus turns ($141) end in a tool call; Sonnet 5.5 is half Opus 5.5's price on every token class |
| 2 | Don't let a big-context session sit >1h idle: compact, or end it with a handoff note, before a gap. | $15–25 | 29 post-gap turns rewrote 5.7M tokens (~$28, 16% of spend) |
| 3 | Compact/restart at 150k context (Task 8). | $12–20 | >150k turns hold 56% of cache reads (~$27). Compaction cuts that context, it doesn't remove it, and the compaction turn costs a rewrite |
| 4 | Cap tool output: scoped reads (offset/limit), `grep -m`/head, tail test logs; no whole-page webfetch. | $6–12 | ~15M chars (~3.7M tokens) of tool results entered context, each written once then re-read every later turn; 25 results >20k chars |
| 5 | Drop `high` effort to `medium` by default; keep high for debugging and profile math. | $6–12 | high = 1.7k output tokens/turn vs medium 0.9k. Bringing 767 high turns to medium's rate saves ~0.6M Opus output tokens (~$12) at most; high sessions may simply be harder tasks |
| 6 | Move grep/find/log-read/test-run/gh steps to a Haiku subagent that returns a short summary. | $5–15 | Haiku 5.5 is 40x cheaper than Opus 5.5 on input (price table); the saving is mostly that raw output never enters the Opus context. Each subagent starts cold at ~20k context, so batch steps, don't spawn one per command |
| 7 | Web fetch/search through a summarizing subagent (Haiku). Overlaps #4. | $5–10 | webfetch + websearch returned 5.9M chars raw |
| 8 | Keep the prompt prefix stable mid-session (no CLAUDE.md/settings edits while running). | $3–8 | 93% hit rate already; breaks are mostly TTL gaps (#2) |
| 9 | Stagger OpenCode batch launches: max 3 parallel sessions. **Not a token saver**: the same work run serially costs the same tokens. It keeps one batch from eating a whole usage window (11-27 01:47–01:48: 6 sessions, ~$35, each grew to 320–440k). | ~$0 tokens; protects the window | parallel launch, not total work, is what spikes usage |
| 10 | Log subagent starts, compactions and cap hits so the next analysis can measure them. | n/a (enabler) | none recorded in these logs |

Fixed overhead is **not** worth trimming. A median first turn of ~21k context costs about $20/week (writes at session start plus re-reads each turn), but most of it is the system prompt and tool schemas, which can't be cut. The repo `CLAUDE.md` is ~2k tokens; halving it saves ~$1/week. Only one MCP server (claude.ai Claude Docs) is connected.

## Per-shift caps (starting values, no cap-hit data to calibrate)

Based on ~$25/day typical, ~$65/day on peak days. The plan is flat-rate, so the caps protect the usage window, not the bill.
- Online shifts: no card cap; the user drives them.
- Offline shift: **max 4 cards and 3 PRs**, max 3 parallel sessions, stop-and-summarize a card at 200k context. Raise these once there's a week of cap-hit data (#10).

## Shift window times (Israel time)

Interactive sessions run on most nights until about 01:00 (11-21, 22, 23, 24, 25 all have main-checkout sessions starting 22:00–01:17). Almost all of them are small (<$2.5); the big late-night hour (01:00, $31) is the 11-27 OpenCode batch, which was itself unattended work. Nothing runs 02:00–07:00.

Recommended rhythm:
- 07–12 online: light (only 08:00 has use). Treat it as overflow.
- 12–17 online: peak 13–15.
- 17–01 online: second peak 17–19, light use until ~01:00.
- **01–06 offline**: board cards and PRs. This fits one 5-hour usage window that starts after the evening's interactive window ends, so offline work doesn't compete with the user.
- 06–07 offline: QA and summary, light.

This replaces the draft's 22–03 / 03–07 split and the first pass's 23:00 start, which still overlapped the user's late sessions. Treat it as provisional: 7 days of data, one machine, and no Mac data.

## Task 8 context threshold

Compact at **150k tokens** for interactive sessions; hard stop-and-summarize at **200k** for offline card sessions. Sessions currently run unchecked to 440k. (The first pass also said "or 35% of window". That doesn't match: sessions reach 440k, so the window is at least that large, and 150k is well under 35% of it. Dropped; use the absolute number.)

## Routing-matrix changes

The draft matrix is mostly supported. Changes:
- Route by session or subagent, never by switching model mid-session (cache loss). A tool-loop phase ("run tool, read result, run tool") goes to a Sonnet/Haiku subagent with a tight brief, not to an Opus parent turn. That pattern was 87% of Opus turns.
- "Implement a scoped change with tests": Sonnet medium, not Opus. Most Opus sessions here were this kind of work.
- "Debug a failing test": Sonnet high; escalate to Opus only after two failed attempts.
- "Find files, grep, read logs" on Haiku: keep, but as one batched subagent per investigation, not one per command (each subagent pays ~20k cold-start context).
- Effort: default medium everywhere; high only for debugging and profile math.
- OpenCode (68% of spend) defaults to `claude-agent/opus`. Setting it to Sonnet is the single biggest lever. OpenCode is out of Phase A's scope, so this is flagged for a later phase, not applied.
- Local models: dropped (Task 3). `glm-4.7-flash` showed 1.1M input tokens in DEV-WindfuryTracker before the change.

## Synthesis review (Opus · medium, 2026-11-27)

Checked against `task9-data.json` and `tools/kpi_prices.json`:
- **#2 compaction, overstated:** it was $35–50, but the cache reads it targets total only ~$27, and compaction shrinks them rather than removing them. Now $12–20, and ranked below the idle-gap fix.
- **#6 parallel cap, wrong kind of saving:** it was "$10–20". Capping parallelism doesn't reduce tokens, so it's reclassified as window protection.
- **#1 routing:** added the cache caveat (routing per session or subagent, not per turn), and the saving is cut to $35–60.
- **#5 effort:** recomputed from output tokens per turn; $10–20 → $6–12.
- **#4 Haiku:** "40x" holds for input in the price table. The saving is mostly context avoided, and cold-start cost was added. $10–20 → $5–15.
- **Fixed overhead:** the first pass said "$0.004/turn". It's about $20/week in total, but only ~$1/week of it is trimmable, so the conclusion stands.
- **Shift times:** 22:00–01:00 use is real but light, and the 01:00 spike was the batch itself. Offline now starts at 01:00, not 23:00.
- **Task 8:** dropped the inconsistent "35% of window".
- **Not re-derived:** the raw numbers in `task9-analysis.md` were spot-checked (model costs reconcile with the price table) but not re-run.
