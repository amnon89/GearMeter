"""GitHub Projects v2 client for the launcher poller (launcher-v2.md s1, s3).

Stdlib only. Transport is injected so tests never touch the network:
  transport(query: str, variables: dict) -> dict   # the GraphQL `data` member
  rest(path: str, body: dict) -> dict              # POST to the REST API (used
                                                   # only by comment())
gh_transport() / gh_rest() are the real implementations (shell out to `gh`).

read() returns one dict per issue-backed board item, in the shape
policy.lint() reads. ready_since is the updatedAt of the Status field value
(i.e. when Status last changed); if the API doesn't give one it falls back to
the item's updatedAt.
"""
import json
import os
import re
import subprocess
import sys
from urllib.parse import quote

from age import parse_iso

HERE = os.path.dirname(os.path.abspath(__file__))

DEFAULT_FIELDS = {
    "status": "Status", "goal": "Goal", "scope": "Scope", "acceptance": "Acceptance",
    "tier": "Tier", "level": "Level", "model": "Model", "effort": "Effort",
    "type": "Card type", "est_tokens": "Est. tokens", "priority": "Priority",
    "depends_on": "Depends on", "session": "Session",
    "why": "Why", "in_column": "In column",
}
WHY_MAX = 120
LOWER_KEYS = ("tier", "level", "model", "effort", "type")


def load_config(path=None):
    with open(path or os.path.join(HERE, "board.json"), encoding="utf-8") as f:
        cfg = json.load(f)
    fields = dict(DEFAULT_FIELDS)
    fields.update(cfg.get("fields") or {})
    cfg["fields"] = fields
    return cfg


def _run_gh(argv, payload, what):
    try:
        r = subprocess.run(argv, input=json.dumps(payload), capture_output=True,
                           encoding="utf-8", timeout=60)
    except subprocess.TimeoutExpired:
        raise RuntimeError("%s timed out after 60s" % what)
    if r.returncode != 0:
        tail = (r.stderr or r.stdout or "").strip()[-500:]
        raise RuntimeError("%s failed (exit %s): %s" % (what, r.returncode, tail))
    try:
        return json.loads(r.stdout) if (r.stdout or "").strip() else {}
    except json.JSONDecodeError:
        tail = (r.stderr or "").strip()[-500:]
        raise RuntimeError("%s returned invalid JSON: %s" % (what, tail or (r.stdout or "")[-200:]))


def gh_transport():
    """Real GraphQL transport: `gh api graphql` with the request on stdin."""
    def transport(query, variables):
        out = _run_gh(["gh", "api", "graphql", "--input", "-"],
                      {"query": query, "variables": variables}, "gh api graphql")
        if out.get("errors"):
            raise RuntimeError("GraphQL errors: %s" % json.dumps(out["errors"]))
        return out["data"]
    return transport


def gh_rest():
    """Real REST transport: POST via `gh api`, JSON body on stdin."""
    def rest(path, body):
        return _run_gh(["gh", "api", "-X", "POST", path, "--input", "-"], body, "gh api " + path)
    return rest


def _json_seq(text):
    """gh --paginate prints one JSON array per page back to back; flatten them."""
    dec, i, items, text = json.JSONDecoder(), 0, [], text or ""
    while True:
        while i < len(text) and text[i].isspace():
            i += 1
        if i >= len(text):
            return items
        val, i = dec.raw_decode(text, i)
        items.extend(val if isinstance(val, list) else [val])


def gh_api():
    """Real REST transport for GET (paginated) and DELETE: api(method, path) -> parsed JSON."""
    def api(method, path):
        argv = ["gh", "api", "-X", method, path] + (["--paginate"] if method == "GET" else [])
        try:
            r = subprocess.run(argv, capture_output=True, encoding="utf-8", timeout=60)
        except subprocess.TimeoutExpired:
            raise RuntimeError("gh api %s timed out after 60s" % path)
        if r.returncode != 0:
            raise RuntimeError("gh api %s failed (exit %s): %s"
                               % (path, r.returncode, (r.stderr or r.stdout or "").strip()[-500:]))
        try:
            return _json_seq(r.stdout)
        except ValueError:
            raise RuntimeError("gh api %s returned invalid JSON: %s" % (path, (r.stdout or "")[-200:]))
    return api


