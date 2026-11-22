#!/usr/bin/env python3
"""Token-savings KPI for the OpenCode multi-agent setup (Python 3.12, stdlib only).

Reads session data from the OpenCode server (through the opencode CLI's
`api` subcommand) and estimates, per architect run, what the cheaper worker
sessions saved versus an all-Opus run, at Anthropic API list prices.

The numbers are an ESTIMATE; see the footer printed with every table.
"""
import argparse
import datetime as dt
import fnmatch
import glob
import json
import os
import re
import shutil
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent
DEFAULT_PRICES = SCRIPT_DIR / "kpi_prices.json"
DEFAULT_AGENTS_DIR = REPO_ROOT / ".opencode" / "agents"
PAGE_LIMIT = 200
OUTCOMES = ("succeeded", "failed", "interrupted")

FOOTER = (
    "* Estimate assumes Opus would have used the same token counts as the cheaper model; "
    "real Opus runs differ, so this likely overstates savings.",
    "* Anthropic API list prices are a proxy: subscription usage is not billed per token "
    "(OpenCode reports $0 for it).",
    "* Architect overhead (its own tokens, including delegating and reviewing) is shown next "
    "to savings but not subtracted from them.",
)


class KpiError(Exception):
    pass


# --------------------------------------------------------------------------
# Field validation
# --------------------------------------------------------------------------
_KINDS = {
    "num": lambda v: isinstance(v, (int, float)) and not isinstance(v, bool),
    "str": lambda v: isinstance(v, str),
    "list": lambda v: isinstance(v, list),
    "dict": lambda v: isinstance(v, dict),
}
_MISSING = object()


def _dig(obj, path):
    cur = obj
    for part in path.split("."):
        if not isinstance(cur, dict) or part not in cur:
            return _MISSING
        cur = cur[part]
    return cur


def req(obj, path, ctx, kind="num"):
    """Return obj[path] (dotted) or raise KpiError if absent or of the wrong type."""
    val = _dig(obj, path)
    if val is _MISSING or not _KINDS[kind](val):
        raise KpiError(f"missing field '{path}' in {ctx} (experimental API shape changed?)")
    return val


def opt(obj, path, ctx, kind="num"):
    """Optional field: None if absent; KpiError if present with the wrong type."""
    val = _dig(obj, path)
    if val is _MISSING:
        return None
    if not _KINDS[kind](val):
        raise KpiError(f"invalid field '{path}' in {ctx} (experimental API shape changed?)")
    return val


# --------------------------------------------------------------------------
# API layer
# --------------------------------------------------------------------------
class Api:
    def call(self, op, params):  # pragma: no cover - interface
        raise NotImplementedError


def find_cli(explicit=None, env=None):
    env = os.environ if env is None else env
    tried = []
    if explicit:
        tried.append(f"--opencode {explicit}")
        if os.path.isfile(explicit):
            return explicit
    envp = env.get("OPENCODE_CLI")
    if envp:
        tried.append(f"env OPENCODE_CLI={envp}")
        if os.path.isfile(envp):
            return envp
    for name in ("opencode", "opencode-cli"):
        tried.append(f"PATH lookup '{name}'")
        found = shutil.which(name)
        if found:
            return found
    appdata = env.get("APPDATA")
    if appdata:
        pat = os.path.join(appdata, "ai.opencode.desktop", "cli", "*", "opencode-cli.exe")
        tried.append(f"glob {pat}")
        hits = glob.glob(pat)
        if hits:
            def vkey(p):
                d = os.path.basename(os.path.dirname(p))
                return [int(x) if x.isdigit() else 0 for x in re.split(r"[.\-]", d)]
            return sorted(hits, key=vkey)[-1]
    local = env.get("LOCALAPPDATA")
    if local:
        p = os.path.join(local, "Programs", "ai.opencode.desktop", "resources", "opencode-cli.exe")
        tried.append(p)
        if os.path.isfile(p):
            return p
    raise KpiError("opencode CLI not found; tried: " + "; ".join(tried))


class CliApi(Api):
    def __init__(self, exe):
        self.exe = exe

    def call(self, op, params):
        cmd = [self.exe, "api", op]
        for k, v in params.items():
            cmd += ["--param", f"{k}={v}"]
        try:
            res = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8")
        except OSError as e:
            raise KpiError(f"cannot run opencode CLI {self.exe}: {e}")
        if res.returncode != 0:
            text = " | ".join(t.strip() for t in (res.stderr, res.stdout) if t.strip())
            raise KpiError(f"opencode api {op} {params} failed (exit {res.returncode}): {text}")
        try:
            return json.loads(res.stdout)
        except ValueError as e:
            raise KpiError(f"opencode api {op} {params} returned invalid JSON: {e}")


