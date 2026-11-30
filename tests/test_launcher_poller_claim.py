#!/usr/bin/env python3
"""Pins the poller split: claim handlers live in poller_claim.ClaimMixin (behavior is covered by
test_launcher_poller.py)."""
import json
import os
import sys
import tempfile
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
        self.whys = []
        self.labels = []

    def add_label(self, n, name):
        self.labels.append(("add", n, name))

    def remove_label(self, n, name):
        self.labels.append(("remove", n, name))

    def set_status(self, item_id, status, why=None):
        self.set.append((item_id, status))
        if why is not None:
            self.set_why(item_id, why)

    def set_why(self, item_id, text):
        self.whys.append((item_id, text))


LEDGER_TS = "2026-01-01T10:00:00Z"
BLOCK_ERR = "dependency #5 is not closed: wait for it or remove it"


def _stub(closed, open_prs, events=(), not_planned=()):
    """Fake poller: gh lists `closed` (completed) / `not_planned` issues and `open_prs` agent PRs; the ledger is a
    real temp jsonl seeded with `events`."""
    claimed, said, ledger = [], [], []
    fd, path = tempfile.mkstemp(suffix=".jsonl")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        for ev in events:
            f.write(json.dumps(ev) + "\n")

    class Stub(M.ClaimMixin):
        cfg = {"repo": "r", "owner": "o", "ledger_path": path}
        pol = PO.P.load_policy()
        _spent = lambda self, s: 0
        now = 0
        _claim_one = lambda self, c: claimed.append(c["number"])
        _save_state = lambda self: None
        say = lambda self, n, t, mention=False: said.append((n, t))
        active = lambda self, desktop=False: {}

        def ledger(self, event, **kw):
            ledger.append(dict(kw, event=event))

        def gh_json(self, argv, default):
            if "issue" in argv:
                return ([{"number": n, "stateReason": "COMPLETED"} for n in closed]
                        + [{"number": n, "stateReason": "NOT_PLANNED"} for n in not_planned])
            return [{"headRefName": "agent/%d-x" % n} for n in open_prs]

    s = Stub()
    s.board = _Board()
    s.state = {"cards": {}}
    s.ledger_path = path
    return s, claimed, said, ledger


def _blocked_ev(card, errors=(BLOCK_ERR,), event="lint_blocked", ts=LEDGER_TS):
    return {"ts": ts, "event": event, "card": card, "errors": list(errors)}


