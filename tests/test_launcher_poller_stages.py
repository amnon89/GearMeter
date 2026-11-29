#!/usr/bin/env python3
"""Pins the poller split: stage handlers live in poller_stages.StagesMixin (behavior is covered by
test_launcher_poller.py)."""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402
import poller_stages as M  # noqa: E402


class TestSplit(unittest.TestCase):
    def test_handlers_live_in_module(self):
        for name in ("_collect", "_collect_one", "_record", "_running", "_new_entry", "_advance", "_failed",
                     "_block", "_publish", "prompt", "_accept_cmd", "_start"):
            self.assertIn(name, vars(M.StagesMixin))
            self.assertNotIn(name, vars(PO.Poller))
            self.assertIs(getattr(PO.Poller, name), getattr(M.StagesMixin, name))
        self.assertIs(PO.AGENT, M.AGENT)


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
