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


class TestPromptBody(unittest.TestCase):
    CS = {"number": 27, "goal": "g", "scope": ["a.py"], "acceptance": "x", "round": 1}
    CFG = {"agent_python": "py", "owner": "o"}

    def _prompt(self, card, stage, cs=None):
        obj = type("P", (), {"cfg": self.CFG})()
        return M.StagesMixin.prompt(obj, cs or dict(self.CS), card, stage)

    def test_body_in_every_stage(self):
        for stage in ("builder", "reviewer", "proof"):
            p = self._prompt({"title": "t", "body": "Details: use the foo flag"}, stage)
            self.assertIn("Details: use the foo flag", p)

    def test_body_from_claim_state_fallback(self):
        cs = dict(self.CS, body="saved details")
        self.assertIn("saved details", self._prompt({"title": "t"}, "reviewer", cs))

    def test_empty_body_adds_nothing(self):
        self.assertNotIn("Card details", self._prompt({"title": "t", "body": ""}, "builder"))


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