def paged(api, op, first, base, ctx):
    """Collect all items of a cursor-paginated list endpoint.

    `first` are the params of the first call; later calls use `base` + cursor
    (the cursor carries the other filters). Stops on an empty page, a page of
    already-seen ids, or a null cursor.
    """
    items, seen = [], set()
    params = dict(first)
    while True:
        resp = api.call(op, params)
        data = req(resp, "data", ctx, "list")
        cur = req(resp, "cursor", ctx, "dict")
        if not data:
            break
        new = []
        for d in data:
            if not isinstance(d, dict):
                raise KpiError(f"invalid item in {ctx} (experimental API shape changed?)")
            i = req(d, "id", ctx, "str")
            if i not in seen:
                seen.add(i)
                new.append(d)
        if not new:
            break
        items.extend(new)
        nxt = cur.get("next")
        if not nxt:
            break
        params = dict(base)
        params["cursor"] = nxt
    return items


# --------------------------------------------------------------------------
# Prices
# --------------------------------------------------------------------------
PRICE_FIELDS = ("input", "output", "cache_read", "cache_write")


class Prices:
    def __init__(self, data):
        ctx = "prices file"
        self.fetched = req(data, "fetched", ctx, "str")
        prices = req(data, "prices", ctx, "dict")
        for name, p in prices.items():
            if not isinstance(p, dict):
                raise KpiError(f"invalid price entry '{name}' in {ctx}")
            req(p, "family", f"{ctx} price '{name}'", "str")
            for f in PRICE_FIELDS:
                req(p, f, f"{ctx} price '{name}'")
        models = req(data, "models", ctx, "dict")
        for key, name in models.items():
            if name not in prices:
                raise KpiError(f"{ctx}: model '{key}' maps to unknown price entry '{name}'")
        base = req(data, "baseline", ctx, "str")
        if base not in prices:
            raise KpiError(f"{ctx}: baseline '{base}' is not in prices")
        self.prices, self.models = prices, models
        self.baseline = prices[base]

    @classmethod
    def load(cls, path):
        try:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
        except (OSError, ValueError) as e:
            raise KpiError(f"cannot read prices file {path}: {e}")
        return cls(data)

    def lookup(self, key, ctx):
        name = self.models.get(key)
        if name is None:
            for pat, nm in self.models.items():
                if "*" in pat and fnmatch.fnmatchcase(key, pat):
                    name = nm
                    break
        if name is None:
            raise KpiError(f"unmapped model '{key}' in {ctx} — add it to tools/kpi_prices.json")
        return self.prices[name]


def cost(tok, p):
    return (tok["input"] * p["input"] + (tok["output"] + tok["reasoning"]) * p["output"]
            + tok["cache_read"] * p["cache_read"] + tok["cache_write"] * p["cache_write"]) / 1e6


def total_tokens(tok):
    return tok["input"] + tok["output"] + tok["reasoning"] + tok["cache_read"] + tok["cache_write"]


def read_tokens(obj, path, ctx):
    return {
        "input": req(obj, path + ".input", ctx),
        "output": req(obj, path + ".output", ctx),
        "reasoning": req(obj, path + ".reasoning", ctx),
        "cache_read": req(obj, path + ".cache.read", ctx),
        "cache_write": req(obj, path + ".cache.write", ctx),
    }


# --------------------------------------------------------------------------
# Sessions
# --------------------------------------------------------------------------
@dataclass
class Sess:
    id: str
    parent: str
    agent: str
    model_key: str
    tokens: dict
    created: int
    updated: int
    busy: object
    idle: object
    outcome: object
    title: str


def parse_session(raw):
    sid = req(raw, "id", "session", "str")
    ctx = f"session {sid}"
    provider = req(raw, "model.providerID", ctx, "str")
    mid = req(raw, "model.id", ctx, "str")
    outcome = opt(raw, "outcome", ctx, "str")
    if outcome is not None and outcome not in OUTCOMES:
        raise KpiError(f"unknown outcome '{outcome}' in {ctx} (experimental API shape changed?)")
    return Sess(
        id=sid,
        parent=opt(raw, "parentID", ctx, "str") or "",
        agent=req(raw, "agent", ctx, "str"),
        model_key=f"{provider}/{mid}",
        tokens=read_tokens(raw, "tokens", ctx),
        created=req(raw, "time.created", ctx),
        updated=req(raw, "time.updated", ctx),
        busy=opt(raw, "time.busy", ctx),
        idle=opt(raw, "time.idle", ctx),
        outcome=outcome,
        title=opt(raw, "title", ctx, "str") or "",
    )


