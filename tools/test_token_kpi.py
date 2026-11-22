#!/usr/bin/env python3
"""Tests for token_kpi.py. unittest, stdlib only, no server, no network."""
import contextlib
import copy
import io
import json
import os
import re
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import token_kpi as K  # noqa: E402

FIX = HERE / "fixtures" / "token_kpi"
FIX_AGENTS = FIX / "agents"
PRICES = K.Prices.load(HERE / "kpi_prices.json")
PROJECT = "proj_test"
NOW_MS = 1795400000000


# --------------------------------------------------------------------------
# Fake APIs
# --------------------------------------------------------------------------
class FixtureApi(K.Api):
    """Serves recorded-shape fixtures: (op, key params) -> file via index.json."""

    IGNORED = {"limit", "order", "from", "to", "timezone", "tools"}

    def __init__(self):
        self.index = json.loads((FIX / "index.json").read_text(encoding="utf-8"))
        self.calls = []

    @staticmethod
    def key(op, params):
        parts = [f"{k}={v}" for k, v in sorted(params.items()) if k not in FixtureApi.IGNORED]
        return "|".join([op] + parts)

    def load(self, name):
        return json.loads((FIX / name).read_text(encoding="utf-8"))

    def call(self, op, params):
        self.calls.append((op, dict(params)))
        if op == "session.get":
            for f in ("roots_p1.json", "roots_p2.json"):
                for s in self.load(f)["data"]:
                    if s["id"] == params["sessionID"]:
                        return {"data": s}
            raise K.KpiError("HTTP 404 Not Found")
        k = self.key(op, params)
        if k not in self.index:
            raise AssertionError(f"no fixture for {k}")
        return self.load(self.index[k])


def sess(sid, parent, agent, provider, model, tok=(0, 0, 0, 0, 0), outcome="succeeded",
         created=1000, updated=2000, busy=1001, idle=2001, title=None):
    s = {"id": sid, "projectID": PROJECT, "agent": agent,
         "model": {"id": model, "providerID": provider, "variant": "default"}, "cost": 0,
         "tokens": {"input": tok[0], "output": tok[1], "reasoning": tok[2],
                    "cache": {"read": tok[3], "write": tok[4]}},
         "time": {"created": created, "updated": updated}, "title": title or f"Title {sid}",
         "permissions": [], "location": {"directory": "C:\\fake\\repo"}}
    if parent:
        s["parentID"] = parent
    if outcome:
        s["outcome"] = outcome
    if busy is not None:
        s["time"]["busy"] = busy
    if idle is not None:
        s["time"]["idle"] = idle
    return s


class MemApi(K.Api):
    """In-memory server with live-like pagination (2 per page, final empty page)."""

    def __init__(self, sessions, messages=None, stats=None, page=2):
        self.sessions, self.messages, self.stats, self.page = sessions, messages or {}, stats, page
        self.calls = []

    def _page(self, items, params, owner):
        off = 0
        if "cursor" in params:
            owner, off = params["cursor"].rsplit("@", 1)
            off = int(off)
        return {"data": items(owner)[off:off + self.page],
                "cursor": {"previous": None, "next": f"{owner}@{off + self.page}"}}, owner

    def call(self, op, params):
        self.calls.append((op, dict(params)))
        if op == "session.list":
            def items(pid):
                return [s for s in self.sessions if s.get("parentID", "null") == pid]
            return self._page(items, params, params.get("parentID"))[0]
        if op == "session.message.list":
            def items(sid):
                spec = self.messages.get(sid, 0)
                if isinstance(spec, int):  # bare count: 1s spans
                    spec = [(1000 * i, 1000 * i + 1000) for i in range(spec)]
                out = []
                for i, (c, done) in enumerate(spec):
                    t = {}
                    if c is not None:
                        t["created"] = c
                    if done is not None:
                        t["completed"] = done
                    out.append({"id": f"msg_{sid}_{i}", "type": "assistant", "time": t})
                return out
            return self._page(items, params, params["sessionID"])[0]
        if op == "experimental.session.stats":
            return self.stats
        raise AssertionError(op)


