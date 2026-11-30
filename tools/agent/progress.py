"""Progress channel helpers for the launcher poller (pure functions, stdlib only).
The only I/O is reading a stream log path (session_id_from_stream, summarize_stream).

Stall detection: the worker rewrites the heartbeat's `updated` every 15 s even when the
agent is stuck, so a stall is "the (events, tokens) signature stopped changing". The poller
keeps the time the signature last changed and passes it to is_stalled()."""
import calendar
import json
import time

MARKER = "<!-- gm-agent progress -->"
STALL_S = 600
MAX_SUMMARY = 6000
LINE = 80


def _safe(s):
    """Neutralise an untrusted string for a GitHub comment: one line, no HTML, no @mentions, no backticks."""
    s = str(s).replace("\r", " ").replace("\n", " ")
    # & first (so the entities below survive); [ ] kill markdown links; # + zero-width space kills #123 refs.
    return (s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("@", "@​")
            .replace("`", "'").replace("#", "#​").replace("[", "&#91;").replace("]", "&#93;"))


def _safe_cut(s, n):
    """_safe(s) truncated to at most n output chars without splitting an entity."""
    out, used = [], 0
    for ch in str(s):
        piece = _safe(ch)
        if used + len(piece) > n:
            break
        out.append(piece)
        used += len(piece)
    return "".join(out)


def find_progress_comment(comments):
    for c in comments or []:
        if isinstance(c, dict) and MARKER in str(c.get("body") or ""):
            return c.get("id")
    return None


def control_flags(labels):
    low = {str(x).lower() for x in (labels or [])}
    return {"pause": "pause" in low, "stop_all": "stop-all" in low}


def hb_signature(hb):
    """(events, tokens) of a worker heartbeat, or None. Changes whenever the agent makes progress."""
    if not isinstance(hb, dict):
        return None
    return (hb.get("events"), hb.get("tokens"))


def is_stalled(last_change_ts, now, limit_s=STALL_S):
    """last_change_ts: when the poller last saw hb_signature change (epoch s)."""
    if not isinstance(last_change_ts, (int, float)):
        return False
    return now - last_change_ts > limit_s


