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


class TestClaimKeepsBody(unittest.TestCase):
    def test_body_saved_in_state_and_reaches_start(self):
        started = []

        class Stub:
            cfg = {"job_dir": os.path.join(HERE, "..", ".nonexistent-unused"), "source_repo": ".", "base_branch": "main"}
            state = {"cards": {}}
            now = 0
            deps = type("D", (), {"git": staticmethod(lambda argv, cwd: (0, ""))})()
            _owner_comments = lambda self, n, since: []
            _save_state = lambda self: None
            _start = lambda self, cs, card, stage: started.append((cs, card, stage))

        stub = Stub()
        card = {"number": 27, "item_id": "i", "goal": "g", "scope": ["a"], "acceptance": "x", "tier": "light",
                "est_tokens": 1, "model": "m", "effort": "e", "body": "Details here"}
        orig = os.makedirs
        os.makedirs = lambda *a, **k: None  # no filesystem side effects from the stub
        try:
            M.ClaimMixin._claim_setup(stub, card, {}, {"number": 27, "item_id": "i"}, "s", "agent/27-s", "b")
        finally:
            os.makedirs = orig
        self.assertEqual(started[0][0]["body"], "Details here")
        self.assertEqual(started[0][1]["body"], "Details here")


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
