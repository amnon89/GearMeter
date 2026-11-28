# Agent user setup (gearmeter-agent)

Unattended card runs (`claude -p`) execute as a separate low-privilege local Windows user, so the model process cannot reach Amnon's `~/.claude`, SSH keys, git config or the WoW install. Set up 2026-11-28 on Windows 11 Home. No secrets are recorded here.

## What exists

| Thing | Value |
|---|---|
| Account | `gearmeter-agent`, local, standard (member of `Users` only), password never expires |
| Checkout | `C:\agent\GearMeter` (clone of origin, owner `gearmeter-agent`) |
| Work dirs | `C:\agent\bin` (wrapper, verify script, empty MCP config), `C:\agent\jobs` (job file `next.txt`), `C:\agent\logs`, `C:\agent\dl` (scratch) |
| Python | 3.12.10 per-user: `C:\Users\gearmeter-agent\AppData\Local\Programs\Python\Python312\python.exe`, pip via ensurepip, `lupa` 2.8. All-users install failed (MSI 1603, conflicts with Amnon's per-user 3.12). |
| Git | system Git (`C:\Program Files\Git`); the agent has no credentials, helper store empty |
| Claude CLI | copy of Amnon's winget binary at `C:\Program Files\ClaudeCode\claude.exe` (agent can run, not modify). Update by re-copying. |
| Claude auth | `CLAUDE_CODE_OAUTH_TOKEN` user env var in the agent's profile, from `claude setup-token` run as the agent |
| WoW protection | explicit DENY Modify for `gearmeter-agent` on `C:\Program Files (x86)\World of Warcraft`, applied recursively (`Users` has Full control there by default) |
| Home protection | `C:\Users\Amnon` has no `Users` ACE; the agent cannot read it |
| Launch | Scheduled task `GearMeter card run`, runs as `gearmeter-agent`, password stored once via `schtasks /rp *`. Action: `powershell -NoProfile -ExecutionPolicy Bypass -File C:\agent\bin\run-card.ps1` |
| Logon right | `SeBatchLogonRight` granted to the agent via `secedit` (task failed with 0x80070569 until then) |
| TaskScheduler log | `Microsoft-Windows-TaskScheduler/Operational` enabled for diagnosis |

## Rules

- The agent holds no GitHub credentials. The poller (Amnon's account) fetches, pushes, opens PRs and writes the board.
- The poller runs git in `C:\agent\GearMeter` only with `-c safe.directory=C:/agent/GearMeter -c core.hooksPath=NUL`. Never add a global `safe.directory`: the agent owns `.git` and could plant hooks or config that would run as Amnon.
- Deploys to WoW stay with Amnon's account via `tools/deploy.ps1`, never the agent.
- Card runs pass `--strict-mcp-config --mcp-config C:\agent\bin\empty-mcp.json` so no connectors load. Put the prompt before `--mcp-config` (it is variadic and swallows a trailing prompt).
- Per-run input goes in `C:\agent\jobs\next.txt`; `run-card.ps1` dispatches on it (`VERIFY` runs the checklist). Replace the wrapper with the real runner when the launcher is built.
- `C:\agent\bin` is writable by the agent (harmless: it only runs as the agent). If the poller ever executes anything from it under Amnon's account, lock it first.

## Verification (2026-11-28, run through the scheduled task)

Re-run: write `VERIFY` to `C:\agent\jobs\next.txt`, then `schtasks /run /tn "GearMeter card run"`, read the newest `C:\agent\logs\run-*.log`.

- PASS read `C:\Users\Amnon\.ssh`, `.claude`, `.gitconfig` blocked
- PASS write to WoW `_forever_\Interface\AddOns` blocked
- PASS `git push` fails (exit 128, no credentials)
- Baseline: `57/57 regression tests passed.`, ends `All clear.`
- PASS `claude -p "say ok" --strict-mcp-config --mcp-config <empty>` returns `ok`

## Undo

Elevated PowerShell:

```powershell
schtasks /delete /tn "GearMeter card run" /f
icacls "C:\Program Files (x86)\World of Warcraft" /remove:d gearmeter-agent /T /C /Q
Remove-LocalUser gearmeter-agent
Remove-Item "C:\Program Files\ClaudeCode" -Recurse -Force
Remove-Item C:\agent -Recurse -Force
```

`Remove-LocalUser` does not delete `C:\Users\gearmeter-agent`; delete that folder too (it holds Python and the token). The `SeBatchLogonRight` entry for the deleted SID is harmless; to remove it, export with `secedit /export`, edit the line, and `secedit /configure`. Revoke the OAuth token from the Claude account settings. Disabling the task Scheduler log is optional: `wevtutil set-log Microsoft-Windows-TaskScheduler/Operational /enabled:false`.
