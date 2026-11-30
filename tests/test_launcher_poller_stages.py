#!/usr/bin/env python3
"""Pins the poller split: stage handlers live in poller_stages.StagesMixin (behavior is covered by
test_launcher_poller.py)."""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402
import poller_stages as M  # noqa: E402


class TestSplit(unittest.TestCase):
    def test_handlers_live_in_module(self):
        for name in ("_collect", "_collect_one", "_record", "_running", "_new_entry", "_advance", "_failed",
                     "_block", "_publish", "prompt", "_accept_cmd", "_start"):
            self.assertIn(name, vars(M.StagesMixin))
            self.assertNotIn(name, vars(PO.Poller))
            self.assertIs(getattr(PO.Poller, name), getattr(M.StagesMixin, name))
        self.assertIs(PO.AGENT, M.AGENT)


class TestPromptBody(unittest.TestCase):
    CS = {"number": 27, "goal": "g", "scope": ["a.py"], "acceptance": "x", "round": 1}
    CFG = {"agent_python": "py", "owner": "o"}

    def _prompt(self, card, stage, cs=None):
        obj = type("P", (), {"cfg": self.CFG})()
        return M.StagesMixin.prompt(obj, cs or dict(self.CS), card, stage)

    def test_body_in_every_stage(self):
        for stage in ("builder", "reviewer", "proof"):
            p = self._prompt({"title": "t", "body": "Details: use the foo flag"}, stage)
            self.assertIn("Details: use the foo flag", p)

    def test_body_from_claim_state_fallback(self):
        cs = dict(self.CS, body="saved details")
        self.assertIn("saved details", self._prompt({"title": "t"}, "reviewer", cs))

    def test_reviewer_prompt_light_card_asks_dark_check(self):
        p = self._prompt({"title": "t", "level": "light", "tier": "medium"}, "reviewer")
        self.assertIn("Card level: light; tier: medium.", p)
        self.assertIn("confirm the slice is dark", p)
        self.assertIn("ESCALATE: not dark, should be Full", p)

    def test_reviewer_prompt_full_card_skips_dark_check(self):
        p = self._prompt({"title": "t", "level": "full"}, "reviewer")
        self.assertIn("Card level: full;", p)
        self.assertNotIn("confirm the slice is dark", p)
        self.assertNotIn("Card level", self._prompt({"title": "t", "level": "light"}, "builder"))

    def test_empty_body_adds_nothing(self):
        self.assertNotIn("Card details", self._prompt({"title": "t", "body": ""}, "builder"))


class TestImpliedTests(unittest.TestCase):
    ROOT = os.path.abspath(os.path.join(HERE, ".."))

    def _prompt(self, scope, stage):
        obj = type("P", (), {"cfg": {"agent_python": "py", "owner": "o"}, "root": self.ROOT})()
        cs = {"number": 1, "goal": "g", "scope": scope, "acceptance": "x", "round": 1}
        return M.StagesMixin.prompt(obj, cs, {"title": "t"}, stage)

    def test_lists_referencing_tests_excludes_scope(self):
        got = M.implied_tests(["tools/agent/poller_stages.py"], self.ROOT)
        self.assertIn("tests/test_launcher_poller_stages.py", got)
        got = M.implied_tests(["tools/agent/poller_stages.py", "tests/test_launcher_poller_stages.py"], self.ROOT)
        self.assertNotIn("tests/test_launcher_poller_stages.py", got)

    def test_empty_scope(self):
        self.assertEqual(M.implied_tests([], self.ROOT), [])

    def test_prompts_contain_list(self):
        for stage in ("builder", "reviewer"):
            self.assertIn("tests/test_launcher_poller_stages.py", self._prompt(["tools/agent/poller_stages.py"], stage))
        self.assertIn("Also in scope", self._prompt(["tools/agent/poller_stages.py"], "builder"))

    def test_lua_source_only_named_files(self):
        import tempfile
        with tempfile.TemporaryDirectory() as d:
            os.makedirs(os.path.join(d, "tests"))
            for fn, txt in (("run1.lua", "dofile('Foo.lua')"), ("run2.lua", "nothing"), ("run3.lua", "Foobar")):
                with open(os.path.join(d, "tests", fn), "w") as f:
                    f.write(txt)
            self.assertEqual(M.implied_tests(["Foo.lua"], d), ["tests/run1.lua"])


