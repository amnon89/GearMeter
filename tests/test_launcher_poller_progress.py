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


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
