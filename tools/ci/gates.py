"""Pure decision logic for the CI weight-drift, notify and rollback workflows.
No network, no gh: every function takes data and returns a decision, so
tests/test_ci_gates.py can pin the rules. Workflows call tools/ci/cli.py,
which does the I/O around these.
"""
import datetime
import re

# --- stat-weight drift (heuristic) -----------------------------------------
# Weights live as numeric literals in GearMeter.lua and Profiles/*.lua (no schema), so the
# check is: in the diff, a line `name = <number>` removed and re-added with the
# same name and a different number. >15% relative move => Blocked.
ASSIGN = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(-?\d+(?:\.\d+)?)\b(?!\s*[*/+\-])")
WEIGHT_LIMIT = 0.15


def weight_moves(diff_text, limit=WEIGHT_LIMIT):
    """Return [(name, old, new, pct)] for assignments that moved more than limit."""
    removed, added = {}, {}
    for line in diff_text.splitlines():
        if line.startswith("---") or line.startswith("+++"):
            continue
        if line[:1] in "-+":
            body = line[1:].split("--", 1)[0]  # drop trailing Lua comment
            for name, val in ASSIGN.findall(body):
                (removed if line[0] == "-" else added).setdefault(name, []).append(float(val))
    out = []
    for name, olds in removed.items():
        news = added.get(name)
        if not news:
            continue
        for o, n in zip(olds, news):
            if o == n:
                continue
            base = abs(o) if o else 1.0
            pct = abs(n - o) / base
            if pct > limit:
                out.append((name, o, n, round(pct * 100, 1)))
    return out


# --- notifications ----------------------------------------------------------
QUIET = (0, 7)  # local hours, [start, end)


def notify_decision(kind, now, state, quiet_until=None, urgent=False, tz_offset_hours=2):
    """kind: blocked|release_failed|other. state: {'last_sent': iso|None, 'held': [str]}.
    now: aware datetime (UTC). Returns ('send'|'hold'|'drop', reason)."""
    if kind not in ("blocked", "release_failed"):
        return "drop", "not a push-worthy event"
    if urgent:
        return "send", "urgent"
    local = now + datetime.timedelta(hours=tz_offset_hours)
    if quiet_until:
        if now < datetime.datetime.fromisoformat(quiet_until.replace("Z", "+00:00")):
            return "hold", "quiet until ETA"
    elif QUIET[0] <= local.hour < QUIET[1]:
        return "hold", "quiet hours"
    last = state.get("last_sent")
    if last and now - datetime.datetime.fromisoformat(last.replace("Z", "+00:00")) < datetime.timedelta(minutes=30):
        return "hold", "batched (max 1 per 30 min)"
    return "send", "ok"


# --- rollback: revert closure -----------------------------------------------
def revert_order(bad, merged, depends):
    """bad: PR numbers to revert. merged: PR numbers in merge order (oldest first).
    depends: {pr: [prs it declares 'Depends on #N']}. Reverting a PR also reverts every merged PR that
    depends on it (transitively). Returns (order newest-first, pulled_in) ."""
    todo, changed = set(bad), True
    while changed:
        changed = False
        for pr in merged:
            if pr not in todo and any(d in todo for d in depends.get(pr, [])):
                todo.add(pr)
                changed = True
    order = [p for p in reversed(merged) if p in todo]
    return order, [p for p in order if p not in set(bad)]


def depends_on(body):
    return [int(n) for n in re.findall(r"(?im)^\s*depends on\s+#(\d+)", body or "")]