def agent_step_cap(agents_dir, agent):
    """`steps: N` from the YAML frontmatter of <agents_dir>/<agent>.md, else None."""
    if not agents_dir or not re.fullmatch(r"[\w.\-]+", agent):
        return None
    path = Path(agents_dir) / f"{agent}.md"
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return None
    if not lines or lines[0].strip() != "---":
        return None
    for line in lines[1:]:
        if line.strip() == "---":
            break
        m = re.match(r"^steps:\s*(\d+)\s*$", line)
        if m:
            return int(m.group(1))
    return None


def fetch_assistant_msgs(api, sid):
    msgs = paged(api, "session.message.list",
                 {"sessionID": sid, "type": "assistant", "limit": PAGE_LIMIT, "order": "asc"},
                 {"sessionID": sid, "type": "assistant", "limit": PAGE_LIMIT},
                 f"message list of session {sid}")
    return [m for m in msgs if m.get("type", "assistant") == "assistant"]


def active_ms(msgs, sid):
    """Sum of (completed - created) over assistant messages; unfinished ones are skipped."""
    total = 0
    for m in msgs:
        ctx = f"message {m['id']} of session {sid}"
        created = req(m, "time.created", ctx)
        completed = opt(m, "time.completed", ctx)
        if completed is not None:
            total += completed - created
    return total


@dataclass
class Worker:
    sess: Sess
    family: str
    actual: float
    opus_equiv: float
    status: str          # succeeded | failed | interrupted | running
    wasted: bool
    reason: str
    spared: float
    waste: float
    wall_ms: int


def eval_worker(api, s, prices, agents_dir):
    ctx = f"session {s.id}"
    p = prices.lookup(s.model_key, ctx)
    actual = cost(s.tokens, p)
    equiv = cost(s.tokens, prices.baseline)
    outcome = s.outcome
    if outcome is None:
        running = s.idle is None or (s.busy is not None and s.busy > s.idle)
        if not running:
            raise KpiError(f"missing field 'outcome' in {ctx} (experimental API shape changed?)")
        status = "running"
    else:
        status = outcome
    wasted, reason = False, ""
    cap = agent_step_cap(agents_dir, s.agent) if status == "succeeded" else None
    msgs = None
    if cap is not None or p["family"] == "local":
        msgs = fetch_assistant_msgs(api, s.id)  # one fetch shared by step cap and active time
    wall = active_ms(msgs, s.id) if msgs is not None and p["family"] == "local" else 0
    if status in ("failed", "interrupted"):
        wasted, reason = True, status
    elif status == "succeeded":
        if cap is not None:
            n = len(msgs)
            if n >= cap:
                wasted, reason = True, f"step cap {n}/{cap}"
    if status == "running":
        spared = waste = 0.0
    elif wasted:
        spared, waste = 0.0, actual
    else:
        spared, waste = equiv - actual, 0.0
    return Worker(s, p["family"], actual, equiv, status, wasted, reason, spared, waste,
                  wall)


@dataclass
class Run:
    root: Sess
    workers: list = field(default_factory=list)
    arch_actual: float = 0.0
    arch_opus: float = 0.0
    all_opus: float = 0.0
    spared: float = 0.0
    waste: float = 0.0
    tok: dict = field(default_factory=dict)
    has_wasted: bool = False
    has_running: bool = False


def descendants(api, root_id, project):
    out, seen, queue = [], {root_id}, [root_id]
    while queue:
        pid = queue.pop(0)
        kids = paged(api, "session.list",
                     {"project": project, "parentID": pid, "limit": PAGE_LIMIT, "order": "desc"},
                     {"project": project, "limit": PAGE_LIMIT},
                     f"child list of session {pid}")
        kids = sorted(kids, key=lambda k: _dig(k, "time.created")
                      if isinstance(_dig(k, "time.created"), (int, float)) else 0)
        for k in kids:
            kid = k["id"]
            if kid in seen:
                continue
            seen.add(kid)
            out.append(k)
            queue.append(kid)
    return out