import json  # noqa: E402
import test_launcher_poller as T  # noqa: E402


class AutoDeps(T.FakeDeps):
    """FakeDeps + the gh calls auto-merge makes: PR files and merge state."""
    def __init__(self):
        super().__init__()
        self.files = ["tools/agent/f7.py"]
        self.merge_state = "CLEAN"
        self.merge_rc = 0
        self.base_oid = "aaa"
        self.base_head = "aaa"

    def gh(self, argv):
        a = list(argv)
        if a[:2] == ["pr", "view"]:
            if "files" in a:
                return 0, json.dumps({"files": [{"path": p} for p in self.files]})
            return 0, json.dumps({"mergeStateStatus": self.merge_state, "baseRefOid": self.base_oid,
                                  "baseRefName": "main"})
        if a[:1] == ["api"]:
            return 0, self.base_head + "\n"
        if a[:2] == ["pr", "merge"]:
            self.gh_calls.append(a)
            return self.merge_rc, "" if self.merge_rc == 0 else "conflict"
        return super().gh(argv)


class TestAutoMerge(T.Base):
    def setUp(self):
        super().setUp()
        self.deps = AutoDeps()
        self.p = PO.Poller(self.board, self.cfg, self.deps, pol=T.TEST_POL)

    def to_publish(self, n=7, reviewer_text="looks good", tier=None):
        self.claim(T.mkcard(n))
        if tier:  # hard cards aren't claimable; set it on the claim state like the poller would carry it
            self.cs(n)["tier"] = tier
        self.finish(n, "builder")
        self.tick()
        self.finish(n, "reviewer", line="RESULT: APPROVE", text=reviewer_text)
        self.tick()
        self.finish(n, "proof")
        self.deps.gate_out = {"action": "wait", "reasons": ["CI not green"], "ci": "pending"}  # CI still running
        self.tick()

    def merges(self):
        return [c for c in self.deps.gh_calls if c[:2] == ["pr", "merge"]]

    def assert_escalated(self, n, fragment):
        self.assertEqual(self.board.card(n)["status"], "Awaiting approval")
        self.assertFalse(self.merges())
        last = self.board.comments(n)[-1]
        self.assertIn("@amnon89", last)
        self.assertIn(fragment, last)
        self.assertIn("escalated", [e["event"] for e in self.ledger()])

    def test_why_follows_stage_advance_block_and_done(self):
        self.claim(T.mkcard(7))
        self.assertEqual(self.board.whys[-1], ("I7", "In progress: builder round 1"))
        self.finish(7, "builder")
        self.tick()
        self.assertEqual(self.board.whys[-1], ("I7", "In progress: reviewer round 1"))
        self.finish(7, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.assertEqual(self.board.whys[-1], ("I7", "In progress: proof round 1"))
        self.finish(7, "proof")
        self.deps.gate_out = {"action": "merge", "reasons": [], "ci": "green"}
        self.tick()
        self.tick()
        self.assertEqual(self.board.card(7)["status"], "Done")
        self.assertRegex(self.board.whys[-1][1], r"^Done: PR #\d+ merged$")

    def test_builder_question_becomes_why(self):
        self.claim(T.mkcard(3))
        self.finish(3, "builder", line="RESULT: BLOCKED " + "which API? " * 20)
        self.tick()
        self.assertEqual(self.board.card(3)["status"], "Blocked")
        why = self.board.whys[-1][1]
        self.assertTrue(why.startswith("Blocked: builder asked — which API?"), why)
        self.assertLessEqual(len(why), len("Blocked: builder asked — ") + 80)

    def test_blocked_comment_carries_question_after_result_line(self):
        # Replay of #40 run 2: the question sat in bullets after the RESULT line.
        tail = ("RESULT: BLOCKED not done. I haven't changed anything.\n"
                "- Which files or lock units should I add to Scope? The card needs tests/run_all.py.\n"
                "- Or should I split the card?")
        self.claim(T.mkcard(3))
        self.finish(3, "builder", line=tail.splitlines()[0], result_tail=tail)
        self.tick()
        self.assertEqual(self.board.card(3)["status"], "Blocked")
        self.assertIn("Which files or lock units should I add to Scope", self.board.comments(3)[-1])
        self.assertIn("split the card", self.board.comments(3)[-1])
        self.assertLessEqual(len(self.board.whys[-1][1]), len("Blocked: builder asked — ") + 80)
        self.assertLessEqual(len(self.ledger()[-1]["why"]), 300)

    def test_gates_pass_merges_closes_done_and_ledger(self):
        self.to_publish()
        self.assertEqual(self.board.card(7)["status"], "In progress")  # waiting on CI
        self.deps.gate_out = {"action": "wait", "reasons": ["CI not green"], "ci": "pending"}
        self.tick()
        self.assertFalse(self.merges())
        self.deps.gate_out = {"action": "merge", "reasons": [], "ci": "green"}
        self.tick()
        m = self.merges()
        self.assertEqual(len(m), 1)
        self.assertIn("--merge", m[0])
        self.assertIn("--delete-branch", m[0])
        self.assertNotIn("--squash", m[0])
        self.assertEqual(self.board.card(7)["status"], "Done")
        self.assertTrue([c for c in self.deps.gh_calls if c[:3] == ["issue", "close", "7"]])
        self.assertIn("auto_merged", [e["event"] for e in self.ledger()])
        self.assertNotIn("7", self.p.state["cards"])

    def test_ci_red_goes_back_to_builder_then_escalates_on_second_failure(self):
        self.to_publish()
        self.deps.gate_out = {"action": "wait", "reasons": ["CI not green"], "ci": "red"}
        self.tick()
        self.assertEqual(self.cs(7)["stage"], "builder")
        self.assertEqual(self.cs(7)["round"], 2)
        self.assertIn("CI checks failed", self.job(7, "builder")["prompt"])
        self.finish(7, "builder")
        self.tick()
        self.finish(7, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.finish(7, "proof")
        self.tick()
        self.tick()
        self.assert_escalated(7, "CI failed twice")

    def test_escalation_triggers(self):
        cases = [("tier hard", dict(tier="hard"), [], None),
                 ("risk:high", {}, ["risk:high"], None),
                 ("plan-approval", {}, ["plan-approval"], None),
                 ("UpgradeScout.lua", {}, [], ["tools/agent/f7.py", "UpgradeScout.lua"]),
                 ("UpgradeScout.toc", {}, [], ["UpgradeScout.toc"]),
                 ("tools/deploy.ps1", {}, [], ["tools/deploy.ps1"]),
                 ("outside Scope: other.py", {}, [], ["tools/agent/f7.py", "other.py"])]
        for frag, kw, labels, files in cases:
            with self.subTest(frag):
                self.setUp()
                self.deps.labels = labels
                if files:
                    self.deps.files = files
                self.to_publish(**kw)
                self.assert_escalated(7, frag)
                self.assertNotIn("merge_pr", {k for k, v in self.cs(7).items() if v})

    def test_reviewer_escalate_line_is_honored(self):
        self.to_publish(reviewer_text="fine\nESCALATE: touches the retry logic\nmore")
        self.assert_escalated(7, "touches the retry logic")

    def test_no_escalate_line_means_no_escalation(self):
        self.to_publish(reviewer_text="ESCALATE is a word here, not a line start")
        self.assertTrue(self.cs(7)["merge_pr"])

    def test_merge_failing_twice_escalates(self):
        self.to_publish()
        self.deps.merge_rc = 1
        self.deps.gate_out = {"action": "merge", "reasons": [], "ci": "green"}
        self.tick()
        self.assertEqual(self.board.card(7)["status"], "In progress")
        self.tick()
        self.assert_escalated_after_failed_merge()

    def assert_escalated_after_failed_merge(self):
        self.assertEqual(self.board.card(7)["status"], "Awaiting approval")
        self.assertIn("merge failed twice", self.board.comments(7)[-1])

    def test_main_moved_escalates(self):
        self.to_publish()
        self.deps.merge_state = "BEHIND"
        self.deps.gate_out = {"action": "merge", "reasons": [], "ci": "green"}
        self.tick()
        self.assert_escalated(7, "main moved")

    def test_main_moved_unprotected_branch_reports_clean_but_head_differs(self):
        self.to_publish()
        self.deps.base_head = "bbb"  # CLEAN, yet the base branch advanced since the PR's base
        self.deps.gate_out = {"action": "merge", "reasons": [], "ci": "green"}
        self.tick()
        self.assert_escalated(7, "main moved")

    def test_unknown_merge_state_escalates(self):
        self.to_publish()
        self.deps.merge_state = "UNKNOWN"
        self.deps.gate_out = {"action": "merge", "reasons": [], "ci": "green"}
        self.tick()
        self.assert_escalated(7, "main moved")

    def test_restart_with_pending_merge_pr_still_merges(self):
        self.to_publish()
        p2 = PO.Poller(self.board, self.cfg, self.deps, pol=T.TEST_POL)
        self.assertTrue(p2.state["cards"]["7"]["merge_pr"])
        self.deps.gate_out = {"action": "merge", "reasons": [], "ci": "green"}
        p2.tick()
        self.assertEqual(len(self.merges()), 1)
        self.assertEqual(self.board.card(7)["status"], "Done")
        self.assertNotIn("blocked", [e["event"] for e in self.ledger()])

    def test_escalated_card_dragged_to_done_is_merged_by_manual_override(self):
        self.to_publish(tier="hard")
        self.assert_escalated(7, "hard")
        # depends on merge_on_done (ships false; the owner turns it on): Done drag then squash-merges
        self.p.cfg["merge_on_done"] = True
        self.deps.open_prs = ["agent/7-card-7-title"]
        self.deps.gate_out = {"action": "merge", "reasons": [], "ci": "green"}
        self.board.set_status("I7", "Done")
        self.tick()
        m = self.merges()
        self.assertEqual(len(m), 1)
        self.assertIn("--squash", m[0])
        self.assertIn("merged_on_done", [e["event"] for e in self.ledger()])
        self.assertNotIn("7", self.p.state["cards"])

    def test_auto_merge_off_keeps_old_behavior(self):
        self.p.cfg["auto_merge"] = False
        self.to_publish()
        self.assert_escalated(7, "auto_merge is off")

    def test_pending_card_is_not_orphaned_and_drag_cancels(self):
        self.to_publish()
        self.deps.gate_out = {"action": "wait", "reasons": [], "ci": "pending"}
        self.tick()
        self.assertEqual(self.board.card(7)["status"], "In progress")
        self.board.set_status("I7", "Blocked")
        self.tick()
        self.assertFalse(self.merges())
        self.assertFalse(self.cs(7)["merge_pr"])

    def test_shipped_config_and_reviewer_prompt(self):
        self.assertIs(PO.load_cfg()["auto_merge"], True)
        self.assertIn("ESCALATE:", self.p.prompt(
            {"number": 1, "goal": "g", "scope": [], "acceptance": "a", "round": 1}, {"title": "t"}, "reviewer"))


class PlanBoard(T.FakeBoard):
    """FakeBoard + issue events and label removal; comments also land in deps.comments with a timestamp."""
    def __init__(self, deps):
        super().__init__()
        self.deps, self.events, self.removed = deps, [], []

    def comment(self, n, body):
        super().comment(n, body)
        self.deps.next_id += 1
        self.deps.comments.append({"id": self.deps.next_id, "body": body, "user": {"login": "gearmeterbot"},
                                   "created_at": PO.iso(self.deps.t)})

    def label_events(self, n):
        return list(self.events)

    def remove_label(self, n, name):
        self.removed.append((n, name))
        self.card(n)["labels"] = [l for l in self.card(n)["labels"] if l != name]


class TestPlanApproval(T.Base):
    def setUp(self):
        super().setUp()
        self.board = PlanBoard(self.deps)
        self.p = PO.Poller(self.board, self.cfg, self.deps, pol=T.TEST_POL)

    def has_job(self, n, stage):
        return os.path.exists(os.path.join(self.cfg["job_dir"], "card-%d-%s.job.json" % (n, stage)))

    def label(self, actor, n=7):
        self.deps.t += 1
        self.board.card(n)["labels"].append("approved")
        self.board.events.append({"id": len(self.board.events) + 1, "event": "labeled", "label": {"name": "approved"},
                                  "actor": {"login": actor}, "created_at": PO.iso(self.deps.t)})

    def held(self, n=7):
        self.claim(T.mkcard(n, labels=["plan-approval"]))
        self.assertTrue(self.has_job(n, "plan"))
        self.assertIn("planning only", self.job(n, "plan")["prompt"])
        self.assertFalse(self.has_job(n, "builder"))
        self.finish(n, "plan", text="1. change poller_stages.py")
        self.tick()

    def assert_held(self, n=7):
        self.assertEqual(self.board.card(n)["status"], "Awaiting approval")
        self.assertFalse(self.has_job(n, "builder"))
        self.assertFalse(self.cs(n)["active"])
        self.assertTrue(self.cs(n)["plan_hold"])

    def test_no_opt_in_is_unchanged(self):
        self.claim(T.mkcard(7))
        self.assertTrue(self.has_job(7, "builder"))
        self.assertFalse(self.has_job(7, "plan"))
        self.claim(T.mkcard(8, labels=["approved"]))  # approved alone opts nothing in
        self.assertTrue(self.has_job(8, "builder"))

    def test_opt_in_posts_plan_and_holds(self):
        self.held()
        self.assert_held()
        plans = [c for c in self.board.comments(7) if "<!-- gm-agent plan -->" in c]
        self.assertEqual(len(plans), 1)
        self.assertIn("1. change poller_stages.py", plans[0])
        self.assertIn("plan_posted", [e["event"] for e in self.ledger()])
        self.tick()
        self.tick()
        self.assert_held()

    def test_owner_label_proceeds_to_builder(self):
        self.held()
        self.label("amnon89")
        self.tick()
        self.assertTrue(self.has_job(7, "builder"))
        self.assertEqual(self.board.card(7)["status"], "In progress")
        self.assertTrue(self.cs(7)["active"])
        self.assertIn("plan_approved", [e["event"] for e in self.ledger()])
        self.finish(7, "builder")
        self.tick()
        self.assertTrue(self.has_job(7, "reviewer"))  # the rest of the pipeline runs as before

    def test_non_owner_label_is_ignored_once(self):
        self.held()
        self.label("mallory")
        self.tick()
        self.tick()
        self.assert_held()
        ignored = [c for c in self.board.comments(7) if "not the board owner" in c]
        self.assertEqual(len(ignored), 1)
        self.assertIn("mallory", ignored[0])
        self.assertEqual([e["actor"] for e in self.ledger() if e["event"] == "approval_ignored"], ["mallory"])

    def test_newer_plan_after_approval_removes_label_and_holds(self):
        self.held()
        self.label("amnon89")
        self.board.set_status("I7", "Ready")  # owner sends it back for a new plan before the poller saw the label
        self.tick()
        self.assertTrue(self.has_job(7, "plan"))
        self.assertFalse(self.has_job(7, "builder"))
        self.finish(7, "plan", text="2. revised plan")
        self.tick()
        self.tick()
        self.assert_held()
        self.assertEqual(self.board.removed, [(7, "approved")])
        self.assertNotIn("approved", self.board.card(7)["labels"])
        self.assertTrue(any("re-approval needed" in c for c in self.board.comments(7)))
        self.assertIn("approval_voided", [e["event"] for e in self.ledger()])
        self.label("amnon89")  # re-approved after the new plan: proceeds
        self.tick()
        self.assertTrue(self.has_job(7, "builder"))

    def test_plan_job_does_not_run_the_suite(self):
        self.claim(T.mkcard(7, labels=["plan-approval"]))
        verify = self.job(7, "plan")["verify_cmd"]
        self.assertNotIn("tests/run_all.py", verify)
        self.assertEqual(verify[1:], ["-c", "pass"])

    def test_plan_ignores_failing_verify(self):
        self.claim(T.mkcard(7, labels=["plan-approval"]))
        self.finish(7, "plan", text="1. change poller_stages.py", verify=1)  # red baseline / flaky suite
        self.tick()
        self.assert_held()
        self.assertTrue(any("<!-- gm-agent plan -->" in c for c in self.board.comments(7)))
        self.assertNotEqual(self.board.card(7)["status"], "Blocked")

    def test_prelabelled_approved_is_voided_by_first_plan(self):
        self.board.events.append({"id": 99, "event": "labeled", "label": {"name": "approved"},
                                  "actor": {"login": "amnon89"}, "created_at": PO.iso(self.deps.t - 100)})
        self.claim(T.mkcard(7, labels=["plan-approval", "approved"]))
        self.assertTrue(self.has_job(7, "plan"))  # the label does not skip planning
        self.finish(7, "plan", text="1. change poller_stages.py")
        self.tick()
        self.tick()
        self.assert_held()
        self.assertEqual(self.board.removed, [(7, "approved")])
        self.assertIn("approval_voided", [e["event"] for e in self.ledger()])


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
