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

    def test_set_once_session_known_and_cache_rebuilt(self):
        self.board.cards = [TP.mkcard(16)]
        self.tick()  # claim: no session id yet, so nothing written
        self.assertEqual(self.fields(), [])
        stream = self.p._stream(16, "builder")
        with open(stream, "w", encoding="utf-8") as f:
            f.write('{"type":"system","subtype":"init","session_id":"sess-abc"}\n')
        self.tick()
        want = "sess-abc " + os.path.join("AGENT_REPO", "wt", "card-16")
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


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
