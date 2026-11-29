"""Throwaway spike #15 watcher: board status change on a test card -> prompt in a desktop session.

Card has no session      -> spawn: worktree agent/<n>-<slug>, `claude --bg` there, stop, `--resume <sid> "/desktop"`.
Card's session not live  -> `--resume <sid> "/desktop"` from its worktree, then peer send.
Card's session live      -> external `claude -p` peer send by registry name (SendMessage).
Routing marker: STATE/card-<n>.json {sessionId, worktree, bg}; sessionId also appended to .claude/card-sessions.txt.
Card sessions never start in the main checkout, so they can't consume the interactive handoff (board-events.md 2f).

Run by hand as Amnon from PowerShell in the repo:
  C:/Users/Amnon/AppData/Local/Programs/Python/Python312/python.exe docs/phase-c5/spike15/spike15_watch.py 3
"""
import shutil, json, os, re, subprocess, sys, time, urllib.parse, glob, datetime

REPO = r"C:\Users\Amnon\GearMeter"
sys.path.insert(0, os.path.join(REPO, "tools", "agent"))
import board  # noqa: E402

STATE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "spike15_state")
os.makedirs(STATE, exist_ok=True)
CARDS = {int(x) for x in sys.argv[1].split(",")} if len(sys.argv) > 1 else {3}
TICK = int(os.environ.get("SPIKE_TICK", "20"))
REG = os.path.join(os.path.expanduser("~"), ".claude", "sessions")


def log(*a):
    print(datetime.datetime.now().strftime("%H:%M:%S"), *a, flush=True)


def registry():
    out = []
    for f in glob.glob(os.path.join(REG, "*.json")):
        try:
            out.append(json.load(open(f, encoding="utf-8")))
        except Exception:
            continue
    return out


def live_sessions():
    """sessionId -> registry entry, for desktop sessions whose process is alive (0 tokens)."""
    return {d["sessionId"]: d for d in registry()
            if d.get("entrypoint") == "claude-desktop" and d.get("sessionId")}


def clean_env():
    return {k: v for k, v in os.environ.items() if not k.startswith(("CLAUDE", "AI_AGENT"))}


def wait_for(pred, timeout=180, step=2):
    end = time.time() + timeout
    while time.time() < end:
        r = pred()
        if r:
            return r
        time.sleep(step)
    return None


def claude(args, cwd, timeout=120):
    p = subprocess.run([shutil.which("claude")] + args, capture_output=True, text=True,
                       encoding="utf-8", errors="replace", timeout=timeout, env=clean_env(), cwd=cwd)
    return p.returncode, (p.stdout or "") + (p.stderr or "")


def bg_agent(bg):
    """`claude agents --json` entry for a background id, or None once it's gone."""
    rc, o = claude(["agents", "--json"], REPO, timeout=30)
    try:
        return next((a for a in json.loads(o) if a.get("id") == bg), None)
    except Exception:
        return None


def is_main_checkout(path):
    """True for the main checkout itself. Background sessions there are refused by the app's
    worktree guard (bgIsolation) and would consume the interactive .claude/handoff.md."""
    return os.path.normcase(os.path.abspath(path)) == os.path.normcase(os.path.abspath(REPO))


def to_desktop(sid, wt):
    """Resume a stopped session into the app. Returns (live registry entry or None, log text)."""
    if is_main_checkout(wt):
        return None, "resume->desktop REFUSED: %s is the main checkout" % wt
    rc, o = claude(["--bg", "--resume", sid, "/desktop"], wt)
    e = wait_for(lambda: live_sessions().get(sid), timeout=90)
    return e, "resume->desktop rc=%s %s" % (rc, "live" if e else "NOT LIVE: " + o[-200:])


def spawn(n, slug, prompt):
    """New card session, fully unattended, in its own worktree. Returns (state dict or None, log text)."""
    wt = os.path.join(REPO, ".claude", "worktrees", "%d-%s" % (n, slug))
    if is_main_checkout(wt):
        return None, "spawn REFUSED: %s is the main checkout" % wt
    # A bg session's edits pass the app's worktree guard only after it enters its worktree
    # with EnterWorktree, so that's the first thing the card session does.
    prompt = ('First call EnterWorktree with path="%s" (the worktree you are already in). Then: '
              % wt.replace("\\", "/")) + prompt
    if not os.path.isdir(wt):
        g = subprocess.run(["git", "-C", REPO, "worktree", "add", "-b", "agent/%d-%s" % (n, slug), wt, "HEAD"],
                           capture_output=True, text=True, encoding="utf-8", errors="replace")
        if g.returncode:
            return None, "worktree add FAILED " + (g.stdout + g.stderr)[-200:]
    t0 = time.time()
    rc, o = claude(["--bg", "--model", "haiku", prompt], wt)
    m = re.search(r"backgrounded\W+([0-9a-f]{8})\b", o)
    if not m:
        return None, "bg start FAILED rc=%s %s" % (rc, o[-200:])
    bg = m.group(1)
    e = wait_for(lambda: bg_agent(bg), timeout=60)
    if not e or not e.get("sessionId"):
        return None, "bg %s never listed" % bg
    sid = e["sessionId"]
    # From here the card owns a session: return state even on failure so the next event resumes, never respawns.
    st = {"sessionId": sid, "worktree": wt, "bg": bg}
    with open(os.path.join(REPO, ".claude", "card-sessions.txt"), "a", encoding="utf-8") as f:
        f.write(sid + "\n")
    # `status` reads idle before the first turn even starts (dry run 1 stopped it unanswered);
    # `state` turns done/blocked only once the prompt's turn has finished.
    fin = wait_for(lambda: (bg_agent(bg) or {}).get("state") in ("done", "blocked", "failed"), timeout=300, step=5)
    if not fin:
        return st, "spawned sid=%s but first turn never finished; not stopping %s" % (sid, bg)
    claude(["stop", bg], wt)
    if wait_for(lambda: bg_agent(bg) is None or (bg_agent(bg) or {}).get("state") == "stopped", timeout=30) is None:
        return st, "spawned sid=%s but stop %s didn't take (%s); not resuming (would start a copy)" % (
            sid, bg, bg_agent(bg))
    live, txt = to_desktop(sid, wt)
    return st, "spawned bg=%s sid=%s %s" % (bg, sid, txt)


