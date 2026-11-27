"""Task 9: crunch ~/.claude/projects/**/*.jsonl for a date window. Writes JSON; prints nothing big.
Usage: python -I task9_analyze.py START END OUT.json   (dates are Israel-local, inclusive, YYYY-MM-DD)
"""
import json, sys, glob, os, collections, datetime as dt

START, END, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    from zoneinfo import ZoneInfo
    TZ = ZoneInfo("Asia/Jerusalem")
except Exception:
    TZ = dt.timezone(dt.timedelta(hours=2))  # Nov = IST (UTC+2)
PRICES = {  # USD / Mtok, from tools/kpi_prices.json (API list price proxy; plan is Max 5x)
    "opus-5.5": (4.0, 20.0, 0.20, 5.0), "opus-4.7": (5.0, 25.0, 0.50, 6.25),
    "sonnet-5.5": (2.0, 10.0, 0.10, 2.5), "haiku-5.5": (0.10, 0.50, 0.01, 0.125)}


def pkey(m):
    m = m or ""
    if "opus-4" in m: return "opus-4.7"
    if "opus" in m: return "opus-5.5"
    if "sonnet" in m: return "sonnet-5.5"
    if "haiku" in m: return "haiku-5.5"
    return None


def cost(k, i, o, cr, cw):
    p = PRICES.get(k)
    return 0.0 if not p else (i * p[0] + o * p[1] + cr * p[2] + cw * p[3]) / 1e6


def local(ts):
    return dt.datetime.fromisoformat(ts.replace("Z", "+00:00")).astimezone(TZ)


def blk(): return collections.defaultdict(lambda: [0, 0, 0, 0, 0, 0.0])  # calls,in,out,cr,cw,cost


by_model, by_proj, by_hour, by_dow, by_day = blk(), blk(), blk(), blk(), blk()
by_effort, by_entry = blk(), blk()
tool_calls = collections.Counter()
tool_res = collections.defaultdict(lambda: [0, 0, 0])  # n, chars, max
big_results = []
sessions = []
d0, d1 = dt.date.fromisoformat(START), dt.date.fromisoformat(END)
read_cache = {"turns": 0, "turns_after_gap_gt_1h": 0, "cw_after_gap": 0, "cw_total": 0, "cw_nongap": 0, "cr": 0, "inp": 0}
sub = {"sidechain_msgs": 0, "sidechain_tokens": 0}