def build_run(api, root_raw, project, prices, agents_dir):
    root = parse_session(root_raw)
    run = Run(root=root)
    rp = prices.lookup(root.model_key, f"session {root.id}")
    run.arch_actual = cost(root.tokens, rp)
    run.arch_opus = cost(root.tokens, prices.baseline)
    run.tok = {"architect": total_tokens(root.tokens), "sonnet": 0, "haiku": 0, "glm": 0, "other": 0}
    # A lead running on a cheaper model than the baseline (the Sonnet `lead`) spares
    # the difference itself; for an Opus architect this is 0.
    run.spared += run.arch_opus - run.arch_actual
    for raw in descendants(api, root.id, project):
        w = eval_worker(api, parse_session(raw), prices, agents_dir)
        run.workers.append(w)
        bucket = {"sonnet": "sonnet", "haiku": "haiku", "local": "glm"}.get(w.family, "other")
        run.tok[bucket] += total_tokens(w.sess.tokens)
        run.spared += w.spared
        run.waste += w.waste
        run.has_wasted |= w.wasted
        run.has_running |= w.status == "running"
    run.all_opus = run.arch_opus + sum(w.opus_equiv for w in run.workers)
    return run


# --------------------------------------------------------------------------
# Run selection
# --------------------------------------------------------------------------
def derive_project(api, repo_root):
    resp = api.call("session.list", {"directory": str(repo_root), "limit": 1})
    data = req(resp, "data", "project lookup", "list")
    if not data:
        raise KpiError(f"cannot derive project: no sessions found for directory {repo_root}")
    return req(data[0], "projectID", "project lookup", "str")


# Primary agents whose sessions count as runs: `architect` (Opus) and `lead` (Sonnet)
# share one prompt and the same workers.
LEAD_AGENTS = frozenset({"architect", "lead"})


def architect_root_by_id(api, sid):
    resp = api.call("session.get", {"sessionID": sid})
    raw = req(resp, "data", f"session {sid}", "dict")
    agent = req(raw, "agent", f"session {sid}", "str")
    if opt(raw, "parentID", f"session {sid}", "str"):
        raise KpiError(f"session {sid} is a child session, not an architect run root")
    if agent not in LEAD_AGENTS:
        raise KpiError(f"session {sid} is not a lead run (agent is '{agent}', "
                       f"expected one of {', '.join(sorted(LEAD_AGENTS))})")
    return raw


def list_architect_roots(api, project):
    roots = paged(api, "session.list",
                  {"project": project, "parentID": "null", "limit": PAGE_LIMIT, "order": "desc"},
                  {"project": project, "limit": PAGE_LIMIT}, "root session list")
    out = []
    for r in roots:
        ctx = f"session {r['id']}"
        agent = req(r, "agent", ctx, "str")
        req(r, "time.created", ctx)
        if agent in LEAD_AGENTS:
            out.append(r)
    return sorted(out, key=lambda r: r["time"]["created"])


def parse_date(s):
    try:
        return dt.datetime.strptime(s, "%Y-%m-%d")
    except ValueError:
        raise KpiError(f"bad date '{s}', expected YYYY-MM-DD")


def to_ms(d):
    return int(d.timestamp() * 1000)


# --------------------------------------------------------------------------
# Stats cross-check
# --------------------------------------------------------------------------
def fetch_stats(api, project, from_ms, to_ms_, prices):
    resp = api.call("experimental.session.stats",
                    {"project": project, "from": str(from_ms), "to": str(to_ms_)})
    models = req(resp, "data.models", "session stats", "list")
    rows = []
    for m in models:
        if not isinstance(m, dict):
            raise KpiError("invalid model entry in session stats (experimental API shape changed?)")
        pid = req(m, "model.providerID", "session stats", "str")
        mid = req(m, "model.id", "session stats", "str")
        key = f"{pid}/{mid}"
        ctx = f"session stats model {key}"
        steps = req(m, "steps", ctx)
        tok = read_tokens(m, "tokens", ctx)
        p = prices.lookup(key, "session stats")
        rows.append((key, steps, total_tokens(tok), cost(tok, p)))
    return rows


# --------------------------------------------------------------------------
# Rendering
# --------------------------------------------------------------------------
def fmt_tok(n):
    if n >= 1e6:
        return f"{n / 1e6:.2f}M"
    if n >= 1e3:
        return f"{n / 1e3:.1f}k"
    return str(int(n))


