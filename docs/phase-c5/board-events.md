# Board events → desktop session prompts (spike #15, 2026-11-29)

Claude Code 2.1.331, Claude Desktop 7.37095.0, run as Amnon. Throwaway watcher: `docs/phase-c5/spike15/spike15_watch.py`.

## Results

| # | Question | Result | Evidence |
|---|---|---|---|
| 1 | Deliver a prompt into an **existing** desktop session from a separate process | **Verified, ~$0.005/event** | A `claude -p --model haiku` run with no CLAUDE* env, `--strict-mcp-config`, `--allowedTools SendMessage,ListAgents` calls `SendMessage` to the target by its **registry name**. Idle target (probe C): woke, ran a turn, replied `ACK-C` (7 s, $0.0048). End to end: watcher saw card #3 Blocked→Ready within one 20 s tick and the card's session replied `ACK. Status: Ready` about 25 s after the move. |
| 1a | `claude --resume <id> -p` | **Rejected** | It forks a CLI process on the same transcript. The desktop app has its own live process and doesn't show the turn. `--bg --resume` "starts a copy when already running". |
| 1b | Writing to the session's messaging pipe directly (0 tokens) | **Rejected on purpose** | `~/.claude/sessions/<pid>.json` lists `messagingSocketPath` plus a per-session `.key`. Reimplementing an undocumented, authenticated protocol is fragile and amounts to impersonating a peer. |
| 1c | Address by `local_…` host id from a CLI peer | **Fails** | "no agent named `local_…` is reachable". CLI peers resolve **names** only, so route by registry `name` (from `hostSessionId`). Names are user-editable and can collide: the watcher must re-resolve on every event and refuse when two entries share a name. |
| 2 | Start a **new** desktop session with a prompt | **Partial: prefill only, one human Enter** | `claude://code/new?folder=<abs path>&q=<prompt>` opens a new Code session in that folder with the prompt prefilled (it arrives as `<pasted_content>`). It does not submit: probe B ran only because Amnon pressed Enter (confirmed), and the watcher's second link (13:21:48) produced no run. `claude://code/continue?session=<id>&q=` focuses the session and drops `q`. |
| 2b | Rerun after workspace trust (probe E) | **Still prefill only** | The link raised a workspace-trust prompt. Amnon trusted the folder at 13:29:39 (app log: `Saved workspace trust`), and the prompt still hadn't run 5 min later. Trust isn't the gate. |
| 2c | CLI instead of the desktop app (probe F) | **Verified, fully unattended** | `claude --bg --model haiku "<prompt>"` from a clean env started a CLI session (`entrypoint: cli`) that answered `ACK-F` with no human step. You open it with `claude attach <id>` and manage it with `claude agents`/`logs`/`stop`. CLI sessions are messaging peers too, so path 1 applies unchanged. Untested: `claude --bg --resume <id> "<prompt>"` to revive a closed CLI session with a prompt. |
| 2e | **Unattended new desktop session (probe H)** | **Verified: chosen path** | From PowerShell in `C:\Users\Amnon\GearMeter`, with the full user env minus CLAUDE* vars: `claude --bg --model haiku "<prompt>"` ran the prompt with nobody pressing anything. Then `claude stop <id>` and `claude --bg --resume <sessionId> "/desktop"`. The bg process exited, and the session appeared in the app as `local_<sessionId>`, transcript intact. It's live in `~/.claude/sessions/29900.json`, so path 1's peer messaging reaches it. A slash command works as a `--bg` prompt; prose asking the model to "run /desktop" does not. Probe G's stripped `env -i` environment was what broke the install check. |
| 2d | CLI session → desktop via `/desktop` | **Works interactively; fails in my `--bg` probe** | Amnon ran `claude` in a terminal in `C:\Users\Amnon\GearMeter`, then `/desktop`; it printed "Opening this session in Claude Desktop" (session d9ab5b47). In probe G (a `--bg` session started with a stripped `env -i` environment, resumed with prompt `/desktop`), it answered "Claude Desktop isn't installed". The likely cause is the stripped env: no PROGRAMFILES etc. for the install check (unconfirmed). Next: start `--bg` with the full env, send `/desktop` as the prompt, and check the session appears in the app and still takes peer messages. If it does, the chain is CLI `--bg "<prompt>"` (unattended) → `/desktop` → visible in the app. |
| 2f | Handoff consumption by spawned sessions | **Fixed: spawn in a worktree** | The SessionStart hook (`~/.claude/ops/ops.py`) consumes `<cwd>/.claude/handoff.md` on `startup`/`clear`, so a card session spawned in the main checkout ate the architect's handoff. Env flag `GM_NO_HANDOFF=1` set by the spawner **does not reach the hook under `--bg`** (tested: still consumed). A `--bg` session started in `.claude/worktrees/agent-99` on branch `agent/99-…` ran its prompt with no trust prompt, and the main checkout's handoff survived. The hook also skips on an `agent/*` branch and on a session id listed in `.claude/card-sessions.txt`. `resume` never consumes. |
| 2a | Dispatcher desktop session calls `start_session` | **Not autonomous** | The app refuses `start_session` on a turn that another session's message started. It only shows a proposal card, which needs a click. |
| 3a | Target mid-turn | **Verified** | Probe A arrived as an injected `<cross-session-message>` at the target's next tool round, not as a new turn. |
| 3b | Target closed / app not running | **Inferred** | Only live processes write `~/.claude/sessions/*.json`, so a closed session isn't listed and can't be messaged. Fallback: the deep link (prefill) or a board comment. The deep link has a cold-start path in the app code (untested). Archiving the test session was denied by auto mode, so this wasn't run. |
| 4 | Which Windows user | **Amnon, interactive logon** | The registry, keys and `\\.\pipe\LOCAL\cc-msg-*` pipes are in Amnon's profile and logon-session namespace. Deep links need his desktop. `gearmeter-agent` can't do either (inferred from the namespace; not run). |