_PROJECT_BODY = """
id
fields(first: 50) { nodes {
  __typename
  ... on ProjectV2Field { id name dataType }
  ... on ProjectV2SingleSelectField { id name dataType options { id name } }
} }
items(first: 100, after: $cursor) {
  pageInfo { hasNextPage endCursor }
  nodes {
    id isArchived updatedAt
    content { __typename ... on Issue { number title body state author { login } labels(first: 50) { nodes { name } } } }
    fieldValues(first: 40) { nodes {
      __typename
      ... on ProjectV2ItemFieldTextValue { text updatedAt field { ... on ProjectV2FieldCommon { name } } }
      ... on ProjectV2ItemFieldNumberValue { number updatedAt field { ... on ProjectV2FieldCommon { name } } }
      ... on ProjectV2ItemFieldSingleSelectValue { name updatedAt field { ... on ProjectV2FieldCommon { name } } }
    } }
  }
}
"""


def _read_query(owner_type):
    root = "organization" if owner_type == "org" else "user"
    return ("query($owner: String!, $number: Int!, $cursor: String) {\n"
            "  %s(login: $owner) { projectV2(number: $number) { %s } }\n}\n" % (root, _PROJECT_BODY))


MUTATION = """
mutation($project: ID!, $item: ID!, $field: ID!, $value: ProjectV2FieldValue!) {
  updateProjectV2ItemFieldValue(input: {projectId: $project, itemId: $item, fieldId: $field, value: $value}) {
    projectV2Item { id }
  }
}
"""


def parse_session(value):
    """'<sessionId> <worktree path>' -> (sessionId, path) or None. Accepts forward slashes, single
    backslashes and the doubled backslashes older values were stored with; the path comes back with '/'."""
    parts = (value or "").strip().split(None, 1)
    if len(parts) != 2:
        return None
    path = parts[1].strip().replace("\\\\", "/").replace("\\", "/")
    return parts[0], path


def _split_list(text, seps=",\n"):
    """Split on separators that sit outside (...) and [...]."""
    out, cur, depth = [], [], 0
    for ch in text or "":
        if ch in "([":
            depth += 1
        elif ch in ")]" and depth:
            depth -= 1
        if depth == 0 and ch in seps:
            out.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    out.append("".join(cur))
    return [p.strip() for p in out if p.strip()]


def _scope_paths(text):
    """Scope entries with a trailing parenthetical note dropped: 'a.lua (x block)' -> 'a.lua'."""
    out = []
    for e in _split_list(text):
        m = re.match(r"^(\S+?)\s*\(.*\)$", e)
        out.append(m.group(1) if m else e)
    return out


def _deps(text):
    """'#12', '12' -> int 12. Any other non-empty token (e.g. 'org/repo#3') stays
    a raw string so lint reports it as an unclosed dependency (fails safe)."""
    out = []
    for tok in _split_list(text, ",;\n"):
        m = re.fullmatch(r"#?(\d+)", tok)
        out.append(int(m.group(1)) if m else tok)
    return out


def _priority(v):
    """Priority: int >= 0, or 'P<n>' (case-insensitive) -> n. Anything else
    -> None (sorts last)."""
    if isinstance(v, bool) or v is None:
        return None
    if isinstance(v, float) and v == int(v):
        v = int(v)
    if isinstance(v, int):
        return v if v >= 0 else None
    if isinstance(v, str):
        m = re.fullmatch(r"\s*[Pp]?(\d+)\s*", v)
        return int(m.group(1)) if m else None
    return None


def _pos_int(v):
    if isinstance(v, bool):
        return None
    if isinstance(v, float) and v == int(v):
        v = int(v)
    if isinstance(v, str):
        v = v.strip()
        if not re.fullmatch(r"\d+", v):
            return None
        v = int(v)
    return v if isinstance(v, int) and v > 0 else None


