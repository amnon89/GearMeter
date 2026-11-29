#!/usr/bin/env python3
"""Pins the poller split: claim handlers live in poller_claim.ClaimMixin (behavior is covered by
test_launcher_poller.py)."""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402
import poller_claim as M  # noqa: E402


class TestSplit(unittest.TestCase):
    def test_handlers_live_in_module(self):
        for name in ("_claim", "_claim_one", "_claim_setup"):
            self.assertIn(name, vars(M.ClaimMixin))
            self.assertNotIn(name, vars(PO.Poller))
            self.assertIs(getattr(PO.Poller, name), getattr(M.ClaimMixin, name))
        self.assertIs(PO.slugify, M.slugify)


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