def run_for(children, messages=None, root_tok=(0, 0, 0, 0, 0)):
    root = sess("ses_root", None, "architect", "claude-agent", "opus", root_tok)
    api = MemApi([root] + children, messages)
    return K.build_run(api, root, PROJECT, PRICES, FIX_AGENTS), api


def child(sid, agent="uncapped-worker", provider="claude-agent", model="sonnet",
          tok=(1000, 2000, 500, 100000, 20000), **kw):
    return sess(sid, "ses_root", agent, provider, model, tok, **kw)


# --------------------------------------------------------------------------
# 1. Grouping
# --------------------------------------------------------------------------
class GroupingTests(unittest.TestCase):
    def test_two_runs_with_descendants_and_pagination(self):
        api = FixtureApi()
        roots = K.list_architect_roots(api, PROJECT)
        self.assertEqual([r["id"] for r in roots], ["ses_archA", "ses_archB"])
        runs = [K.build_run(api, r, PROJECT, PRICES, FIX_AGENTS) for r in roots]
        self.assertEqual(len(runs), 2)
        self.assertEqual({w.sess.id for w in runs[0].workers}, {"ses_wSonA1", "ses_wGlmA1", "ses_gcA"})
        self.assertEqual({w.sess.id for w in runs[1].workers}, {"ses_wB1"})
        everything = {w.sess.id for r in runs for w in r.workers} | {r.root.id for r in runs}
        self.assertNotIn("ses_planC", everything)
        self.assertNotIn("ses_wC", everything)
        # the plan root's child must not even have been fetched
        self.assertFalse([c for c in api.calls if c[1].get("parentID") == "ses_planC"])
        # pagination: second page of A's children and the final empty pages were requested
        cursors = [c[1]["cursor"] for c in api.calls if "cursor" in c[1]]
        for expected in ("cur_roots_2", "cur_roots_3", "cur_A_2", "cur_A_3"):
            self.assertIn(expected, cursors)
        # cursor calls must not carry order (server rejects the combination)
        self.assertTrue(all("order" not in c[1] for c in api.calls if "cursor" in c[1]))

    def test_grandchild_belongs_to_run_a(self):
        api = FixtureApi()
        run = K.build_run(api, api.load("roots_p1.json")["data"][1], PROJECT, PRICES, FIX_AGENTS)
        gc = [w for w in run.workers if w.sess.id == "ses_gcA"][0]
        self.assertEqual(gc.sess.parent, "ses_wSonA1")
        self.assertEqual(gc.family, "haiku")


