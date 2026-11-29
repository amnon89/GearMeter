#!/usr/bin/env python3
"""Pins tools/agent/control_setup.py against a fake gh (no network)."""
import json
import os
import re
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
REAL_CFG = os.path.join(HERE, "..", "tools", "agent", "poller.json")
REPO = "amnon89/GearMeter"
MUTATING = (["label", "create"], ["issue", "create"])
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import control_setup as C  # noqa: E402


class FakeGh:
    def __init__(self, issues=None):
        self.issues = dict(issues or {})  # number -> (title, state)
        self.calls = []

    def __call__(self, argv):
        self.calls.append(argv)
        if argv[:2] != ["issue", "create"] and argv[:2] != ["label", "create"]:
            assert argv[argv.index("--repo") + 1] == REPO, argv
        if argv[:2] == ["label", "create"]:
            assert argv[argv.index("--repo") + 1] == REPO, argv
            return ""
        if argv[:2] == ["issue", "view"]:
            assert argv[argv.index("--json") + 1] == "state,title", argv
            n = int(argv[2])
            if n not in self.issues:
                raise RuntimeError("not found")
            t, s = self.issues[n]
            return json.dumps({"title": t, "state": s})
        if argv[:2] == ["issue", "list"]:
            assert argv[argv.index("--state") + 1] == "open", argv
            assert argv[argv.index("--search") + 1] == '"%s" in:title' % C.TITLE, argv
            assert argv[argv.index("--json") + 1] == "number,title", argv
            return json.dumps([{"number": n, "title": t} for n, (t, s) in self.issues.items() if s == "OPEN"])
        if argv[:2] == ["issue", "create"]:
            assert argv[argv.index("--repo") + 1] == REPO, argv
            assert argv[argv.index("--title") + 1] == C.TITLE, argv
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

    def test_open_issue_with_wrong_title_is_not_reused(self):
        p, gh = self.cfg(7), FakeGh({7: ("Something else", "OPEN")})
        self.assertEqual(C.setup(p, gh), 8)
        self.assertEqual(gh.n(["issue", "create"]), 1)

    def test_dry_run_writes_nothing_and_does_not_mutate(self):
        p, gh = self.cfg(), FakeGh()
        before = open(p, "rb").read()
        msgs = []
        C.setup(p, gh, dry_run=True, out=msgs.append)
        self.assertEqual(open(p, "rb").read(), before)
        self.assertEqual([c for c in gh.calls if c[:2] in MUTATING], [])
        self.assertTrue(msgs and all(m.startswith("dry-run:") for m in msgs))

    def real_fixture(self):
        d = tempfile.mkdtemp()
        p = os.path.join(d, "poller.json")
        with open(REAL_CFG, "rb") as f:
            raw = f.read()
        # the committed file carries this install's control_issue; start from the unset format
        raw = re.sub(rb'"control_issue": \d+', b'"control_issue": null', raw)
        with open(p, "wb") as f:
            f.write(raw)
        return p

    def test_output_matches_committed_format_and_rerun_is_byte_identical(self):
        p, gh = self.real_fixture(), FakeGh()
        orig = open(p, "rb").read()
        self.assertEqual(self.read(p)["control_issue"], None)
        C.setup(p, gh)
        out1 = open(p, "rb").read()
        self.assertEqual(out1, orig.replace(b'"control_issue": null', b'"control_issue": 41'))
        C.setup(p, gh)
        self.assertEqual(open(p, "rb").read(), out1)

    def test_output_is_lf_only_no_bom_two_space_indent(self):
        p = self.real_fixture()
        C.setup(p, FakeGh())
        raw = open(p, "rb").read()
        self.assertNotIn(b"\r", raw)
        self.assertFalse(raw.startswith(b"\xef\xbb\xbf"))
        self.assertTrue(raw.endswith(b"}\n") and not raw.endswith(b"\n\n"))
        self.assertIn(b'\n  "repo": ', raw)


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])  # run_all.py passes the addon path as argv[1]
