#!/usr/bin/env python3
"""Pins tools/agent/poller_merge.py: the serial Done merge queue (rebase, full suite, merge)."""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller_merge as M  # noqa: E402
import test_launcher_poller as TP  # noqa: E402

OK = "60/60 regression tests passed.\n\n-- static checks --\n\nAll clear.\n"


class QDeps(TP.FakeDeps):
    def __init__(self):
        super().__init__()
        self.suite_calls, self.suite_out, self.rebase_fail, self.diff_out = [], {}, set(), {}

    def suite(self, cwd):
        self.suite_calls.append(cwd)
        out = self.suite_out.get(cwd, (0, OK))
        return out

    def gh(self, argv):
        r = super().gh(argv)
        if list(argv)[:2] == ["pr", "merge"]:  # a merged PR is no longer open
            self.open_prs.pop(int(argv[2]) - 200)
            for c in self.board.cards:  # "Closes #n" closes the issue
                if ("agent/%d-x" % c["number"]) not in self.open_prs:
                    c["state"] = "closed"
        return r

    def git(self, argv, cwd):
        if "rebase" in argv and "--abort" not in argv and cwd in self.rebase_fail:
            self.git_calls.append((list(argv), cwd))
            return 1, "CONFLICT (content): Merge conflict in x"
        if "diff" in argv and cwd in self.diff_out:
            self.git_calls.append((list(argv), cwd))
            return 0, self.diff_out[cwd]
        return super().git(argv, cwd)


class Base(TP.Base):
    def setUp(self):
        super().setUp()
        self.deps = QDeps()
        self.p.deps = self.deps
        self.deps.board = self.board
        self.p.cfg.update(merge_on_done=True, merge_queue=True)

    def wt(self, n):
        return os.path.join("AGENT_REPO", "wt", "card-%d" % n)

    def done(self, n, **cs):
        self.board.cards.append(TP.mkcard(n, status="Done"))
        self.deps.open_prs.append("agent/%d-x" % n)
        self.p.state["cards"][str(n)] = dict({"number": n, "active": False, "slug": "x", "bundle": "b",
                                              "branch": "agent/%d-x" % n, "round": 1, "attempts": 0,
                                              "goal": "g", "scope": ["f"], "acceptance": "a",
                                              "model": "sonnet", "effort": "medium", "stage": "reviewer",
                                              "history": [], "verified_y": 60, "tier": "medium",
                                              "est_tokens": 50000, "item_id": "I%d" % n}, **cs)

    def merges(self):
        return [a for a in self.deps.gh_calls if a[:2] == ["pr", "merge"]]


