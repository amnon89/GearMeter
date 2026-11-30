#!/usr/bin/env python3
"""Owner comments on a finished card (Awaiting approval / Blocked / Testing, PR open) reach its session:
peer send when live, else a headless `claude --resume` worker job whose answer is posted back.
Also pins the worker side: --resume argv, read-only tools, and "gone" results."""
import json
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402
import poller_resume as R  # noqa: E402
import poller_comments as M  # noqa: E402
import test_launcher_poller as TP  # noqa: E402
import worker as W  # noqa: E402

SID = "11111111-2222-3333-4444-555555555555"
BRANCH = "agent/7-card-7-title"


class Base(TP.Base):
    def setUp(self):
        super().setUp()
        self.sdir = os.path.join(self.tmp, "sessions")
        os.makedirs(self.sdir)
        self.repo = os.path.join(self.tmp, "agent")
        self.wt = os.path.join(self.repo, "wt", "card-7")
        os.makedirs(self.wt)
        self.cfg.update(sessions_dir=self.sdir, agent_repo=self.repo)
        self.sent = []
        self.deps.claude = lambda argv, cwd, env: (self.sent.append(argv) or (0, "sent"))
        self.deps.open_prs = [BRANCH]
        self.p = PO.Poller(self.board, self.cfg, self.deps, pol=TP.TEST_POL)
        # a card whose run ended at Awaiting approval: inactive, board Session field already cleared
        self.board.cards = [TP.mkcard(7, status="Awaiting approval", session="")]
        self.p.state["cards"]["7"] = {
            "number": 7, "active": False, "slug": "card-7-title", "branch": BRANCH, "bundle": "B",
            "model": "opus", "effort": "high", "history": [
                {"stage": "builder", "session_id": SID, "model": "sonnet", "effort": "medium"},
                {"stage": "reviewer", "session_id": "rev-sid", "model": "sonnet", "effort": "medium"},
                {"stage": "proof", "session_id": "proof-sid", "model": "haiku", "effort": "low"}]}
        self.p.now = self.deps.t
        self.run_tick()  # first sight seeds the watermark
        self.n = 0

    def run_tick(self):
        self.p.forward_comments(self.board.cards)
        self.p.resume_comments(self.board.cards)

    def comment(self, body, login="amnon89"):
        self.n += 1
        self.deps.comments.append({"id": self.n, "body": body, "user": {"login": login},
                                   "created_at": "2099-01-01T00:00:%02dZ" % self.n})

    def reg(self, sid=SID, name="card-7"):
        with open(os.path.join(self.sdir, "a.json"), "w", encoding="utf-8") as f:
            json.dump({"sessionId": sid, "name": name}, f)

    def jobpath(self):
        return os.path.join(self.cfg["job_dir"], "card-7-comment.job.json")

    def result(self, text="the answer", outcome="ok", verify=0, error=None, head="feedbeef0000aa",
               is_error=False, start="0ldhead00000"):
        job = self.job(7, "comment")
        os.remove(self.jobpath())  # the worker claimed it
        res = {"card": 7, "stage": "comment", "attempt_id": job["attempt_id"], "outcome": outcome,
               "cli": {"type": "result", "result": text, "is_error": is_error, "total_cost_usd": 0.2}
               if outcome == "ok" else None, "verify_exit": verify, "head_sha": head, "start_sha": start,
               "test_tail": "3/4 regression tests passed.", "error": error}
        W._atomic_json(os.path.join(self.cfg["job_dir"], "card-7-comment.result.json"), res)
        return job

    def events(self):
        return [e["event"] for e in self.ledger()]

    def pushes(self):
        return [a for a, cwd in self.deps.git_calls if "push" in a]


