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


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
