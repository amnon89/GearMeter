"""Shared peer-send module: deliver one message to a live Claude Desktop session by registry name.

The registry is ~/.claude/sessions/*.json (one file per live session). Names are user-editable, so the
name is resolved fresh from the registry on every send. The subprocess is injectable:
    run(argv, cwd, env) -> (returncode, output)
A CLI peer can't address local_... ids, so the only address is the registry `name`.
"""
import glob
import json
import os
import re
import subprocess
import time

NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 ._-]{0,79}\Z")
SEND_TOOLS = "SendMessage,ListAgents"
UUID_RE = re.compile(r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}")

OK, NOT_LIVE, DUPLICATE, FAILED = "sent", "not_live", "duplicate", "failed"


def default_sessions_dir():
    return os.path.join(os.path.expanduser("~"), ".claude", "sessions")


def clean_env(env=None):
    """Full user env minus CLAUDE* and AI_AGENT* (not a stripped env: probe G broke on that)."""
    src = os.environ if env is None else env
    return {k: v for k, v in src.items() if not k.upper().startswith(("CLAUDE", "AI_AGENT"))}


def real_run(argv, cwd=None, env=None):
    import shutil
    exe = shutil.which(argv[0])
    argv = [exe or argv[0]] + list(argv[1:])
    try:
        r = subprocess.run(argv, cwd=cwd, env=env, capture_output=True, encoding="utf-8", errors="replace",
                           timeout=600)
    except subprocess.TimeoutExpired:
        return 1, "timeout"
    return r.returncode, (r.stdout or "") + ("" if r.returncode == 0 else (r.stderr or ""))


def read_registry(sessions_dir=None):
    out = []
    for path in sorted(glob.glob(os.path.join(sessions_dir or default_sessions_dir(), "*.json"))):
        try:
            with open(path, encoding="utf-8") as f:
                d = json.load(f)
        except (OSError, ValueError):
            continue
        if isinstance(d, dict):
            d.setdefault("sessionId", d.get("id") or os.path.splitext(os.path.basename(path))[0])
            out.append(d)
    return out


def entry_for(session_id, sessions_dir=None):
    for d in read_registry(sessions_dir):
        if d.get("sessionId") == session_id:
            return d
    return None


def wait_for(session_id, sessions_dir=None, tries=30, interval=1.0, sleep=time.sleep):
    for i in range(max(1, tries)):
        e = entry_for(session_id, sessions_dir)
        if e:
            return e
        if i + 1 < tries:
            sleep(interval)
    return None


def send_by_name(name, text, run=None, sessions_dir=None, env=None):
    """One peer send. Returns (status, detail); status is OK, NOT_LIVE, DUPLICATE or FAILED."""
    same = [d for d in read_registry(sessions_dir) if d.get("name") == name]
    if not isinstance(name, str) or not NAME_RE.match(name):
        return FAILED, "session name %r is not a plain name (letters, digits, space, . _ -)" % (name,)
    if not same:
        return NOT_LIVE, "no live session named %r" % (name,)
    if len(same) > 1:
        return DUPLICATE, "%d live sessions are named %r: %s" % (
            len(same), name, ", ".join(str(d.get("sessionId")) for d in same))
    prompt = ("Use the SendMessage tool to send the agent named \"%s\" exactly the message between the "
              "markers, then reply 'sent'.\n---\n%s\n---" % (name, text))
    argv = ["claude", "-p", "--model", "haiku", "--strict-mcp-config", "--allowedTools", SEND_TOOLS, prompt]
    rc, out = (run or real_run)(argv, None, clean_env() if env is None else env)
    if rc != 0:
        return FAILED, str(out)[-300:]
    return OK, ""


def comment_message(n, body):
    return "Comment from Amnon on #%d:\n%s" % (n, body)


def send_to_session(session_id, text, run=None, sessions_dir=None, env=None):
    """Resolve session_id -> live registry entry -> name, fresh every call, then one send_by_name."""
    ent = entry_for(session_id, sessions_dir) if session_id else None
    if not ent:
        return NOT_LIVE, "session %s is not in the registry" % (session_id,)
    return send_by_name(ent.get("name"), text, run, sessions_dir, env)