def name_of(sid):
    """Registry name for a live session; refuse when another entry shares it."""
    e = live_sessions().get(sid)
    if not e:
        return None, "not live"
    nm = e.get("name") or ""
    if not nm:
        return None, "live but unnamed"
    if sum(1 for d in registry() if d.get("name") == nm) > 1:
        return None, "duplicate name %r, refusing" % nm
    return nm, "ok"


def deliver_existing(name, text, cwd):
    # Run the relay from the card's worktree, never the main checkout: every `claude -p`
    # started in the main checkout consumes the interactive .claude/handoff.md, not just
    # card sessions.
    if is_main_checkout(cwd):
        return "peer-send REFUSED: %s is the main checkout" % cwd
    p = subprocess.run(
        [shutil.which("claude"), "-p", "--model", "haiku", "--strict-mcp-config",
         "--mcp-config", os.path.join(REPO, "tools", "agent", "empty-mcp.json"),
         "--allowedTools", "SendMessage,ListAgents", "--output-format", "json",
         'Call SendMessage with to="%s" and message exactly the text between the markers.\n'
         "<<<\n%s\n>>>\nThen reply with only the tool result text." % (name, text)],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
        timeout=180, env=clean_env(), cwd=cwd)
    try:
        d = json.loads(p.stdout or "")
        return "peer-send cost=$%.4f result=%s" % (d.get("total_cost_usd", 0), (d.get("result") or "")[:160])
    except Exception:
        return "peer-send FAILED rc=%s %s" % (p.returncode, ((p.stdout or "") + (p.stderr or ""))[:300])


def start_new(text):
    """Fallback only (prefill + one human Enter). Not called by handle()."""
    url = "claude://code/new?folder=%s&q=%s" % (urllib.parse.quote(REPO, safe=""), urllib.parse.quote(text, safe=""))
    os.startfile(url)
    return "deep-link new session"


def slugify(t):
    return (re.sub(r"[^a-z0-9]+", "-", (t or "card").lower()).strip("-") or "card")[:30].strip("-")


def handle(n, card, ev):
    stf = os.path.join(STATE, "card-%d.json" % n)
    st = json.load(open(stf, encoding="utf-8")) if os.path.exists(stf) else None
    if not st:
        st, txt = spawn(n, slugify(card.get("title")),
                        ev + " You are now card #%d's session. Reply ACK, nothing else." % n)
        if st:
            json.dump(st, open(stf, "w", encoding="utf-8"))
        return txt
    sid = st["sessionId"]
    txt = ""
    if sid not in live_sessions():
        e, txt = to_desktop(sid, st["worktree"])
        if not e:
            return txt
    nm, why = name_of(sid)
    if not nm:
        return (txt + " peer-send skipped: " + why).strip()
    return (txt + " " + deliver_existing(nm, ev + " This came from the board watcher, a one-shot relay that has"
            " already exited: do not SendMessage back. Answer here with ACK and the new status, nothing else.",
            st["worktree"])).strip()


def main():
    b = board.Board(board.gh_transport(), board.load_config(), rest=board.gh_rest())
    last = {}
    log("watching cards", sorted(CARDS), "tick", TICK, "s")
    while True:
        try:
            cards = {c["number"]: c for c in b.read() if c["number"] in CARDS}
        except Exception as e:
            log("board read failed:", e)
            time.sleep(TICK)
            continue
        for n, c in cards.items():
            st = c.get("status")
            if n in last and last[n] != st:
                ev = "SPIKE15 board event: card #%d moved %s -> %s." % (n, last[n], st)
                try:
                    log(ev, "->", handle(n, c, ev))
                except Exception as e:
                    log(ev, "-> handler FAILED:", repr(e))
            last[n] = st
        time.sleep(TICK)


if __name__ == "__main__":
    main()