class TestResume(Base):
    def test_live_session_gets_peer_send(self):
        self.reg()
        self.comment("why this approach?")
        self.run_tick()
        self.assertEqual(len(self.sent), 1)
        self.assertIn("Comment from Amnon on #7:\nwhy this approach?", self.sent[0][-1])
        self.assertFalse(os.path.exists(self.jobpath()))
        self.assertIn("comment_forwarded", self.events())

    def test_not_live_resumes_headless_and_posts_answer(self):
        self.comment("why this approach?")
        self.run_tick()
        job = self.job(7, "comment")
        self.assertEqual(job["resume_session"], SID)  # the builder's session, not reviewer/proof
        self.assertEqual(job["model"], "sonnet")
        self.assertTrue(job["read_only"])
        self.assertEqual(job["max_budget_usd"], self.p.cfg["comment_budget_usd"])
        self.assertEqual(job["max_turns"], self.p.cfg["comment_max_turns"])
        self.assertIn("why this approach?", job["prompt"])
        self.assertIn("do not edit files, commit, push, merge or deploy", job["prompt"])
        self.assertEqual(self.p.state["cards"]["7"]["last_session"]["wt"], self.wt)
        self.result("because X")
        self.run_tick()
        replies = [b for b in self.board.comments(7) if "reply from the card session" in b]
        self.assertEqual(len(replies), 1)
        self.assertTrue(replies[0].startswith(M.MARKER))
        self.assertIn("because X", replies[0])
        self.assertEqual(self.pushes(), [])  # read-only: nothing pushed
        self.run_tick()  # the poller's own reply is never re-forwarded, the comment is not re-run
        self.assertFalse(os.path.exists(self.jobpath()))
        self.assertEqual(self.events().count("comment_resumed"), 1)

    def test_watermark_holds_while_answering_and_later_comments_queue(self):
        self.comment("first")
        self.run_tick()
        self.comment("second")
        self.run_tick()
        self.assertIn("first", self.job(7, "comment")["prompt"])  # second waits
        self.result("a1")
        self.run_tick()  # first settles, second starts in the same tick
        self.assertIn("second", self.job(7, "comment")["prompt"])

    def test_fix_runs_editable_and_pushes_agent_branch_only(self):
        self.comment("/fix rename x to y")
        self.run_tick()
        job = self.job(7, "comment")
        self.assertFalse(job["read_only"])
        self.assertEqual(job["verify_cmd"][-1], "tests/run_all.py")
        self.result("renamed")
        self.run_tick()
        pushes = self.pushes()
        self.assertEqual(len(pushes), 1)
        self.assertEqual(pushes[0][-1], "FETCH_HEAD:refs/heads/" + BRANCH)
        self.assertIn("comment_fix_pushed", self.events())
        self.assertNotIn(["pr", "merge"], [a[:2] for a in self.deps.gh_calls])

    def test_fix_with_failing_suite_pushes_nothing(self):
        self.comment("/fix it")
        self.run_tick()
        self.result("tried", verify=1)
        self.run_tick()
        self.assertEqual(self.pushes(), [])
        self.assertTrue(any("suite failed" in b for b in self.board.comments(7)))

    def test_gone_transcript_posts_one_line(self):
        self.comment("hello?")
        self.run_tick()
        self.result(outcome="crash", error="gone: the transcript of session %s is gone" % SID)
        self.run_tick()
        self.run_tick()
        lines = [b for b in self.board.comments(7) if "can't be resumed" in b]
        self.assertEqual(len(lines), 1)
        self.assertIn("transcript", lines[0])
        self.assertFalse(os.path.exists(self.jobpath()))  # not retried

    def test_gone_worktree_posts_one_line_without_a_job(self):
        os.rmdir(self.wt)
        self.comment("hello?")
        self.run_tick()
        self.run_tick()
        self.assertFalse(os.path.exists(self.jobpath()))
        self.assertEqual(len([b for b in self.board.comments(7) if "worktree" in b and "gone" in b]), 1)

    def test_failed_resume_retried_then_dropped(self):
        self.comment("x")
        self.run_tick()
        for _ in range(M.MAX_SEND_TRIES):
            self.result(outcome="crash", error="boom")
            self.run_tick()
        self.assertFalse(os.path.exists(self.jobpath()))
        self.assertEqual(self.events().count("comment_resume_start"), M.MAX_SEND_TRIES)
        self.assertEqual(self.events().count("comment_forward_dropped"), 1)
        self.assertEqual(len([b for b in self.board.comments(7) if "could not resume" in b]), 1)

    def test_stale_watermark_from_before_this_path_is_reseeded_once(self):
        cs = self.p.state["cards"]["7"]
        cs.pop("resume_seeded")
        cs["comment_wm"] = ["2020-01-01T00:00:00Z", 0]  # a card that existed before comment resume
        self.deps.comments.append({"id": 91, "body": "old question", "user": {"login": "amnon89"},
                                  "created_at": "2021-01-01T00:00:00Z"})
        self.run_tick()
        self.run_tick()
        self.assertFalse(os.path.exists(self.jobpath()))  # old comment not replayed as a paid resume
        self.comment("new question")
        self.run_tick()
        self.assertIn("new question", self.job(7, "comment")["prompt"])  # later comments still resume

    def test_unclaimed_job_times_out_removed_with_one_line(self):
        self.comment("q")
        self.run_tick()
        self.assertTrue(os.path.exists(self.jobpath()))
        self.p.now += self.p.cfg["resume_claim_timeout_s"] - 5
        self.run_tick()
        self.assertTrue(os.path.exists(self.jobpath()))  # still within the window
        self.p.now += 10
        self.run_tick()
        self.run_tick()
        self.assertFalse(os.path.exists(self.jobpath()))
        self.assertEqual(len([b for b in self.board.comments(7) if "no worker picked up" in b]), 1)
        self.assertIn("comment_resume_unclaimed", self.events())
        self.comment("next")  # not blocked forever
        self.run_tick()
        self.assertIn("next", self.job(7, "comment")["prompt"])

    def test_job_carries_the_worktree_the_poller_checked(self):
        other = os.path.join(self.tmp, "elsewhere", "card-7")
        os.makedirs(other)
        os.rmdir(self.wt)  # the worker's old default path (repo/wt/card-7) no longer exists
        self.p.state["cards"]["7"]["last_session"] = {"sid": SID, "wt": other, "stage": "builder",
                                                      "model": "sonnet", "effort": "medium"}
        self.comment("q")
        self.run_tick()
        job = self.job(7, "comment")
        self.assertEqual(job["worktree"], other)
        with self.assertRaises(W.Gone) as cm:  # the worker resolves the job's path (transcript is the next check)
            W.resume_worktree(job, os.path.join(self.tmp, "no-projects"))
        self.assertIn("transcript", str(cm.exception))

    def test_every_attempt_cost_is_ledgered_including_failed(self):
        self.comment("x")
        self.run_tick()
        self.result(outcome="ok", is_error=True)  # paid run that ended in an error: retried
        self.run_tick()
        self.result("fine")
        self.run_tick()
        attempts = [e for e in self.ledger() if e["event"] == "comment_resume_attempt"]
        self.assertEqual([e["cost"] for e in attempts], [0.2, 0.2])
        self.assertEqual([e["attempt"] for e in attempts], [1, 2])

    def test_fix_refused_when_pr_head_is_not_the_cards_agent_branch(self):
        self.p.state["cards"]["7"]["branch"] = "main"
        self.comment("/fix it")
        self.run_tick()
        self.result("done")
        self.run_tick()
        self.assertEqual(self.pushes(), [])
        self.assertEqual(self.deps.git_calls, [])
        self.assertTrue(any("not this card's agent branch" in b and "nothing was pushed" in b
                            for b in self.board.comments(7)))
        self.assertNotIn("comment_fix_pushed", self.events())

    def test_fix_without_commit_reports_no_changes_not_pushed(self):
        self.comment("/fix nothing to do")
        self.run_tick()
        self.result("no change needed", head="samehead", start="samehead")
        self.run_tick()
        self.assertEqual(self.pushes(), [])
        replies = [b for b in self.board.comments(7) if "reply from the card session" in b]
        self.assertIn("no changes", replies[0])
        self.assertNotIn("pushed samehead", replies[0])
        self.assertNotIn("comment_fix_pushed", self.events())

    def test_resume_tokens_feed_the_spend_guard_including_failed_attempts(self):
        self.comment("x")
        self.run_tick()
        before = len(self.p.state["spend"])
        job = self.job(7, "comment")
        os.remove(self.jobpath())
        res = {"card": 7, "stage": "comment", "attempt_id": job["attempt_id"], "outcome": "ok",
               "cli": {"result": "r", "is_error": True, "total_cost_usd": 0.1,
                       "usage": {"input_tokens": 1000, "output_tokens": 500}}, "verify_exit": 0}
        W._atomic_json(os.path.join(self.cfg["job_dir"], "card-7-comment.result.json"), res)
        self.run_tick()  # failed attempt, retried
        self.assertEqual(len(self.p.state["spend"]), before + 1)
        self.assertGreater(self.p.state["spend"][-1][1], 0)

    def test_non_owner_not_forwarded(self):
        self.comment("do evil", login="mallory")
        self.run_tick()
        self.assertFalse(os.path.exists(self.jobpath()))
        self.assertEqual(len([b for b in self.board.comments(7) if "mallory" in b]), 1)

    def test_comment_before_first_sight_not_resumed(self):
        self.p.state["cards"]["7"].pop("comment_wm")
        self.deps.comments.append({"id": 90, "body": "old", "user": {"login": "amnon89"},
                                   "created_at": "2020-01-01T00:00:00Z"})
        self.run_tick()
        self.run_tick()
        self.assertFalse(os.path.exists(self.jobpath()))

    def test_edit_does_not_rerun(self):
        self.comment("q")
        self.run_tick()
        self.result("a")
        self.run_tick()
        self.deps.comments[-1]["body"] = "q (edited)"
        self.run_tick()
        self.assertEqual(self.events().count("comment_resume_start"), 1)

    def test_no_open_pr_says_so(self):
        self.deps.open_prs = []
        self.comment("q")
        self.run_tick()
        self.assertFalse(os.path.exists(self.jobpath()))
        self.assertTrue(any("no open agent PR" in b for b in self.board.comments(7)))

    def test_other_statuses_ignored(self):
        for st in ("Ready", "Done", "In progress"):
            self.board.cards[0]["status"] = st
            self.comment("q " + st)
            self.run_tick()
            self.assertFalse(os.path.exists(self.jobpath()))

    def test_escalate_remembers_session(self):
        cs = self.p.state["cards"]["7"]
        cs.pop("last_session", None)
        self.p._escalate(cs, self.board.cards[0], "https://x/pull/1", ["why"])
        self.assertEqual(cs["last_session"]["sid"], SID)