def pct(x, whole):
    return 0.0 if not whole else 100.0 * x / whole


def money_pct(x, whole):
    return f"${x:,.2f} ({pct(x, whole):.0f}%)"


def fmt_dur(ms):
    s = max(0, int(ms // 1000))
    return f"{s // 3600}:{s % 3600 // 60:02d}:{s % 60:02d}"


def table(headers, rows, right):
    widths = [max(len(str(r[i])) for r in [headers] + rows) for i in range(len(headers))]
    def line(r):
        return "  ".join(str(c).rjust(w) if i in right else str(c).ljust(w)
                          for i, (c, w) in enumerate(zip(r, widths))).rstrip()
    out = [line(headers), "  ".join("-" * w for w in widths)]
    out += [line(r) for r in rows]
    return out


def trunc(s, n=40):
    s = " ".join(s.split())
    return s if len(s) <= n else s[:n - 3] + "..."


def totals(runs):
    t = {"arch": 0.0, "spared": 0.0, "waste": 0.0, "all": 0.0,
         "tok": {"architect": 0, "sonnet": 0, "haiku": 0, "glm": 0, "other": 0}}
    for r in runs:
        t["arch"] += r.arch_actual
        t["spared"] += r.spared
        t["waste"] += r.waste
        t["all"] += r.all_opus
        for k in t["tok"]:
            t["tok"][k] += r.tok[k]
    return t


def oneline(run):
    t = totals([run])
    return (f"KPI (estimate, list-price USD): spared ${t['spared']:.2f} "
            f"({pct(t['spared'], t['all']):.0f}% of all-Opus ${t['all']:.2f}) | "
            f"waste ${t['waste']:.2f} ({pct(t['waste'], t['all']):.0f}%) | "
            f"architect ${t['arch']:.2f} ({pct(t['arch'], t['all']):.0f}%)")


def render(runs, prices, stats_rows, stats_note):
    out = [f"Token-savings KPI (ESTIMATE, USD at Anthropic API list prices fetched {prices.fetched})", ""]
    headers = ["Date", "Run title", "Arch tok", "Sonnet tok", "Haiku tok", "GLM tok", "Other tok",
               "All-Opus $", "Arch $ (%)", "Spared $ (%)", "Waste $ (%)", "Flags"]
    rows = []
    for r in runs:
        date = dt.datetime.fromtimestamp(r.root.created / 1000).strftime("%Y-%m-%d %H:%M")
        flags = ("W" if r.has_wasted else "") + ("R" if r.has_running else "")
        rows.append([date, trunc(r.root.title), fmt_tok(r.tok["architect"]), fmt_tok(r.tok["sonnet"]),
                     fmt_tok(r.tok["haiku"]), fmt_tok(r.tok["glm"]), fmt_tok(r.tok["other"]), f"${r.all_opus:,.2f}",
                     money_pct(r.arch_actual, r.all_opus), money_pct(r.spared, r.all_opus),
                     money_pct(r.waste, r.all_opus), flags])
    t = totals(runs)
    rows.append(["TOTAL", f"{len(runs)} run(s)", fmt_tok(t["tok"]["architect"]), fmt_tok(t["tok"]["sonnet"]),
                 fmt_tok(t["tok"]["haiku"]), fmt_tok(t["tok"]["glm"]), fmt_tok(t["tok"]["other"]), f"${t['all']:,.2f}",
                 money_pct(t["arch"], t["all"]), money_pct(t["spared"], t["all"]),
                 money_pct(t["waste"], t["all"]), ""])
    out += table(headers, rows, right={2, 3, 4, 5, 6, 7, 8, 9, 10})
    out.append("Flags: W = run has wasted worker session(s) (failed / interrupted / hit step cap); "
               "R = run has still-running session(s), excluded from spared and waste.")
    out.append("")

    out.append("GLM (local-model) worker active time (sum of assistant message spans):")
    glm = [(r, w) for r in runs for w in r.workers if w.family == "local"]
    if not glm:
        out.append("  none")
    else:
        grows, total_ms = [], 0
        for r, w in glm:
            total_ms += w.wall_ms
            st = w.status + (f" (wasted: {w.reason})" if w.wasted else "")
            grows.append([trunc(r.root.title, 30), trunc(w.sess.title, 30), w.sess.agent, st,
                          fmt_tok(total_tokens(w.sess.tokens)), fmt_dur(w.wall_ms)])
        grows.append(["TOTAL", "", "", "", "", fmt_dur(total_ms)])
        out += ["  " + l for l in table(["Run", "Session", "Agent", "Outcome", "Tokens", "Active"],
                                        grows, right={4, 5})]
    out.append("")

    out.append("Per-model totals — server stats, all sessions in window (cross-check)"
               + (f" [{stats_note}]" if stats_note else "") + ":")
    if stats_rows is None:
        out.append("  n/a (no runs in window)")
    else:
        srows = [[k, int(s), fmt_tok(tk), f"${c:,.2f}"] for k, s, tk, c in stats_rows]
        out += ["  " + l for l in table(["Model", "Steps", "Tokens", "List-price $"], srows, right={1, 2, 3})]
    out.append("")
    out += list(FOOTER)
    return "\n".join(out)


# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------
def parse_args(argv):
    ap = argparse.ArgumentParser(prog="token_kpi", description="Token-savings KPI (estimate).")
    ap.add_argument("--last", type=int, help="last N runs (default 10 when no other selector)")
    ap.add_argument("--from", dest="from_", help="first local date, YYYY-MM-DD (inclusive)")
    ap.add_argument("--to", help="last local date, YYYY-MM-DD (inclusive)")
    ap.add_argument("--run", help="one specific run (architect root session id)")
    ap.add_argument("--this-run", action="store_true", help="run from env OPENCODE_SESSION_ID")
    ap.add_argument("--oneline", action="store_true", help="one-line summary (with --run/--this-run)")
    ap.add_argument("--project", help="project id (default: derived from this repo)")
    ap.add_argument("--opencode", help="path to the opencode CLI")
    ap.add_argument("--prices", default=str(DEFAULT_PRICES), help="prices json")
    return ap.parse_args(argv)


def run_kpi(args, api, env, now_ms, agents_dir):
    """Collect everything, return the text to print. Raises KpiError."""
    if args.oneline and not (args.run or args.this_run):
        raise KpiError("--oneline is only valid with --run or --this-run")
    if args.to and not args.from_:
        raise KpiError("--to requires --from")
    if args.run and args.this_run:
        raise KpiError("--run and --this-run are mutually exclusive")
    if args.last is not None and args.last < 1:
        raise KpiError("--last must be >= 1")
    prices = Prices.load(args.prices)
    project = args.project or derive_project(api, REPO_ROOT)

    sid = args.run
    if args.this_run:
        sid = env.get("OPENCODE_SESSION_ID")
        if not sid:
            raise KpiError("--this-run needs env OPENCODE_SESSION_ID (not set)")
    from_ms = to_ms_ = None
    note = ""
    if sid:
        roots = [architect_root_by_id(api, sid)]
    else:
        roots = list_architect_roots(api, project)
        if args.from_:
            from_ms = to_ms(parse_date(args.from_))
            end = parse_date(args.to) if args.to else None
            to_ms_ = to_ms(end + dt.timedelta(days=1)) - 1 if end else now_ms
            roots = [r for r in roots if from_ms <= r["time"]["created"] <= to_ms_]
            note = f"{args.from_}..{args.to or 'now'}"
        if args.last is not None or not args.from_:
            roots = roots[-(args.last or 10):]
    runs = [build_run(api, r, project, prices, agents_dir) for r in roots]
    if args.oneline:
        return oneline(runs[0])

    stats_rows = None
    if runs:
        lo = from_ms if from_ms is not None else min(r.root.created for r in runs)
        hi = to_ms_ if to_ms_ is not None else now_ms
        stats_rows = fetch_stats(api, project, lo, hi, prices)
    return render(runs, prices, stats_rows, note)


def main(argv=None, api=None, env=None, now_ms=None, agents_dir=None):
    args = parse_args(sys.argv[1:] if argv is None else argv)
    env = os.environ if env is None else env
    try:
        if api is None:
            api = CliApi(find_cli(args.opencode, env))
        if now_ms is None:
            now_ms = int(dt.datetime.now().timestamp() * 1000)
        text = run_kpi(args, api, env, now_ms, DEFAULT_AGENTS_DIR if agents_dir is None else agents_dir)
    except KpiError as e:
        print(f"token_kpi: error: {e}", file=sys.stderr)
        return 2
    print(text)
    return 0


if __name__ == "__main__":
    for _s in (sys.stdout, sys.stderr):
        try:
            _s.reconfigure(encoding="utf-8", errors="replace")
        except (AttributeError, ValueError):
            pass
    sys.exit(main())