class TestDependencyRelease(unittest.TestCase):
    def _card(self, n, status, deps, scope, since=LEDGER_TS, **kw):
        c = {"number": n, "item_id": "i%d" % n, "status": status, "state": "open", "author": "o",
             "goal": "g", "scope": scope, "acceptance": "python tests/x.py", "tier": "light", "level": "light",
             "model": "sonnet", "effort": "medium", "est_tokens": 1, "depends_on": deps, "type": "feature",
             "ready_since": since}
        c.update(kw)
        return c

    def tearDown(self):
        for p in getattr(self, "_paths", []):
            os.remove(p)

    def _run(self, cards, closed=(), open_prs=(), events=(), not_planned=()):
        s, claimed, said, ledger = _stub(closed, open_prs, events, not_planned)
        self._paths = getattr(self, "_paths", []) + [s.ledger_path]
        M.ClaimMixin._claim(s, cards)
        return s, claimed, said, ledger

    def test_policy_really_loads(self):
        self.assertIn("lock_units", PO.P.load_policy())

    def test_dep_only_block_released_when_dep_done(self):
        s, _, said, ledger = self._run([self._card(7, "Blocked", [5, 6], ["tests/a.py"])], closed=[5, 6],
                                       events=[_blocked_ev(7, [BLOCK_ERR, BLOCK_ERR.replace("#5", "#6")])])
        self.assertEqual(s.board.set, [("i7", "Ready")])
        self.assertEqual(said, [(7, "released: dependencies #5, #6 done")])
        self.assertEqual([e["event"] for e in ledger], ["dep_released"])

    def test_released_when_dependency_card_status_is_done(self):
        dep = self._card(5, "Done", [], ["tests/b.py"])
        s, _, _, _ = self._run([self._card(7, "Blocked", [5], ["tests/a.py"]), dep], events=[_blocked_ev(7)])
        self.assertEqual(s.board.set, [("i7", "Ready")])

    def test_legacy_lint_blocked_event_released(self):
        # event as the old poller wrote it: no "reason" field, full lint wording
        ev = {"ts": LEDGER_TS, "event": "lint_blocked", "card": 7, "errors": [BLOCK_ERR]}
        s, _, _, _ = self._run([self._card(7, "Blocked", [5], ["tests/a.py"])], closed=[5], events=[ev])
        self.assertEqual(s.board.set, [("i7", "Ready")])

    def test_stays_blocked_while_dependency_open(self):
        s, _, said, ledger = self._run([self._card(7, "Blocked", [5], ["tests/a.py"])], events=[_blocked_ev(7)])
        self.assertEqual((s.board.set, said, ledger), ([], [], []))

    def test_human_reblock_after_event_not_released(self):
        s, _, _, _ = self._run([self._card(7, "Blocked", [5], ["tests/a.py"], since="2026-01-01T11:00:00Z")],
                               closed=[5], events=[_blocked_ev(7)])
        self.assertEqual(s.board.set, [])

    def test_status_within_60s_of_event_still_released(self):
        s, _, _, _ = self._run([self._card(7, "Blocked", [5], ["tests/a.py"], since="2026-01-01T10:00:50Z")],
                               closed=[5], events=[_blocked_ev(7)])
        self.assertEqual(s.board.set, [("i7", "Ready")])

    def test_later_block_for_other_reason_not_released(self):
        evs = [_blocked_ev(7), _blocked_ev(7, event="failure", ts="2026-01-01T10:05:00Z")]
        s, _, _, _ = self._run([self._card(7, "Blocked", [5], ["tests/a.py"], since="2026-01-01T10:05:00Z")],
                               closed=[5], events=evs)
        self.assertEqual(s.board.set, [])

    def test_non_dependency_error_block_not_released(self):
        ev = _blocked_ev(7, [BLOCK_ERR, "missing field 'goal': fill it in on the card"])
        s, _, _, _ = self._run([self._card(7, "Blocked", [5], ["tests/a.py"])], closed=[5], events=[ev])
        self.assertEqual(s.board.set, [])

    def test_wont_do_dependency_stays_blocked_with_one_comment(self):
        s, _, said, _ = self._run([self._card(7, "Blocked", [5], ["tests/a.py"])], not_planned=[5],
                                  events=[_blocked_ev(7)])
        self.assertEqual(s.board.set, [])
        self.assertEqual(len(said), 1)
        self.assertIn("#5", said[0][1])
        M.ClaimMixin._claim(s, [self._card(7, "Blocked", [5], ["tests/a.py"])])  # next tick: no second comment
        self.assertEqual(len(said), 1)

    def test_new_dependency_block_records_reason_deps(self):
        s, _, _, ledger = self._run([self._card(7, "Ready", [5], ["tests/a.py"])])
        self.assertEqual(s.board.set, [("i7", "Blocked")])
        self.assertEqual(ledger[0]["event"], "lint_blocked")
        self.assertEqual(ledger[0]["reason"], "deps")
        self.assertEqual(ledger[0]["errors"], [BLOCK_ERR])

    def test_non_dependency_block_has_no_reason(self):
        _, _, _, ledger = self._run([self._card(7, "Ready", [5], ["tests/a.py"], goal="")])
        self.assertNotIn("reason", ledger[0])

    def test_scope_locked_while_pr_open(self):
        owner = self._card(3, "In review", [], ["tests/a.py"])
        _, claimed, _, _ = self._run([owner, self._card(8, "Ready", [], ["tests/a.py"])], open_prs=[3])
        self.assertEqual(claimed, [])
        _, claimed2, _, _ = self._run([owner, self._card(8, "Ready", [], ["tests/a.py"])], open_prs=[])
        self.assertEqual(claimed2, [8])

    def test_overlap_skip_sets_why_and_logs_once_across_ticks(self):
        s, claimed, _, ledger = _stub([], [])
        s.active = lambda desktop=False: {23: {"scope": ["tests/a.py"], "est_tokens": 1}}
        cards = [self._card(8, "Ready", [], ["tests/a.py"])]
        self._paths = getattr(self, "_paths", []) + [s.ledger_path]
        for _ in range(2):
            M.ClaimMixin._claim(s, cards)
        self.assertEqual(claimed, [])
        self.assertEqual(s.board.whys, [("i8", "Waiting: scope overlaps #23 (a.py)")] * 2)
        deferred = [e for e in ledger if e["event"] == "claim_deferred"]
        self.assertEqual(len(deferred), 1)
        self.assertEqual((deferred[0]["with"], deferred[0]["units"]), ([23], ["tests/a.py"]))

    def test_max_parallel_defers_once_and_sets_why(self):
        s, claimed, _, ledger = _stub([], [])
        s.active = lambda desktop=False: {n: {"scope": ["x/%d" % n], "est_tokens": 1} for n in range(90, 99)}
        cards = [self._card(8, "Ready", [], ["tests/a.py"])]
        self._paths = getattr(self, "_paths", []) + [s.ledger_path]
        for _ in range(2):
            M.ClaimMixin._claim(s, cards)
        self.assertEqual(claimed, [])
        self.assertTrue(s.board.whys[0][1].startswith("Waiting: max_parallel "), s.board.whys)
        self.assertEqual(len([e for e in ledger if e["event"] == "claim_deferred"]), 1)

    def test_redefer_after_state_change_logs_again(self):
        s, claimed, _, ledger = _stub([], [])
        busy = {23: {"scope": ["tests/a.py"], "est_tokens": 1}}
        s.active = lambda desktop=False: busy
        card = self._card(8, "Ready", [], ["tests/a.py"])
        self._paths = getattr(self, "_paths", []) + [s.ledger_path]
        M.ClaimMixin._claim(s, [card])
        M.ClaimMixin._claim(s, [dict(card, status="Blocked")])  # moved off Ready: entry forgotten
        M.ClaimMixin._claim(s, [card])
        self.assertEqual(len([e for e in ledger if e["event"] == "claim_deferred"]), 2)

    def test_stale_waiting_becomes_ready_next_tick(self):
        s, claimed, _, ledger = _stub([], [])
        s.active = lambda desktop=False: {}
        card = self._card(8, "Ready", [], ["tests/a.py"])
        self._paths = getattr(self, "_paths", []) + [s.ledger_path]
        s._defer_overlap(card, {"inflight": [{"number": 23, "scope": ["other/x.py"]}]})
        self.assertEqual(s.board.whys, [("i8", "Ready: next tick")])
        self.assertEqual(ledger, [])

    def test_claim_sets_in_progress_why(self):
        s, _, _, _ = _stub([], [])
        s.cfg = dict(s.cfg, job_dir="unused")
        s._claim_setup = lambda *a: None
        M.ClaimMixin._claim_one(s, self._card(8, "Ready", [], ["tests/a.py"], title="t", branch=None, model="sonnet"))
        self.assertEqual(s.board.whys, [("i8", "In progress: builder round 1")])

    def test_dependency_release_sets_released_why(self):
        s, _, _, _ = self._run([self._card(7, "Blocked", [5, 6], ["tests/a.py"])], closed=[5, 6],
                               events=[_blocked_ev(7, [BLOCK_ERR, BLOCK_ERR.replace("#5", "#6")])])
        self.assertEqual(s.board.whys, [("i7", "Released: dependencies #5, #6 done")])

    def test_lint_block_sets_why(self):
        s, _, _, _ = self._run([self._card(7, "Ready", [5], ["tests/a.py"])])
        self.assertEqual(s.board.whys, [("i7", "Blocked: dependency #5 not done")])
        s, _, _, _ = self._run([self._card(7, "Ready", [], ["tests/a.py"], goal="")])
        self.assertTrue(s.board.whys[0][1].startswith("Planning: missing field 'goal'"))  # #14: planner fills it
        self.assertEqual(s.board.set, [("i7", "Planning")])
        s, _, _, _ = self._run([self._card(7, "Ready", [], ["tests/a.py"], goal="", author="x")])
        self.assertTrue(s.board.whys[0][1].startswith("Blocked: lint — author is not the owner"))

    def test_own_open_pr_scope_does_not_block_rework(self):
        # a card with its own open PR is excluded by lint (open agent PR), but never by its own scope
        _, _, said, _ = self._run([self._card(8, "Ready", [], ["tests/a.py"])], open_prs=[8])
        self.assertNotIn("overlaps", " ".join(t for _, t in said))

    def test_dep_label_added_when_blocked_on_open_dep(self):
        s, _, _, _ = self._run([self._card(7, "Blocked", [5], ["tests/a.py"], labels=[])], events=[_blocked_ev(7)])
        self.assertEqual(s.board.labels, [("add", 7, "blocked:dep")])

    def test_dep_label_removed_when_deps_closed(self):
        s, _, _, _ = self._run([self._card(7, "Blocked", [5], ["tests/a.py"], labels=["blocked:dep"])], closed=[5])
        self.assertEqual(s.board.labels, [("remove", 7, "blocked:dep")])

    def test_dep_label_removed_when_not_blocked(self):
        s, _, _, _ = self._run([self._card(7, "Review", [5], ["tests/a.py"], labels=["blocked:dep"])])
        self.assertEqual(s.board.labels, [("remove", 7, "blocked:dep")])

    def test_dep_label_human_blocked_card_gets_label(self):
        # no lint_blocked ledger event: a human moved it to Blocked
        s, _, _, _ = self._run([self._card(7, "Blocked", [5], ["tests/a.py"], labels=["x"])])
        self.assertEqual(s.board.labels, [("add", 7, "blocked:dep")])

    def test_dep_label_no_api_call_when_unchanged(self):
        cards = [self._card(7, "Blocked", [5], ["tests/a.py"], labels=["blocked:dep"]),
                 self._card(8, "Ready", [], ["tests/b.py"], labels=[])]
        s, _, _, _ = self._run(cards)
        self.assertEqual(s.board.labels, [])

    def test_dep_label_kept_when_dep_closed_not_planned(self):
        # same rule as _claim: a not-planned dependency is not "closed", the card stays stuck and keeps the label
        s, _, _, _ = self._run([self._card(7, "Blocked", [5], ["tests/a.py"], labels=["blocked:dep"])],
                               not_planned=[5])
        self.assertEqual(s.board.labels, [])

    def test_dep_label_add_failure_logged_once(self):
        def boom(n, name):
            raise RuntimeError("label not found")
        s, _, _, ledger = self._run([self._card(7, "Blocked", [5], ["tests/a.py"], labels=[]),
                                     self._card(8, "Blocked", [5], ["tests/b.py"], labels=[])])
        s.board.add_label = boom
        s._dep_label_warned = False
        s._sync_dep_labels([self._card(7, "Blocked", [5], ["tests/a.py"], labels=[]),
                            self._card(8, "Blocked", [5], ["tests/b.py"], labels=[])])
        self.assertEqual([e["event"] for e in ledger if e["event"] == "dep_label_failed"], ["dep_label_failed"])


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
