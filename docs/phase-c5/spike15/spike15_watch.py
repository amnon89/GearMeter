"""Throwaway spike #15 watcher: board status change on a test card -> prompt in a desktop session.

Live session for the card  -> external `claude -p` peer sends a cross-session message (SendMessage).
No live session            -> claude://code/new?folder=..&q=.. deep link starts a new desktop session.
The new session records its own CLAUDE_CODE_HOST_SESSION_ID in STATE/card-<n>.sid (the routing marker).
"""
import shutil, json, os, subprocess, sys, time, urllib.parse, glob, datetime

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


def live_sessions():
    """hostSessionId -> registry entry, for desktop sessions whose process is alive (0 tokens)."""
    out = {}
    for f in glob.glob(os.path.join(REG, "*.json")):
        try:
            d = json.load(open(f, encoding="utf-8"))
        except Exception:
            continue
        if d.get("entrypoint") == "claude-desktop" and d.get("hostSessionId"):
            out[d["hostSessionId"]] = d
    return out


def deliver_existing(host_id, text):
    env = {k: v for k, v in os.environ.items() if not k.startswith(("CLAUDE", "AI_AGENT"))}
    p = subprocess.run(
        [shutil.which("claude"), "-p", "--model", "haiku", "--strict-mcp-config",
         "--mcp-config", os.path.join(REPO, "tools", "agent", "empty-mcp.json"),
         "--allowedTools", "SendMessage,ListAgents", "--output-format", "json",
         'Call SendMessage with to="%s" and message exactly the text between the markers.\n'
         "<<<\n%s\n>>>\nThen reply with only the tool result text." % (host_id, text)],
        capture_output=True, text=True, timeout=180, env=env, cwd=REPO)
    try:
        d = json.loads(p.stdout)
        return "peer-send cost=$%.4f result=%s" % (d.get("total_cost_usd", 0), (d.get("result") or "")[:160])
    except Exception:
        return "peer-send FAILED rc=%s %s" % (p.returncode, (p.stdout + p.stderr)[:300])


def start_new(text):
    url = "claude://code/new?folder=%s&q=%s" % (urllib.parse.quote(REPO, safe=""), urllib.parse.quote(text, safe=""))
    os.startfile(url)
    return "deep-link new session"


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
                sidf = os.path.join(STATE, "card-%d.sid" % n)
                sid = open(sidf).read().strip() if os.path.exists(sidf) else None
                live = live_sessions()
                ev = "SPIKE15 board event: card #%d moved %s -> %s." % (n, last[n], st)
                if sid and sid in live:
                    log(ev, "->", sid, live[sid].get("status"), deliver_existing(live[sid].get("name") or sid, ev + " Reply with ACK and the new status, nothing else."))
                else:
                    log(ev, "-> no live session (sid=%s)," % sid, start_new(
                        ev + " You are now this card's session. Run this one shell command and nothing else: "
                        "echo $CLAUDE_CODE_HOST_SESSION_ID > \"%s\"  then reply ACK." % sidf.replace("\\", "/")))
            last[n] = st
        time.sleep(TICK)


if __name__ == "__main__":
    main()