# --------------------------------------------------------------------------
# 2. Pricing math
# --------------------------------------------------------------------------
class PricingTests(unittest.TestCase):
    def test_sonnet_session(self):
        api = FixtureApi()
        run = K.build_run(api, api.load("roots_p1.json")["data"][1], PROJECT, PRICES, FIX_AGENTS)
        w = [x for x in run.workers if x.sess.id == "ses_wSonA1"][0]
        # tokens: input 1000, output 2000, reasoning 500, cache.read 100000, cache.write 20000
        # sonnet-5.5 (in 2, out 10, cr 0.10, cw 2.5), reasoning billed as output:
        #   (1000*2 + 2500*10 + 100000*0.10 + 20000*2.5) / 1e6
        #   = (2000 + 25000 + 10000 + 50000) / 1e6 = 0.087
        # opus-5.5 (in 4, out 20, cr 0.20, cw 5.0):
        #   (1000*4 + 2500*20 + 100000*0.2 + 20000*5) / 1e6
        #   = (4000 + 50000 + 20000 + 100000) / 1e6 = 0.174
        # spared = 0.174 - 0.087 = 0.087
        self.assertAlmostEqual(w.actual, 0.087)
        self.assertAlmostEqual(w.opus_equiv, 0.174)
        self.assertAlmostEqual(w.spared, 0.087)
        self.assertEqual(K.total_tokens(w.sess.tokens), 1000 + 2000 + 500 + 100000 + 20000)

    def test_glm_session(self):
        api = FixtureApi()
        run = K.build_run(api, api.load("roots_p1.json")["data"][1], PROJECT, PRICES, FIX_AGENTS)
        w = [x for x in run.workers if x.sess.id == "ses_wGlmA1"][0]
        # tokens: input 5000, output 800. opus-5.5: (5000*4 + 800*20) / 1e6 = 36000/1e6 = 0.036
        self.assertAlmostEqual(w.actual, 0.0)
        self.assertAlmostEqual(w.opus_equiv, 0.036)
        self.assertAlmostEqual(w.spared, 0.036)
        self.assertEqual(w.family, "local")
        # real data: updated - created was 3,109,448 ms (51:49); active is the sum of message spans
        self.assertEqual(w.wall_ms, 144842)
        self.assertNotEqual(w.wall_ms, w.sess.updated - w.sess.created)

    def test_run_totals(self):
        api = FixtureApi()
        run = K.build_run(api, api.load("roots_p1.json")["data"][1], PROJECT, PRICES, FIX_AGENTS)
        # root: input 10, output 1000, cache.read 50000, cache.write 10000
        #   opus-5.5: (10*4 + 1000*20 + 50000*0.2 + 10000*5)/1e6 = 80040/1e6 = 0.08004
        # haiku child (100 in, 100 out): opus 0.0024, actual (100*.1+100*.5)/1e6 = 0.00006
        # all_opus = 0.08004 + 0.174 + 0.036 + 0.0024 = 0.29244
        self.assertAlmostEqual(run.arch_actual, 0.08004)
        self.assertAlmostEqual(run.all_opus, 0.29244)
        self.assertAlmostEqual(run.spared, 0.087 + 0.036 + (0.0024 - 0.00006))
        self.assertAlmostEqual(run.waste, 0.0)
        self.assertEqual(run.tok["glm"], 5800)
        self.assertEqual(run.tok["haiku"], 200)  # haiku grandchild
        self.assertEqual(run.tok["other"], 0)
        self.assertEqual(run.tok["sonnet"], 123500)

    def test_pattern_and_exact_model_mapping(self):
        self.assertEqual(PRICES.lookup("ollama/anything:latest", "x")["family"], "local")
        self.assertEqual(PRICES.lookup("claude-agent/claude-opus-4-7", "x")["input"], 5.0)


