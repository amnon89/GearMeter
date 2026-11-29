#!/usr/bin/env python3
"""Pins tools/agent/poller_sessions.py (session_mode desktop) with a fake claude/git and a fake sessions dir."""
import json
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402
import test_launcher_poller as TP  # noqa: E402

SID = "11111111-2222-3333-4444-555555555555"


class DesktopDeps(TP.FakeDeps):
    def __init__(self, sdir):
        super().__init__()
        self.sdir, self.calls, self.who = sdir, [], "Amnon"
        self.register_on_resume, self.resume_rc, self.name = True, 0, "card-23"

    def user(self):
        return self.who

    def git(self, argv, cwd):
        if argv[:2] == ["show-ref", "--verify"]:
            self.git_calls.append((list(argv), cwd))
            return (0 if argv[-1] in getattr(self, "branches", ()) else 1), ""
        return super().git(argv, cwd)

    def sleep(self, s):
        pass

    def register(self, name=None):
        with open(os.path.join(self.sdir, "x.json"), "w", encoding="utf-8") as f:
            json.dump({"sessionId": SID, "name": name or self.name}, f)

    def claude(self, argv, cwd, env):
        self.calls.append((list(argv), cwd, dict(env)))
        if argv[:2] == ["claude", "--bg"] and "--resume" in argv:
            if self.register_on_resume and self.resume_rc == 0:
                self.register()
            return self.resume_rc, ""
        if argv[:2] == ["claude", "--bg"]:
            return 0, "started session %s" % SID
        if argv[:2] == ["claude", "-p"]:
            return 0, "sent"
        return 0, ""


