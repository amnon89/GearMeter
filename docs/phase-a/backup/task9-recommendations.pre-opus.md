# Task 9 — recommendations

Based on `task9-analysis.md` (7 days of PC data, 2026-11-21..27; $175 API-equivalent). Savings are rough estimates in API-equivalent $/week, used as a proxy for plan usage. Ranked by estimated saving.

## Top 10 fixes

| # | Fix | Est. saving / week | Basis |
| --- | --- | --- | --- |
| 1 | Default model Sonnet; Opus only for the Opus rows of the matrix. Mechanical/tool-loop turns never on Opus. | $50–70 | 87% of Opus turns end in a tool call; Sonnet is 2x cheaper than Opus 5.5 |
| 2 | Compact/restart at 150k context (Task 8). | $35–50 | >150k turns = 26% of turns, 56% of cache-read tokens |
| 3 | Don't let long sessions sit >1h idle with big context; end the session or compact before a gap. | $15–25 | 29 post-gap turns rewrote 5.7M tokens (~$28) |
| 4 | Move grep/find/log-read/test-run/gh steps to Haiku (subagent or per-task model). | $10–20 | Haiku is 40x cheaper; these were ~1,500 of the shell/read/grep calls |
| 5 | Drop `high` effort to `medium` by default; keep high for debugging and profile math. | $10–20 | high = 767 turns, $90 |
| 6 | Stagger OpenCode batch launches: cap 3 parallel sessions (11-27 01:48 launched 6+ at once, ~$40 in one night). | $10–20 | parallel sessions each carry 20k fixed + grow to 400k |
| 7 | Cap tool output: scoped reads (offset/limit), `grep -m`/head, tail test logs; no whole-file webfetch. | $8–15 | 25 results >20k chars, webfetch avg 18.5k |
| 8 | Set `webfetch`/`websearch` to return summaries (web-fetch subagent on Haiku). | $5–10 | 5.9M chars returned raw into context |
| 9 | Keep the prompt prefix stable mid-session (no CLAUDE.md/settings edits while running) to protect the cache. | $3–8 | 93% hit rate already; breaks are mainly TTL gaps |
| 10 | Log subagent starts and compaction events so next analysis can measure them (currently unmeasurable). | n/a (enabler) | no sidechain/compact data |

Fixed overhead (20.6k median first turn) is **not** worth trimming: ~$0.004/turn.

## Per-shift caps (starting values, no cap-hit data to calibrate)

Based on ~$25/day typical, ~$65/day peak days. Plan flat-rate; caps protect the window, not the bill.
- Online shifts (07–12, 12–17, 17–22): no card cap; user-driven.
- Offline shifts (22–03, 03–07): **max 4 cards and 3 PRs per shift**, max 3 parallel sessions, stop a card at 150k context. Raise after one week of cap-hit data.

## Shift window times (Israel time)

Data shows real use at 08, 13–15, 17–19, 22–01; nothing 02–07. Keep the draft rhythm with these adjustments:
- 07–12 online: light (only 08:00 has use). Treat as overflow.
- 12–17 online: peak window 13–15.
- 17–22 online: second peak 17–19; offline allowed after 20:00 if the user isn't around.
- 22–03 offline: starts when use is already high (22–01), so start the offline shift at **23:00** instead of 22:00 and run 23:00–04:00 to avoid colliding with interactive use.
- 03/04–07 offline: QA and summary, light.

Treat these as provisional: 7 days of data, one machine.

## Task 8 context threshold

Compact at **150k tokens** (or 35% of window) for interactive sessions; hard stop-and-summarize at **200k** for offline card sessions. Current sessions run unchecked to 440k.

## Routing-matrix changes

Draft matrix is mostly supported. Changes:
- Add a hard rule: any turn pattern that is "run tool, read result, run tool" belongs on Haiku/Sonnet, not Opus. 87% of Opus turns were that pattern.
- "Implement a scoped change with tests": keep Sonnet medium, not Opus (most Opus sessions here were this).
- "Debug a failing test": Sonnet high is fine; escalate to Opus only after two failed attempts.
- Effort: default medium everywhere; high only for debug and profile math.
- OpenCode (68% of spend) needs its own default model set to Sonnet; today it runs claude-opus-5-5.
- Local models: dropped (Task 3). `glm-4.7-flash` showed 1.1M input tokens in DEV-WindfuryTracker before the change.
