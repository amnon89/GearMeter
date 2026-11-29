#!/usr/bin/env python3
"""Pins tools/agent/control_setup.py against a fake gh (no network)."""
import json
import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import control_setup as C  # noqa: E402


class FakeGh:
    def __init__(self, issues=None):
        self.issues = dict(issues or {})  # number -> (title, state)
        self.calls = []

    def __call__(self, argv):
        self.calls.append(argv)
        if argv[:2] == ["label", "create"]:
            return ""
        if argv[:2] == ["issue", "view"]:
            n = int(argv[2])
            if n not in self.issues:
                raise RuntimeError("not found")
            t, s = self.issues[n]
            return json.dumps({"title": t, "state": s})
        if argv[:2] == ["issue", "list"]:
            return json.dumps([{"number": n, "title": t} for n, (t, s) in self.issues.items() if s == "OPEN"])
        if argv[:2] == ["issue", "create"]:
            n = max(self.issues, default=40) + 1
            self.issues[n] = (argv[argv.index("--title") + 1], "OPEN")
            return "https://github.com/amnon89/GearMeter/issues/%d\n" % n
        raise AssertionError(argv)

    def n(self, kind):
        return sum(1 for c in self.calls if c[:2] == kind)


class T(unittest.TestCase):
    def cfg(self, number=None):
        d = tempfile.mkdtemp()
        p = os.path.join(d, "poller.json")
        with open(p, "w", encoding="utf-8") as f:
            json.dump({"repo": "amnon89/GearMeter", "poll_s": 90, "control_issue": number}, f)
        return p

    def read(self, p):
        with open(p, encoding="utf-8") as f:
            return json.load(f)

    def test_creates_labels_and_issue_and_records_number(self):
        p, gh = self.cfg(), FakeGh()
        self.assertEqual(C.setup(p, gh), 41)
        self.assertEqual(self.read(p)["control_issue"], 41)
        self.assertEqual(self.read(p)["poll_s"], 90)
        names = sorted(c[2] for c in gh.calls if c[:2] == ["label", "create"])
        self.assertEqual(names, ["pause", "stop-all"])
        self.assertTrue(all("--force" in c for c in gh.calls if c[:2] == ["label", "create"]))

    def test_rerun_is_idempotent(self):
        p, gh = self.cfg(), FakeGh()
        C.setup(p, gh)
        C.setup(p, gh)
        self.assertEqual(gh.n(["issue", "create"]), 1)
        self.assertEqual(self.read(p)["control_issue"], 41)

    def test_finds_existing_issue_by_title_when_config_empty(self):
        p, gh = self.cfg(), FakeGh({7: (C.TITLE, "OPEN")})
        self.assertEqual(C.setup(p, gh), 7)
        self.assertEqual(gh.n(["issue", "create"]), 0)

    def test_closed_configured_issue_is_replaced(self):
        p, gh = self.cfg(7), FakeGh({7: (C.TITLE, "CLOSED")})
        self.assertEqual(C.setup(p, gh), 8)
        self.assertEqual(self.read(p)["control_issue"], 8)


if __name__ == "__main__":
    unittest.main()
