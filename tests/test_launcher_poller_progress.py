#!/usr/bin/env python3
"""Pins the poller split: progress handlers live in poller_progress.ProgressMixin (behavior is
covered by test_launcher_poller.py)."""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402
import poller_progress as M  # noqa: E402


class TestSplit(unittest.TestCase):
    def test_handlers_live_in_module(self):
        for name in ("_progress", "_progress_final", "_progress_body", "_write_progress", "_progress_one"):
            self.assertIn(name, vars(M.ProgressMixin))
            self.assertNotIn(name, vars(PO.Poller))
            self.assertIs(getattr(PO.Poller, name), getattr(M.ProgressMixin, name))
        self.assertEqual(PO.PROGRESS_MAX, M.PROGRESS_MAX)


import test_launcher_poller as TP  # noqa: E402
import worker as W  # noqa: E402


class TestLiveStageField(TP.Base):
    def hb(self, events, tokens=10, steps=("Edit {a}",)):
        W._atomic_json(W.hb_path(self.cfg["job_dir"], 1, "builder"),
                       {"attempt_id": self.cs(1)["attempt_id"], "events": events, "tokens": tokens,
                        "last_event": "e%d" % events, "steps": list(steps)})

    def last_stage(self):
        return [c for c in self.board.calls if c[0] == "field"][-1][3]

    def test_stage_field_shows_last_tool_then_ages_then_stalls(self):
        self.claim(TP.mkcard(1))
        self.hb(1)
        self.tick(0)
        self.assertIn("builder r1", self.last_stage())
        self.assertIn("Edit now", self.last_stage())
        self.tick(120)  # nothing changed: the field refreshes with the age, not stalled yet
        self.assertIn("Edit 2m ago", self.last_stage())
        self.assertNotIn("STALLED", self.last_stage())
        self.tick(600)  # past stall_s with the same signature
        self.assertIn("Edit 12m ago", self.last_stage())
        self.assertTrue(self.last_stage().endswith("STALLED"))
        self.hb(2, steps=("Bash {b}",))  # activity resumes
        self.tick(60)
        self.assertIn("Bash now", self.last_stage())
        self.assertNotIn("STALLED", self.last_stage())

    def test_stage_field_shows_up_since_claim_and_reclaim_resets(self):
        self.claim(TP.mkcard(1))
        t0 = self.cs(1)["claimed_ts"]
        self.assertEqual(t0, self.deps.t)
        self.hb(1)
        self.tick(0)
        self.assertIn("up 0s", self.last_stage())
        self.tick(300)
        self.assertIn("up 5m", self.last_stage())
        old = self.cs(1)
        old.pop("claimed_ts")  # state file from before this field existed
        self.hb(2)
        self.tick(60)
        self.assertNotIn("up ", self.last_stage())
        self.deps.t += 100
        self.p._claim_one(TP.mkcard(1))  # re-claim builds a fresh cs
        self.assertGreater(self.cs(1)["claimed_ts"], t0)

    def test_stage_field_shows_hb_age_through_progress_one(self):
        import time
        self.claim(TP.mkcard(1))
        upd = self.deps.t - 40
        W._atomic_json(W.hb_path(self.cfg["job_dir"], 1, "builder"),
                       {"attempt_id": self.cs(1)["attempt_id"], "events": 1, "tokens": 10, "last_event": "e",
                        "steps": ["Edit {a}"], "updated": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(upd))})
        self.tick(0)
        self.assertIn("hb 40s", self.last_stage())
        self.assertIn("up ", self.last_stage())
        self.tick(30)  # worker wrote nothing newer: the age grows
        self.assertIn("hb 70s", self.last_stage())


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
