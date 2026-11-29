#!/usr/bin/env python3
"""Pins the poller split: comment/gh helpers live in poller_comments.CommentsMixin (behavior is
covered by test_launcher_poller.py)."""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402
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


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