class Board:
    def __init__(self, transport, cfg, rest=None, api=None):
        if cfg.get("project_number") is None:
            raise ValueError("board.json: project_number is not set (null); set it to the Projects v2 number")
        self.transport = transport
        self.cfg = cfg
        self.rest = rest
        self.api = api  # api(method, path) for GET/DELETE; label_events() and remove_label() need it
        self.fields = dict(DEFAULT_FIELDS)
        self.fields.update(cfg.get("fields") or {})
        self.project_id = None
        self._by_name = {}   # board field name -> {id, name, dataType, options{name.lower(): (id, name)}}

    # ---- read ----
    def read(self):
        query = _read_query(self.cfg.get("owner_type", "user"))
        cards, cursor = [], None
        while True:
            data = self.transport(query, {"owner": self.cfg["owner"],
                                          "number": self.cfg["project_number"], "cursor": cursor})
            root = data.get("organization") if self.cfg.get("owner_type") == "org" else data.get("user")
            proj = (root or {}).get("projectV2")
            if not proj:
                raise ValueError("project #%s not found for %s" % (self.cfg["project_number"], self.cfg["owner"]))
            self._cache_fields(proj)
            items = proj["items"]
            for node in items["nodes"]:
                c = self._card(node)
                if c:
                    cards.append(c)
            if not items["pageInfo"]["hasNextPage"]:
                by_title = {}
                for c in cards:
                    by_title.setdefault(c["title"].strip().lower(), c["number"])
                for c in cards:
                    c["depends_on"] = [by_title.get(d.strip().lower(), d) if isinstance(d, str) else d
                                       for d in c["depends_on"]]
                return cards
            cursor = items["pageInfo"]["endCursor"]

    def _cache_fields(self, proj):
        self.project_id = proj["id"]
        self._by_name = {}
        for f in proj["fields"]["nodes"]:
            if not f or "name" not in f:
                continue
            opts = {}
            for o in f.get("options") or []:
                key = o["name"].lower()
                if key in opts:
                    raise ValueError("field %r has duplicate option names (case-insensitive): %r and %r"
                                     % (f["name"], opts[key][1], o["name"]))
                opts[key] = (o["id"], o["name"])
            self._by_name[f["name"]] = {"id": f["id"], "name": f["name"],
                                        "dataType": f.get("dataType"), "options": opts}

    def _card(self, node):
        content = node.get("content") or {}
        if content.get("__typename") != "Issue":
            return None  # draft items and PRs are not claimable cards
        vals, stamps = {}, {}
        for fv in node["fieldValues"]["nodes"]:
            if not fv or not (fv.get("field") or {}).get("name"):
                continue
            name = fv["field"]["name"]
            vals[name] = fv.get("text", fv.get("number", fv.get("name")))
            stamps[name] = fv.get("updatedAt")

        def raw(key):
            return vals.get(self.fields[key])

        card = {
            "number": content["number"], "title": content.get("title") or "",
            "body": content.get("body") or "",
            "state": (content.get("state") or "").lower(),
            "archived": bool(node.get("isArchived")),
            "author": (content.get("author") or {}).get("login"),
            "labels": [l["name"] for l in ((content.get("labels") or {}).get("nodes") or []) if l and l.get("name")],
            "status": raw("status"), "item_id": node["id"],
            "goal": raw("goal") or "", "acceptance": raw("acceptance") or "",
            "scope": _scope_paths(raw("scope")),
            "est_tokens": _pos_int(raw("est_tokens")),
            "priority": _priority(raw("priority")),
            "depends_on": _deps(raw("depends_on")),
            "session": (raw("session") or "").strip() if isinstance(raw("session"), str) else "",
            "session_ref": parse_session(raw("session") if isinstance(raw("session"), str) else ""),
            "ready_since": stamps.get(self.fields["status"]) or node.get("updatedAt"),
            "status_ts": parse_iso(stamps.get(self.fields["status"])),
        }
        for k in LOWER_KEYS:
            v = raw(k)
            card[k] = v.lower() if isinstance(v, str) else v
        why = raw("why")
        card["why"] = why if isinstance(why, str) else ""
        self.__dict__.setdefault("_why_seen", {})[node["id"]] = card["why"]
        return card

    # ---- writes ----
    def _field(self, field):
        """field is a card key ('est_tokens') or a board field name ('Est tokens')."""
        name = self.fields.get(field, field)
        if name not in self._by_name:
            raise ValueError("unknown field %r; valid: %s" % (field, ", ".join(sorted(self._by_name)) or "(call read() first)"))
        return self._by_name[name]

    def _mutate(self, item_id, f, value):
        if self.project_id is None:
            raise ValueError("call read() before writing: field ids are not cached yet")
        self.transport(MUTATION, {"project": self.project_id, "item": item_id,
                                  "field": f["id"], "value": value})

    def set_status(self, item_id, column_name, why=None):
        self.set_field(item_id, "status", column_name)
        if why is not None:
            self.set_why(item_id, why)

    def set_why(self, item_id, text):
        """One-line reason for the card's column. Skipped (no API call) when unchanged."""
        text = " ".join(str(text).split())
        if len(text) > WHY_MAX:
            text = text[:WHY_MAX - 1] + "…"
        seen = self.__dict__.setdefault("_why_seen", {})
        if seen.get(item_id) == text:
            return
        try:  # Why is cosmetic: a failed write must never break a status decision or the tick
            self.set_field(item_id, "why", text)
        except Exception:
            return  # not recorded as seen, so the next call retries
        seen[item_id] = text

    def set_field(self, item_id, field, value):
        f = self._field(field)
        if f["options"] or f["dataType"] == "SINGLE_SELECT":
            hit = f["options"].get(str(value).lower())
            if not hit:
                raise ValueError("unknown option %r for field %r; valid: %s"
                                 % (value, f["name"], ", ".join(n for _, n in f["options"].values())))
            payload = {"singleSelectOptionId": hit[0]}
        elif f["dataType"] == "NUMBER":
            try:
                payload = {"number": float(value)}
            except (TypeError, ValueError):
                raise ValueError("field %r needs a number, got %r" % (f["name"], value))
        else:
            payload = {"text": str(value)}
        self._mutate(item_id, f, payload)

    def comment(self, issue_number, body):
        """Comments go through the REST callable (issues/<n>/comments); GraphQL
        would need the issue's node id, an extra read."""
        if self.rest is None:
            raise ValueError("Board has no rest callable; pass rest=gh_rest()")
        self.rest("repos/%s/issues/%d/comments" % (self.cfg["repo"], issue_number), {"body": body})

    def _api(self):
        if self.api is None:
            raise ValueError("Board has no api callable; pass api=gh_api()")
        return self.api

    def label_events(self, issue_number):
        """labeled/unlabeled events from the issue events API, oldest first: each has event, label{name},
        actor{login}, created_at (who added a label is only known here, not on the card query)."""
        evs = self._api()("GET", "repos/%s/issues/%d/events" % (self.cfg["repo"], issue_number)) or []
        return [e for e in evs if isinstance(e, dict) and e.get("event") in ("labeled", "unlabeled")]

    def add_label(self, issue_number, name):
        self._api()("POST", "repos/%s/issues/%d/labels" % (self.cfg["repo"], issue_number), {"labels": [name]})

    def remove_label(self, issue_number, name):
        self._api()("DELETE", "repos/%s/issues/%d/labels/%s" % (self.cfg["repo"], issue_number, quote(name, safe="")))


