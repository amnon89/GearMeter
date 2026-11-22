---
description: Token-savings KPI for architect runs (estimate, list-price USD)
agent: local-worker
---

Run the token-savings KPI. Optional arguments: `$ARGUMENTS`

Pick exactly one command from this table and run it:

- arguments empty: `C:\Users\Amnon\AppData\Local\Programs\Python\Python312\python.exe tools/token_kpi.py`
- "last N runs" or "last N": `C:\Users\Amnon\AppData\Local\Programs\Python\Python312\python.exe tools/token_kpi.py --last N`
- a date or date range ("2026-11-01 to 2026-11-20", "since 2026-11-01"): `C:\Users\Amnon\AppData\Local\Programs\Python\Python312\python.exe tools/token_kpi.py --from A` (add `--to B` when an end date is given)
- a `ses_` session id: `C:\Users\Amnon\AppData\Local\Programs\Python\Python312\python.exe tools/token_kpi.py --run <id>`

Show the output verbatim. It is an estimate; keep the footer lines.

If the output contains `token_kpi: error:`, report that error line verbatim and stop. Do not retry with other commands, do not compute numbers by hand, and do not hand-roll API calls.