class TestWorkerResume(unittest.TestCase):
    def job(self, **kw):
        j = {"card": 7, "slug": "s", "stage": "comment", "agent": "builder", "model": "sonnet", "effort": "medium",
             "prompt": "p", "base_bundle": "", "base_ref": "r", "max_budget_usd": 1, "timeout_s": 60,
             "max_turns": 5, "verify_cmd": ["x"], "repo": "R", "resume_session": SID, "read_only": True}
        j.update(kw)
        return j

    def test_build_cmd_resume_read_only(self):
        argv = W.build_cmd(self.job(), ["claude"], "mcp.json")
        self.assertEqual(argv[1:4], ["-p", "--resume", SID])
        allowed = argv[argv.index("--allowedTools") + 1:argv.index("--disallowedTools")]
        denied = argv[argv.index("--disallowedTools") + 1:]
        for t in ("Edit", "Write", "Bash(git commit:*)", "Bash(git add:*)"):
            self.assertNotIn(t, allowed)
            self.assertIn(t, denied)
        self.assertEqual(argv[argv.index("--permission-mode") + 1], "default")

    def test_build_cmd_fix_and_plain_stage(self):
        argv = W.build_cmd(self.job(read_only=False), ["claude"], "mcp.json")
        self.assertIn("Edit", argv[argv.index("--allowedTools") + 1:argv.index("--disallowedTools")])
        plain = W.build_cmd(self.job(resume_session=None, read_only=None), ["claude"], "mcp.json")
        self.assertNotIn("--resume", plain)

    def test_gone_results(self):
        import tempfile
        import shutil
        tmp = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, tmp, True)
        jd, proj = os.path.join(tmp, "jobs"), os.path.join(tmp, "projects")
        os.makedirs(jd)
        r = W.run_job(self.job(repo=os.path.join(tmp, "repo"), projects_dir=proj), jd, ["claude"])
        self.assertTrue(r["error"].startswith("gone: the card worktree"), r)
        os.makedirs(os.path.join(tmp, "repo", "wt", "card-7"))
        r = W.run_job(self.job(repo=os.path.join(tmp, "repo"), projects_dir=proj), jd, ["claude"])
        self.assertTrue(r["error"].startswith("gone: the transcript"), r)
        os.makedirs(os.path.join(proj, "C--x"))
        open(os.path.join(proj, "C--x", SID + ".jsonl"), "w").close()
        self.assertTrue(W.transcript_exists(SID, proj))


class TestSplit(unittest.TestCase):
    def test_mixed_in(self):
        for name in ("resume_comments", "_remember_session"):
            self.assertIs(getattr(PO.Poller, name), getattr(R.ResumeMixin, name))
        self.assertTrue(R.is_fix("/fix do it") and R.is_fix("/FIX") and not R.is_fix("please /fix"))


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