def check_cards(board, closed_issues, owner, open_agent_prs, wont="Won't do"):
    """Read-only lint of every card not Done/Won't do. Returns ['#n title: error', ...]."""
    import policy
    pol = policy.load_policy()
    cards = board.read()
    nums = {c["number"] for c in cards}
    closed = set(closed_issues) | {c["number"] for c in cards if c.get("status") == "Done"}
    problems = []
    for c in cards:
        if c.get("status") in ("Done", wont):
            continue
        c = dict(c)
        c.setdefault("poison", False)
        ctx = {"owner": owner, "closed_issues": closed, "inflight": [],
               "open_agent_prs": set(open_agent_prs) - {c["number"]}}
        for e in policy.lint(c, ctx, pol):
            m = re.match(r"dependency #(\d+) is not closed", e)
            if m and int(m.group(1)) in nums:
                continue  # waiting on a known open card is legitimate
            problems.append("#%s %s: %s" % (c["number"], c["title"], e))
    return problems


def _gh_json(argv, default):
    try:
        r = subprocess.run(["gh"] + argv, capture_output=True, encoding="utf-8", timeout=60)
        return json.loads(r.stdout) if r.returncode == 0 and r.stdout.strip() else default
    except (OSError, subprocess.TimeoutExpired, ValueError):
        return default