class Desktop(TP.Base):
    def setUp(self):
        super().setUp()
        self.sdir = os.path.join(self.tmp, "sessions")
        os.makedirs(self.sdir)
        self.deps = DesktopDeps(self.sdir)
        self.cfg.update(session_mode="desktop", sessions_dir=self.sdir, desktop_wait_tries=1,
                        agent_repo="C:\\agent\\GearMeter", card_sessions_path=os.path.join(self.tmp, "cs.txt"))
        self.p = PO.Poller(self.board, self.cfg, self.deps)

    def claim(self):
        self.board.cards = [TP.mkcard(23, goal="g")]
        self.tick()

    def sends(self):
        return [c for c in self.deps.calls if c[0][:2] == ["claude", "-p"]]

    def session_writes(self):
        return [c[3] for c in self.board.calls if c[0] == "field" and c[2] == "session"]

    def test_spawn_runs_commands_in_order_in_worktree_with_clean_env(self):
        self.deps.register_on_resume = True
        os.environ["CLAUDECODE"] = "1"
        self.addCleanup(os.environ.pop, "CLAUDECODE", None)
        self.claim()
        wt = "C:/agent/GearMeter/.claude/worktrees/23-card-23-title"
        wt_git = [c for c in self.deps.git_calls if c[0][:2] == ["worktree", "add"]]
        self.assertEqual(wt_git[0][0][:3], ["worktree", "add", "-b"])
        self.assertEqual(wt_git[0][0][3], "agent/23-card-23-title")
        kinds = [(c[0][1] if c[0][1] != "--bg" else ("resume" if "--resume" in c[0] else "bg")) for c in self.deps.calls]
        self.assertEqual(kinds, ["bg", "stop", "resume"])
        self.assertEqual(self.deps.calls[2][0][-1], "/desktop")
        for c in self.deps.calls:
            self.assertEqual(c[1], wt)
            self.assertFalse([k for k in c[2] if k.upper().startswith(("CLAUDE", "AI_AGENT"))])
        self.assertEqual(self.cs(23)["desktop_session_id"], SID)

    def test_session_written_only_after_registry_shows_it(self):
        self.deps.register_on_resume = False
        self.claim()
        self.assertEqual(self.session_writes(), [])
        self.assertIn("Blocked", self.board.statuses(23))

    def test_session_written_with_forward_slashes(self):
        self.claim()
        self.assertEqual(self.session_writes(), [SID + " C:/agent/GearMeter/.claude/worktrees/23-card-23-title"])

    def test_live_one_send_by_name(self):
        self.claim()
        self.deps.calls.clear()
        self.assertTrue(self.p._deliver(23, "ping"))
        self.assertEqual(len(self.sends()), 1)
        self.assertIn("card-23", self.sends()[0][0][-1])
        self.assertEqual(len([c for c in self.deps.calls if "--resume" in c[0]]), 0)

    def test_duplicate_name_refused(self):
        self.claim()
        with open(os.path.join(self.sdir, "y.json"), "w", encoding="utf-8") as f:
            json.dump({"sessionId": "other", "name": "card-23"}, f)
        self.deps.calls.clear()
        self.assertFalse(self.p._deliver(23, "ping"))
        self.assertEqual(self.sends(), [])
        self.assertTrue(self.board.comments(23))

    def test_not_live_resume_then_send(self):
        self.claim()
        os.remove(os.path.join(self.sdir, "x.json"))
        self.deps.calls.clear()
        self.assertTrue(self.p._deliver(23, "ping"))
        order = ["resume" if "--resume" in c[0] else "send" for c in self.deps.calls]
        self.assertEqual(order, ["resume", "send"])
        self.assertEqual(self.deps.calls[0][1], self.cs(23)["worktree"])

    def test_resume_fails_comment_and_deep_link(self):
        self.claim()
        os.remove(os.path.join(self.sdir, "x.json"))
        self.deps.resume_rc = 1
        self.deps.calls.clear()
        self.assertFalse(self.p._deliver(23, "ping"))
        self.assertEqual(self.sends(), [])
        self.assertTrue(any("claude://code/new?folder=" in b for b in self.board.comments(23)))

    def owner_comment(self, cid, ts):
        self.deps.comments.append({"id": cid, "body": "note %d" % cid, "user": {"login": "amnon89"}, "created_at": ts})

    def test_failed_delivery_keeps_comment_and_success_saves_cursor(self):
        self.claim()
        self.cs(23)["last_event_iso"] = "2000-01-01T00:00:00Z"
        self.owner_comment(901, "2001-01-01T00:00:00Z")
        self.owner_comment(902, "2002-01-01T00:00:00Z")
        os.remove(os.path.join(self.sdir, "x.json"))
        self.deps.resume_rc = 1
        self.p._desktop_events()
        self.assertEqual(self.cs(23)["last_event_iso"], "2000-01-01T00:00:00Z")
        self.deps.resume_rc = 0
        self.deps.calls.clear()
        self.p._desktop_events()
        self.assertEqual(len(self.sends()), 2)
        self.assertEqual(self.cs(23)["last_event_iso"], "2002-01-01T00:00:00Z")
        with open(self.cfg["state_path"], encoding="utf-8") as f:
            self.assertIn("2002-01-01T00:00:00Z", f.read())
        self.deps.calls.clear()
        self.p._desktop_events()
        self.assertEqual(self.sends(), [])

    def test_failed_delivery_comments_once_across_ticks(self):
        self.claim()
        self.cs(23)["last_event_iso"] = "2000-01-01T00:00:00Z"
        self.owner_comment(901, "2001-01-01T00:00:00Z")
        os.remove(os.path.join(self.sdir, "x.json"))
        self.deps.resume_rc = 1
        before = len(self.board.comments(23))
        for _ in range(3):
            self.p._desktop_events()
        self.assertEqual(len(self.board.comments(23)) - before, 1)

    def test_rework_reuses_existing_branch_without_dash_b(self):
        self.deps.branches = ["refs/heads/agent/23-card-23-title"]
        self.claim()
        adds = [c[0] for c in self.deps.git_calls if c[0][:2] == ["worktree", "add"]]
        self.assertEqual(adds, [["worktree", "add", ".claude/worktrees/23-card-23-title", "agent/23-card-23-title"]])

    def test_send_timeout_is_a_failed_delivery_not_an_exception(self):
        self.claim()
        self.deps.claude_orig = self.deps.claude

        def boom(argv, cwd, env):
            if argv[:2] == ["claude", "-p"]:
                return 1, "timeout"
            return self.deps.claude_orig(argv, cwd, env)
        self.deps.claude = boom
        self.assertFalse(self.p._deliver(23, "ping"))

    def test_spawn_failure_cleans_worktree_and_branch_and_blocks(self):
        self.deps.register_on_resume = False
        self.claim()
        git = [c[0] for c in self.deps.git_calls]
        self.assertIn(["worktree", "remove", "--force", ".claude/worktrees/23-card-23-title"], git)
        self.assertIn(["branch", "-D", "agent/23-card-23-title"], git)
        self.assertIn("Blocked", self.board.statuses(23))
        self.assertTrue(any("could not start the desktop session" in b for b in self.board.comments(23)))
        self.assertFalse(self.cs(23)["active"])

    def test_spawn_failure_keeps_an_existing_rework_branch(self):
        self.deps.register_on_resume = False
        self.deps.branches = ("refs/heads/agent/23-card-23-title",)
        self.claim()
        git = [c[0] for c in self.deps.git_calls]
        self.assertIn(["worktree", "remove", "--force", ".claude/worktrees/23-card-23-title"], git)
        self.assertNotIn(["branch", "-D", "agent/23-card-23-title"], git)
        self.assertIn("Blocked", self.board.statuses(23))

    def test_progress_comment_has_session_link(self):
        self.claim()
        self.tick()
        bodies = [c["body"] for c in self.deps.comments]
        self.assertTrue(any(b.startswith("[Open the session](claude://code/continue?session=%s)" % SID) and
                            "C:/agent/GearMeter/.claude/worktrees/" in b for b in bodies))

    def test_refuses_desktop_mode_when_not_amnon(self):
        self.deps.who = "gearmeter-agent"
        with self.assertRaises(RuntimeError):
            PO.Poller(self.board, self.cfg, self.deps)

    def test_worker_mode_unchanged(self):
        self.cfg["session_mode"] = "worker"
        self.deps.who = "gearmeter-agent"
        p = PO.Poller(self.board, self.cfg, self.deps)  # no user check in worker mode
        self.board.cards = [TP.mkcard(23)]
        self.deps.t += 60
        p.tick()
        self.assertEqual(self.deps.calls, [])
        self.assertTrue(os.path.exists(os.path.join(self.cfg["job_dir"], "card-23-builder.job.json")))


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
