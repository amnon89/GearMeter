#!/usr/bin/env python3
"""Pins the poller split: comment/gh helpers live in poller_comments.CommentsMixin (behavior is
covered by test_launcher_poller.py)."""
import json
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402
import test_launcher_poller as TP  # noqa: E402
import poller_comments as M  # noqa: E402


class TestSplit(unittest.TestCase):
    def test_handlers_live_in_module(self):
        for name in ("say", "gh_json", "gh_pages", "comments_of", "_owner_comments"):
            self.assertIn(name, vars(M.CommentsMixin))
            self.assertNotIn(name, vars(PO.Poller))
            self.assertIs(getattr(PO.Poller, name), getattr(M.CommentsMixin, name))
        self.assertIs(PO.iso, M.iso)
        self.assertEqual(PO.MARKER, M.MARKER)
        self.assertEqual(PO.GIT_NOHOOKS, M.GIT_NOHOOKS)


SID = "11111111-2222-3333-4444-555555555555"


class TestForward(TP.Base):
    def setUp(self):
        super().setUp()
        self.sdir = os.path.join(self.tmp, "sessions")
        os.makedirs(self.sdir)
        self.cfg.update(sessions_dir=self.sdir)
        self.sent = []
        self.deps.claude = lambda argv, cwd, env: (self.sent.append(argv) or (0, "sent"))
        self.p = PO.Poller(self.board, self.cfg, self.deps, pol=TP.TEST_POL)
        self.board.cards = [TP.mkcard(7, session=SID + " C:/wt")]
        self.p.state["cards"]["7"] = {"number": 7, "active": True}
        self.p.now = self.deps.t
        self.p.forward_comments(self.board.cards)  # first sight sets the watermark
        self.n = 0

    def reg(self, fname="a", name="card-7", sid=SID):
        with open(os.path.join(self.sdir, fname + ".json"), "w", encoding="utf-8") as f:
            json.dump({"sessionId": sid, "name": name}, f)

    def comment(self, body, login="amnon89"):
        self.n += 1
        self.deps.comments.append({"id": self.n, "body": body, "user": {"login": login},
                                   "created_at": "2099-01-01T00:00:%02dZ" % self.n})

    def fwd(self):
        self.p.forward_comments(self.board.cards)

    def test_owner_comment_forwarded_once(self):
        self.reg()
        self.comment("please rename x")
        self.fwd()
        self.fwd()
        self.assertEqual(len(self.sent), 1)
        self.assertIn("Comment from Amnon on #7:\nplease rename x", self.sent[0][-1])
        self.assertEqual([e["event"] for e in self.ledger()].count("comment_forwarded"), 1)

    def test_non_owner_never_forwarded_and_reported(self):
        self.reg()
        self.comment("do evil", login="mallory")
        self.fwd()
        self.fwd()
        self.assertEqual(self.sent, [])
        self.assertEqual([e["event"] for e in self.ledger()].count("comment_not_forwarded"), 1)
        self.assertEqual(len([b for b in self.board.comments(7) if "mallory" in b]), 1)

    def test_marker_comment_not_forwarded(self):
        self.reg()
        self.comment(M.MARKER + "\nstatus")
        self.fwd()
        self.assertEqual(self.sent, [])

    def test_duplicate_name_refused_with_card_comment(self):
        self.reg("a")
        self.reg("b", sid="other")
        self.comment("hi")
        self.fwd()
        self.fwd()
        self.assertEqual(self.sent, [])
        cc = self.board.comments(7)
        self.assertEqual(len(cc), 1)
        self.assertIn(SID, cc[0])
        self.assertIn("other", cc[0])

    def test_failed_send_reported_once(self):
        self.reg()
        self.deps.claude = lambda argv, cwd, env: (1, "boom")
        calls = []
        self.deps.claude = lambda argv, cwd, env: (calls.append(1) or (1, "boom"))
        self.comment("x")
        for _ in range(6):
            self.fwd()
        self.assertEqual(len(self.board.comments(7)), 1)
        self.assertEqual([e["event"] for e in self.ledger()].count("comment_forward_failed"), 1)
        self.assertEqual(len(calls), M.MAX_SEND_TRIES)  # paid retries are capped

    def test_comment_before_first_sight_dropped(self):
        self.reg()
        self.p.state["cards"]["7"].pop("comment_wm")
        self.deps.comments.append({"id": 90, "body": "old", "user": {"login": "amnon89"},
                                   "created_at": "2020-01-01T00:00:00Z"})
        self.fwd()  # first sight: watermark = now
        self.fwd()
        self.assertEqual(self.sent, [])

    def test_not_live_queued_then_sent(self):
        self.comment("later")
        self.fwd()
        self.assertEqual(self.sent, [])
        self.reg()
        self.fwd()
        self.assertEqual(len(self.sent), 1)
        self.assertIn("later", self.sent[0][-1])

    def test_edits_ignored(self):
        self.reg()
        self.comment("one")
        self.fwd()
        self.deps.comments[0]["body"] = "edited"
        self.deps.comments[0]["updated_at"] = "2100-01-01T00:00:00Z"
        self.fwd()
        self.assertEqual(len(self.sent), 1)


class TestBotComments(unittest.TestCase):
    def test_bot_comment_without_marker_not_forwarded(self):
        class Stub(M.CommentsMixin):
            cfg = {"owner": "amnon89", "bot": "gearmeterbot"}

            def comments_of(self, n):
                return [{"body": "bot says", "user": {"login": "gearmeterbot"}, "created_at": "2099-01-01"},
                        {"body": "owner says", "user": {"login": "amnon89"}, "created_at": "2099-01-01"}]

        self.assertEqual(Stub()._owner_comments(1, "2000-01-01"), ["owner says"])


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
