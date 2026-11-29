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


class _Board:
    def __init__(self):
        self.set = []

    def set_status(self, item_id, status):
        self.set.append((item_id, status))


def _stub(closed, open_prs, state):
    claimed, said = [], []

    class Stub:
        cfg = {"repo": "r", "owner": "o"}
        pol = PO.P.load_policy() if hasattr(PO.P, "load_policy") else None
        board = _Board()
        _spent = lambda self, s: 0
        _claim_one = lambda self, c: claimed.append(c["number"])
        _save_state = lambda self: None
        say = lambda self, n, t, mention=False: said.append((n, t))
        ledger = lambda self, *a, **k: None
        active = lambda self: {}

        def gh_json(self, argv, default):
            if "issue" in argv:
                return [{"number": n} for n in closed]
            return [{"headRefName": "agent/%d-x" % n} for n in open_prs]

    s = Stub()
    s.state = state
    return s, claimed, said


class TestDependencyRelease(unittest.TestCase):
    def _card(self, n, status, deps, scope):
        return {"number": n, "item_id": "i%d" % n, "status": status, "state": "open", "author": "o",
                "goal": "g", "scope": scope, "acceptance": "python tests/x.py", "tier": "light", "level": "light",
                "model": "sonnet", "effort": "medium", "est_tokens": 1, "depends_on": deps, "type": "feature"}

    def test_blocked_card_returns_to_ready_when_dependency_closes(self):
        s, _, _ = _stub([5], [], {"cards": {}, "dep_blocked": [7]})
        if s.pol is None:
            self.skipTest("no policy loader")
        M.ClaimMixin._claim(s, [self._card(7, "Blocked", [5], ["tests/a.py"])])
        self.assertIn(("i7", "Ready"), s.board.set)
        self.assertEqual(s.state["dep_blocked"], [])

    def test_blocked_card_stays_while_dependency_open(self):
        s, _, _ = _stub([], [], {"cards": {}, "dep_blocked": [7]})
        if s.pol is None:
            self.skipTest("no policy loader")
        M.ClaimMixin._claim(s, [self._card(7, "Blocked", [5], ["tests/a.py"])])
        self.assertEqual(s.board.set, [])

    def test_scope_locked_while_pr_open(self):
        s, claimed, _ = _stub([], [3], {"cards": {"3": {"number": 3, "active": False, "scope": ["tests/a.py"]}}})
        if s.pol is None:
            self.skipTest("no policy loader")
        M.ClaimMixin._claim(s, [self._card(8, "Ready", [], ["tests/a.py"])])
        self.assertEqual(claimed, [])
        s2, claimed2, _ = _stub([], [], {"cards": {"3": {"number": 3, "active": False, "scope": ["tests/a.py"]}}})
        M.ClaimMixin._claim(s2, [self._card(8, "Ready", [], ["tests/a.py"])])
        self.assertEqual(claimed2, [8])


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