for f in glob.glob(os.path.expanduser("~/.claude/projects/*/*.jsonl")):
    proj = os.path.basename(os.path.dirname(f))
    proj = ("opencode-worktree" if "opencode-worktree" in proj else "dev3-worktree" if "dev3-0-worktrees" in proj
            else proj.replace("C--Users-Amnon-", ""))
    seen = set(); tooluse = {}; first = None; last = None; nmsg = 0
    s = {"file": os.path.basename(f)[:8], "proj": proj, "turns": 0, "compactions": 0, "first_ctx": None, "max_ctx": 0,
         "models": collections.Counter(), "cost": 0.0, "sidechain": 0, "prompts": 0}
    prev_t = None
    for line in open(f, encoding="utf8", errors="replace"):
        try: d = json.loads(line)
        except Exception: continue
        ts = d.get("timestamp")
        if not ts: continue
        lt = local(ts)
        if not (d0 <= lt.date() <= d1): continue
        first = first or lt; last = lt
        t = d.get("type")
        if d.get("isCompactSummary"): s["compactions"] += 1
        if t == "user":
            m = d.get("message", {}); c = m.get("content")
            if isinstance(c, str):
                if not d.get("isSidechain"): s["prompts"] += 1
            elif isinstance(c, list):
                for b in c:
                    if b.get("type") == "tool_result":
                        cc = b.get("content"); n = len(cc) if isinstance(cc, str) else sum(len(x.get("text", "")) for x in cc if isinstance(x, dict)) if isinstance(cc, list) else 0
                        nm = tooluse.get(b.get("tool_use_id"), "?")
                        r = tool_res[nm]; r[0] += 1; r[1] += n; r[2] = max(r[2], n)
                        if n > 20000: big_results.append((nm, n, s["file"], lt.strftime("%m-%d %H:%M")))
        elif t == "assistant":
            m = d.get("message", {}); mid = m.get("id")
            c = m.get("content")
            if isinstance(c, list):
                for b in c:
                    if b.get("type") == "tool_use":
                        tooluse[b.get("id")] = b.get("name"); tool_calls[b.get("name")] += 1
                        if b.get("name") in ("Agent", "Task"): tool_calls["_subagent_spawn"] += 1
            if mid in seen: continue  # usage repeated per content block
            seen.add(mid)
            u = m.get("usage") or {}; model = m.get("model") or ""
            if model == "<synthetic>": continue
            i, o, cr, cw = (u.get("input_tokens", 0), u.get("output_tokens", 0), u.get("cache_read_input_tokens", 0), u.get("cache_creation_input_tokens", 0))
            k = pkey(model); cs = cost(k, i, o, cr, cw)
            if d.get("isSidechain"): sub["sidechain_msgs"] += 1; sub["sidechain_tokens"] += i + o + cr + cw; s["sidechain"] += 1
            ctx = i + cr + cw
            if s["first_ctx"] is None and not d.get("isSidechain"): s["first_ctx"] = ctx
            if not d.get("isSidechain"): s["max_ctx"] = max(s["max_ctx"], ctx)
            s["turns"] += 1; s["models"][model] += 1; s["cost"] += cs
            for tab, key in ((by_model, model), (by_proj, proj), (by_hour, lt.hour), (by_dow, lt.strftime("%a")),
                             (by_day, lt.strftime("%m-%d")), (by_effort, d.get("effort") or "none"), (by_entry, d.get("entrypoint") or "?")):
                r = tab[key]; r[0] += 1; r[1] += i; r[2] += o; r[3] += cr; r[4] += cw; r[5] += cs
            # cache break analysis (main-thread, same session)
            gap = (lt - prev_t).total_seconds() if prev_t else 0
            read_cache["turns"] += 1; read_cache["cr"] += cr; read_cache["inp"] += i + cw + cr; read_cache["cw_total"] += cw
            if gap > 3600: read_cache["turns_after_gap_gt_1h"] += 1; read_cache["cw_after_gap"] += cw
            elif prev_t: read_cache["cw_nongap"] += cw
            prev_t = lt
    if s["turns"]:
        s["start"] = first.strftime("%m-%d %H:%M"); s["mins"] = round((last - first).total_seconds() / 60)
        s["models"] = dict(s["models"]); sessions.append(s)

# context drops (compaction proxy): none tracked per-turn; use isCompactSummary count + max_ctx
def fin(t): return {str(k): v for k, v in sorted(t.items(), key=lambda kv: -kv[1][5])}
res = {"window": [START, END], "files_scanned": len(sessions),
       "by_model": fin(by_model), "by_proj": fin(by_proj), "by_hour": {str(k): v for k, v in sorted(by_hour.items())},
       "by_dow": fin(by_dow), "by_day": {k: v for k, v in sorted(by_day.items())}, "by_effort": fin(by_effort), "by_entry": fin(by_entry),
       "tool_calls": tool_calls.most_common(25),
       "tool_results": {k: v for k, v in sorted(tool_res.items(), key=lambda kv: -kv[1][1])[:20]},
       "big_results_gt20k": sorted(big_results, key=lambda x: -x[1])[:25],
       "sessions": sorted(sessions, key=lambda x: -x["cost"]), "cache": read_cache, "sidechain": sub}
json.dump(res, open(OUT, "w"), indent=1, default=str)
print("ok", len(sessions), "sessions;", sum(v[5] for v in by_model.values()).__round__(2), "USD-equiv")