# --------------------------------------------------------------------------
# 3. Waste
# --------------------------------------------------------------------------
class WasteTests(unittest.TestCase):
    def test_failed_and_interrupted(self):
        for outcome in ("failed", "interrupted"):
            run, _ = run_for([child("ses_w", outcome=outcome)])
            w = run.workers[0]
            self.assertTrue(w.wasted, outcome)
            self.assertAlmostEqual(w.waste, 0.087)
            self.assertAlmostEqual(w.spared, 0.0)
            self.assertAlmostEqual(run.waste, 0.087)
            self.assertAlmostEqual(run.spared, 0.0)
            self.assertTrue(run.has_wasted)

    def test_step_cap_hit(self):
        # fixture agent capped-worker has `steps: 3`; 3 assistant messages (over 2 pages) = hit
        run, api = run_for([child("ses_w", agent="capped-worker")], {"ses_w": 3})
        w = run.workers[0]
        self.assertTrue(w.wasted)
        self.assertIn("step cap", w.reason)
        self.assertAlmostEqual(w.waste, 0.087)
        self.assertAlmostEqual(w.spared, 0.0)
        msg_calls = [c for c in api.calls if c[0] == "session.message.list"]
        self.assertEqual(msg_calls[0][1]["type"], "assistant")
        self.assertTrue(any("cursor" in c[1] for c in msg_calls))

    def test_under_cap_not_wasted(self):
        run, _ = run_for([child("ses_w", agent="capped-worker")], {"ses_w": 2})
        self.assertFalse(run.workers[0].wasted)
        self.assertAlmostEqual(run.workers[0].spared, 0.087)

    def test_no_cap_no_message_call(self):
        run, api = run_for([child("ses_w", agent="uncapped-worker")], {"ses_w": 500})
        self.assertFalse(run.workers[0].wasted)
        self.assertFalse([c for c in api.calls if c[0] == "session.message.list"])
        # an agent with no file at all behaves the same
        run, api = run_for([child("ses_w", agent="no-such-agent")], {"ses_w": 500})
        self.assertFalse(run.workers[0].wasted)

    def test_failed_glm_is_wasted_with_zero_cost(self):
        run, _ = run_for([child("ses_g", agent="local-worker", provider="ollama",
                                model="glm-4.7-flash:latest", tok=(5000, 800, 0, 0, 0),
                                outcome="failed")])
        w = run.workers[0]
        self.assertTrue(w.wasted)
        self.assertAlmostEqual(w.waste, 0.0)
        self.assertAlmostEqual(w.spared, 0.0)
        self.assertTrue(run.has_wasted)
        out = K.render([run], PRICES, None, "")
        self.assertIn("wasted: failed", out)
        self.assertRegex(out, r"(?m)\bW\s*$")

    def test_running_child_excluded(self):
        run, _ = run_for([child("ses_run", outcome=None, idle=None, busy=1500),
                          child("ses_ok")])
        w = {x.sess.id: x for x in run.workers}["ses_run"]
        self.assertEqual(w.status, "running")
        self.assertAlmostEqual(w.spared, 0.0)
        self.assertAlmostEqual(w.waste, 0.0)
        self.assertFalse(w.wasted)
        self.assertTrue(run.has_running)
        self.assertAlmostEqual(run.spared, 0.087)  # only the finished one
        # busy later than idle also means running
        run, _ = run_for([child("ses_run", outcome=None, busy=3000, idle=2000)])
        self.assertEqual(run.workers[0].status, "running")


def glm_child(sid, agent="local-worker", **kw):
    return child(sid, agent=agent, provider="ollama", model="glm-4.7-flash:latest",
                 tok=(5000, 800, 0, 0, 0), **kw)


# --------------------------------------------------------------------------
# Active time
# --------------------------------------------------------------------------
class ActiveTimeTests(unittest.TestCase):
    def test_resumed_session_sums_spans_only(self):
        # Mode 1 then Mode 2 hours later in the same session; updated - created is huge
        msgs = {"ses_g": [(1000, 61000), (9_000_000, 9_030_000)]}
        run, _ = run_for([glm_child("ses_g", created=1000, updated=9_100_000)], msgs)
        self.assertEqual(run.workers[0].wall_ms, 60000 + 30000)

    def test_running_message_without_completed_is_skipped(self):
        msgs = {"ses_g": [(1000, 6000), (7000, None)]}
        run, _ = run_for([glm_child("ses_g", outcome=None, idle=None, busy=1500)], msgs)
        w = run.workers[0]
        self.assertEqual(w.status, "running")
        self.assertEqual(w.wall_ms, 5000)
        self.assertAlmostEqual(w.spared, 0.0)
        self.assertIn("0:00:05", K.render([run], PRICES, None, ""))

    def test_paging_adds_both_pages(self):
        # page size is 2, so 5 messages span three pages
        msgs = {"ses_g": [(0, 1000), (2000, 4000), (5000, 8000), (9000, 13000), (14000, 19000)]}
        run, api = run_for([glm_child("ses_g")], msgs)
        self.assertEqual(run.workers[0].wall_ms, 1000 + 2000 + 3000 + 4000 + 5000)
        msg_calls = [c for c in api.calls if c[0] == "session.message.list"]
        self.assertGreaterEqual(len([c for c in msg_calls if "cursor" in c[1]]), 2)

    def test_message_without_created_raises(self):
        with self.assertRaises(K.KpiError) as cm:
            run_for([glm_child("ses_g")], {"ses_g": [(None, 5000)]})
        self.assertIn("time.created", str(cm.exception))
        self.assertIn("ses_g", str(cm.exception))

    def test_messages_fetched_once_with_step_cap(self):
        # a capped local agent needs both step count and active time: one fetch
        run, api = run_for([glm_child("ses_g", agent="capped-worker")], {"ses_g": 2})
        msg_calls = [c for c in api.calls if c[0] == "session.message.list"]
        self.assertEqual(len([c for c in msg_calls if "cursor" not in c[1]]), 1)
        self.assertEqual(run.workers[0].wall_ms, 2000)


