#!/usr/bin/env python3
"""Poller exits between cards when tools/agent/*.py changed, so run-poller.ps1 restarts it."""
import json
import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402


class TestSelfRestart(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.code = os.path.join(self.tmp.name, "code")
        os.makedirs(self.code)
        self.write("a.py", "x = 1\n")
        self.write("b.py", "y = 2\n")
        self.ledger = os.path.join(self.tmp.name, "ledger.jsonl")
        self.p = PO.Poller.__new__(PO.Poller)
        self.p.cfg = {"ledger_path": self.ledger}
        self.p.state = {"cards": {}}
        self.p.now = 0.0
        self.p.code_hash_start = self.p.code_hash(self.code)

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, name, text):
        with open(os.path.join(self.code, name), "w", encoding="utf-8") as f:
            f.write(text)

    def events(self):
        if not os.path.exists(self.ledger):
            return []
        with open(self.ledger, encoding="utf-8") as f:
            return [json.loads(line)["event"] for line in f]

    def test_unchanged_keeps_running(self):
        self.assertFalse(self.p.restart_due(self.code))
        self.assertEqual(self.events(), [])

    def test_changed_exits_between_cards(self):
        self.write("b.py", "y = 3\n")
        self.assertTrue(self.p.restart_due(self.code))
        self.assertEqual(self.events(), ["code_changed_restart"])

    def test_changed_mid_card_defers(self):
        self.write("a.py", "x = 9\n")
        self.p.state["cards"]["7"] = {"active": True, "number": 7}
        self.assertFalse(self.p.restart_due(self.code))
        self.assertEqual(self.events(), [])
        self.p.state["cards"]["7"]["active"] = False
        self.assertTrue(self.p.restart_due(self.code))

    def test_hash_is_sorted_and_ignores_non_py(self):
        h = self.p.code_hash(self.code)
        self.write("notes.txt", "hi")
        self.assertEqual(h, self.p.code_hash(self.code))


if __name__ == "__main__":
    unittest.main()