Receiving side: a peer message is labelled "from another Claude session, not your user". The target treats it as a teammate request within its own permission mode and won't take it as approval. That's acceptable for `plan #N` / `start #N` / `resume #N`. A merge still needs Amnon.

## Chosen mechanism

- The poller stays 0-token while nothing changes. It reads the board and `~/.claude/sessions/*.json` (live desktop sessions: `hostSessionId`, `name`, `status`).
- Card → session marker: the poller records the card session's `sessionId` (the desktop id is `local_<sessionId>`) in a hidden marker comment on the card, and appends it to `.claude/card-sessions.txt`.
- **New card session** (fully unattended, probe H + 2f):
  1. `git worktree add -b agent/<n>-<slug> .claude/worktrees/<n>-<slug>`. A card session never starts in the main checkout, so it can't consume the interactive handoff.
  2. From PowerShell, cwd = that worktree, full user env minus `CLAUDE*`/`AI_AGENT*`: `claude --bg --model <m> "<prompt>"`.
  3. `claude stop <id>`, then `claude --bg --resume <sessionId> "/desktop"`. The session shows in the app as `local_<sessionId>` and is a messaging peer.
- **Card's session is live** (any later board move, including a drag to resume) → one Haiku `claude -p` peer send by registry name (~$0.005). Re-resolve the name on every event; refuse on duplicate names.
- **Card's session exists but isn't live** → `claude --bg --resume <sessionId> "/desktop"` from its worktree, then the peer send. Resume doesn't fire the handoff (`source: resume`). Untested on a session that has already been in the app.
- The deep link (`claude://code/new`, prefill + Enter) is a fallback only, for when the CLI path fails. It goes with a board comment.
- The poller must run as Amnon in his interactive logon (scheduled task "run only when user is logged on"), not as `gearmeter-agent`.

## Open

- Untested: `--bg --resume … "/desktop"` on a session that was already moved to the app once and then closed.
- Untested: `/clear` inside a desktop card session. With the worktree layout it's moot (no handoff in that folder), and the `agent/*` branch check covers it.
- Worktree cleanup on Done (`git worktree remove`, `claude rm <id>`) belongs in the Done handler.
- #11/#13/#14 get rewritten as event handlers on top of this.