# --------------------------------------------------------------------------
# Haiku column / explore child
# --------------------------------------------------------------------------
class HaikuTests(unittest.TestCase):
    def test_explore_child_in_haiku_column(self):
        tok = (1000, 2000, 500, 100000, 20000)
        run, _ = run_for([child("ses_x", agent="explore", model="haiku", tok=tok),
                          child("ses_s")])
        w = {x.sess.id: x for x in run.workers}["ses_x"]
        n = K.total_tokens(w.sess.tokens)
        self.assertEqual(w.family, "haiku")
        self.assertEqual(run.tok["haiku"], n)
        self.assertEqual(run.tok["other"], 0)
        # spared like any worker: opus equivalent minus actual haiku cost
        self.assertAlmostEqual(w.spared, w.opus_equiv - w.actual)
        self.assertGreater(w.spared, 0)
        t = K.totals([run])
        self.assertEqual(t["tok"]["haiku"], n)
        out = K.render([run], PRICES, None, "")
        lines = out.splitlines()
        hdr = [l for l in lines if l.startswith("Date")][0]
        self.assertLess(hdr.index("Sonnet tok"), hdr.index("Haiku tok"))
        self.assertLess(hdr.index("Haiku tok"), hdr.index("GLM tok"))
        total = [l for l in lines if l.startswith("TOTAL") and "run(s)" in l][0]
        self.assertIn(K.fmt_tok(n), total.split())

    def test_sonnet_lead_run(self):
        # A run led by the Sonnet `lead` agent is a run, and its own Opus-vs-Sonnet
        # difference counts as spared; an Opus architect root spares nothing itself.
        tok = (1000, 2000, 500, 100000, 20000)
        root = sess("ses_lead", None, "lead", "claude-agent", "sonnet", tok)
        kid = sess("ses_lk", "ses_lead", "qa", "claude-agent", "sonnet", tok)
        api = MemApi([root, kid])
        self.assertEqual([r["id"] for r in K.list_architect_roots(api, PROJECT)], ["ses_lead"])
        run = K.build_run(api, root, PROJECT, PRICES, FIX_AGENTS)
        self.assertGreater(run.arch_opus, run.arch_actual)
        self.assertAlmostEqual(run.spared,
                               (run.arch_opus - run.arch_actual) + run.workers[0].spared)
        self.assertAlmostEqual(run.spared + run.arch_actual + run.workers[0].actual,
                               run.all_opus)
        arch, _ = run_for([child("ses_s")], root_tok=tok)
        self.assertAlmostEqual(arch.spared, arch.workers[0].spared)

    def test_explore_child_collected_regardless_of_agent(self):
        api = FixtureApi()
        run = K.build_run(api, api.load("roots_p1.json")["data"][1], PROJECT, PRICES, FIX_AGENTS)
        self.assertIn("ses_gcA", {w.sess.id for w in run.workers})  # haiku grandchild
        run, _ = run_for([child("ses_x", agent="explore", model="haiku")])
        self.assertEqual([w.sess.agent for w in run.workers], ["explore"])


