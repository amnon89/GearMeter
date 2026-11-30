"""Pure launcher policy (docs/phase-c5/launcher-v2.md). Stdlib only; the only
I/O is load_policy(). Every rule is deterministic: callers pass `now` in."""
import json
import os
import posixpath
import re

HERE = os.path.dirname(os.path.abspath(__file__))
NEXT_MODEL = {"haiku": "sonnet", "sonnet": "opus"}


def load_policy(path=None):
    with open(path or os.path.join(HERE, "policy.json"), encoding="utf-8") as f:
        return json.load(f)


LUA = "GearMeter.lua"
_RANGE_RE = re.compile(r"^tests/run(\d+)-(\d+)$")
_RUN_RE = re.compile(r"^tests/run(\d+)\.lua$")
# Gate, merge and policy code: a card touching any of these must be tier hard.
# poller_lifecycle.py holds the poller's merge code (_merge_done/_auto_merge).
HARD_SCOPE = ("tools/ci/gates.py", "tools/ci/cli.py", "tools/agent/policy.py", "tools/agent/poller_lifecycle.py")


def _scope_unit(entry, units):
    """Classify one Scope entry. Returns (lock, error): lock is a tuple, error a
    fix-it string; exactly one is None."""
    if not isinstance(entry, str) or not entry.strip():
        return None, "scope entry must be a non-empty string: fix the Scope field"
    if re.search(r"[*?\[\]{}]", entry):
        return None, "scope entry '%s' is a glob: list exact files or declared lock units" % entry
    if entry.startswith(("/", "\\")) or re.match(r"^[A-Za-z]:", entry) or "\\" in entry:
        return None, "scope entry '%s' is an absolute path: use a repo-relative path" % entry
    if ".." in entry.split("/"):
        return None, "scope entry '%s' contains '..': use a repo-relative path" % entry
    if entry == LUA:
        return ("lua", None), None
    if entry.startswith(LUA + ":"):
        unit = entry[len(LUA) + 1:]
        if unit not in units:
            return None, "unknown lock unit '%s' in '%s': use one of %s" % (unit, entry, ", ".join(units))
        return ("lua", unit), None
    m = _RANGE_RE.match(entry)
    if m:
        lo, hi = int(m.group(1)), int(m.group(2))
        if lo > hi:
            return None, "test range '%s' is reversed: write tests/run<low>-<high>" % entry
        return ("range", lo, hi), None
    m = _RUN_RE.match(entry)
    if m:
        n = int(m.group(1))
        return ("range", n, n), None
    if entry.endswith("/"):
        return ("dir", entry), None
    return ("file", entry), None


def _lock_path(x):
    """A representative repo path for a non-dir lock, for prefix checks against a dir lock."""
    if x[0] == "lua":
        return LUA
    if x[0] == "range":
        return "tests/run%d" % x[1]
    return x[1]


def _locks_overlap(x, y):
    # A Scope entry ending in '/' locks everything under it as a prefix.
    if x[0] == "dir" or y[0] == "dir":
        if x[0] == "dir" and y[0] == "dir":
            return x[1].startswith(y[1]) or y[1].startswith(x[1])
        d, o = (x, y) if x[0] == "dir" else (y, x)
        return _lock_path(o).startswith(d[1])
    if x[0] != y[0]:
        return False
    if x[0] == "lua":
        return x[1] is None or y[1] is None or x[1] == y[1]
    if x[0] == "range":
        return x[1] <= y[2] and y[1] <= x[2]
    return x[1] == y[1]


def _scopes_overlap(a, b, units):
    """Unit-aware overlap. Entries that don't parse fall back to exact match."""
    def locks(entries):
        out = []
        for e in entries:
            lock, _ = _scope_unit(e, units)
            out.append(lock if lock else ("file", e))
        return out
    return any(_locks_overlap(x, y) for x in locks(a) for y in locks(b))