def check_cards_main(argv=None, transport=None, gh_json=None, cfg=None):
    import argparse
    ap = argparse.ArgumentParser(prog="board.py")
    ap.add_subparsers(dest="cmd", required=True).add_parser(
        "check-cards", help="lint every open card the way the poller will (read-only)")
    ap.parse_args(argv)
    cfg = cfg or load_config()
    gh_json = gh_json or _gh_json
    closed = {i["number"] for i in gh_json(["issue", "list", "--repo", cfg["repo"], "--state", "closed",
                                            "--json", "number,stateReason", "--limit", "500"], [])
              if i.get("stateReason") != "NOT_PLANNED"}
    prs = set()
    for pr in gh_json(["pr", "list", "--repo", cfg["repo"], "--state", "open", "--json",
                       "headRefName", "--limit", "200"], []):
        m = re.match(r"agent/(\d+)-", pr.get("headRefName") or "")
        if m:
            prs.add(int(m.group(1)))
    board = Board(transport or gh_transport(), cfg)
    problems = check_cards(board, closed, cfg["owner"], prs, cfg.get("wont_do_status", "Won't do"))
    print("\n".join(problems) if problems else "all cards ok")
    return 1 if problems else 0


# ---- session-sync: a card session's state -> its card, no model tokens ----
SYNC_STATUSES = ("Needs you", "Review", "In progress")
_COUNT_RE = re.compile(r"\d+/\d+ regression tests passed\.")
REPO_ROOT = os.path.dirname(os.path.dirname(HERE))


def gh_api():
    """Real REST transport for any verb: api(method, path, body|None) -> parsed JSON."""
    def api(method, path, body=None):
        argv = ["gh", "api", "-X", method, path] + (["--input", "-"] if body is not None else [])
        return _run_gh(argv, body, "gh api " + path)
    return api


def last_count_line(transcript_path):
    """Last 'X/Y regression tests passed.' in the transcript file, or None."""
    try:
        with open(transcript_path, encoding="utf-8", errors="replace") as f:
            hits = _COUNT_RE.findall(f.read())
    except (OSError, TypeError, ValueError):
        return None
    return hits[-1] if hits else None


def _read_state(root):
    try:
        with open(os.path.join(root, ".claude", "card-state.json"), encoding="utf-8") as f:
            st = json.load(f)
    except (OSError, ValueError):
        st = {}
    st = st if isinstance(st, dict) else {}
    return str(st.get("stage") or "unknown"), str(st.get("round") or "unknown")


def _cache_path(root, cfg=None):
    """Where the poller writes card-sessions.txt: its configured path, else the main checkout's
    .claude (a worktree shares the main checkout's git common dir), else this root's."""
    if cfg and cfg.get("card_sessions_path"):
        return cfg["card_sessions_path"]
    base = root
    try:
        r = subprocess.run(["git", "-C", root, "rev-parse", "--path-format=absolute", "--git-common-dir"],
                           capture_output=True, encoding="utf-8", timeout=5)
        common = (r.stdout or "").strip()
        if r.returncode == 0 and common:
            base = os.path.dirname(common)
    except (OSError, subprocess.SubprocessError):
        pass
    return os.path.join(base, ".claude", "card-sessions.txt")


def _cache_says_not_card(session_id, path):
    """True only when the local cache exists and lacks the id (no network call needed)."""
    try:
        with open(path, encoding="utf-8") as f:
            ids = [ln.split(None, 1)[0] for ln in f if ln.strip()]
    except OSError:
        return False
    return session_id not in ids