# --------------------------------------------------------------------------
# 4/5. Errors
# --------------------------------------------------------------------------
class ErrorTests(unittest.TestCase):
    def test_unmapped_model(self):
        with self.assertRaises(K.KpiError) as cm:
            run_for([child("ses_w", provider="claude-agent", model="mystery")])
        self.assertIn("claude-agent/mystery", str(cm.exception))
        self.assertIn("ses_w", str(cm.exception))

    def test_missing_cache_write(self):
        bad = child("ses_badtok")
        del bad["tokens"]["cache"]["write"]
        with self.assertRaises(K.KpiError) as cm:
            run_for([bad])
        self.assertIn("ses_badtok", str(cm.exception))
        self.assertIn("tokens.cache.write", str(cm.exception))

    def test_bool_is_not_a_number(self):
        bad = child("ses_boolean")
        bad["tokens"]["input"] = True
        with self.assertRaises(K.KpiError):
            run_for([bad])

    def test_finished_worker_without_outcome(self):
        with self.assertRaises(K.KpiError) as cm:
            run_for([child("ses_noout", outcome=None)])  # idle after busy => finished
        self.assertIn("outcome", str(cm.exception))
        self.assertIn("ses_noout", str(cm.exception))

    def test_stats_missing_models(self):
        api = MemApi([], stats={"data": {"sessions": 1}})
        with self.assertRaises(K.KpiError) as cm:
            K.fetch_stats(api, PROJECT, 1, 2, PRICES)
        self.assertIn("data.models", str(cm.exception))

    def test_stats_unmapped_model(self):
        stats = {"data": {"models": [{"model": {"id": "weird", "providerID": "acme"}, "steps": 1,
                                      "tokens": {"input": 1, "output": 1, "reasoning": 0,
                                                 "cache": {"read": 0, "write": 0}}}]}}
        with self.assertRaises(K.KpiError) as cm:
            K.fetch_stats(MemApi([], stats=stats), PROJECT, 1, 2, PRICES)
        self.assertIn("acme/weird", str(cm.exception))

    def test_root_without_agent(self):
        root = sess("ses_noagent", None, "architect", "claude-agent", "opus")
        del root["agent"]
        with self.assertRaises(K.KpiError) as cm:
            K.list_architect_roots(MemApi([root]), PROJECT)
        self.assertIn("agent", str(cm.exception))

    def test_bad_prices_file(self):
        data = json.loads((HERE / "kpi_prices.json").read_text(encoding="utf-8"))
        bad = copy.deepcopy(data)
        bad["models"]["claude-agent/opus"] = "nope"
        with self.assertRaises(K.KpiError):
            K.Prices(bad)
        bad = copy.deepcopy(data)
        bad["baseline"] = "nope"
        with self.assertRaises(K.KpiError):
            K.Prices(bad)
        bad = copy.deepcopy(data)
        del bad["prices"]["local"]["cache_write"]
        with self.assertRaises(K.KpiError):
            K.Prices(bad)

    def test_cli_not_found_lists_attempts(self):
        with mock.patch("token_kpi.shutil.which", return_value=None):
            with self.assertRaises(K.KpiError) as cm:
                K.find_cli("C:/nope/opencode.exe", env={})
        self.assertIn("--opencode", str(cm.exception))
        self.assertIn("opencode-cli", str(cm.exception))


# --------------------------------------------------------------------------
# 6. Output
# --------------------------------------------------------------------------
def run_main(argv, api=None, env=None):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = K.main(argv, api=api or FixtureApi(), env=env if env is not None else {},
                      now_ms=NOW_MS, agents_dir=str(FIX_AGENTS))
    return code, out.getvalue(), err.getvalue()


ONELINE_RE = re.compile(r"^KPI \(estimate, list-price USD\): spared \$\d+\.\d\d \(\d+% of all-Opus "
                        r"\$\d+\.\d\d\) \| waste \$\d+\.\d\d \(\d+%\) \| architect \$\d+\.\d\d \(\d+%\)$")


