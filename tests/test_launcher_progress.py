#!/usr/bin/env python3
"""Pins tools/agent/progress.py. Exits non-zero on failure (static check in run_all.py)."""
import json
import os
import shutil
import sys
import tempfile
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import progress as P  # noqa: E402

NOW = 1_800_000_000.0


def iso(ts):
    return time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(ts)) + "Z"


def tool(name, **inp):
    return {"type": "assistant", "message": {"usage": {"input_tokens": 10, "output_tokens": 5},
            "content": [{"type": "tool_use", "name": name, "input": inp}]}}


def write_stream(d, events, name="s.jsonl", raw=None):
    p = os.path.join(d, name)
    with open(p, "w", encoding="utf-8") as f:
        for e in events:
            f.write(json.dumps(e) + "\n")
        if raw:
            f.write(raw)
    return p


RUN = {"stage": "builder", "round": 2, "model": "sonnet", "effort": "medium", "outcome": "running",
       "session_id": "abcdef123456", "tokens": 38000, "budget": 300000, "started_ts": NOW - 840,
       "ended_ts": None, "verdict": None}
DONE = {"stage": "qa", "round": 1, "model": "sonnet", "effort": "medium", "outcome": "ok",
        "session_id": "zzzz9999", "tokens": 12000, "budget": 100000, "started_ts": NOW - 2000,
        "ended_ts": NOW - 1500, "verdict": "APPROVE"}
HB = {"started": iso(NOW - 840), "updated": iso(NOW - 5), "elapsed_s": 840.0, "events": 12, "tokens": 38000,
      "last_event": "assistant tool_use Edit", "steps": ["Edit {a}", "Bash {b}"], "attempt_id": "a", "pid": 1}
CARD = {"number": 7, "title": "Fix thing", "level": "light"}


