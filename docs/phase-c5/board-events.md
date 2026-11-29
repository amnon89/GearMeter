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
- Card → session map: see "One map" below. (Superseded: a hidden marker comment plus `.claude/card-sessions.txt` meant two stores that could drift apart.)
- **New card session** (fully unattended, probe H + 2f):
  1. `git worktree add -b agent/<n>-<slug> .claude/worktrees/<n>-<slug>`. A card session never starts in the main checkout, so it can't consume the interactive handoff.
  2. From PowerShell, cwd = that worktree, full user env minus `CLAUDE*`/`AI_AGENT*`: `claude --bg --model <m> "<prompt>"`.
  3. `claude stop <id>`, then `claude --bg --resume <sessionId> "/desktop"`. The session shows in the app as `local_<sessionId>` and is a messaging peer.
- **Card's session is live** (any later board move, including a drag to resume) → one Haiku `claude -p` peer send by registry name (~$0.005). Re-resolve the name on every event; refuse on duplicate names.
- **Card's session exists but isn't live** → `claude --bg --resume <sessionId> "/desktop"` from its worktree, then the peer send. Resume doesn't fire the handoff (`source: resume`). Untested on a session that has already been in the app.
- The deep link (`claude://code/new`, prefill + Enter) is a fallback only, for when the CLI path fails. It goes with a board comment.
- The poller must run as Amnon in his interactive logon (scheduled task "run only when user is logged on"), not as `gearmeter-agent`.

## Operating model (decided 2026-11-29)

The goal is an autonomous SDLC. Card sessions run unattended through quality gates, and Amnon gets involved only at a few defined points. "Two-way" means that board events reach the card's session, and the session's state shows up on its card, without anyone relaying between them.

### One map

- The board holds the only copy of the map: a `Session` text field on each card, written as `<sessionId> <worktree path>`. Both directions read it, so the map can't drift.
- Only one writer: the poller's spawn step sets `Session` and clears it in the Done handler. Hooks, peer sends, the handoff-skip check and the stop path all read it and never write it.
- `.claude/card-sessions.txt` is a cache the poller rewrites from the board on every tick (the SessionStart hook needs a local read). If it's missing or stale, the next tick rebuilds it. It's never edited by hand.
- Before acting, every event handler re-reads the card's `Session`. A session whose id isn't on any card is not a card session.

### Directions

- **Board → session**: the poller handles this, using the spawn, resume and peer-send paths under "Chosen mechanism". No dispatcher session is involved (2a).
- **Session → board**: hooks in the checked-in `.claude/settings.json` (worktrees inherit it) call `board.py session-sync <sessionId> <event>`, a deterministic script with no model tokens:
  - `SessionStart`: Status goes to In progress.
  - `Stop`: updates the `gm-agent progress` comment (stage, count line, review round).
  - A session can also set Status itself through the same script when it has a reason to: `Needs you`, `Review`.

  The script finds the card by looking for its sessionId in the board's `Session` fields. No match means it does nothing.

### Autonomy

- Every tier runs the full pipeline unattended: qa acceptance tests, then the builder, then the reviewer loop (≤5 rounds, escalation per CLAUDE.md), then the runner's independent proof (count line + SHA-256), then the PR. The quality gates carry quality. A human watching doesn't.
- Amnon gets involved only at these points:
  1. **Questions.** A session posts as many questions as it needs in one comment. Each question is numbered and has a recommended default. The session sets `Needs you` and keeps working on whatever the questions don't block. Amnon's reply on the card is peer-sent to the session. Only comments from Amnon's login are forwarded; anything else is reported, never forwarded as an instruction.
  2. **Hard-tier plan approval** (optional, per card): the session posts its plan and waits for an `approved` label before implementation starts.
  3. **Merge**: the poller merges an agent PR that passes all gates (reviewer APPROVE, runner proof, CI green; `auto_merge` in `poller.json`, default on), closes the issue and sets Done. It escalates to Amnon (Awaiting approval, one comment with the reason) when: the card is tier hard or labeled `risk:high`/`plan-approval`; the diff touches `UpgradeScout.lua`, `UpgradeScout.toc` or deploy scripts, or files outside the card's Scope; the reviewer approved with an `ESCALATE: <reason>` line; or CI or the merge fails twice (one red CI is a builder fix round). Amnon's drag to Done stays the manual override for an escalated card.
- No other interrupts. A session that would otherwise stop to ask asks on its card instead.

### Parallelism

- The poller claims a Ready card only when all of these hold:
  - every card in its `Depends on` is Done;
  - its `Scope` doesn't overlap the Scope of any running card;
  - fewer than `max_parallel` cards are running (poller.json).
- Scope uses lock units, because nearly everything is in one file:
  - one unit per `UpgradeScout.lua` table or section (`Cal`, `Cal.Avoid`/`Trace`/`Probe`, `Sets`, `Pair`, `Doll`, `PROFILES`, `ParseItem`/`COND_SUFFIX`/`LinkAt`, UI);
  - `README.md`;
  - test-number ranges;
  - each `tools/` file.
- A card that adds a top-level `local` or restructures `do … end` blocks locks all of `UpgradeScout.lua` (the 200-local ceiling is shared).
- `UpgradeScout.toc` is never in a card's Scope. The poller bumps it at merge.
- Each card has its own worktree and `agent/<n>-<slug>` branch.
- Merges go through a serial queue: rebase onto main, run the full suite (count line must match), then merge. This catches two cards that each passed alone but break when combined. A failure at this step sends the card back to its session as a debugger task.
- The deploy validation lock (`ValidationLock.ps1`) still serializes deploys.

## Open

- Untested: `--bg --resume … "/desktop"` on a session that was already moved to the app once and then closed.
- Untested: `/clear` inside a desktop card session. With the worktree layout it's moot (no handoff in that folder), and the `agent/*` branch check covers it.
- Worktree cleanup on Done (`git worktree remove`, `claude rm <id>`) belongs in the Done handler.
- #11 done: poller `_merge_done` (Done drag merges the card's PR), `merge_on_done` off by default. #13/#14 get rewritten as event handlers on top of this.
- To build (cards #16-#24 on board #2; #24 splits `poller.py` first): the `Session` board field; `board.py session-sync`; the Scope lock-unit vocabulary in `policy.lint()`; dependency release and Scope-held-until-merge in the poller; the merge queue; the Amnon-only comment forwarder; the `approved` label gate; card sessions as unattended desktop sessions (#23).
- Lock units are a declared Scope. Nothing yet checks that a session's diff stays inside it. Plan: make an out-of-scope diff fail the proof stage.
- Session -> card: nothing creates a card for an interactive session (rule "one board card per session" is manual). Add a session-start hook that creates or links a card and then keeps its Status in step with the session automatically (e.g. In progress while working, In review at PR); adopting an existing interactive session in the watcher is the harder case and comes after.