class OutputTests(unittest.TestCase):
    def test_default_render(self):
        code, out, err = run_main(["--project", PROJECT, "--prices", str(HERE / "kpi_prices.json")])
        self.assertEqual((code, err), (0, ""))
        self.assertIn("ESTIMATE", out)
        for line in K.FOOTER:
            self.assertIn(line, out.splitlines())
        self.assertEqual(K.FOOTER[0], "* Estimate assumes Opus would have used the same token counts as "
                         "the cheaper model; real Opus runs differ, so this likely overstates savings.")
        self.assertIn("2 run(s)", out)
        self.assertIn("Fake run A", out)
        self.assertNotIn("Fake plan root", out)
        self.assertIn("0:02:24", out)  # GLM active time
        self.assertIn("Haiku tok", out)
        self.assertNotIn("1:02:05", out)
        self.assertIn("server stats, all sessions in window (cross-check)", out)
        # stats: opus 1M input * $4 = $4.00 ; sonnet 100k out*10 + 1M cache.read*0.1 = $1.10
        self.assertIn("$4.00", out)
        self.assertIn("$1.10", out)

    def test_oneline_run(self):
        code, out, err = run_main(["--project", PROJECT, "--run", "ses_archA", "--oneline"])
        self.assertEqual((code, err), (0, ""))
        line = out.strip()
        self.assertRegex(line, ONELINE_RE)
        # all_opus 0.29244 ; spared 0.12534 (43%) ; waste 0 ; architect 0.08004 (27%)
        self.assertEqual(line, "KPI (estimate, list-price USD): spared $0.13 (43% of all-Opus $0.29) "
                               "| waste $0.00 (0%) | architect $0.08 (27%)")

    def test_this_run(self):
        code, out, _ = run_main(["--project", PROJECT, "--this-run", "--oneline"],
                                env={"OPENCODE_SESSION_ID": "ses_archB"})
        self.assertEqual(code, 0)
        self.assertRegex(out.strip(), ONELINE_RE)

    def test_this_run_errors(self):
        code, out, err = run_main(["--project", PROJECT, "--this-run", "--oneline"], env={})
        self.assertEqual(code, 2)
        self.assertEqual(out, "")
        self.assertTrue(err.startswith("token_kpi: error: "))
        self.assertIn("OPENCODE_SESSION_ID", err)
        code, out, err = run_main(["--project", PROJECT, "--this-run"],
                                  env={"OPENCODE_SESSION_ID": "ses_planC"})
        self.assertEqual(code, 2)
        self.assertIn("not a lead run", err)

    def test_oneline_requires_run(self):
        code, out, err = run_main(["--project", PROJECT, "--oneline"])
        self.assertEqual(code, 2)
        self.assertEqual(out, "")
        self.assertIn("--oneline", err)

    def test_error_prints_no_partial_table(self):
        bad = FixtureApi()
        bad.index = dict(bad.index)
        del bad.index["experimental.session.stats|project=proj_test"]
        with self.assertRaises(AssertionError):
            run_main(["--project", PROJECT], api=bad)
        api = MemApi([sess("ses_r", None, "architect", "claude-agent", "opus")],
                     stats={"data": {}})
        code, out, err = run_main(["--project", PROJECT], api=api)
        self.assertEqual((code, out), (2, ""))
        self.assertIn("data.models", err)

    def test_date_filter_and_last(self):
        code, out, _ = run_main(["--project", PROJECT, "--last", "1"])
        self.assertEqual(code, 0)
        self.assertIn("1 run(s)", out)
        self.assertIn("Fake run B", out)
        self.assertNotIn("Fake run A", out)
        code, out, err = run_main(["--project", PROJECT, "--from", "2999-01-01"])
        self.assertEqual(code, 0)
        self.assertIn("0 run(s)", out)
        code, out, err = run_main(["--project", PROJECT, "--to", "2026-01-01"])
        self.assertEqual(code, 2)

    def test_step_cap_frontmatter_parse(self):
        self.assertEqual(K.agent_step_cap(FIX_AGENTS, "capped-worker"), 3)
        self.assertIsNone(K.agent_step_cap(FIX_AGENTS, "uncapped-worker"))
        self.assertIsNone(K.agent_step_cap(FIX_AGENTS, "../evil"))
        self.assertIsNone(K.agent_step_cap(None, "capped-worker"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