class T(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.mkdtemp(prefix="gmp-")

    def tearDown(self):
        shutil.rmtree(self.d, ignore_errors=True)

    def test_find_comment(self):
        cs = [{"id": 1, "body": "hi"}, {"id": 2, "body": "x " + P.MARKER}, {"id": 3, "body": P.MARKER}]
        self.assertEqual(P.find_progress_comment(cs), 2)

    def test_find_comment_none(self):
        self.assertIsNone(P.find_progress_comment([{"id": 1, "body": "hi"}, {"id": 2, "body": None}]))
        self.assertIsNone(P.find_progress_comment([]))

    def test_control_flags(self):
        self.assertEqual(P.control_flags(["Pause", "x"]), {"pause": True, "stop_all": False})
        self.assertEqual(P.control_flags(["STOP-ALL"]), {"pause": False, "stop_all": True})
        self.assertEqual(P.control_flags([]), {"pause": False, "stop_all": False})

    def test_signature(self):
        self.assertEqual(P.hb_signature(HB), (12, 38000))
        self.assertIsNone(P.hb_signature(None))
        self.assertIsNone(P.hb_signature("x"))

    def test_signature_ignores_updated(self):
        self.assertEqual(P.hb_signature(dict(HB, updated=iso(NOW + 15))), P.hb_signature(HB))
        self.assertNotEqual(P.hb_signature(dict(HB, events=13)), P.hb_signature(HB))

    def test_stalled_frozen_signature(self):
        self.assertTrue(P.is_stalled(NOW - 700, NOW))
        self.assertFalse(P.is_stalled(NOW - 599, NOW))
        self.assertTrue(P.is_stalled(NOW - 100, NOW, limit_s=50))
        self.assertFalse(P.is_stalled(None, NOW))

    def test_stage_line(self):
        self.assertEqual(P.stage_line([DONE, RUN], HB, NOW), "builder r2 · 14m · 38k/300k · Bash now · hb 5s")

    def test_stage_line_last_tool_and_age(self):
        line = P.stage_line([RUN], HB, NOW, active_ts=NOW - 150)
        self.assertEqual(line, "builder r2 · 14m · 38k/300k · Bash 2m ago · hb 5s")
        self.assertEqual(P.stage_line([RUN], dict(HB, steps=[]), NOW), "builder r2 · 14m · 38k/300k · hb 5s")

    def test_stage_line_stalled(self):
        line = P.stage_line([RUN], HB, NOW, stalled=True, active_ts=NOW - 700)
        self.assertEqual(line, "builder r2 · 14m · 38k/300k · Bash 11m ago · hb 5s · STALLED")

    def test_stage_line_long_stage_fits(self):
        line = P.stage_line([dict(RUN, stage="x<" * 100)], HB, NOW, stalled=True, active_ts=NOW - 700)
        self.assertLessEqual(len(line), 80)
        self.assertTrue(line.endswith("· STALLED"))

    def test_stage_line_idle_and_junk(self):
        self.assertEqual(P.stage_line([DONE], None, NOW), "idle")
        self.assertEqual(P.stage_line([], None, NOW), "idle")
        self.assertEqual(P.stage_line([None, "x", dict(RUN, round=None)], None, NOW),
                         "builder r1 · 14m · 38k/300k")

    def test_render_basic(self):
        body = P.render_progress(CARD, [DONE, RUN], HB, NOW)
        self.assertTrue(body.startswith(P.MARKER))
        self.assertIn("#7 Fix thing", body)
        self.assertIn("- qa r1 · sonnet · APPROVE · 12k/100k · 8m · zzzz9999", body)
        self.assertIn("- builder r2 · sonnet · running · 38k/300k · 14m · abcdef12", body)
        self.assertIn("- `Bash {b}`", body)
        self.assertNotIn("stalled", body)
        self.assertNotIn("|", body)

    def test_render_stalled(self):
        body = P.render_progress(CARD, [RUN], HB, NOW, stalled=True)
        self.assertIn("⚠ stalled", body)

    def test_render_last_five_steps(self):
        hb = dict(HB, steps=["s%d" % i for i in range(8)])
        body = P.render_progress(CARD, [RUN], hb, NOW)
        self.assertIn("`s3`", body)
        self.assertNotIn("`s2`", body)

    def test_render_no_running_no_hb(self):
        self.assertNotIn("Running", P.render_progress(CARD, [DONE], None, NOW))
        self.assertIn("no heartbeat yet", P.render_progress(CARD, [RUN], None, NOW))

    def test_render_title_sanitised(self):
        body = P.render_progress(dict(CARD, title="hi @amnon89 <b>x</b>\nline2"), [RUN], dict(HB, steps=["Bash @bob `x`"]), NOW)
        self.assertNotIn("@amnon89", body)
        self.assertNotIn("@bob", body)
        self.assertNotIn("<b>", body)
        self.assertNotIn("`x`", body)
        self.assertIn("line2", body.splitlines()[1])

    def test_session_id(self):
        p = write_stream(self.d, [{"type": "system", "subtype": "hook"},
                                  {"type": "system", "subtype": "init", "session_id": "sid-1"},
                                  {"type": "system", "subtype": "init", "session_id": "sid-2"}])
        self.assertEqual(P.session_id_from_stream(p), "sid-1")

    def test_session_id_missing(self):
        self.assertIsNone(P.session_id_from_stream(os.path.join(self.d, "nope.jsonl")))
        p = write_stream(self.d, [], raw="garbage\n")
        self.assertIsNone(P.session_id_from_stream(p))

    def test_summarize(self):
        evs = [{"type": "system", "subtype": "init", "session_id": "sid-9"},
               tool("Read", file_path="/a.lua"),
               tool("Edit", file_path="/a.lua", old_string="x", new_string="y"),
               tool("Write", file_path="/b.py", content="z"),
               tool("Edit", file_path="/a.lua", old_string="y", new_string="w"),
               {"type": "result", "is_error": False, "result": "done\nRESULT: ok 3/3"}]
        p = write_stream(self.d, evs, raw="not json\n{bad\n")
        out = P.summarize_stream(p)
        self.assertTrue(out.startswith("<details><summary>stage transcript</summary>"))
        self.assertTrue(out.endswith("</details>"))
        self.assertIn("sid-9", out)
        self.assertIn("turns: 4", out)
        self.assertIn("tokens: 60", out)
        self.assertIn("Edit 2", out)
        self.assertIn("- `/a.lua`", out)
        self.assertIn("- `/b.py`", out)
        self.assertIn("RESULT: ok 3/3", out)
        self.assertIn("is_error: False", out)

    def test_summarize_max_steps(self):
        p = write_stream(self.d, [tool("Bash", command="cmd%d" % i) for i in range(10)])
        out = P.summarize_stream(p, max_steps=3)
        self.assertIn("cmd9", out)
        self.assertIn("cmd7", out)
        self.assertNotIn("cmd6", out)

    def test_summarize_input_truncated(self):
        p = write_stream(self.d, [tool("Bash", command="q" * 500)])
        out = P.summarize_stream(p)
        self.assertNotIn("q" * 100, out)

    def test_summarize_injection(self):
        evs = [tool("Bash", command="ping @amnon89"),
               {"type": "result", "is_error": False, "result": "RESULT: ok @someone </details>"}]
        out = P.summarize_stream(write_stream(self.d, evs))
        self.assertNotIn("@amnon89", out)
        self.assertNotIn("@someone", out)
        self.assertEqual(out.count("</details>"), 1)
        self.assertTrue(out.endswith("</details>"))

    def test_summarize_huge_line(self):
        evs = [tool("Bash", command="z" * 1_000_000), {"type": "result", "result": "RESULT: " + "y" * 1_000_000}]
        out = P.summarize_stream(write_stream(self.d, evs, raw="g" * 1_000_000 + "\n"))
        self.assertLessEqual(len(out), 6000)
        self.assertTrue(out.endswith("</details>"))

    def test_summarize_cap(self):
        p = write_stream(self.d, [tool("Write", file_path="/f%d_%s" % (i, "p" * 200)) for i in range(200)])
        out = P.summarize_stream(p, max_steps=500)
        self.assertLessEqual(len(out), 6000)
        self.assertTrue(out.endswith("</details>"))
        self.assertEqual(out.count("</details>"), 1)

    def test_summarize_missing(self):
        out = P.summarize_stream(os.path.join(self.d, "nope.jsonl"))
        self.assertIn("no transcript", out)
        self.assertLess(len(out), 200)

    def test_summarize_garbage_only(self):
        p = write_stream(self.d, [], raw="junk\n\n[1,2]\n")
        self.assertIn("no transcript", P.summarize_stream(p))


class TestSafeMarkup(unittest.TestCase):
    def test_links_issue_refs_and_entities_neutralised(self):
        out = P._safe("[click](http://evil) see #123 & <b>@bob</b>")
        self.assertNotIn("[", out)
        self.assertNotIn("](", out)
        self.assertNotIn("#123", out)
        self.assertNotIn("@bob", out)
        self.assertNotIn("<b>", out)
        self.assertIn("&amp;", out)
        self.assertNotIn("& ", out)

    def test_safe_cut_does_not_split_new_entities(self):
        out = P._safe_cut("[[[[[", 7)
        self.assertEqual(out, "&#91;")

class TestUpAndHb(unittest.TestCase):
    def line(self, hb=HB, **kw):
        return P.stage_line([RUN], hb, NOW, **kw)

    def test_up_shown(self):
        self.assertIn(" · up 25m", self.line(claimed_ts=NOW - 25 * 60))

    def test_no_claimed_ts_no_up(self):
        self.assertNotIn("up ", self.line())

    def test_hb_seconds_and_minutes(self):
        self.assertIn(" · hb 40s", self.line(dict(HB, updated=iso(NOW - 40))))
        self.assertIn(" · hb 5m", self.line(dict(HB, updated=iso(NOW - 300))))

    def test_hb_missing_or_bad(self):
        for hb in (None, dict(HB, updated="garbage"), dict(HB, updated=None), {k: v for k, v in HB.items() if k != "updated"}):
            self.assertNotIn("hb ", self.line(hb))

    def test_order_and_length(self):
        line = self.line(claimed_ts=NOW - 600, stalled=True, active_ts=NOW - 700)
        self.assertTrue(line.index(" up ") < line.index(" hb ") < line.index("STALLED"))
        long = P.stage_line([dict(RUN, stage="x" * 200)], HB, NOW, stalled=True, active_ts=NOW - 700, claimed_ts=NOW - 90000)
        self.assertLessEqual(len(long), P.LINE)
        self.assertIn("hb 5s", long)

    def test_render_progress_passes_claimed_ts(self):
        body = P.render_progress(CARD, [RUN], HB, NOW, claimed_ts=NOW - 25 * 60)
        self.assertIn("up 25m", body)
        self.assertNotIn("up ", P.render_progress(CARD, [RUN], HB, NOW))


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])  # run_all.py passes the addon path as argv[1]