def lint(card, ctx, policy):
    errs = []
    g = card.get
    if g("state") != "open":
        errs.append("issue is not open: reopen it or pick another card")
    if g("archived"):
        errs.append("item is archived: unarchive it or pick another card")
    if g("author") != ctx.get("owner"):
        if g("_bot") and g("author") == g("_bot"):  # set by the poller only, never from the board
            if not g("_owner_ok"):
                errs.append("bot-authored card needs label owner-ok applied by the owner: ask the owner to label it")
        else:
            errs.append("author is not the owner: only owner-authored issues are claimable")
    if g("poison"):
        errs.append("card is poisoned: clear the poison flag after human review")
    if g("number") in ctx.get("open_agent_prs", set()):
        errs.append("an open agent PR exists for this card: merge or close it first")
    errs += _field_errors(card, policy)
    closed = ctx.get("closed_issues", set())
    for d in g("depends_on") or []:
        if d not in closed:
            errs.append("dependency #%s is not closed: wait for it or remove it" % d)
    scope = g("scope") or []
    units = policy["lock_units"]
    errs += _scope_errors(scope, units)
    for other in ctx.get("inflight", []):
        if other.get("number") == g("number"):
            continue
        if _scopes_overlap(scope, other.get("scope") or [], units):
            errs.append("scope overlaps in-flight card #%s: wait for it to finish" % other.get("number"))
    return errs


def lint_fields(card, policy):
    """The planning-field subset of lint(): missing fields, acceptance format, matrix rules, ceilings and
    Scope entry syntax. A planner can fix every one of these; everything else lint() reports is a real blocker."""
    return _field_errors(card, policy) + _scope_errors(card.get("scope") or [], policy["lock_units"])


def split_lint(errs, card, policy):
    """(planning, hard) partition of lint() errors; scope-overlap deferrals belong to neither."""
    fe = set(lint_fields(card, policy))
    planning = [e for e in errs if e in fe]
    hard = [e for e in errs if e not in fe and not e.startswith("scope overlaps in-flight")]
    return planning, hard


def _scope_errors(scope, units):
    errs = []
    for e in scope:
        _, err = _scope_unit(e, units)
        if err:
            errs.append(err)
    return errs


def _field_errors(card, policy):
    errs = []
    g = card.get
    for fld in ("goal", "scope", "acceptance", "tier", "level", "model", "effort"):
        if not g(fld):
            errs.append("missing field '%s': fill it in on the card" % fld)
    est = g("est_tokens")
    if not isinstance(est, int) or isinstance(est, bool) or est <= 0:
        errs.append("est_tokens must be a positive int: set an estimate")
        est = None
    acc = g("acceptance")
    if acc and not re.match(policy["acceptance_regex"], acc):
        errs.append("acceptance must be a single `python tests/...` command with no shell syntax")
    if acc and re.search(r"(?i)C:[/\\]+Users[/\\]+Amnon[/\\]", acc):
        # The worker runs as gearmeter-agent, which can't read Amnon's profile: verify would never start.
        errs.append("acceptance must not use a path under C:/Users/Amnon: use `python tests/...`")
    tier, level, model = g("tier"), g("level"), g("model")
    if (tier == "hard" or level == "hard") and model != "opus":
        errs.append("tier/level hard requires model opus: set model to opus")
    # Stricter reading: haiku needs BOTH easy tier and a chore/docs type.
    if model == "haiku" and not (tier == "easy" and g("type") in ("chore", "docs")):
        errs.append("haiku only for tier easy and type chore or docs: use sonnet or change the card")
    if g("effort") == "high" and g("type") not in ("debug", "profile", "bug"):
        errs.append("effort high only for type debug, profile or bug: lower the effort")
    # Normalise first so "./tools/ci/gates.py" or "tools/ci//gates.py" can't dodge the rule.
    hard_hit = [e for e in (g("scope") or [])
                if isinstance(e, str) and e.strip() and posixpath.normpath(e.strip()) in HARD_SCOPE]
    if hard_hit and tier != "hard":
        errs.append("scope touches %s (gate/merge/policy): set tier hard" % ", ".join(hard_hit))
    ceil = policy["ceilings"].get(tier)
    if est is not None and ceil is not None and est > ceil:
        errs.append("est_tokens %d exceeds %s ceiling %d: split the card" % (est, tier, ceil))
    return errs


def order(cards, hint=None):
    def key(c):
        p = c.get("priority")
        return (0 if hint is not None and c.get("number") == hint else 1,
                1 if p is None else 0, p if p is not None else 0,
                c.get("ready_since") or "")
    return sorted(cards, key=key)


def set_tokens(usage, model, policy):
    u = usage or {}
    n = (u.get("input_tokens", 0) or 0) + (u.get("cache_creation_input_tokens", 0) or 0) \
        + (u.get("output_tokens", 0) or 0)
    return float(n * policy["weights"][model])


def attempt_budget(card, policy):
    return min(2 * card["est_tokens"], policy["ceilings"][card["tier"]])