class TestQueue(Base):
    def test_two_done_cards_merge_in_order_one_per_tick(self):
        self.done(3)
        self.done(2)
        self.tick()
        self.assertEqual(len(self.merges()), 1)
        self.tick()
        self.assertEqual(len(self.merges()), 2)
        evs = [e for e in self.ledger() if e["event"] == "merged_on_done"]
        self.assertEqual([e["card"] for e in evs], [2, 3])
        self.assertEqual(self.deps.suite_calls, [self.wt(2), self.wt(3)])
        self.assertEqual(self.p.state["merge_queue"], [])
        self.assertTrue(any("--force-with-lease" in c[0] for c in self.deps.git_calls))

    def test_second_fails_after_first_lands_sent_back_queue_continues(self):
        self.done(1)
        self.done(2)
        self.done(3)
        self.deps.suite_out[self.wt(2)] = (1, "58/60 regression tests passed.\nFAIL: run9\n")
        self.tick()
        self.tick()
        self.assertEqual(self.board.card(2)["status"], "In progress")
        self.assertTrue(self.cs(2)["active"])
        self.assertIn("Debugger task", self.cs(2)["findings"])
        self.assertIn("FAIL: run9", self.cs(2)["findings"])
        self.assertEqual(self.job(2, "builder")["stage"], "builder")
        self.assertIn("merge_queue_fail", [e["event"] for e in self.ledger()])
        self.tick()
        self.assertEqual([e["card"] for e in self.ledger() if e["event"] == "merged_on_done"], [1, 3])

    def test_conflict_aborts_rebase_and_sends_back(self):
        self.done(4)
        self.deps.rebase_fail.add(self.wt(4))
        self.tick()
        self.assertTrue(any("--abort" in c[0] for c in self.deps.git_calls))
        self.assertEqual(self.merges(), [])
        self.assertEqual(self.deps.suite_calls, [])
        self.assertEqual(self.board.card(4)["status"], "In progress")
        self.assertIn("conflicted", self.cs(4)["findings"])

    def test_lock_held_stays_queued_and_retries(self):
        self.done(5)
        self.deps.suite_out[self.wt(5)] = (2, "validation lock held")
        self.tick()
        self.assertEqual(self.merges(), [])
        self.assertEqual([e["n"] for e in self.p.state["merge_queue"]], [5])
        self.assertEqual(self.board.card(5)["status"], "Done")
        del self.deps.suite_out[self.wt(5)]
        self.tick()
        self.assertEqual(len(self.merges()), 1)

    def test_count_rules(self):
        f = M.MergeMixin._suite_problem
        self.assertIsNone(f(0, OK, 60))
        self.assertIsNone(f(0, OK, 0))
        self.assertIn("mismatch", f(0, "59/60 regression tests passed.\nAll clear.", 0))
        self.assertIn("lost tests", f(0, "59/59 regression tests passed.\nAll clear.", 60))
        self.assertIn("no 'X/Y", f(0, "All clear.", 0))
        self.assertIn("not clean", f(0, "60/60 regression tests passed.\n", 0))
        self.assertIn("not clean", f(1, OK, 0))

    def test_extra_tests_pass_and_short_suite_sent_back(self):
        self.done(6)
        self.deps.suite_out[self.wt(6)] = (0, "59/59 regression tests passed.\nAll clear.\n")
        self.tick()
        self.assertEqual(self.merges(), [])
        self.assertIn("lost tests", self.cs(6)["findings"])

    MAIN_DIFF = "A\ttests/run61.lua\nA\ttests/run62.lua\nA\ttests/harness2.lua\nM\ttests/run3.lua\n"

    def test_y_must_equal_verified_plus_tests_added_on_main(self):
        self.done(10)
        self.deps.diff_out[self.wt(10)] = self.MAIN_DIFF
        self.deps.suite_out[self.wt(10)] = (0, "62/62 regression tests passed.\nAll clear.\n")
        self.tick()
        self.assertEqual(len(self.merges()), 1)
        diffs = [c[0] for c in self.deps.git_calls if "diff" in c[0]]
        self.assertTrue(diffs and "HEAD...origin/main" in diffs[0])

    def test_y_not_counting_main_tests_sent_back(self):
        self.done(11)
        self.deps.diff_out[self.wt(11)] = self.MAIN_DIFF
        self.deps.suite_out[self.wt(11)] = (0, "61/61 regression tests passed.\nAll clear.\n")
        self.tick()
        self.assertEqual(self.merges(), [])
        self.assertIn("expected Y=62", self.cs(11)["findings"])

    def test_y_above_expected_sent_back(self):
        self.done(12)
        self.deps.suite_out[self.wt(12)] = (0, "61/61 regression tests passed.\nAll clear.\n")
        self.tick()
        self.assertEqual(self.merges(), [])
        self.assertIn("unexpected", self.cs(12)["findings"])

    def test_lock_held_retry_keeps_tests_added_on_main(self):
        # tick 1: main added 2 tests, rebase succeeds, lock held. tick 2: branch already rebased, so the
        # diff is empty; expected Y must still be 60 + 2, not 60.
        self.done(13)
        self.deps.diff_out[self.wt(13)] = self.MAIN_DIFF
        self.deps.suite_out[self.wt(13)] = (2, "validation lock held")
        self.tick()
        self.assertEqual(self.merges(), [])
        self.assertEqual([e["n"] for e in self.p.state["merge_queue"]], [13])
        self.deps.diff_out[self.wt(13)] = ""
        self.deps.suite_out[self.wt(13)] = (0, "62/62 regression tests passed.\nAll clear.\n")
        self.tick()
        self.assertEqual(len(self.merges()), 1)
        self.assertNotIn("merge_queue_fail", [e["event"] for e in self.ledger()])
        self.assertEqual(self.board.card(13)["status"], "Done")

    def test_tests_added_counts_net_run_lua(self):
        f = M.MergeMixin._tests_added
        self.assertEqual(f(self.MAIN_DIFF), 2)
        self.assertEqual(f("A\ttests/run70.lua\nD\ttests/run9.lua\n"), 0)
        self.assertEqual(f(""), 0)

    def test_post_push_gate_wait_defers_merge_without_rerunning_suite(self):
        import json
        self.done(8)
        seq = [{"action": "merge", "reasons": []}, {"action": "wait", "reasons": ["CI"]},
               {"action": "merge", "reasons": []}]
        self.deps.gate = lambda pr, cwd: (0, json.dumps(seq.pop(0)))
        self.tick()
        self.assertEqual(self.merges(), [])
        self.assertEqual(len(self.deps.suite_calls), 1)
        self.tick()
        self.assertEqual(len(self.merges()), 1)
        self.assertEqual(len(self.deps.suite_calls), 1)

    def test_merge_failures_are_capped_then_blocked(self):
        self.done(9)
        self.deps.gh = lambda argv: (1, "boom") if list(argv)[:2] == ["pr", "merge"] else TP.FakeDeps.gh(self.deps, argv)
        for _ in range(M.MAX_TRIES + 2):
            self.tick()
        self.assertEqual(self.board.card(9)["status"], "Blocked")
        self.assertEqual(len(self.deps.suite_calls), M.MAX_TRIES)
        self.assertEqual(self.p.state["merge_queue"], [])

    def test_realdeps_suite_returns_2_when_lock_held(self):
        import poller as PO
        seen = []
        d = PO.RealDeps(None)

        def run(argv, cwd=None):
            seen.append(argv[0])
            return (2, "") if argv[0] == "powershell" else (0, OK)
        d._run = run
        self.assertEqual(d.suite("wt")[0], 2)
        self.assertEqual(seen, ["powershell"])

    def test_verified_y_recorded_from_pipeline_suite_run(self):
        # no fixture verified_y: the Y comes from the builder's real suite run via the worker result
        self.claim(TP.mkcard(13))
        self.finish(13, "builder", test_tail="=== x ===\n60/60 regression tests passed.\n\n-- static checks --\n\nAll clear.\n")
        self.tick()
        cs = self.cs(13)
        self.assertEqual((cs["verified_y"], cs["verified_sha"], cs["stage"]), (60, "abc123", "reviewer"))
        self.finish(13, "reviewer", line="RESULT: CHANGES", verify=1,
                    test_tail="59/60 regression tests passed.\nFAILED -- see above.")
        self.tick()
        self.assertEqual(cs["verified_y"], 60)  # a failing run never overwrites the proof
        cs["active"] = False
        self.board.card(13)["status"] = "Done"
        self.deps.open_prs.append("agent/13-x")
        self.tick()
        self.assertEqual(len(self.merges()), 1)
        d = {}
        M.MergeMixin._note_verified_one(d, {"test_tail": OK, "verify_exit": 1})  # nonzero exit: not proof
        self.assertEqual(d, {})

    def test_no_verified_y_fails_closed(self):
        self.done(14, verified_y=None)
        self.tick()
        self.assertEqual(self.merges(), [])
        self.assertEqual(self.deps.suite_calls, [])
        self.assertEqual(self.board.card(14)["status"], "Blocked")
        self.assertIn("merge_queue_blocked", [e["event"] for e in self.ledger()])
        self.assertEqual(self.p.state["merge_queue"], [])

    def test_lock_held_forever_is_capped_and_queue_moves_on(self):
        self.done(15)
        self.done(16)
        self.deps.suite_out[self.wt(15)] = (2, "validation lock held")
        for _ in range(M.MAX_HELD):
            self.tick()
        self.assertEqual(self.board.card(15)["status"], "Blocked")
        self.assertEqual(self.merges(), [])
        self.tick()
        self.assertEqual([e["card"] for e in self.ledger() if e["event"] == "merged_on_done"], [16])

    def test_tests_added_ignores_python_tests(self):
        # run_all.py's Y is len(glob tests/run*.lua); its .py checks gate 'All clear.' only
        self.assertEqual(M.MergeMixin._tests_added("A\ttests/test_launcher_poller_merge.py\nA\ttests/run61.lua\n"), 1)

    @unittest.skipUnless(sys.platform == "win32", "PowerShell lock probe")
    def test_lock_probe_ignores_stale_lock(self):
        import subprocess
        import tempfile
        import time
        import poller as PO
        with tempfile.TemporaryDirectory() as d:
            lp = os.path.join(d, "validation.lock")

            def probe():
                return subprocess.run(PO.RealDeps.lock_check_cmd(lp), capture_output=True, timeout=60).returncode
            self.assertEqual(probe(), 0)  # no file
            with open(lp, "w") as f:
                f.write("{not json")
            self.assertEqual(probe(), 2)  # fresh corrupt file: a deploy may be mid-write
            old = time.time() - 3600
            os.utime(lp, (old, old))
            self.assertEqual(probe(), 0)  # stale corrupt file: not held
            with open(lp, "w") as f:
                f.write('{"task": "t1", "branch": "b", "files": [], "acquiredAt": "2026-01-01T00:00:00Z"}')
            os.utime(lp, (old, old))
            self.assertEqual(probe(), 2)  # a readable lock is held however old

    def test_queue_off_keeps_direct_merge(self):
        self.p.cfg["merge_queue"] = False
        self.done(7)
        self.tick()
        self.assertEqual(len(self.merges()), 1)
        self.assertEqual(self.deps.suite_calls, [])


if __name__ == "__main__":
    unittest.main()