def _dur(s):
    s = max(0, int(s))
    if s < 60:
        return "%ds" % s
    if s < 3600:
        return "%dm" % (s // 60)
    return "%dh%02dm" % (s // 3600, s % 3600 // 60)


def _k(n):
    try:
        n = int(n)
    except (TypeError, ValueError):
        return "?"
    return "%dk" % round(n / 1000) if n >= 1000 else str(n)


def _stages(stages):
    return [s for s in (stages or []) if isinstance(s, dict)]


def _running(stages):
    for s in reversed(_stages(stages)):
        if s.get("outcome") == "running":
            return s
    return None


def _tokens(s, hb=None):
    t = s.get("tokens")
    if t is None and isinstance(hb, dict):
        t = hb.get("tokens")
    return t


def _started(s, now):
    ts = s.get("started_ts")
    return ts if isinstance(ts, (int, float)) else now


def _last_tool(hb):
    """Name of the most recent tool the worker ran (first word of the last heartbeat step), or None."""
    steps = hb.get("steps") if isinstance(hb, dict) and isinstance(hb.get("steps"), list) else []
    for step in reversed(steps):
        word = str(step).split(None, 1)[0] if str(step).strip() else ""
        if word:
            return _safe_cut(word, 20)
    return None


def _hb_age(hb, now):
    """Seconds since the worker last wrote its heartbeat, or None when absent/unparseable."""
    try:
        return max(0, now - calendar.timegm(time.strptime(str(hb["updated"]), "%Y-%m-%dT%H:%M:%SZ")))
    except (TypeError, KeyError, ValueError, OverflowError):
        return None


def stage_line(stages, hb, now, stalled=False, active_ts=None, claimed_ts=None):
    """Board Stage field text. active_ts: when the poller last saw the heartbeat signature change;
    it drives the 'last tool, how long ago' part (minute granularity, so the text only changes once a minute)."""
    s = _running(stages)
    if not s:
        return "idle"
    rest = " r%s · %s · %s/%s" % (_safe_cut(s.get("round") or 1, 6), _dur(now - _started(s, now)),
                                         _k(_tokens(s, hb)), _k(s.get("budget")))
    tool = _last_tool(hb)
    if tool:
        ago = "<1m" if not isinstance(active_ts, (int, float)) or now - active_ts < 60 else _dur(now - active_ts)
        rest += " · %s %s ago" % (tool, ago) if ago != "<1m" else " · %s now" % tool
    if isinstance(claimed_ts, (int, float)) and not isinstance(claimed_ts, bool):
        rest += " · up " + _dur(now - claimed_ts)
    age = _hb_age(hb, now) if isinstance(hb, dict) else None
    if age is not None:
        rest += " · hb " + ("%ds" % age if age < 120 else _dur(age))
    if stalled:
        rest += " · STALLED"
    return _safe_cut(s.get("stage") or "?", max(1, LINE - len(rest))) + rest


def _stage_row(s, now):
    res = s.get("verdict") or s.get("outcome") or "-"
    st, en = s.get("started_ts"), s.get("ended_ts")
    if not isinstance(en, (int, float)) and s.get("outcome") == "running":
        en = now
    dur = _dur(en - st) if isinstance(st, (int, float)) and isinstance(en, (int, float)) else "-"
    row = "%s r%s · %s · %s · %s/%s · %s" % (
        _safe_cut(s.get("stage") or "?", 20), _safe_cut(s.get("round") or 1, 6),
        _safe_cut(s.get("model") or "-", 20), _safe_cut(res, 20),
        _k(_tokens(s)), _k(s.get("budget")), dur)
    sid = _safe_cut(str(s.get("session_id") or "")[:8], 8)
    return "- " + row + (" · " + sid if sid else "")


def render_progress(card, stages, hb, now, stalled=False, claimed_ts=None):
    card = card if isinstance(card, dict) else {}
    out = [MARKER, "**gm-agent** #%s %s (%s)" % (_safe_cut(card.get("number"), 10), _safe_cut(card.get("title") or "", 120),
                                                 _safe_cut(card.get("level") or "?", 12)), ""]
    for s in _stages(stages):
        out.append(_stage_row(s, now))
    if _running(stages):
        out += ["", "**Running:** " + stage_line(stages, hb, now, stalled, claimed_ts=claimed_ts)]
        if isinstance(hb, dict):
            if hb.get("last_event"):
                out.append("last event: " + _safe_cut(hb["last_event"], 100))
            if stalled:
                out.append("⚠ stalled")
            steps = hb.get("steps") if isinstance(hb.get("steps"), list) else []
            for step in steps[-5:]:
                out.append("- `%s`" % _safe_cut(step, 100))
        else:
            out.append("no heartbeat yet")
    return "\n".join(out)


def _events(path):
    try:
        f = open(path, encoding="utf-8", errors="replace")
    except (OSError, TypeError, ValueError):
        return
    with f:
        for line in f:
            try:
                ev = json.loads(line)
            except ValueError:
                continue
            if isinstance(ev, dict):
                yield ev


def session_id_from_stream(path):
    for ev in _events(path):
        if ev.get("type") == "system" and ev.get("subtype") == "init":
            return ev.get("session_id")
    return None


def summarize_stream(path, max_steps=30):
    head, tail = "<details><summary>stage transcript</summary>\n\n", "\n\n</details>"
    turns, counts, calls, files = 0, {}, [], []
    sid, result, is_err, tokens, seen = None, None, None, 0, False
    for ev in _events(path):
        seen = True
        t = ev.get("type")
        if t == "system" and ev.get("subtype") == "init" and sid is None:
            sid = ev.get("session_id")
        elif t == "assistant" and isinstance(ev.get("message"), dict):
            turns += 1
            msg = ev["message"]
            u = msg.get("usage") if isinstance(msg.get("usage"), dict) else {}
            for k in ("input_tokens", "cache_creation_input_tokens", "output_tokens"):
                try:
                    tokens += int(u.get(k) or 0)
                except (TypeError, ValueError):
                    pass
            content = msg.get("content") if isinstance(msg.get("content"), list) else []
            for c in content:
                if isinstance(c, dict) and c.get("type") == "tool_use":
                    name = str(c.get("name"))[:40]
                    inp = c.get("input")
                    counts[name] = counts.get(name, 0) + 1
                    calls.append("%s %s" % (name, json.dumps(inp, default=str)[:LINE]))
                    if name in ("Edit", "Write") and isinstance(inp, dict) and inp.get("file_path"):
                        fp = str(inp["file_path"])
                        if fp not in files:
                            files.append(fp)
        elif t == "result":
            is_err = ev.get("is_error")
            for line in reversed(str(ev.get("result") or "").splitlines()):
                if line.strip().startswith("RESULT"):
                    result = line.strip()
                    break
    if not seen:
        return head + "no transcript" + tail
    L = ["session: %s" % _safe_cut(sid or "?", 60), "turns: %d, tokens: %d" % (turns, tokens),
         "tools: " + (", ".join("%s %d" % (_safe_cut(k, 40), v) for k, v in sorted(counts.items())[:20]) or "none"),
         "result: %s" % _safe_cut(result or "none", 200), "is_error: %s" % _safe_cut(is_err, 10)]
    if files:
        L.append("files:")
        L += ["- `%s`" % _safe_cut(f, 200) for f in files[:30]]
    if calls:
        L.append("last calls:")
        L += ["- `%s`" % _safe_cut(c, 120) for c in calls[-max_steps:]]
    room = MAX_SUMMARY - len(head) - len(tail) - len("(truncated)") - 1
    kept, used = [], 0
    for line in L:
        if used + len(line) + 1 > room:
            kept.append("(truncated)")
            break
        kept.append(line)
        used += len(line) + 1
    return head + "\n".join(kept) + tail