def caps_ok(card, spent_today, spent_week, inflight, policy):
    warn = spent_week >= policy["week_warn_frac"] * policy["week_cap"]
    if len(inflight) >= policy["max_parallel"]:
        return False, "max_parallel reached", warn
    res = policy["reserve_mult"] * (card["est_tokens"] + sum(c["est_tokens"] for c in inflight))
    if spent_today + res > policy["day_cap"]:
        return False, "day cap would be exceeded", warn
    if spent_week + res > policy["week_cap"]:
        return False, "week cap would be exceeded", warn
    return True, "", warn


_AUTH_RE = re.compile(r"(invalid|expired).*(oauth|auth)|(oauth|auth).*(invalid|expired)", re.I | re.S)
_QUOTA_RE = re.compile(r"rate.?limit|usage.?limit|quota", re.I)


# A verify that never produced a verdict: the worker could not start it, or killed it (timeout/crash/stop).
VERIFY_INFRA = "verify did not run"
_VERIFY_INFRA_RE = re.compile(r"spawn failed|WinError|^verify (timeout|crash|stopped) after", re.M)
_RESULT_TOKEN_RE = re.compile(r"RESULT:\s*(DONE|BLOCKED)")


def tail_lines(text, n=3):
    """Last n non-blank lines of a test tail, joined by newlines."""
    return "\n".join([l.rstrip() for l in str(text or "").splitlines() if l.strip()][-n:])


def classify(cli, result_line, verify_ok, verify_exit=None, test_tail=""):
    if cli is None:
        return "fail", "no cli output"
    status = cli.get("api_error_status")
    text = str(cli.get("result") or "")
    # Text patterns apply only to error runs; a successful answer may mention these words.
    err = bool(cli.get("is_error"))
    if status in (401, 403) or (err and _AUTH_RE.search(text)):
        return "auth", text or str(status)
    if status == 429 or (err and _QUOTA_RE.search(text)):
        return "quota", text or str(status)
    if isinstance(status, int) and (status == 529 or 500 <= status <= 599):
        return "transient", str(status)
    if cli.get("subtype") in ("error_max_turns", "error_max_budget_usd") or cli.get("is_error"):
        return "fail", str(cli.get("subtype") or "is_error")
    rl = (result_line or "").strip()
    # The last RESULT token wins: prose before it ("RESULT: Ran 19 tests, OK ... RESULT: DONE.") can't flip it.
    toks = list(_RESULT_TOKEN_RE.finditer(rl))
    tok = toks[-1] if toks else None
    if tok and tok.group(1) == "BLOCKED":
        return "blocked", rl[tok.end():].strip()
    if tok and tok.group(1) == "DONE":
        if verify_ok:
            return "ok", ""
        last = tail_lines(test_tail, 1)
        if verify_exit == -1 or _VERIFY_INFRA_RE.search(str(test_tail or "")):
            return "transient", "%s (exit %s): %s" % (VERIFY_INFRA, verify_exit, last)
        if verify_exit is not None or last:
            return "fail", "verify failed (exit %s): %s" % (verify_exit, last)
    return "fail", rl or "no result line"


def next_attempt(card, cls, policy):
    model, effort = card["model"], card["effort"]
    att, esc = card.get("attempts", 0), bool(card.get("escalated"))

    def out(action, **kw):
        d = {"action": action, "model": model, "effort": effort, "attempts": att, "escalated": esc}
        d.update(kw)
        return d

    if cls == "quota":
        return out("requeue", pause_min=policy["quota_pause_min"])
    if cls == "transient":
        return out("requeue", pause_min=policy["transient_pause_min"])
    if cls == "auth":
        return out("pause_all")
    if cls == "blocked":
        return out("block")
    if cls == "ok":
        return out("advance")
    att += 1
    if att < 2:
        return out("retry")
    if not esc and model != "opus":
        return {"action": "escalate", "model": NEXT_MODEL[model],
                "effort": "high" if card.get("type") == "debug" else effort,
                "attempts": 0, "escalated": True}
    return out("poison")


def tdd_check(red_exit, green_exit, qa_files, builder_files):
    if red_exit == 0:
        return False, "red run passed: qa tests must fail before implementation"
    if green_exit != 0:
        return False, "green run failed: implementation does not pass the tests"
    both = set(qa_files) & set(builder_files)
    if both:
        return False, "builder touched qa files: " + ", ".join(sorted(both))
    return True, ""