def session_sync(session_id, event, arg=None, transcript_path=None, transport=None, api=None,
                 cfg=None, root=None, err=None, now=None, cache_path=None, cwd=None):
    """Returns nothing; raises ValueError only for a bad event/status (before any I/O)."""
    import time
    if event == "status":
        if arg not in SYNC_STATUSES:
            raise ValueError("status must be one of: %s" % ", ".join(SYNC_STATUSES))
    elif event not in ("start", "stop"):
        raise ValueError("event must be start, stop or status")
    session_id = (session_id or "").strip()
    root = root or REPO_ROOT
    if not session_id:
        return
    try:
        cfg = cfg or load_config()
    except (OSError, ValueError):
        cfg = {}
    if _cache_says_not_card(session_id, cache_path or _cache_path(root, cfg)):
        return
    if not cfg:
        cfg = load_config()
    api = api or gh_api()
    board = Board(transport or gh_transport(), cfg, rest=gh_rest())
    cards = [c for c in board.read() if c["session"].split(None, 1)[:1] == [session_id]]
    if not cards:
        return
    if len(cards) > 1:
        (err or sys.stderr).write("session-sync: %d cards match session %s; writing nothing\n" % (len(cards), session_id))
        return
    card = cards[0]
    if event in ("start", "status"):
        board.set_status(card["item_id"], "In progress" if event == "start" else arg)
        return
    import progress
    ref = card.get("session_ref")
    wt = ref[1] if ref and len(ref) > 1 and ref[1] and os.path.isdir(ref[1]) else None
    hook_cwd = cwd if cwd and os.path.isdir(cwd) else None
    stage, rnd = _read_state(wt or hook_cwd or root)
    body = progress.render_progress(card, [{"stage": stage, "round": rnd, "outcome": "running"}], None,
                                    now if now is not None else time.time())
    count = last_count_line(transcript_path)
    body += "\n\n" + (count or "no regression count yet")
    path = "repos/%s/issues/%d/comments" % (cfg["repo"], card["number"])
    cid = progress.find_progress_comment(api("GET", path + "?per_page=100"))
    if cid:
        api("PATCH", "repos/%s/issues/comments/%s" % (cfg["repo"], cid), {"body": body})
    else:
        api("POST", path, {"body": body})


def session_main(argv):
    """board.py session-sync <sessionId|-> start|stop | status "<value>". Hook-safe: exits 0 on anything
    except a rejected status value (exit 2, so a session setting it by hand sees the error)."""
    if len(argv) < 3 or argv[1] != "session-sync":
        sys.stderr.write("usage: board.py session-sync <sessionId|-> start|stop|status [value]\n")
        return 2
    sid, event = argv[2], argv[3] if len(argv) > 3 else ""
    arg = argv[4] if len(argv) > 4 else None
    if event == "status" and arg not in SYNC_STATUSES:
        sys.stderr.write("status must be one of: %s\n" % ", ".join(SYNC_STATUSES))
        return 2
    if event not in ("start", "stop", "status"):
        sys.stderr.write("event must be start, stop or status\n")
        return 2
    tpath = hcwd = None
    try:
        if (sid == "-" or event == "stop") and not sys.stdin.isatty():  # never block on a terminal
            data = json.loads(sys.stdin.read() or "{}")
            if sid == "-":
                sid = str(data.get("session_id") or "")
            tpath = data.get("transcript_path")
            hcwd = data.get("cwd")
        session_sync(sid, event, arg, tpath, cwd=hcwd)
    except Exception as e:  # a hook must never fail a session
        sys.stderr.write("session-sync: %s\n" % str(e)[:200])
    return 0


def main(argv=None, **kw):
    """Dispatch: `session-sync ...` (hook, argv may start with 'board.py') or `check-cards`."""
    argv = list(argv or [])
    if argv[:1] == ["board.py"]:
        argv = argv[1:]
    if argv[:1] == ["session-sync"]:
        return session_main(["board.py"] + argv)
    return check_cards_main(argv, **kw)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
