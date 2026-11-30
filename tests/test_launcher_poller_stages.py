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
        self.cs(3)["architect_answers"] = 2  # answer cap reached: the next builder question goes to Amnon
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
        self.cs(3)["architect_answers"] = 2  # answer cap reached: the next builder question goes to Amnon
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
                 ("GearMeter.lua", {}, [], ["tools/agent/f7.py", "GearMeter.lua"]),
                 ("GearMeter.toc", {}, [], ["GearMeter.toc"]),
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


class TestVerifyFailures(T.Base):
    """Card #77: proof/poison comments say why verify failed; verify infra errors never poison."""
    SPAWN = "verify crash after 900s\nspawn failed: [WinError 5] Access is denied"

    def fail(self, n, stage, vexit, tail):
        cls = list(M.P.classify({"is_error": False}, "RESULT: DONE", vexit == 0, vexit, tail))
        self.finish(n, stage, verify=vexit, test_tail=tail, classify=cls)
        self.tick()

    def to_proof(self, n=7):
        self.finish(n, "builder")
        self.tick()
        self.finish(n, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.assertEqual(self.cs(n)["stage"], "proof")

    def test_poison_comment_carries_verify_exit_and_tail(self):
        tail = "Ran 19 tests\nFAIL: test_x\n18/19 regression tests passed.\nFAILED: test_launcher_policy.py"
        self.claim(T.mkcard(7))
        for _ in range(6):
            if self.board.card(7)["status"] == "Blocked":
                break
            self.fail(7, "builder", 1, tail)
        self.assertEqual(self.board.card(7)["status"], "Blocked")
        last = self.board.comments(7)[-1]
        self.assertIn("(poison)", last)
        self.assertIn("verify failed (exit 1): FAILED: test_launcher_policy.py", last)
        self.assertIn("verify exit: 1", last)
        self.assertIn("FAIL: test_x\n18/19 regression tests passed.\nFAILED: test_launcher_policy.py", last)
        self.assertNotIn("Ran 19 tests", last)  # last 3 lines only

    def test_proof_failed_twice_comment_says_why(self):
        tail = "17/18 regression tests passed.\nFAILED: check_locals.py"
        self.claim(T.mkcard(7))
        self.to_proof()
        self.fail(7, "proof", 1, tail)
        self.fail(7, "proof", 1, tail)
        last = self.board.comments(7)[-1]
        self.assertIn("stage proof failed twice: verify failed (exit 1): FAILED: check_locals.py", last)
        self.assertIn("verify exit: 1", last)

    def test_verify_spawn_error_requeues_then_blocks_never_poisons(self):
        # Replay of #54: proof's verify could not start as the agent user.
        self.claim(T.mkcard(7))
        self.to_proof()
        self.fail(7, "proof", -1, self.SPAWN)
        self.assertEqual(self.board.card(7)["status"], "Ready")
        self.assertEqual(self.cs(7)["attempts"], 0)
        self.assertIn("[WinError 5] Access is denied", self.board.comments(7)[-1])
        self.assertEqual(self.p.state["verify_transient"], {"7": ["proof"]})
        # Re-claimed after the pause: a fresh card state, the streak survives in poller state.
        self.deps.t = self.p.state["quota_until"] + 1
        self.tick()
        self.to_proof()
        self.fail(7, "proof", -1, self.SPAWN)
        self.assertEqual(self.board.card(7)["status"], "Blocked")
        last = self.board.comments(7)[-1]
        self.assertNotIn("poison", last)
        self.assertIn("verify could not run twice at stage proof", last)
        self.assertIn("spawn failed: [WinError 5] Access is denied", last)
        self.assertIn("verify exit: -1", last)
        self.assertNotIn("7", self.p.state.get("verify_transient", {}))

    def test_verify_transient_streak_resets_on_a_real_verify(self):
        self.claim(T.mkcard(7))
        self.to_proof()
        self.fail(7, "proof", -1, self.SPAWN)
        self.deps.t = self.p.state["quota_until"] + 1
        self.tick()
        self.to_proof()
        self.fail(7, "proof", 1, "FAILED: x")  # verify ran: the infra streak is over
        self.assertNotIn("7", self.p.state.get("verify_transient", {}))

    def test_accept_cmd_remaps_absolute_python(self):
        for acc in ("C:/Users/Amnon/AppData/Local/Programs/Python/Python312/python.exe tests/run_all.py",
                    "C:/Python312/python3.exe tests/run_all.py", "python tests/run_all.py"):
            self.assertEqual(self.p._accept_cmd(acc), [self.p.cfg["agent_python"], "tests/run_all.py"], acc)
        self.assertEqual(self.p._accept_cmd("tests/run_all.py x")[0], "tests/run_all.py")


class TestArchitect(T.Base):
    def start(self, n=7, **kw):
        self.claim(T.mkcard(n, **kw))

    def blocked(self, q="which flag should I use?", n=7):
        self.finish(n, "builder", line="RESULT: BLOCKED " + q, text="summary so far")
        self.tick()

    def reply(self, text="use the foo flag", n=7, extra="", line="RESULT: ANSWER", **kw):
        self.finish(n, "architect", line=line, text=text + "\n" + extra + line, **kw)
        self.tick()

    def mentions(self, n=7):
        return [c for c in self.board.comments(n) if "@amnon89" in c]

    def escalations(self):
        return [e for e in self.ledger() if e["event"] == "architect_escalate"]

    def two_answers(self):
        self.start()
        self.blocked("which flag should I use?")
        self.reply("use the foo flag")
        self.blocked("where does the test go?")
        self.reply("put it in tests/test_x.py")

    def test_blocked_builder_starts_architect_not_blocked(self):
        self.start()
        self.blocked()
        self.assertEqual(self.cs(7)["stage"], "architect")
        self.assertEqual(self.board.card(7)["status"], "In progress")
        self.assertNotIn("Blocked", self.board.statuses(7))
        self.assertFalse(self.mentions())
        j = self.job(7, "architect")
        self.assertEqual((j["agent"], j["model"], j["effort"]), ("architect", "opus", "medium"))
        self.assertIn("which flag should I use?", j["prompt"])
        self.assertIn("summary so far", j["prompt"])
        self.assertIn("RESULT: NEEDS_AMNON", j["prompt"])

    def test_answer_posts_comment_and_restarts_builder_same_round(self):
        self.start()
        self.blocked()
        self.reply("use the foo flag")
        self.assertEqual((self.cs(7)["stage"], self.cs(7)["round"]), ("builder", 1))
        self.assertTrue([c for c in self.board.comments(7) if "Architect (answer 1/2):" in c and "use the foo flag" in c])
        self.assertFalse(self.mentions())
        prompt = self.job(7, "builder")["prompt"]
        self.assertIn("Architect answers (binding):", prompt)
        self.assertIn("which flag should I use?", prompt)
        self.assertIn("use the foo flag", prompt)
        ev = [e for e in self.ledger() if e["event"] == "architect_answer"]
        self.assertEqual([e["n"] for e in ev], [1])

    def test_second_answer_prompt_holds_both(self):
        self.two_answers()
        prompt = self.job(7, "builder")["prompt"]
        for frag in ("which flag should I use?", "use the foo flag", "where does the test go?",
                     "put it in tests/test_x.py"):
            self.assertIn(frag, prompt)
        self.assertTrue([c for c in self.board.comments(7) if "Architect (answer 2/2):" in c])

    def test_third_blocked_after_two_answers_escalates_cap(self):
        self.two_answers()
        before = self.job(7, "builder")["attempt_id"]
        self.blocked("a third, different question")
        self.assertEqual(self.board.card(7)["status"], "Blocked")
        m = self.mentions()
        self.assertEqual(len(m), 1)
        for frag in ("a third, different question", "which flag should I use?", "use the foo flag",
                     "where does the test go?", "put it in tests/test_x.py"):
            self.assertIn(frag, m[0])
        self.assertEqual(self.cs(7)["attempt_id"], before)  # no third architect job
        self.assertEqual([e["reason"] for e in self.escalations()], ["cap"])

    def test_repeated_question_escalates_repeat(self):
        self.start()
        self.blocked("Which flag should I use?")
        self.reply("use the foo flag")
        self.blocked("  which FLAG should I use?  please answer ")
        self.assertEqual(self.board.card(7)["status"], "Blocked")
        self.assertEqual([e["reason"] for e in self.escalations()], ["repeat"])
        self.assertEqual(len(self.mentions()), 1)

    def test_malformed_architect_result_escalates_failed_and_counts(self):
        self.start()
        self.blocked()
        self.reply("no idea", line="RESULT: MAYBE")
        self.assertEqual(self.board.card(7)["status"], "Blocked")
        self.assertEqual([e["reason"] for e in self.escalations()], ["failed"])
        self.assertEqual(self.cs(7)["architect_answers"], 1)

    def test_architect_edit_attempt_is_a_failure(self):
        self.start()
        self.blocked()
        self.reply("done", head_sha="def456")
        self.assertEqual([e["reason"] for e in self.escalations()], ["failed"])

    def test_counter_survives_restart_and_reclaim(self):
        self.start()
        self.blocked()
        self.reply("use the foo flag")
        p2 = PO.Poller(self.board, self.cfg, self.deps, pol=T.TEST_POL)
        self.assertEqual(p2.state["cards"]["7"]["architect_answers"], 1)
        self.assertEqual(p2.state["cards"]["7"]["architect_qa"][0]["a"], "use the foo flag")
        # a re-claim (Amnon's reply) builds a fresh card state: the history comes back from the mirror
        fresh = {"number": 7}
        p2._arch_sync(fresh)
        self.assertEqual(fresh["architect_answers"], 1)

    def test_scope_plus_applied_when_free(self):
        self.start()
        self.blocked()
        self.reply("add the helper", extra="SCOPE+: tools/agent/new.py\n")
        self.assertIn("tools/agent/new.py", self.cs(7)["scope"])
        self.assertTrue([c for c in self.board.calls if c[:3] == ("field", "I7", "scope")
                         and "tools/agent/new.py" in c[3]])
        self.assertEqual(self.cs(7)["stage"], "builder")
        self.assertNotIn("SCOPE+", self.board.comments(7)[-1])

    def test_scope_plus_waits_when_overlapping_then_applies(self):
        self.claim(T.mkcard(7), T.mkcard(8, scope=["tools/agent/new.py"]))
        self.blocked()
        self.reply("add the helper", extra="SCOPE+: tools/agent/new.py\n")
        self.assertTrue(self.cs(7)["waiting_scope"])
        self.assertEqual(self.cs(7)["architect_answers"], 0)
        self.assertEqual(self.cs(7)["stage"], "architect")
        n_comments = len(self.board.comments(7))
        self.tick()
        self.assertEqual(len(self.board.comments(7)), n_comments)
        self.assertFalse(self.mentions())
        self.cs(8)["active"] = False  # the other card finished
        self.tick()
        self.assertEqual(self.cs(7)["stage"], "builder")
        self.assertEqual(self.cs(7)["architect_answers"], 1)
        self.assertIn("tools/agent/new.py", self.cs(7)["scope"])
        self.assertFalse(self.cs(7).get("waiting_scope"))

    def test_scope_plus_protected_path_escalates(self):
        self.start()
        self.blocked()
        self.reply("edit the workflow", extra="SCOPE+: .github/workflows/ci.yml\n")
        self.assertEqual(self.board.card(7)["status"], "Blocked")
        self.assertEqual([e["reason"] for e in self.escalations()], ["architect"])
        self.assertEqual(len(self.mentions()), 1)
        self.assertNotIn(".github/workflows/ci.yml", self.cs(7)["scope"])

    def test_needs_amnon_blocks_with_single_mention(self):
        self.start()
        self.blocked()
        self.reply("", line="RESULT: NEEDS_AMNON pick flag A or B? default A")
        self.assertEqual(self.board.card(7)["status"], "Blocked")
        m = self.mentions()
        self.assertEqual(len(m), 1)
        self.assertIn("needs you: pick flag A or B? default A", m[0])
        self.assertEqual([e["reason"] for e in self.escalations()], ["architect"])

    def test_shipped_config(self):
        cfg = PO.load_cfg()
        self.assertEqual((cfg["architect_model"], cfg["architect_effort"], cfg["architect_max_answers"]),
                         ("opus", "medium", 2))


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


class StatDeps(AutoDeps):
    STAT = " tools/agent/f7.py | 4 ++--\n 1 file changed, 2 insertions(+), 2 deletions(-)"

    def __init__(self):
        super().__init__()
        self.stat = self.STAT

    def git(self, argv, cwd):
        rc, out = super().git(argv, cwd)
        if "diff" in argv and "--stat" in argv and rc == 0:
            return 0, self.stat or ""
        return rc, out


class TestPrBody(T.Base):
    def setUp(self):
        super().setUp()
        self.deps = StatDeps()
        self.p = PO.Poller(self.board, self.cfg, self.deps, pol=T.TEST_POL)

    def run_to_publish(self, n=7, card=None, blank=False, builder_text="added the thing\nRESULT: DONE",
                       proof_text="69/69 regression tests passed.\nAll clear."):
        self.claim(card or T.mkcard(n))
        if blank:  # fields the card or the run never recorded
            self.board.card(n).update(goal="", level="")
            self.cs(n).update(goal="", level="")
        self.finish(n, "builder", text=builder_text)
        self.tick()
        self.finish(n, "reviewer", line="RESULT: APPROVE", text="looks good")
        self.tick()
        self.finish(n, "proof", text=proof_text)
        self.deps.gate_out = {"action": "wait", "reasons": ["CI not green"], "ci": "pending"}
        self.tick()

    def creates(self):
        return [c for c in self.deps.gh_calls if c[:2] == ["pr", "create"]]

    def body(self, call):
        return call[call.index("--body") + 1]

    def test_pr_body_has_what_how_why(self):
        self.run_to_publish()
        self.assertEqual(len(self.creates()), 1)
        b = self.body(self.creates()[0])
        for part in ("## What", "## How", "## Why", "## Verification", "none: dark slice", "do thing 7",
                     "added the thing", "tools/agent/f7.py | 4", "Card #7: Card 7 title", "Closes #7",
                     "Level: light", "Review rounds: 1", "Reviewer verdict: APPROVE",
                     "69/69 regression tests passed."):
            self.assertIn(part, b)
        self.assertLessEqual(len(b.splitlines()), 60)

    def test_pr_body_missing_data_not_recorded(self):
        self.deps.stat = ""
        self.run_to_publish(blank=True, builder_text="", proof_text="all fine")
        creates = self.creates()
        self.assertEqual(len(creates), 1)  # creation is never failed by gaps
        b = self.body(creates[0])
        self.assertIn("(not recorded)", b)
        self.assertIn("Proof: (not recorded)", b)
        self.assertIn("Level: (not recorded)", b)
        self.assertIn("Closes #7", b)

    def test_pr_body_updated_on_existing_pr(self):
        self.run_to_publish()
        self.deps.open_prs.append(self.cs(7)["branch"])  # the PR now exists; a rework round republishes
        self.deps.stat = " tools/agent/f7.py | 9 +++++++++\n"
        self.finish(7, "builder", text="reworked\nRESULT: DONE")
        cs = self.cs(7)
        cs.update(active=True, stage="builder", round=2)
        self.p._publish(cs, T.mkcard(7), {"head_sha": "abc123", "test_tail": "70/70 regression tests passed."})
        edits = [c for c in self.deps.gh_calls if c[:2] == ["pr", "edit"]]
        self.assertEqual(len(edits), 1)
        self.assertEqual(len(self.creates()), 1)  # no second PR
        b = self.body(edits[0])
        self.assertIn("tools/agent/f7.py | 9", b)
        self.assertIn("70/70 regression tests passed.", b)
        self.assertIn("Closes #7", b)


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
