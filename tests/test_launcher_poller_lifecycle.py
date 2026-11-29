#!/usr/bin/env python3
"""Pins the poller split: lifecycle handlers live in poller_lifecycle.LifecycleMixin (behavior is
covered by test_launcher_poller.py)."""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402
import poller_lifecycle as M  # noqa: E402


class TestSplit(unittest.TestCase):
    def test_handlers_live_in_module(self):
        for name in ("_control", "_paused", "_orphans", "_resume", "_wont_do", "_wont_do_one",
                     "_wont_do_cleanup", "_merge_done", "_merge_done_one", "_stop", "_handle_dragged",
                     "_reap", "_finish"):
            self.assertIn(name, vars(M.LifecycleMixin))
            self.assertNotIn(name, vars(PO.Poller))
            self.assertIs(getattr(PO.Poller, name), getattr(M.LifecycleMixin, name))
        self.assertEqual(PO.POLLER_ROOT, M.POLLER_ROOT)


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
