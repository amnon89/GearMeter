#!/usr/bin/env python3
"""Pins the poller split: lifecycle handlers live in poller_lifecycle.LifecycleMixin (behavior is
covered by test_launcher_poller.py)."""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402
import poller_lifecycle as M  # noqa: E402


class TestSplit(unittest.TestCase):
    def test_handlers_live_in_module(self):
        for name in ("_control", "_paused", "_orphans", "_resume", "_wont_do", "_wont_do_one",
                     "_wont_do_cleanup", "_merge_done", "_merge_done_one", "_stop", "_handle_dragged",
                     "_reap", "_finish"):
            self.assertIn(name, vars(M.LifecycleMixin))
            self.assertNotIn(name, vars(PO.Poller))
            self.assertIs(getattr(PO.Poller, name), getattr(M.LifecycleMixin, name))
        self.assertEqual(PO.POLLER_ROOT, M.POLLER_ROOT)


import test_launcher_poller as TP  # noqa: E402


class TestSessionField(TP.Base):
    def setUp(self):
        super().setUp()
        self.sessions = os.path.join(self.tmp, "cache", "card-sessions.txt")
        self.p.cfg["card_sessions_path"] = self.sessions
        self.p.cfg["agent_repo"] = "AGENT_REPO"

    def fields(self):
        return [c[3] for c in self.board.calls if c[0] == "field" and c[2] == "session"]

    def fail_session_writes(self):
        orig = self.board.set_field

        def f(item_id, field, value):
            if field == "session":
                raise ValueError("no Session field")
            return orig(item_id, field, value)
        self.board.set_field = f

    def start_with_stream(self, sid):
        self.board.cards = [TP.mkcard(16)]
        self.tick()
        with open(self.p._stream(16, "builder"), "w", encoding="utf-8") as f:
            f.write('{"type":"system","subtype":"init","session_id":"%s"}\n' % sid)

    def test_session_write_failure_does_not_stop_progress(self):
        self.start_with_stream("sess-abc")
        self.fail_session_writes()
        self.tick()
        self.tick()
        stage = [c for c in self.board.calls if c[0] == "field" and c[2] == self.p.cfg["stage_field"]]
        self.assertTrue(stage)
        self.assertTrue(any("session set" in str(r.get("error")) for r in self.ledger()))

    def test_rewritten_when_stored_value_differs(self):
        self.start_with_stream("sess-new")
        self.board.card(16)["session"] = "sess-old " + os.path.join("AGENT_REPO", "wt", "card-16")
        self.tick()
        self.assertEqual(self.fields(), ["sess-new AGENT_REPO/wt/card-16"])

    def test_cleared_field_survives_retick(self):
        self.p.cfg["merge_on_done"] = True
        self.deps.open_prs = ["agent/16-x"]
        self.board.cards = [TP.mkcard(16, status="Done", session="s1 /w/16")]
        self.tick()
        self.board.card(16)["session"] = ""  # the board now returns the cleared value
        self.tick()
        self.assertEqual(self.fields(), [""])
        with open(self.sessions, encoding="utf-8") as f:
            self.assertEqual(f.read(), "")

    def test_clear_failure_does_not_abort_retirement(self):
        self.fail_session_writes()
        self.board.cards = [TP.mkcard(16, status="Won't do", session="s1 /w/16")]
        self.p.state["cards"]["16"] = {"branch": None}
        self.tick()
        self.assertNotIn("16", self.p.state["cards"])
        self.assertTrue(any("session clear" in str(r.get("error")) for r in self.ledger()))

    def test_cache_failure_does_not_abort_tick(self):
        blocker = os.path.join(self.tmp, "blocker")
        with open(blocker, "w") as f:
            f.write("x")
        self.p.cfg["card_sessions_path"] = os.path.join(blocker, "sub", "card-sessions.txt")
        self.board.cards = [TP.mkcard(1, status="Backlog", session="s1 /w/1")]
        self.tick()
        self.assertTrue(any("card sessions cache" in str(r.get("error")) for r in self.ledger()))

    def test_set_once_session_known_and_cache_rebuilt(self):
        self.board.cards = [TP.mkcard(16)]
        self.tick()  # claim: no session id yet, so nothing written
        self.assertEqual(self.fields(), [])
        stream = self.p._stream(16, "builder")
        with open(stream, "w", encoding="utf-8") as f:
            f.write('{"type":"system","subtype":"init","session_id":"sess-abc"}\n')
        self.tick()
        want = "sess-abc AGENT_REPO/wt/card-16"
        self.assertEqual(self.fields(), [want])
        self.board.card(16)["session"] = want  # the board now returns it
        self.tick()  # already on the card: not rewritten
        self.assertEqual(self.fields(), [want])
        with open(self.sessions, encoding="utf-8") as f:
            self.assertEqual(f.read(), want + "\n")

    def test_cache_rebuilt_from_board_every_tick(self):
        self.board.cards = [TP.mkcard(1, status="Backlog", session="s1 /w/1"),
                            TP.mkcard(2, status="Backlog", session="")]
        self.tick()
        with open(self.sessions, encoding="utf-8") as f:
            self.assertEqual(f.read(), "s1 /w/1\n")
        self.board.cards[0]["session"] = ""  # stale or hand-edited cache is replaced from the board
        self.tick()
        with open(self.sessions, encoding="utf-8") as f:
            self.assertEqual(f.read(), "")

    def test_cleared_on_merge_done(self):
        self.p.cfg["merge_on_done"] = True
        self.deps.open_prs = ["agent/16-x"]
        self.board.cards = [TP.mkcard(16, status="Done", session="s1 /w/16")]
        self.tick()
        self.assertEqual(self.fields(), [""])
        with open(self.sessions, encoding="utf-8") as f:
            self.assertEqual(f.read(), "")

    def test_cleared_on_wont_do(self):
        self.board.cards = [TP.mkcard(16, status="Won't do", session="s1 /w/16")]
        self.tick()
        self.assertEqual(self.fields(), [""])


