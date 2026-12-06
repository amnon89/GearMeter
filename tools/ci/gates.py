"""Pure decision logic for the CI / board / merge / notify workflows.
No network, no gh: every function takes data and returns a decision, so
tests/test_ci_gates.py can pin the rules. Workflows call tools/ci/cli.py,
which does the I/O around these.
"""
import datetime
import fnmatch
import re

# --- protected paths: an agent never edits its own gates -------------------
PROTECTED_GLOBS = ["LICENSE", ".github/*", ".github/**", "tools/ci/*", "tools/ci/**",
                   "**/secrets*", ".env*", "**/.env*"]


def _norm(p):
    p = p.replace("\\", "/")
    while p.startswith("./"):
        p = p[2:]
    return p.lstrip("/")


def protected_hits(paths):
    hits = []
    for p in map(_norm, paths):
        if any(fnmatch.fnmatch(p, g) for g in PROTECTED_GLOBS):
            hits.append(p)
    return hits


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


# --- SavedVariables schema rule --------------------------------------------
def schema_ok(changed_paths, pr_body):
    """DEFAULTS/InitDB changes are detected by caller (flag). A migration test file must be among the changes."""
    return any(_norm(p).startswith("tests/") and "migrat" in _norm(p).lower() for p in changed_paths)


def cites_source(pr_body):
    return bool(re.search(r"(?im)^\s*(source|evidence)s?\s*:\s*\S+", pr_body or ""))


# --- merge gate -------------------------------------------------------------
PASSING = ("SUCCESS", "SKIPPED", "NEUTRAL")


def ci_green(checks):
    """statusCheckRollup entries: every check COMPLETED and SUCCESS/SKIPPED/NEUTRAL. Skipped jobs
    (review/fix on a PR that doesn't need them) must not keep a PR red; anything else must."""
    checks = checks or []
    return bool(checks) and all(c.get("status") == "COMPLETED" and c.get("conclusion") in PASSING for c in checks)


def merge_decision(pr):
    """pr: dict with ci_green, approved, cycles, labels, paths, weight_moves, schema_changed,
    has_migration, cites_source. Returns (action, reasons) action in merge|blocked|wait.
    pr["human_approved"] (the Done drag) replaces the shift:auto label and the review APPROVE;
    protected paths, weight, schema and CI rules still apply."""
    reasons = []
    human = bool(pr.get("human_approved"))
    if not human and "shift:auto" not in pr.get("labels", []):
        return "wait", ["no shift:auto label"]
    hits = protected_hits(pr.get("paths", []))
    if hits:
        return "blocked", ["protected paths: " + ", ".join(hits)]
    if pr.get("weight_moves"):
        reasons.append("weight moved >15%: " + ", ".join(f"{n} {o}->{v}" for n, o, v, _ in pr["weight_moves"]))
    if pr.get("weights_changed") and not pr.get("cites_source"):
        reasons.append("weight change without cited source")
    if pr.get("schema_changed") and not pr.get("has_migration"):
        reasons.append("SavedVariables schema change without migration test")
    if pr.get("cycles", 0) >= 5 and not pr.get("approved") and not human:
        reasons.append("5 review cycles without approval")
    if reasons:
        return "blocked", reasons
    if not pr.get("ci_green"):
        return "wait", ["CI not green"]
    if not pr.get("approved") and not human:
        return "wait", ["not approved yet"]
    return "merge", []


# --- board card status ------------------------------------------------------
def card_status(event, state=None):
    """Map a GitHub event to a board Status, or None for no move."""
    state = state or {}
    if event == "pr_opened":
        return "In review"
    if event == "pr_merged":
        return "Done"
    if event == "ci_failed":
        return "Blocked" if state.get("ci_failures", 0) >= 1 else None  # second failure
    if event == "stuck":
        return "Blocked"
    return None


def is_stuck(status, last_commit_iso, now_iso, hours=3):
    if status != "In progress" or not last_commit_iso:
        return False
    d = datetime.datetime.fromisoformat
    delta = d(now_iso.replace("Z", "+00:00")) - d(last_commit_iso.replace("Z", "+00:00"))
    return delta >= datetime.timedelta(hours=hours)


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


# --- reviewer verdicts ------------------------------------------------------
def latest_verdict(reviews):
    """reviews: [{'state','body'}] oldest first. Verdict = first line of the body (APPROVE /
    CHANGES_REQUESTED) or the formal state. GITHUB_TOKEN cannot formally approve by default, so
    the bot's verdict travels in the review body. Returns (verdict|None, cycles)."""
    verdict, cycles = None, 0
    for r in reviews:
        first = (r.get("body") or "").strip().split("\n", 1)[0].upper()
        v = None
        if first.startswith("APPROVE") or r.get("state") == "APPROVED":
            v = "APPROVE"
        elif first.startswith("CHANGES_REQUESTED") or r.get("state") == "CHANGES_REQUESTED":
            v = "CHANGES_REQUESTED"
        if v:
            verdict, cycles = v, cycles + 1
    return verdict, cycles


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