class TestWhyPaths(unittest.TestCase):
    """Each lifecycle status change names its reason on the board (stubbed poller, no gh)."""

    def _stub(self, cs_map=None):
        said, whys = [], []

        class Board:
            def set_status(self, item_id, status, why=None):
                whys.append((item_id, status, why))

        class Stub(M.LifecycleMixin):
            say = lambda self, n, t, mention=False: said.append(n)
            ledger = lambda self, event, **kw: None
            active = lambda self, desktop=False: cs_map or {}

        s = Stub()
        s.board = Board()
        s.state = {"cards": {}}
        return s, whys

    def test_orphan_sets_why(self):
        s, whys = self._stub()
        s._orphans([{"number": 9, "item_id": "i9", "status": "In progress"}])
        self.assertEqual(whys, [("i9", "Blocked", "Blocked: stalled — poller lost track of this run")])

    def test_stop_all_sets_why(self):
        s, whys = self._stub()
        cs = {"number": 9, "stopped": "stop-all"}
        s._finish(cs, {"item_id": "i9", "status": "In progress"}, "stopped")
        self.assertEqual(whys, [("i9", "Blocked", "Blocked: needs Amnon — stopped by stop-all")])

    def test_stopped_outside_poller_sets_why(self):
        s, whys = self._stub()
        s._finish({"number": 9}, {"item_id": "i9", "status": "In progress"}, "stopped")
        self.assertEqual(whys, [("i9", "Blocked", "Blocked: stalled — run stopped outside the poller")])


import test_launcher_poller_stages as TS  # noqa: E402


class TestLightLuaAutoMerge(TP.Base):
    """#90: a Light, non-hard card whose diff touches UpgradeScout.lua auto-merges after an Opus review APPROVE;
    Full/hard/unreadable level and .toc diffs still escalate. Replays #55 (Light dark slice in UpgradeScout.lua)."""
    SCOPE = ["tools/agent/f7.py", "UpgradeScout.lua", "UpgradeScout.toc"]
    merges = TS.TestAutoMerge.merges
    assert_escalated = TS.TestAutoMerge.assert_escalated

    def setUp(self):
        super().setUp()
        self.deps = TS.AutoDeps()
        self.p = PO.Poller(self.board, self.cfg, self.deps, pol=TP.TEST_POL)

    def publish(self, level="light", tier=None, files=("UpgradeScout.lua",), drop_level=False):
        self.deps.files = list(files)
        self.claim(TP.mkcard(7, level=level, scope=list(self.SCOPE)))
        if tier:
            self.cs(7)["tier"] = tier
        if drop_level:
            self.board.card(7)["level"] = None
        self.finish(7, "builder")
        self.tick()
        self.assertEqual(self.job(7, "reviewer")["model"], "sonnet")
        self.finish(7, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.finish(7, "proof")
        self.deps.gate_out = {"action": "wait", "reasons": ["CI not green"], "ci": "pending"}
        self.tick()

    def assert_no_opus_round(self):
        self.assertFalse([e for e in self.cs(7)["history"] if e.get("model") == "opus"])

    def test_light_lua_diff_waits_for_opus_review(self):
        self.publish()
        self.assertEqual(self.board.card(7)["status"], "In progress")
        self.assertEqual(self.cs(7)["stage"], "reviewer")
        self.assertTrue(self.cs(7)["active"])
        self.assertFalse(self.cs(7).get("merge_pr"))
        self.assertEqual(self.job(7, "reviewer")["model"], "opus")
        self.assertEqual(self.cs(7)["round"], 2)
        self.tick()
        self.assertFalse(self.merges())
        self.assertNotIn("escalated", [e["event"] for e in self.ledger()])

    def test_light_lua_diff_auto_merges_after_opus_approve(self):
        self.publish()
        self.finish(7, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.finish(7, "proof")
        self.tick()
        self.assertTrue(self.cs(7)["merge_pr"])
        self.deps.gate_out = {"action": "merge", "reasons": [], "ci": "green"}
        self.tick()
        self.assertEqual(len(self.merges()), 1)
        self.assertEqual(self.board.card(7)["status"], "Done")
        self.assertNotIn("escalated", [e["event"] for e in self.ledger()])

    def test_opus_changes_goes_back_to_builder_and_rereviews_on_opus(self):
        self.publish()
        self.finish(7, "reviewer", line="RESULT: CHANGES", text="fix x")
        self.tick()
        self.assertEqual(self.cs(7)["stage"], "builder")
        self.finish(7, "builder")
        self.tick()
        self.assertEqual(self.job(7, "reviewer")["model"], "opus")

    def test_full_lua_diff_escalates(self):
        self.publish(level="full")
        self.assert_escalated(7, "UpgradeScout.lua")
        self.assert_no_opus_round()

    def test_hard_light_lua_diff_escalates(self):
        self.publish(tier="hard")
        self.assert_escalated(7, "tier hard")
        self.assert_no_opus_round()

    def test_light_toc_diff_escalates(self):
        self.publish(files=("UpgradeScout.lua", "UpgradeScout.toc"))
        self.assert_escalated(7, "UpgradeScout.toc")
        self.assert_no_opus_round()

    def test_missing_level_escalates(self):
        self.publish(drop_level=True)
        self.assert_escalated(7, "level unreadable")
        self.assert_no_opus_round()


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
