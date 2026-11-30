#!/usr/bin/env python3
"""Pins tools/agent/poller.py with fakes: board, git, gh, clock and progress. No network,
no real git, no worker process (tests write result files the way the worker would)."""
import json
import os
import re
import shutil
import socket
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402
import progress as RP  # noqa: E402
import policy as P  # noqa: E402
TEST_POL = dict(P.load_policy(), max_parallel=2, day_cap=1_800_000, week_cap=6_000_000, week_warn_frac=0.8, reserve_mult=1.2)  # tests pin the caps; live values may differ
import worker as W  # noqa: E402


class FakeBoard:
    def __init__(self):
        self.cards, self.calls, self.reads = [], [], 0

    def read(self):
        self.reads += 1
        return [dict(c) for c in self.cards]

    def card(self, n):
        return next(c for c in self.cards if c["number"] == n)

    def set_status(self, item_id, name, why=None):
        self.calls.append(("status", item_id, name))
        for c in self.cards:
            if c["item_id"] == item_id:
                c["status"] = name
        if why is not None:
            self.set_why(item_id, why)

    def set_why(self, item_id, text):
        self.whys = getattr(self, "whys", [])
        self.whys.append((item_id, text))

    def set_field(self, item_id, field, value):
        self.calls.append(("field", item_id, field, value))
        if field == "depends_on":  # persist like the real board, so the next read sees it
            for c in self.cards:
                if c["item_id"] == item_id:
                    c["depends_on"] = [int(x) for x in re.findall(r"#(\d+)", value or "")]

    def comment(self, n, body):
        self.calls.append(("comment", n, body))

    def add_label(self, n, name):
        self.calls.append(("add_label", n, name))
        c = self.card(n)
        c["labels"] = list(c.get("labels") or []) + [name]

    def remove_label(self, n, name):
        self.calls.append(("remove_label", n, name))
        c = self.card(n)
        c["labels"] = [x for x in (c.get("labels") or []) if x != name]

    def comments(self, n):
        return [c[2] for c in self.calls if c[0] == "comment" and c[1] == n]

    def statuses(self, n):
        return [c[2] for c in self.calls if c[0] == "status" and c[1] == "I%d" % n]


class FakeDeps:
    def __init__(self):
        self.t = 1_800_000_000.0
        self.progress = RP
        self.git_calls, self.gh_calls = [], []
        self.labels, self.closed, self.open_prs, self.comments = [], [], [], []
        self.not_planned = []  # issues closed as not planned on GitHub
        self.git_fail = None
        self.page_size = None
        self.next_id = 100
        self.gate_calls, self.gate_out = [], {"action": "merge", "reasons": []}
        self.login, self.timeline = "gearmeterbot", []
        self.texts, self.hashes, self.git_diff_rc = {}, {}, None  # fake files: path -> text / sha256; diff rc override

    def read_text(self, path):
        return self.texts.get(path)

    def file_sha256(self, path):
        return self.hashes.get(path)

    def gate(self, pr, cwd):
        self.gate_calls.append((pr, cwd))
        return 0, "noise\n" + json.dumps(self.gate_out)

    def clock(self):
        return self.t

    def git(self, argv, cwd):
        self.git_calls.append((list(argv), cwd))
        if self.git_fail and self.git_fail in argv:
            return 1, "boom"
        if argv and argv[0] == "diff" and self.git_diff_rc is not None:
            return self.git_diff_rc, ""
        return 0, ""

    def gh(self, argv):
        self.gh_calls.append(list(argv))
        a = list(argv)
        if a[:2] == ["issue", "view"]:
            return 0, json.dumps({"labels": [{"name": n} for n in self.labels]})
        if a[:2] == ["issue", "list"]:
            return 0, json.dumps([{"number": n} for n in self.closed] +
                                 [{"number": n, "stateReason": "NOT_PLANNED"} for n in self.not_planned])
        if a[:2] == ["pr", "list"]:
            if "--head" in a:
                h = a[a.index("--head") + 1]
                return 0, json.dumps([{"url": "https://x/pull/1"}] if h in self.open_prs else [])
            return 0, json.dumps([{"headRefName": h, "number": 200 + i} for i, h in enumerate(self.open_prs)])
        if a[:2] == ["pr", "close"] and a[2] in self.open_prs:
            self.open_prs.remove(a[2])
            return 0, ""
        if a[:2] in (["issue", "close"], ["pr", "close"], ["pr", "merge"], ["pr", "comment"]):
            return 0, ""
        if a[:2] == ["pr", "create"]:
            return 0, "https://github.com/amnon89/GearMeter/pull/9\n"
        if a[0] == "api" and "-X" in a:
            method = a[a.index("-X") + 1]
            body = next(x for x in a if x.startswith("body="))[5:]
            if method == "POST":
                self.next_id += 1
                self.comments.append({"id": self.next_id, "body": body, "user": {"login": "amnon89"},
                                      "created_at": "2099-01-01T00:00:00Z"})
                return 0, json.dumps({"id": self.next_id})
            cid = int(a[a.index("-X") + 2].rsplit("/", 1)[1])
            for c in self.comments:
                if c["id"] == cid:
                    c["body"] = body
            return 0, "{}"
        if a == ["api", "user"]:
            if self.login is None:
                return 1, "gh: not logged in"
            return 0, json.dumps({"login": self.login})
        if a[0] == "api" and a[-1].endswith("/timeline"):
            return 0, json.dumps(self.timeline)
        if a[0] == "api":
            assert "--paginate" in a, "comment lists must be paginated"
            size = self.page_size or max(1, len(self.comments))
            pages = [self.comments[i:i + size] for i in range(0, len(self.comments), size)] or [[]]
            return 0, "".join(json.dumps(pg) for pg in pages)  # gh prints one array per page
        return 1, "unexpected " + " ".join(a)


def mkcard(n, **kw):
    c = {"number": n, "title": "Card %d title" % n, "body": "", "state": "open", "archived": False,
         "author": "amnon89", "status": "Ready", "item_id": "I%d" % n, "goal": "do thing %d" % n,
         "acceptance": "python tests/test_x.py", "scope": ["tools/agent/f%d.py" % n], "tier": "medium",
         "level": "light", "model": "sonnet", "effort": "medium", "type": "feature", "est_tokens": 50000,
         "priority": None, "depends_on": [], "ready_since": "2026-01-0%dT00:00:00Z" % n, "poison": False}
    c.update(kw)
    return c


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.cfg = {"job_dir": os.path.join(self.tmp, "jobs"), "state_path": os.path.join(self.tmp, "s", "state.json"),
                    "ledger_path": os.path.join(self.tmp, "s", "ledger.jsonl"),
                    "pause_path": os.path.join(self.tmp, "s", "pause"),
                    "agent_repo": "AGENT_REPO", "source_repo": "SRC_REPO", "control_issue": None}
        self.board, self.deps = FakeBoard(), FakeDeps()
        self.p = PO.Poller(self.board, self.cfg, self.deps, pol=TEST_POL)

    # helpers
    def tick(self, dt=60):
        self.deps.t += dt
        self.p.tick()

    def cs(self, n):
        return self.p.state["cards"][str(n)]

    def job(self, n, stage):
        with open(os.path.join(self.cfg["job_dir"], "card-%d-%s.job.json" % (n, stage)), encoding="utf-8") as f:
            return json.load(f)

    def finish(self, n, stage, line="RESULT: DONE", text="done", verify=0, is_error=False, status=None,
               tokens=1000, **extra):
        job = self.job(n, stage)
        cli = {"type": "result", "result": text, "is_error": is_error, "subtype": "success",
               "usage": {"input_tokens": tokens, "output_tokens": 500}}
        if status:
            cli["api_error_status"] = status
        res = {"card": n, "stage": stage, "attempt_id": job["attempt_id"], "outcome": "ok", "cli": cli,
               "result_line": line, "verify_exit": verify, "head_sha": "abc123", "changed_files": [],
               "classify": list(P.classify(cli, line, verify == 0)), "error": None}
        res.update(extra)
        W._atomic_json(os.path.join(self.cfg["job_dir"], "card-%d-%s.result.json" % (n, stage)), res)

    def ledger(self):
        with open(self.cfg["ledger_path"], encoding="utf-8") as f:
            return [json.loads(l) for l in f if l.strip()]

    def claim(self, *cards):
        self.board.cards.extend(cards)
        self.tick()


class TestPipeline(Base):
    def test_full_light_pipeline_to_pr(self):
        self.claim(mkcard(7, title="Add Foo"))
        self.assertEqual(self.board.statuses(7), ["In progress"])
        j = self.job(7, "builder")
        self.assertEqual((j["agent"], j["model"], j["slug"], j["repo"]), ("builder", "sonnet", "add-foo", "AGENT_REPO"))
        self.assertEqual(j["verify_cmd"][1:], ["tests/run_all.py"])
        self.assertIn("do thing 7", j["prompt"])
        self.assertIn(["bundle", "create", os.path.join(self.cfg["job_dir"], "card-7-base.bundle"), "origin/main"],
                      [c[0] for c in self.deps.git_calls])
        self.finish(7, "builder")
        self.tick()
        self.assertEqual(self.cs(7)["stage"], "reviewer")
        self.assertEqual(self.job(7, "reviewer")["agent"], "reviewer")
        self.finish(7, "reviewer", line="RESULT: CHANGES", text="1. fix the null case")
        self.tick()
        self.assertEqual(self.cs(7)["stage"], "builder")
        self.assertEqual(self.cs(7)["round"], 2)
        self.assertIn("1. fix the null case", self.job(7, "builder")["prompt"])
        self.finish(7, "builder")
        self.tick()
        self.finish(7, "reviewer", line="RESULT: APPROVE", text="looks good")
        self.tick()
        self.assertEqual(self.cs(7)["stage"], "proof")
        pj = self.job(7, "proof")
        self.assertEqual((pj["agent"], pj["verify_cmd"]), ("runner", [self.p.cfg["agent_python"], "tests/test_x.py"]))
        self.finish(7, "proof")
        self.tick()
        self.assertEqual(self.board.card(7)["status"], "Awaiting approval")
        self.assertFalse(self.cs(7)["active"])
        branch = "agent/7-add-foo"
        gits = [c[0] for c in self.deps.git_calls]
        self.assertIn(["-c", "safe.directory=AGENT_REPO", "-c", "core.hooksPath=NUL", "fetch", "AGENT_REPO", branch], gits)
        self.assertIn(["-c", "core.hooksPath=NUL", "push", "origin", "FETCH_HEAD:refs/heads/" + branch], gits)
        create = [c for c in self.deps.gh_calls if c[:2] == ["pr", "create"]]
        self.assertEqual(len(create), 1)
        self.assertEqual(create[0][create[0].index("--head") + 1], branch)
        last = self.board.comments(7)[-1]
        self.assertIn("@amnon89", last)
        self.assertIn("https://github.com/amnon89/GearMeter/pull/9", last)
        self.assertEqual([e["event"] for e in self.ledger()].count("claim"), 1)

    def test_five_change_rounds_then_blocked(self):
        self.claim(mkcard(3))
        for r in range(5):
            self.finish(3, "builder")
            self.tick()
            self.finish(3, "reviewer", line="RESULT: CHANGES", text="again %d" % r)
            self.tick()
        self.assertEqual(self.board.card(3)["status"], "Blocked")
        self.assertIn("5 rounds", self.board.comments(3)[-1])

    def test_builder_blocked_result_starts_architect_stage(self):
        self.claim(mkcard(3))
        self.finish(3, "builder", line="RESULT: BLOCKED which API?")
        self.tick()
        self.assertNotEqual(self.board.card(3)["status"], "Blocked")
        self.assertNotIn("@amnon89", "\n".join(self.board.comments(3)))
        self.assertIn("which API?", self.job(3, "architect")["prompt"])

    def test_push_failure_is_a_failed_attempt_not_a_pr(self):
        self.claim(mkcard(3))
        self.finish(3, "builder")
        self.tick()
        self.finish(3, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.deps.git_fail = "push"
        self.finish(3, "proof")
        self.tick()
        self.assertEqual(self.board.card(3)["status"], "In progress")
        self.assertEqual(self.cs(3)["attempts"], 1)
        self.assertFalse([c for c in self.deps.gh_calls if c[:2] == ["pr", "create"]])

    def test_existing_pr_is_reused(self):
        self.claim(mkcard(3, title="Zed"))
        self.finish(3, "builder")
        self.tick()
        self.finish(3, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.deps.open_prs = ["agent/3-zed"]
        self.finish(3, "proof")
        self.tick()
        self.assertFalse([c for c in self.deps.gh_calls if c[:2] == ["pr", "create"]])
        self.assertIn("pull/1", self.board.comments(3)[-1])

    def test_prior_findings_and_new_owner_comments_in_prompt(self):
        self.deps.comments = [
            {"id": 1, "body": "old note", "user": {"login": "amnon89"}, "created_at": "2000-01-01T00:00:00Z"},
            {"id": 2, "body": "please use the cache", "user": {"login": "amnon89"}, "created_at": "2099-01-01T00:00:00Z"},
            {"id": 3, "body": "<!-- gm-agent:poller -->\nbot", "user": {"login": "amnon89"}, "created_at": "2099-01-01T00:00:00Z"},
            {"id": 4, "body": "stranger", "user": {"login": "evil"}, "created_at": "2099-01-01T00:00:00Z"}]
        self.board.cards.append(mkcard(4))
        self.p.state["cards"]["4"] = {"findings": "old finding", "last_run_iso": "2001-01-01T00:00:00Z"}
        self.tick()
        prompt = self.job(4, "builder")["prompt"]
        self.assertIn("please use the cache", prompt)
        self.assertNotIn("old finding", prompt)  # a fresh claim starts with no findings
        self.assertNotIn("old note", prompt)
        self.assertNotIn("stranger", prompt)
        self.assertNotIn("bot", prompt.replace("builder", ""))


class TestClaiming(Base):
    def test_lint_failure_blocks_with_one_comment(self):
        self.claim(mkcard(5, goal="", est_tokens=None, author="someone"))  # a real blocker plus missing fields
        self.assertEqual(self.board.card(5)["status"], "Blocked")
        cm = self.board.comments(5)
        self.assertEqual(len(cm), 1)
        self.assertIn("missing field 'goal'", cm[0])
        self.assertIn("est_tokens", cm[0])
        self.assertFalse(self.p.active())
        self.tick()
        self.assertEqual(len(self.board.comments(5)), 1)  # Blocked cards are not re-linted

    # ---- planner stage (#14) ----
    def test_missing_only_fields_goes_to_planning_not_blocked(self):
        self.claim(mkcard(5, goal="", est_tokens=None))
        self.assertEqual(self.board.card(5)["status"], "Planning")
        self.assertNotIn("Blocked", self.board.statuses(5))
        cm = self.board.comments(5)
        self.assertEqual(len(cm), 1)
        self.assertIn("missing field 'goal'", cm[0])
        self.assertFalse(self.p.active())
        self.assertEqual([e["event"] for e in self.ledger()].count("to_planning"), 1)

    def test_not_owner_card_with_missing_fields_stays_blocked(self):
        self.claim(mkcard(5, goal="", author="stranger"))
        self.assertEqual(self.board.card(5)["status"], "Blocked")
        self.assertNotIn("Planning", self.board.statuses(5))

    def test_planner_runs_once_per_issue_edit(self):
        self.claim(mkcard(5, goal=""))
        self.tick()  # Planning -> planner job
        job = self.job(5, "planner")
        self.assertEqual((job["model"], job["effort"], job["agent"]), ("opus", "medium", "architect"))
        self.assertNotIn("json_schema", job)  # worker.build_cmd never passes --json-schema: no false claim
        self.finish(5, "planner", line="RESULT: BLOCKED which file?", text="RESULT: BLOCKED which file?")
        self.tick()
        self.assertEqual(self.board.card(5)["status"], "Blocked")
        self.assertIn("planner failed", self.board.comments(5)[-1])
        self.board.card(5)["status"] = "Planning"  # dragged back without editing the issue
        for ext in ("result", "job"):
            os.remove(os.path.join(self.cfg["job_dir"], "card-5-planner.%s.json" % ext))
        self.tick()
        self.assertFalse(os.path.exists(os.path.join(self.cfg["job_dir"], "card-5-planner.job.json")))
        self.assertEqual([e["event"] for e in self.ledger()].count("plan_start"), 1)
        self.board.card(5)["body"] = "edited: goal is X"  # an issue edit re-plans
        self.tick()
        self.assertEqual([e["event"] for e in self.ledger()].count("plan_start"), 2)

    def test_profile_card_planner_is_opus_high_researcher(self):
        self.claim(mkcard(5, goal="", type="profile"))
        self.tick()
        job = self.job(5, "planner")
        self.assertEqual((job["model"], job["effort"], job["agent"]), ("opus", "high", "researcher"))

    def _plan(self, **fields):
        t = {"title": "t", "goal": "g", "scope": ["tools/agent/f5.py"], "anchors": [], "tier": "easy",
             "acceptance": "python tests/test_x.py", "type": "impl", "level": "light", "model": "sonnet",
             "effort": "medium", "est_tokens": 40000, "depends_on": [], "routing_reason": "small impl",
             "baseline_passes": False}
        t.update(fields)
        return t

    def _finish_plan(self, n, plan):
        text = "plan\n```json\n%s\n```\nRESULT: DONE" % json.dumps(plan)
        self.finish(n, "planner", text=text)

    def test_easy_single_self_plan_goes_back_to_ready(self):
        self.cfg["plan_root"] = os.path.join(self.tmp, "norepo")  # no repo: skip the re-search
        self.p.cfg["plan_root"] = self.cfg["plan_root"]
        self.claim(mkcard(5, goal=""))
        self.tick()
        self._finish_plan(5, {"kind": "self", "changes": [], "impact": [], "excluded": [], "questions": [],
                              "routing_reason": "easy impl", "fields": self._plan()})
        self.tick()
        self.assertIn("Ready", self.board.statuses(5))
        self.assertIn(("field", "I5", "goal", "g"), self.board.calls)
        self.assertIn("**Plan**", self.board.comments(5)[-1])

    def test_children_wait_for_owner_approve(self):
        self.p.cfg["plan_root"] = os.path.join(self.tmp, "norepo")
        made = []

        def gh(argv, orig=self.deps.gh):
            if argv[:2] == ["issue", "create"]:
                made.append(argv)
                return 0, "https://github.com/amnon89/GearMeter/issues/%d\n" % (60 + len(made))
            if argv[:2] == ["project", "item-add"]:
                return 0, json.dumps({"id": "C%d" % (60 + len(made))})
            if argv[:2] == ["issue", "edit"]:
                return 0, ""
            return orig(argv)
        self.deps.gh = gh
        self.claim(mkcard(5, goal=""))
        self.tick()
        kids = [self._plan(title="a", tier="medium"), self._plan(title="b", tier="medium", after=[0])]
        self._finish_plan(5, {"kind": "children", "changes": [], "impact": [], "excluded": [], "questions": [],
                              "routing_reason": "two steps", "children": kids})
        self.tick()
        self.assertEqual(len(made), 2)
        self.assertEqual(self.board.card(5)["status"], "Blocked")
        self.assertIn(("field", "C61", "status", "Backlog"), self.board.calls)
        self.assertIn(("field", "C62", "depends_on", "#61"), self.board.calls)
        self.tick()
        self.assertNotIn(("status", "C61", "Ready"), self.board.calls)  # no approval yet
        self.deps.comments.append({"id": 1, "body": "looks good\n/approve", "user": {"login": "amnon89"},
                                   "created_at": "2099-01-01T00:00:00Z"})
        self.tick()
        self.assertIn(("status", "C61", "Ready"), self.board.calls)
        self.assertIn(("status", "C62", "Ready"), self.board.calls)

    def test_planner_job_uses_fenced_json_path(self):
        # The real worker command line for the planner job: no --json-schema, so the schema must be in the prompt
        # and the plan comes back as a ```json block that extract_plan reads.
        import plan_apply as PA
        self.claim(mkcard(5, goal=""))
        self.tick()
        job = self.job(5, "planner")
        cmd = W.build_cmd(job, ["claude"], "EMPTY")
        self.assertNotIn("--json-schema", cmd)
        self.assertEqual(cmd[cmd.index("--model") + 1], "opus")
        self.assertIn(json.dumps(PA.load_schema(), separators=(",", ":"), sort_keys=True), job["prompt"])
        self.assertIn("```json", job["prompt"])
        plan = {"kind": "failed", "changes": [], "impact": [], "excluded": [], "questions": ["q"],
                "routing_reason": "r"}
        self.assertEqual(PA.extract_plan({"result": "x\n```json\n%s\n```\nRESULT: DONE" % json.dumps(plan)}), plan)

    def test_failed_plan_posts_planner_questions(self):
        self.p.cfg["plan_root"] = os.path.join(self.tmp, "norepo")
        self.claim(mkcard(5, goal=""))
        self.tick()
        self._finish_plan(5, {"kind": "failed", "changes": [], "impact": [], "excluded": [],
                              "questions": ["Which tooltip line?", "Is bag scanning in scope?"],
                              "routing_reason": "cannot route"})
        self.tick()
        self.assertEqual(self.board.card(5)["status"], "Blocked")
        cm = self.board.comments(5)[-1]
        self.assertIn("planner failed, nothing created", cm)
        self.assertIn("Planner questions:\n- Which tooltip line?\n- Is bag scanning in scope?", cm)
        self.assertEqual(self.p.state["plans"]["5"]["status"], "failed")

    def test_second_child_create_failure_lists_orphan_and_blocks(self):
        self.p.cfg["plan_root"] = os.path.join(self.tmp, "norepo")
        made = []

        def gh(argv, orig=self.deps.gh):
            if argv[:2] == ["issue", "create"]:
                made.append(argv)
                if len(made) == 2:
                    return 1, "HTTP 502"
                return 0, "https://github.com/amnon89/GearMeter/issues/61\n"
            if argv[:2] == ["project", "item-add"]:
                return 0, json.dumps({"id": "C61"})
            if argv[:2] == ["issue", "edit"]:
                return 0, ""
            return orig(argv)
        self.deps.gh = gh
        self.claim(mkcard(5, goal=""))
        self.tick()
        kids = [self._plan(title="a", tier="medium"), self._plan(title="b", tier="medium")]
        self._finish_plan(5, {"kind": "children", "changes": [], "impact": [], "excluded": [], "questions": [],
                              "routing_reason": "two steps", "children": kids})
        self.tick()
        self.assertEqual(len(made), 2)
        self.assertEqual(self.board.card(5)["status"], "Blocked")
        cm = self.board.comments(5)[-1]
        self.assertIn("planner failed part-way", cm)
        self.assertIn("HTTP 502", cm)
        self.assertIn("already created, close or adopt: #61", cm)
        st = self.p.state["plans"]["5"]
        self.assertEqual((st["status"], st["created"]), ("failed", [61]))
        self.tick()  # not re-applied, not re-planned without an edit
        self.assertEqual(len(made), 2)

    def test_stale_planner_without_result_blocks(self):
        self.claim(mkcard(5, goal=""))
        self.tick()
        jp = os.path.join(self.cfg["job_dir"], "card-5-planner.job.json")
        self.assertTrue(os.path.exists(jp))
        limit = self.p.cfg["timeout_s"] + self.p.cfg["stall_s"]
        self.tick(dt=limit - 120)
        self.assertEqual(self.board.card(5)["status"], "Planning")  # still inside the window
        self.tick(dt=300)
        self.assertEqual(self.board.card(5)["status"], "Blocked")
        self.assertIn("planner produced no result within %ds" % limit, self.board.comments(5)[-1])
        self.assertFalse(os.path.exists(jp))  # withdrawn: no Opus spend after Blocked
        self.assertEqual([e["event"] for e in self.ledger()].count("plan_stale"), 1)
        self.tick()
        self.assertEqual([e["event"] for e in self.ledger()].count("plan_start"), 1)

    def test_planner_day_cap_waits(self):
        cap = self.p.pol["planner"]
        self.p.state["plan_spend"] = [[self.deps.t, cap["day_cap"] - cap["est_tokens"] + 1]]
        self.claim(mkcard(5, goal=""))
        self.tick()
        self.assertEqual(self.board.card(5)["status"], "Planning")
        self.assertFalse(os.path.exists(os.path.join(self.cfg["job_dir"], "card-5-planner.job.json")))
        self.assertIn(("I5", "Waiting: planner day cap"), self.board.whys)
        self.assertNotIn("plan_start", [e["event"] for e in self.ledger()])
        self.tick(dt=86400)  # the window rolls off: the planner starts
        self.assertTrue(os.path.exists(os.path.join(self.cfg["job_dir"], "card-5-planner.job.json")))

    def test_max_parallel_caps_claims(self):
        self.claim(mkcard(1), mkcard(2), mkcard(3))
        self.assertEqual(sorted(self.p.active()), [1, 2])
        self.assertEqual(self.board.card(3)["status"], "Ready")
        self.tick()
        self.assertEqual(sorted(self.p.active()), [1, 2])

    def test_scope_overlap_defers_instead_of_blocking(self):
        self.claim(mkcard(1, scope=["tools/a.py"]), mkcard(2, scope=["tools/a.py"]))
        self.assertEqual(sorted(self.p.active()), [1])
        self.assertEqual(self.board.card(2)["status"], "Ready")
        self.assertEqual(self.board.comments(2), [])

    def test_order_honours_priority(self):
        self.claim(mkcard(1, priority=5), mkcard(2, priority=1), mkcard(3, priority=3))
        self.assertEqual(sorted(self.p.active()), [2, 3])

    def test_closed_dependency_allows_claim_open_blocks(self):
        self.deps.closed = [10]
        self.claim(mkcard(1, depends_on=[10]), mkcard(2, depends_on=[11]))
        self.assertEqual(sorted(self.p.active()), [1])
        self.assertEqual(self.board.card(2)["status"], "Blocked")

    def test_rework_with_own_open_pr_reruns_and_reuses_pr(self):
        # Card 8 sits in Awaiting approval with an open PR; Amnon comments and drags it to Ready.
        self.deps.open_prs = ["agent/8-card-8-title"]
        self.deps.comments = [{"id": 1, "body": "also handle the empty bag case", "user": {"login": "amnon89"},
                               "created_at": "2099-01-01T00:00:00Z"}]
        self.p.state["cards"]["8"] = {"findings": "", "last_run_iso": "2001-01-01T00:00:00Z", "active": False}
        self.claim(mkcard(8))
        self.assertEqual(self.board.card(8)["status"], "In progress")
        self.assertIn("also handle the empty bag case", self.job(8, "builder")["prompt"])
        self.finish(8, "builder")
        self.tick()
        self.finish(8, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.finish(8, "proof")
        self.tick()
        self.assertFalse([c for c in self.deps.gh_calls if c[:2] == ["pr", "create"]])
        self.assertIn("pull/1", self.board.comments(8)[-1])
        self.assertEqual(self.board.card(8)["status"], "Awaiting approval")

    def test_wont_do_closes_issue_pr_and_branch(self):
        self.deps.open_prs = ["agent/8-card-8-title", "agent/99-other"]
        self.p.state["cards"]["8"] = {"active": False, "branch": "agent/8-card-8-title"}
        self.board.cards.append(mkcard(8, status="Won't do"))
        self.board.cards.append(mkcard(99, status="Awaiting approval"))
        self.tick()
        closes = [c for c in self.deps.gh_calls if c[:2] == ["pr", "close"]]
        self.assertEqual(len(closes), 1)
        self.assertEqual(closes[0][2], "agent/8-card-8-title")
        self.assertIn("--delete-branch", closes[0])
        self.assertIn(["issue", "close", "8", "--repo", "amnon89/GearMeter", "--reason", "not planned"],
                      self.deps.gh_calls)
        self.assertFalse([c for c in self.deps.gh_calls if c[:3] == ["issue", "close", "99"]])
        self.assertEqual(self.board.card(8)["status"], "Won't do")
        self.assertIn("wont_do", [e["event"] for e in self.ledger()])

    def test_wont_do_without_pr_deletes_branch_and_closed_card_is_left_alone(self):
        self.p.state["cards"]["8"] = {"active": False, "branch": "agent/8-card-8-title"}
        self.board.cards.append(mkcard(8, status="Won't do"))
        self.tick()
        self.assertTrue([g for g, _ in self.deps.git_calls if "--delete" in g and g[-1] == "agent/8-card-8-title"])
        self.assertTrue([c for c in self.deps.gh_calls if c[:2] == ["issue", "close"]])
        n = len(self.deps.gh_calls)
        self.board.card(8)["state"] = "closed"
        self.tick()
        self.assertFalse([c for c in self.deps.gh_calls[n:] if c[:2] in (["issue", "close"], ["pr", "close"])])

    def test_wont_do_issue_close_failure_is_retried(self):
        self.board.cards.append(mkcard(8, status="Won't do"))
        orig = self.deps.gh
        self.deps.gh = lambda a: (1, "nope") if list(a)[:2] == ["issue", "close"] else orig(a)
        self.tick()
        self.assertIn("wont_do_failed", [e["event"] for e in self.ledger()])
        self.deps.gh = orig
        self.tick()
        self.assertIn("wont_do", [e["event"] for e in self.ledger()])

    def test_wont_do_card_1_does_not_touch_pr_of_card_10(self):
        self.deps.open_prs = ["agent/10-x"]
        self.board.cards.append(mkcard(1, status="Won't do"))
        self.tick()
        self.assertFalse([c for c in self.deps.gh_calls if c[:2] == ["pr", "close"]])
        self.assertTrue([c for c in self.deps.gh_calls if c[:3] == ["issue", "close", "1"]])

    def test_wont_do_skips_active_card(self):
        self.p.state["cards"]["8"] = {"active": True, "branch": "agent/8-x", "stage": "build"}
        self.board.cards.append(mkcard(8, status="Won't do"))
        self.p._wont_do(self.board.read())
        self.assertFalse([c for c in self.deps.gh_calls if c[:2] in (["issue", "close"], ["pr", "close"])])
        self.assertIn("8", self.p.state["cards"])

    def test_wont_do_cleans_local_state(self):
        self.p.cfg["agent_repo"] = os.path.join(self.tmp, "agent")
        os.makedirs(os.path.join(self.p.cfg["agent_repo"], "wt", "card-8"))
        os.makedirs(self.cfg["job_dir"])
        bundle = os.path.join(self.cfg["job_dir"], "card-8-base.bundle")
        with open(bundle, "w") as f:
            f.write("x")
        self.p.state["cards"]["8"] = {"active": False, "branch": "agent/8-card-8-title"}
        self.board.cards.append(mkcard(8, status="Won't do"))
        self.tick()
        gits = [g for g, _ in self.deps.git_calls]
        self.assertTrue([g for g in gits if "worktree" in g and "remove" in g and g[-1].endswith("card-8")])
        self.assertTrue([g for g in gits if g[-3:] == ["branch", "-D", "agent/8-card-8-title"]])
        self.assertFalse(os.path.exists(bundle))
        self.assertNotIn("8", self.p.state["cards"])

    def test_wont_do_no_status_is_noop(self):
        self.board.cards.append(mkcard(8, status=None))
        self.p._wont_do(self.board.read())
        self.assertEqual(self.deps.gh_calls, [])
        self.assertEqual(self.deps.git_calls, [])

    # ---- #95: closed as not planned leaves no trace ----
    def close_not_planned(self, n):
        self.board.card(n)["state"] = "closed"
        self.deps.not_planned.append(n)

    def assert_idempotent(self, n):
        gh, calls, git = len(self.deps.gh_calls), len(self.board.calls), len(self.deps.git_calls)
        self.tick()
        self.tick()
        self.assertFalse([c for c in self.deps.gh_calls[gh:] if c[:2] in (["issue", "close"], ["pr", "close"])])
        self.assertFalse([c for c in self.board.calls[calls:] if c[0] in ("status", "field") and c[1] == "I%d" % n])
        self.assertFalse([c for c in self.board.calls[calls:] if c[0] == "field" and c[2] == "depends_on"])
        self.assertFalse([g for g, _ in self.deps.git_calls[git:] if "--delete" in g or "-D" in g])
        self.assertNotIn(str(n), self.p.state["cards"])

    def test_not_planned_on_github_from_ready_cleans_up(self):
        self.deps.open_prs = ["agent/8-card-8-title"]
        self.p.state["cards"]["8"] = {"active": False, "branch": "agent/8-card-8-title"}  # an earlier run's PR
        self.board.cards.append(mkcard(8, status="Ready"))
        self.close_not_planned(8)
        self.tick()
        closes = [c for c in self.deps.gh_calls if c[:2] == ["pr", "close"]]
        self.assertEqual([c[2] for c in closes], ["agent/8-card-8-title"])
        self.assertIn("--delete-branch", closes[0])
        self.assertFalse([c for c in self.deps.gh_calls if c[:2] == ["issue", "close"]])  # already closed
        self.assertEqual(self.board.statuses(8), ["Won't do"])  # never claimed, never Blocked
        self.assertNotIn("8", self.p.state["cards"])
        self.assertFalse(os.path.exists(os.path.join(self.cfg["job_dir"], "card-8-builder.job.json")))
        self.assert_idempotent(8)

    def test_not_planned_from_blocked_releases_dependent_card(self):
        self.board.cards.append(mkcard(8, status="Blocked"))
        self.claim(mkcard(9, depends_on=[8]))
        self.tick()  # the label follows a tick after the block
        self.assertEqual(self.board.card(9)["status"], "Blocked")
        self.assertIn("blocked:dep", self.board.card(9)["labels"])
        self.close_not_planned(8)
        self.tick()
        self.assertEqual(self.board.card(8)["status"], "Won't do")
        self.assertIn(("field", "I9", "depends_on", ""), self.board.calls)
        self.assertEqual(self.board.card(9)["depends_on"], [])
        self.assertEqual(self.board.card(9)["status"], "In progress")  # claimable again, claimed same tick
        self.assertNotIn("blocked:dep", self.board.card(9)["labels"])
        self.assertFalse([w for _, w in getattr(self.board, "whys", []) if "needs Amnon" in w])
        self.assert_idempotent(8)

    def test_wont_do_drag_drops_dep_but_keeps_other_open_deps(self):
        self.board.cards.append(mkcard(7, status="Backlog"))
        self.board.cards.append(mkcard(8, status="Blocked"))
        self.claim(mkcard(9, depends_on=[7, 8]))
        self.assertEqual(self.board.card(9)["status"], "Blocked")
        self.board.card(8)["status"] = "Won't do"
        self.tick()
        self.assertIn(["issue", "close", "8", "--repo", "amnon89/GearMeter", "--reason", "not planned"],
                      self.deps.gh_calls)
        self.assertEqual(self.board.card(9)["depends_on"], [7])
        self.assertEqual(self.board.card(9)["status"], "Blocked")
        self.assertIn(("I9", "Blocked: dependency #7 not done"), self.board.whys)
        self.board.card(8)["state"] = "closed"
        self.assert_idempotent(8)

    def test_not_planned_in_progress_stops_run_and_releases_scope_lock(self):
        self.claim(mkcard(8))
        self.assertTrue(self.cs(8)["active"])
        self.board.cards.append(mkcard(9, scope=list(self.board.card(8)["scope"])))
        self.tick()
        self.assertEqual(self.board.card(9)["status"], "Ready")  # waits on #8's scope
        self.close_not_planned(8)
        self.tick()
        self.assertEqual(self.board.card(8)["status"], "Won't do")
        self.assertTrue(os.path.exists(W.stop_path(self.cfg["job_dir"], 8)))
        self.assertTrue(self.cs(8)["stopped"])
        self.assertIn("wont_do_stop", [e["event"] for e in self.ledger()])
        self.tick(self.p.cfg["stop_grace_s"] + 1)  # never claimed by a worker: let it go
        self.assertNotIn("8", self.p.state["cards"])
        self.assertTrue([g for g, _ in self.deps.git_calls if "--delete" in g and g[-1] == "agent/8-card-8-title"])
        self.assertFalse([c for c in self.deps.gh_calls if c[:2] == ["issue", "close"]])
        self.assertNotIn("orphan", [e["event"] for e in self.ledger()])
        self.assertEqual(self.board.statuses(8), ["In progress", "Won't do"])
        self.tick()
        self.assertEqual(self.board.card(9)["status"], "In progress")  # scope lock released
        self.assert_idempotent(8)

    # ---- #11: Done drag merges the card's PR ----
    def merges(self):
        return [c for c in self.deps.gh_calls if c[:2] == ["pr", "merge"]]

    def done_card(self, n=8, **kw):
        self.p.cfg["merge_on_done"] = True
        self.board.cards.append(mkcard(n, status="Done", **kw))

    def test_done_green_allowed_merges_the_right_pr_once(self):
        self.deps.open_prs = ["agent/99-other", "agent/8-card-8-title"]
        self.done_card()
        self.tick()
        self.assertEqual(self.deps.gate_calls, [(201, PO.POLLER_ROOT)])  # never the agents' work clone
        m = self.merges()
        self.assertEqual(len(m), 1)
        self.assertEqual(m[0][:3], ["pr", "merge", "201"])
        self.assertIn("--squash", m[0])
        self.assertIn("--delete-branch", m[0])
        self.assertIn("merged_on_done", [e["event"] for e in self.ledger()])

    def test_done_gate_blocked_moves_card_blocked_and_comments(self):
        self.deps.open_prs = ["agent/8-x"]
        self.deps.gate_out = {"action": "blocked", "reasons": ["protected paths: tools/x"]}
        self.done_card()
        self.tick()
        self.assertFalse(self.merges())
        self.assertEqual(self.board.card(8)["status"], "Blocked")
        self.assertIn("protected paths", self.board.comments(8)[-1])
        self.assertTrue([c for c in self.deps.gh_calls if c[:3] == ["pr", "comment", "200"]])

    def test_done_gate_wait_does_nothing_and_retries_next_tick(self):
        self.deps.open_prs = ["agent/8-x"]
        self.deps.gate_out = {"action": "wait", "reasons": ["CI not green"]}
        self.done_card()
        self.tick()
        self.assertFalse(self.merges())
        self.assertEqual(self.board.card(8)["status"], "Done")
        self.assertEqual(self.board.comments(8), [])
        self.deps.gate_out = {"action": "merge", "reasons": []}
        self.tick()
        self.assertEqual(len(self.merges()), 1)
        self.assertEqual(len(self.deps.gate_calls), 2)

    def test_merge_on_done_off_makes_no_gh_calls(self):
        self.deps.open_prs = ["agent/8-x"]
        self.board.cards.append(mkcard(8, status="Done"))
        self.tick()
        self.assertEqual(self.deps.gate_calls, [])
        self.assertFalse([c for c in self.deps.gh_calls if c[:2] in (["pr", "list"], ["pr", "merge"])])

    def test_done_card_1_never_touches_agent_10(self):
        self.deps.open_prs = ["agent/10-x"]
        self.done_card(1)
        self.tick()
        self.assertEqual(self.deps.gate_calls, [])
        self.assertFalse(self.merges())

    def test_done_active_or_closed_card_is_skipped(self):
        self.deps.open_prs = ["agent/8-x", "agent/9-x"]
        self.p.state["cards"]["8"] = {"active": True, "branch": "agent/8-x", "stage": "build"}
        self.done_card(8)
        self.board.cards.append(mkcard(9, status="Done", state="closed"))
        self.p._merge_done(self.board.read())
        self.assertEqual(self.deps.gate_calls, [])

    def test_done_merge_failure_is_retried_and_state_cleared_on_success(self):
        self.deps.open_prs = ["agent/8-x"]
        self.p.state["cards"]["8"] = {"active": False, "branch": "agent/8-x"}
        self.done_card()
        orig = self.deps.gh
        self.deps.gh = lambda a: (1, "nope") if list(a)[:2] == ["pr", "merge"] else orig(a)
        self.tick()
        self.assertIn("merge_failed", [e["event"] for e in self.ledger()])
        self.assertIn("8", self.p.state["cards"])
        self.deps.gh = orig
        self.tick()
        self.assertNotIn("8", self.p.state["cards"])

    def test_done_gate_repo_is_configurable(self):
        self.deps.open_prs = ["agent/8-x"]
        self.p.cfg["gate_repo"] = "TRUSTED"
        self.done_card()
        self.tick()
        self.assertEqual(self.deps.gate_calls, [(200, "TRUSTED")])

    def test_realdeps_gate_runs_cli_merge_gate_done_from_given_checkout(self):
        seen = []
        d = PO.RealDeps(RP)
        d._run = lambda argv, cwd=None: seen.append((list(argv), cwd)) or (0, "{}")
        d.gate(7, "C:/trusted")
        argv, cwd = seen[0]
        self.assertEqual(cwd, "C:/trusted")
        self.assertEqual(argv[1:], [os.path.join("C:/trusted", "tools", "ci", "cli.py"), "merge-gate", "7", "--done"])

    def test_done_gate_garbage_output_never_merges(self):
        self.deps.open_prs = ["agent/8-x"]
        self.deps.gate = lambda pr, cwd: (0, "Traceback...")
        self.done_card()
        self.tick()
        self.assertFalse(self.merges())
        self.assertIn("merge_gate_failed", [e["event"] for e in self.ledger()])

    def _pr_lock(self, status, release=None):
        if release is not None:
            self.p.cfg["lock_release_statuses"] = release
        self.deps.open_prs = ["agent/40-x"]
        self.claim(mkcard(40, status=status, scope=["tools/a.py"]), mkcard(77, scope=["tools/a.py"]))
        return self.board.card(77)["status"]

    def test_blocked_card_with_open_pr_releases_scope_lock(self):
        self.assertEqual(self._pr_lock("Blocked"), "In progress")

    def test_parked_statuses_release_scope_lock(self):
        for st in ("Backlog", "Triage"):
            self.setUp()
            self.assertEqual(self._pr_lock(st), "In progress", st)

    def test_review_and_running_statuses_keep_scope_lock(self):
        for st in ("Awaiting approval", "Testing", "In progress"):
            self.setUp()
            self.assertEqual(self._pr_lock(st), "Ready", st)

    def test_lock_release_statuses_is_config_driven(self):
        self.assertEqual(self._pr_lock("Blocked", release=[]), "Ready")
        self.setUp()
        self.assertEqual(self._pr_lock("Testing", release=["Testing"]), "In progress")

    def test_dep_blocked_why_lists_only_open_deps_and_drops_closed(self):
        self.board.cards.append(mkcard(58, status="Blocked", depends_on=[54, 55]))
        self.tick()
        self.assertEqual(self.board.whys[-1], ("I58", "Waiting on #54, #55"))
        self.deps.closed = [54]
        self.tick()
        self.assertEqual(self.board.whys[-1], ("I58", "Waiting on #55"))
        self.assertEqual(self.board.comments(58), [])

    def test_other_cards_open_pr_does_not_block(self):
        self.deps.open_prs = ["agent/99-other"]
        self.claim(mkcard(1))
        self.assertEqual(self.board.card(1)["status"], "In progress")


class TestControl(Base):
    def test_pause_file_stops_claiming(self):
        os.makedirs(os.path.dirname(self.cfg["pause_path"]))
        open(self.cfg["pause_path"], "w").close()
        self.claim(mkcard(1))
        self.assertEqual(self.board.card(1)["status"], "Ready")
        os.remove(self.cfg["pause_path"])
        self.tick()
        self.assertEqual(self.board.card(1)["status"], "In progress")

    def test_pause_label_stops_claiming(self):
        self.cfg["control_issue"] = 99
        self.p.cfg["control_issue"] = 99
        self.deps.labels = ["pause"]
        self.claim(mkcard(1))
        self.assertEqual(self.board.card(1)["status"], "Ready")
        self.assertTrue(any(c[:3] == ["issue", "view", "99"] for c in self.deps.gh_calls))

    def test_stop_all_stops_every_inflight_card(self):
        self.claim(mkcard(1), mkcard(2))
        self.p.cfg["control_issue"] = 99
        self.deps.labels = ["stop-all"]
        self.tick()
        for n in (1, 2):
            self.assertTrue(os.path.exists(W.stop_path(self.cfg["job_dir"], n)))
        self.board.cards.append(mkcard(3))
        self.tick()
        self.assertEqual(self.board.card(3)["status"], "Ready")  # stop-all also pauses claiming
        self.finish(1, "builder", outcome="stopped")
        self.finish(2, "builder", outcome="stopped")
        self.tick()
        self.assertFalse(self.p.active())
        self.assertEqual((self.board.card(1)["status"], self.board.card(2)["status"]), ("Blocked", "Blocked"))
        self.assertIn("stopped by stop-all; drag to Ready to rerun", self.board.comments(1)[-1])

    def test_dragged_out_stops_run_keeps_branch(self):
        self.claim(mkcard(1))
        self.board.card(1)["status"] = "Testing"
        self.tick()
        self.assertTrue(os.path.exists(W.stop_path(self.cfg["job_dir"], 1)))
        self.assertTrue(self.cs(1)["active"])  # until the result arrives
        n_git = len(self.deps.git_calls)
        self.finish(1, "builder", outcome="stopped")
        self.tick()
        self.assertFalse(self.cs(1)["active"])
        self.assertEqual(self.board.card(1)["status"], "Testing")  # the poller doesn't fight Amnon's drag
        after = [c[0] for c in self.deps.git_calls[n_git:]]
        self.assertEqual([a for a in after if {"push", "branch", "worktree", "-D", "--delete", "reset"} & set(a)], [])
        self.assertFalse([c for c in self.deps.gh_calls if c[:2] == ["pr", "create"]])


class TestFailures(Base):
    def test_quota_requeues_and_pauses_claiming(self):
        self.claim(mkcard(1, priority=9))
        self.finish(1, "builder", line="", is_error=True, text="usage limit reached", status=429)
        self.tick()
        self.assertEqual(self.board.card(1)["status"], "Ready")
        self.assertEqual(self.cs(1)["attempts"], 0)
        self.assertEqual(self.p.state["top_hint"], 1)
        self.assertGreater(self.p.state["quota_until"], self.deps.t)
        self.assertIn("@amnon89", self.board.comments(1)[-1])
        self.board.cards += [mkcard(2, priority=1), mkcard(3, priority=2)]
        self.tick()
        self.assertEqual(self.p.active(), {})  # claiming paused, nothing starts
        self.deps.t = self.p.state["quota_until"] + 1
        self.p.tick()
        # The requeued card goes first despite the worse priority; the second slot goes to the best of the rest.
        self.assertEqual(sorted(self.p.active()), [1, 2])
        self.assertEqual(self.board.card(3)["status"], "Ready")

    def test_stale_claim_counts_as_failed_attempt(self):
        self.claim(mkcard(1))
        aid = self.cs(1)["attempt_id"]
        W._atomic_json(os.path.join(self.cfg["job_dir"], "card-1-builder.running.json"),
                       {"pid": 2147483000, "started_ts": self.deps.t, "host": socket.gethostname(),
                        "card": 1, "stage": "builder", "attempt_id": aid, "timeout_s": 10})
        self.tick()
        self.assertEqual(self.cs(1)["attempts"], 1)
        self.assertNotEqual(self.cs(1)["attempt_id"], aid)  # job rewritten for the retry
        self.assertTrue(self.cs(1)["active"])
        self.assertIn("stale_claim", [e["event"] for e in self.ledger()])

    def test_two_failures_escalate_then_block(self):
        self.claim(mkcard(1))
        self.finish(1, "builder", line="RESULT: DONE", verify=1)
        self.tick()
        self.assertEqual((self.cs(1)["attempts"], self.cs(1)["model"]), (1, "sonnet"))
        self.finish(1, "builder", line="RESULT: DONE", verify=1)
        self.tick()
        self.assertEqual((self.cs(1)["model"], self.cs(1)["escalated"], self.cs(1)["attempts"]), ("opus", True, 0))
        self.assertEqual(self.job(1, "builder")["model"], "opus")
        esc = [e for e in self.ledger() if e["event"] == "escalation"]
        self.assertEqual((esc[0]["frm"], esc[0]["to"]), ("sonnet", "opus"))
        self.finish(1, "builder", line="RESULT: DONE", verify=1)
        self.tick()
        self.assertEqual(self.board.card(1)["status"], "In progress")
        self.finish(1, "builder", line="RESULT: DONE", verify=1)
        self.tick()
        self.assertEqual(self.board.card(1)["status"], "Blocked")
        self.assertIn("@amnon89", self.board.comments(1)[-1])

    def test_stale_result_from_old_attempt_ignored(self):
        self.claim(mkcard(1))
        self.finish(1, "builder")
        self.p.state["cards"]["1"]["attempt_id"] = "other"
        self.tick()
        self.assertEqual(self.cs(1)["stage"], "builder")
        self.assertEqual([e["outcome"] for e in self.cs(1)["history"]], ["running"])


class TestProgress(Base):
    def hb(self, n, stage, events, tokens=10, attempt_id=None):
        aid = attempt_id if attempt_id is not None else self.cs(n)["attempt_id"]
        W._atomic_json(W.hb_path(self.cfg["job_dir"], n, stage),
                       {"attempt_id": aid, "events": events, "tokens": tokens, "last_event": "e%d" % events})

    def test_progress_comment_edited_not_duplicated(self):
        self.claim(mkcard(1))
        self.hb(1, "builder", 1)
        self.tick()
        self.assertEqual(len(self.deps.comments), 1)
        self.hb(1, "builder", 2)
        self.tick()
        self.hb(1, "builder", 3)
        self.tick()
        self.assertEqual(len(self.deps.comments), 1)
        self.assertIn(RP.MARKER, self.deps.comments[0]["body"])
        posts = [c for c in self.deps.gh_calls if c[:3] == ["api", "-X", "POST"]]
        patches = [c for c in self.deps.gh_calls if c[:3] == ["api", "-X", "PATCH"]]
        self.assertEqual((len(posts), len(patches)), (1, 3))

    def test_existing_progress_comment_found_after_restart(self):
        self.deps.comments = [{"id": 55, "body": RP.MARKER + "\nold", "user": {"login": "amnon89"},
                               "created_at": "2000-01-01T00:00:00Z"}]
        self.claim(mkcard(1))
        self.hb(1, "builder", 1)
        self.tick()
        self.assertEqual(len(self.deps.comments), 1)
        self.assertIn("builder", self.deps.comments[0]["body"])
        self.assertEqual(self.cs(1)["progress_comment_id"], 55)

    def test_finished_stage_summary_appended(self):
        self.claim(mkcard(1))
        self.finish(1, "builder")
        self.tick()
        self.hb(1, "reviewer", 1)
        self.tick()
        self.assertIn("stage transcript", self.deps.comments[-1]["body"])

    def test_stage_field_written_only_on_change(self):
        self.claim(mkcard(1))
        self.hb(1, "builder", 1)
        self.tick(0)
        self.tick(0)
        self.tick(0)
        writes = [c for c in self.board.calls if c[0] == "field"]
        self.assertEqual(len(writes), 2)  # claim tick (no heartbeat yet), then the first heartbeat
        self.assertEqual(writes[1][2], "Stage")
        self.assertTrue(writes[1][3].startswith("builder r1"))
        self.hb(1, "builder", 2, tokens=2500)
        self.tick(0)
        self.assertEqual(len([c for c in self.board.calls if c[0] == "field"]), 3)

    def test_stall_mentions_once_per_stall(self):
        self.claim(mkcard(1))
        self.hb(1, "builder", 1)
        self.tick(0)
        self.tick(700)  # signature unchanged for > 10 min
        self.tick(60)
        stalls = [c for c in self.board.comments(1) if "stalled" in c]
        self.assertEqual(len(stalls), 1)
        self.assertIn("@amnon89", stalls[0])
        self.hb(1, "builder", 2)
        self.tick(60)  # signature changed: stall over
        self.tick(700)
        self.assertEqual(len([c for c in self.board.comments(1) if "stalled" in c]), 2)

    def test_new_stage_resets_stall_clock(self):
        self.claim(mkcard(1))
        self.hb(1, "builder", 1)
        self.tick(0)
        self.tick(500)
        self.finish(1, "builder")
        self.tick(500)  # reviewer starts here
        self.tick(300)
        self.assertEqual([c for c in self.board.comments(1) if "stalled" in c], [])

    def test_session_id_recorded_in_history(self):
        self.claim(mkcard(1))
        stream = os.path.join(self.cfg["job_dir"], "card-1-builder.stream.jsonl")
        with open(stream, "w", encoding="utf-8") as f:
            f.write(json.dumps({"type": "system", "subtype": "init", "session_id": "sess-abc"}) + "\n")
        self.finish(1, "builder")
        self.tick()
        self.assertEqual(self.cs(1)["history"][0]["session_id"], "sess-abc")

    def test_progress_errors_do_not_break_tick(self):
        self.claim(mkcard(1))

        class Boom:
            def __getattr__(self, name):
                return getattr(RP, name)

            def stage_line(self, *a, **k):
                raise ValueError("x")
        self.deps.progress = Boom()
        self.tick()
        self.assertIn("progress_error", [e["event"] for e in self.ledger()])
        self.assertTrue(self.cs(1)["active"])


class TestHardening(Base):
    def test_one_board_read_per_tick(self):
        self.board.cards.append(mkcard(1))
        for i in range(3):
            self.tick()
        self.assertEqual(self.board.reads, 3)
        self.finish(1, "builder")
        self.tick()
        self.assertEqual(self.board.reads, 4)

    def test_hostile_title_gives_safe_slug_and_branch(self):
        self.claim(mkcard(5, title="../../Foo; rm -rf / --force $(x) `y` \\ main"))
        slug = self.cs(5)["slug"]
        self.assertRegex(slug, r"^[a-z0-9][a-z0-9-]*$")
        self.assertEqual(self.cs(5)["branch"], "agent/5-" + slug)
        self.assertEqual(PO.slugify("!!!"), "card")
        self.assertEqual(self.job(5, "builder")["slug"], slug)

    def test_push_argv_is_only_the_agent_branch(self):
        self.claim(mkcard(6, title="Main --force"))
        self.finish(6, "builder")
        self.tick()
        self.finish(6, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.finish(6, "proof")
        self.tick()
        pushes = [c[0] for c in self.deps.git_calls if "push" in c[0]]
        self.assertEqual(len(pushes), 1)
        argv = pushes[0]
        branch = self.cs(6)["branch"]
        self.assertEqual(argv[argv.index("push"):], ["push", "origin", "FETCH_HEAD:refs/heads/" + branch])
        self.assertTrue(branch.startswith("agent/6-"))
        self.assertFalse({"--force", "-f", "--force-with-lease", "--delete", "--mirror", "--all"} & set(argv))
        self.assertNotIn("main", argv)
        self.assertFalse([a for a in argv if a.startswith("+")])

    def test_rework_keeps_branch_after_retitle(self):
        self.claim(mkcard(8, title="Old name"))
        branch = self.cs(8)["branch"]
        self.finish(8, "builder")
        self.tick()
        self.finish(8, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.finish(8, "proof")
        self.tick()
        self.assertEqual(self.board.card(8)["status"], "Awaiting approval")
        self.deps.open_prs = [branch]
        self.board.card(8).update(status="Ready", title="Brand new name")
        self.tick()
        self.assertEqual(self.cs(8)["branch"], branch)
        self.assertEqual(self.job(8, "builder")["slug"], "old-name")

    def test_comment_lists_are_paginated(self):
        self.deps.page_size = 2
        self.deps.comments = [{"id": i, "body": "note %d" % i, "user": {"login": "amnon89"},
                               "created_at": "2099-01-01T00:00:00Z"} for i in range(1, 6)]
        self.claim(mkcard(4))
        prompt = self.job(4, "builder")["prompt"]
        for i in range(1, 6):
            self.assertIn("note %d" % i, prompt)
        self.assertTrue(all("--paginate" in c for c in self.deps.gh_calls if c[0] == "api" and "-X" not in c and c != ["api", "user"]))

    def test_progress_comment_found_on_second_page(self):
        self.deps.page_size = 2
        self.deps.comments = [{"id": i, "body": "x", "user": {"login": "z"}, "created_at": "2000-01-01T00:00:00Z"}
                              for i in range(1, 5)]
        self.deps.comments.append({"id": 77, "body": RP.MARKER + "\nold", "user": {"login": "amnon89"},
                                   "created_at": "2000-01-01T00:00:00Z"})
        self.claim(mkcard(1))
        self.tick()
        self.assertEqual(self.cs(1)["progress_comment_id"], 77)
        self.assertEqual(len(self.deps.comments), 5)

    def test_failed_progress_write_is_retried(self):
        real = self.deps.gh

        def flaky(argv):
            if argv[:3] == ["api", "-X", "POST"]:
                return 1, "502"
            return real(argv)
        self.deps.gh = flaky
        self.claim(mkcard(1))
        self.assertIsNone(self.cs(1)["progress_body"])
        self.deps.gh = real
        self.tick(0)
        self.assertIsNotNone(self.cs(1)["progress_body"])
        self.assertEqual(len(self.deps.comments), 1)

    def test_acceptance_python_uses_agent_python(self):
        for acc, first in (("python tests/a.py", True), ("python3 tests/a.py x=1", True),
                           ("C:/Users/Amnon/AppData/Local/Programs/Python/Python312/python.exe tests/a.py", False)):
            argv = self.p._accept_cmd(acc)
            if first:
                self.assertEqual(argv[0], self.p.cfg["agent_python"])
                self.assertEqual(argv[1], "tests/a.py")
            else:
                self.assertTrue(argv[0].endswith("python.exe"))

    def test_reviewer_failure_retries_once_same_model_then_blocks(self):
        self.claim(mkcard(1))
        self.finish(1, "builder")
        self.tick()
        for expect_active in (True, False):
            self.finish(1, "reviewer", line="RESULT: ???")
            self.tick()
            self.assertEqual(self.cs(1)["active"], expect_active)
        self.assertEqual(self.board.card(1)["status"], "Blocked")
        self.assertEqual((self.cs(1)["model"], self.cs(1)["escalated"]), ("sonnet", False))
        self.assertFalse([e for e in self.ledger() if e["event"] == "escalation"])
        self.assertEqual(self.job(1, "reviewer")["model"], "sonnet")

    def test_proof_failure_retries_once_same_model_then_blocks(self):
        self.claim(mkcard(1))
        self.finish(1, "builder")
        self.tick()
        self.finish(1, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.finish(1, "proof", verify=1)
        self.tick()
        self.assertEqual(self.board.card(1)["status"], "In progress")
        self.assertEqual(self.job(1, "proof")["model"], "haiku")
        self.finish(1, "proof", verify=1)
        self.tick()
        self.assertEqual(self.board.card(1)["status"], "Blocked")
        self.assertFalse([e for e in self.ledger() if e["event"] == "escalation"])

    def test_exception_in_a_stage_blocks_that_card_and_tick_goes_on(self):
        self.claim(mkcard(1), mkcard(2))
        self.finish(1, "builder")
        self.finish(2, "builder")
        real = self.p._start

        def bad(cs, card, stage):
            if cs["number"] == 1:
                raise RuntimeError("disk full")
            return real(cs, card, stage)
        self.p._start = bad
        self.tick()
        self.assertEqual(self.board.card(1)["status"], "Blocked")
        self.assertIn("disk full", self.board.comments(1)[-1])
        self.assertEqual(self.cs(2)["stage"], "reviewer")

    def test_exception_during_claim_blocks_card(self):
        self.board.cards.append(mkcard(1))
        self.deps.git_fail = None
        real = self.deps.git

        def boom(argv, cwd):
            raise OSError("no git")
        self.deps.git = boom
        self.tick()
        self.assertEqual(self.board.card(1)["status"], "Blocked")
        self.assertFalse(self.p.active())
        self.deps.git = real

    def test_unrequested_stop_result_blocks_card(self):
        self.claim(mkcard(1))
        self.finish(1, "builder", outcome="stopped")
        self.tick()
        self.assertEqual(self.board.card(1)["status"], "Blocked")
        self.assertIn("stopped outside the poller", self.board.comments(1)[-1])

    def test_day_cap_defers_claim(self):
        self.claim(mkcard(1))
        self.finish(1, "builder", tokens=1_790_000)
        self.tick()
        self.board.cards.append(mkcard(2, scope=["other"]))
        self.tick()
        self.assertEqual(self.board.card(2)["status"], "Ready")
        d = [e for e in self.ledger() if e["event"] == "claim_deferred"]
        self.assertIn("day cap", d[-1]["why"])
        self.tick(25 * 3600)  # a day later the spend has aged out
        self.assertEqual(self.board.card(2)["status"], "In progress")

    def test_week_cap_defers_claim(self):
        for n in (1, 2, 3, 4):
            self.board.cards.append(mkcard(n, scope=["s%d" % n]))
            self.tick(25 * 3600)
            self.finish(n, "builder", tokens=1_490_000)
            self.tick()
            self.assertEqual(self.board.card(n)["status"], "Blocked")  # card budget used up
        self.board.cards.append(mkcard(5, scope=["s5"]))
        self.tick(25 * 3600)
        self.assertEqual(self.board.card(5)["status"], "Ready")
        d = [e for e in self.ledger() if e["event"] == "claim_deferred"]
        self.assertIn("week cap", d[-1]["why"])


class TestReviewFixes(Base):
    def hb(self, n, stage, events, tokens=10, attempt_id=None):
        aid = attempt_id if attempt_id is not None else self.cs(n)["attempt_id"]
        W._atomic_json(W.hb_path(self.cfg["job_dir"], n, stage),
                       {"attempt_id": aid, "events": events, "tokens": tokens, "last_event": "e%d" % events})

    def test_progress_body_capped_and_latest_attempt_per_stage(self):
        self.claim(mkcard(1))
        for r in range(1, 4):  # three builder+reviewer rounds share one stream path per stage
            self.finish(1, "builder")
            self.tick()
            with open(self.p._stream(1, "builder"), "w", encoding="utf-8") as f:
                f.write(json.dumps({"type": "system", "subtype": "init", "session_id": "sess-round-%d" % r}) + "\n")
            self.finish(1, "reviewer", line="RESULT: CHANGES")
            self.tick()
        body = self.deps.comments[-1]["body"]
        self.assertEqual(body.count("stage transcript"), 2)  # builder + reviewer, once each
        self.assertIn("sess-round-3", body)
        self.assertNotIn("sess-round-1", body)
        # a huge history can never push the body past the GitHub limit
        cs = self.cs(1)
        cs["history"] = cs["history"] * 400
        body = self.p._progress_body(RP, 1, {"number": 1, "title": "t", "level": "light"}, cs["history"], None, False)
        self.assertLess(len(body), 60000)

    def test_stale_heartbeat_from_old_attempt_ignored(self):
        self.claim(mkcard(1))
        self.hb(1, "builder", 5, tokens=999000, attempt_id="old-attempt")
        self.tick(0)
        self.assertIsNone(self.cs(1)["last_sig"])  # not read as this attempt's progress
        self.assertNotIn("999k", self.deps.comments[-1]["body"])
        self.hb(1, "builder", 1)
        self.tick(0)
        self.assertEqual(self.cs(1)["last_sig"], [1, 10])

    def test_deactivated_card_gets_final_progress_write_and_idle_stage(self):
        self.claim(mkcard(1))
        self.hb(1, "builder", 1)
        self.tick()
        self.finish(1, "builder")
        self.tick()
        self.finish(1, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.finish(1, "proof")
        self.tick()  # publishes
        self.assertFalse(self.cs(1)["active"])
        fields = [c for c in self.board.calls if c[0] == "field"]
        self.assertEqual(fields[-1][3], "idle")
        self.assertNotIn("Running", self.deps.comments[-1]["body"])

    def test_blocked_card_stage_not_left_running(self):
        self.claim(mkcard(1))
        self.finish(1, "builder", line="RESULT: BLOCKED why?")
        self.tick()
        self.finish(1, "architect", line="RESULT: NEEDS_AMNON why? (default: yes)")
        self.tick()
        self.assertEqual(self.board.card(1)["status"], "Blocked")
        self.assertEqual([c for c in self.board.calls if c[0] == "field"][-1][3], "idle")

    def test_stopped_card_without_claim_or_result_is_released_after_grace(self):
        self.claim(mkcard(1))
        self.p.cfg["control_issue"] = 99
        self.deps.labels = ["stop-all"]
        self.tick()
        self.assertTrue(self.cs(1)["active"])  # within the grace period
        self.tick(60)
        self.assertTrue(self.cs(1)["active"])
        self.tick(self.cfg.get("stop_grace_s", 180))
        self.assertFalse(self.cs(1)["active"])
        self.assertEqual(self.board.card(1)["status"], "Blocked")
        self.assertFalse(os.path.exists(os.path.join(self.cfg["job_dir"], "card-1-builder.job.json")))

    def test_dragged_card_without_claim_leaves_in_progress_status_alone(self):
        self.claim(mkcard(1))
        self.board.card(1)["status"] = "Testing"
        self.tick()
        self.tick(self.cfg.get("stop_grace_s", 180))
        self.assertFalse(self.cs(1)["active"])
        self.assertEqual(self.board.card(1)["status"], "Testing")

    def test_claimed_stopped_card_is_not_released_early(self):
        self.claim(mkcard(1))
        W._atomic_json(os.path.join(self.cfg["job_dir"], "card-1-builder.running.json"),
                       {"card": 1, "stage": "builder", "attempt_id": self.cs(1)["attempt_id"]})
        self.board.card(1)["status"] = "Testing"
        self.tick()
        self.tick(3600)
        self.assertTrue(self.cs(1)["active"])  # a live worker owns it; reap/result decide

    def test_findings_cleared_on_approve_and_on_new_claim(self):
        self.claim(mkcard(1))
        self.finish(1, "builder")
        self.tick()
        self.finish(1, "reviewer", line="RESULT: CHANGES", text="fix the thing")
        self.tick()
        self.assertEqual(self.cs(1)["findings"], "fix the thing")
        self.finish(1, "builder")
        self.tick()
        self.finish(1, "reviewer", line="RESULT: APPROVE")
        self.tick()
        self.assertEqual(self.cs(1)["findings"], "")


class TestCrash(Base):
    class Crash(BaseException):
        pass

    def kill_after(self, install):
        """install(raise_) arms a fake that applies its effect and then raises Crash; once Crash
        fires the poller is 'dead': no further state saves."""
        self.dead = False
        real_save = self.p._save_state

        def save():
            if not self.dead:
                real_save()
        self.p._save_state = save

        def raise_():
            self.dead = True
            raise self.Crash()
        install(raise_)

    def restart(self):
        return PO.Poller(self.board, self.cfg, self.deps, pol=TEST_POL)

    def test_crash_after_status_write_blocks_orphan_on_restart(self):
        self.board.cards.append(mkcard(1))
        real = self.board.set_status

        def install(raise_):
            def set_status(item_id, name, why=None):
                real(item_id, name, why)
                if name == "In progress":
                    raise_()
            self.board.set_status = set_status
        self.kill_after(install)
        with self.assertRaises(self.Crash):
            self.tick()
        self.assertEqual(self.board.card(1)["status"], "In progress")
        self.board.set_status = real
        p2 = self.restart()
        self.deps.t += 60
        p2.tick()
        self.assertEqual(self.board.card(1)["status"], "Blocked")
        self.assertIn("poller lost track of this run; drag to Ready to rerun", self.board.comments(1)[-1])
        self.assertEqual(p2.active(), {})

    def test_crash_after_write_job_resumes(self):
        self.board.cards.append(mkcard(1))
        real = PO.W.write_job

        def install(raise_):
            def write_job(jd, job):
                real(jd, job)
                raise_()
            PO.W.write_job = write_job
        self.kill_after(install)
        self.addCleanup(setattr, PO.W, "write_job", real)
        with self.assertRaises(self.Crash):
            self.tick()
        PO.W.write_job = real
        p2 = self.restart()
        self.assertEqual(list(p2.active()), [1])
        self.assertEqual(p2.state["cards"]["1"]["attempt_id"], self.job(1, "builder")["attempt_id"])
        self.finish(1, "builder")
        self.deps.t += 60
        p2.tick()
        self.assertEqual(p2.state["cards"]["1"]["stage"], "reviewer")
        self.assertEqual(self.board.card(1)["status"], "In progress")

    def test_crash_before_write_job_republishes(self):
        self.board.cards.append(mkcard(1))
        real = PO.W.write_job

        def install(raise_):
            def write_job(jd, job):
                raise_()
            PO.W.write_job = write_job
        self.kill_after(install)
        self.addCleanup(setattr, PO.W, "write_job", real)
        with self.assertRaises(self.Crash):
            self.tick()
        PO.W.write_job = real
        p2 = self.restart()
        self.assertEqual(list(p2.active()), [1])
        self.deps.t += 60
        p2.tick()
        self.assertEqual(self.job(1, "builder")["attempt_id"], p2.state["cards"]["1"]["attempt_id"])
        self.assertEqual(self.board.card(1)["status"], "In progress")


class TestState(Base):
    def test_state_survives_restart(self):
        self.claim(mkcard(1))
        p2 = PO.Poller(self.board, self.cfg, self.deps, pol=TEST_POL)
        self.assertEqual(list(p2.active()), [1])
        self.finish(1, "builder")
        self.deps.t += 60
        p2.tick()
        self.assertEqual(p2.state["cards"]["1"]["stage"], "reviewer")

    def test_main_once_wires_real_deps(self):
        self.assertTrue(callable(PO.main))
        cfg = PO.load_cfg()
        # control_issue is set per install by control_setup.py (None or the issue number), so don't pin it
        self.assertEqual((cfg["owner"], cfg["project"], cfg["poll_s"]), ("amnon89", 2, 90))
        self.assertTrue(cfg["control_issue"] is None or isinstance(cfg["control_issue"], int))
        self.assertIs(cfg["merge_on_done"], False)  # merge authority ships off


class TestBotIdentity(Base):
    def _ev(self, event, actor, label="owner-ok"):
        return {"event": event, "label": {"name": label}, "actor": {"login": actor}}

    def test_identity_owner_warns_once_and_runs(self):
        self.deps.login = "amnon89"
        self.claim(mkcard(1))
        self.tick()
        self.assertEqual([e["event"] for e in self.ledger()].count("identity_warning"), 1)
        self.assertIn(1, self.p.active())

    def test_identity_stranger_refuses(self):
        self.deps.login = "stranger"
        self.claim(mkcard(1))
        self.assertEqual(self.p.active(), {})
        self.assertEqual(self.board.calls, [])
        self.assertIn("identity_refused", [e["event"] for e in self.ledger()])

    def test_bot_card_needs_owner_ok_from_owner(self):
        self.claim(mkcard(1, author="gearmeterbot"))
        self.assertEqual(self.p.active(), {})
        self.assertIn("lint_blocked", [e["event"] for e in self.ledger()])

    def test_bot_card_ok_applied_by_bot_still_errors(self):
        self.deps.timeline = [self._ev("labeled", "gearmeterbot")]
        self.claim(mkcard(1, author="gearmeterbot"))
        self.assertEqual(self.p.active(), {})

    def test_bot_card_unlabeled_after_owner_label_errors(self):
        self.deps.timeline = [self._ev("labeled", "amnon89"), self._ev("unlabeled", "amnon89")]
        self.claim(mkcard(1, author="gearmeterbot"))
        self.assertEqual(self.p.active(), {})

    def test_bot_card_owner_label_then_bot_label_claims(self):
        self.deps.timeline = [self._ev("labeled", "amnon89"), self._ev("labeled", "gearmeterbot")]
        self.claim(mkcard(1, author="gearmeterbot"))
        self.assertIn(1, self.p.active())

    def test_bot_card_other_label_by_owner_ignored(self):
        self.deps.timeline = [self._ev("labeled", "amnon89", label="risk:high")]
        self.claim(mkcard(1, author="gearmeterbot"))
        self.assertEqual(self.p.active(), {})

    def test_bot_card_not_ready_skips_timeline(self):
        self.deps.timeline = [self._ev("labeled", "amnon89")]
        self.claim(mkcard(1, author="gearmeterbot", status="Done"))
        self.assertEqual(self.p.active(), {})
        self.assertFalse([c for c in self.deps.gh_calls if c[-1].endswith("/timeline")])

    def test_unreadable_login_fails_closed_at_startup_only(self):
        self.deps.login = None
        self.assertFalse(self.p.identity_ok(startup=True))
        self.assertTrue(self.p.identity_ok())

    def test_bot_card_ok_applied_by_owner_claims(self):
        self.deps.timeline = [self._ev("labeled", "amnon89")]
        self.claim(mkcard(1, author="gearmeterbot"))
        self.assertIn(1, self.p.active())


class TestDeployedLabel(Base):
    TIP = "-- build A\n"
    SHA = __import__("hashlib").sha256(TIP.encode()).hexdigest()
    LOCK, HIST, INST = "L/validation.lock", "H", "I"
    REC = os.path.join("H", "installed.json")
    FILE = os.path.join("I", "GearMeter.lua")

    def setUp(self):
        super().setUp()
        self.p.cfg.update(validation_lock=self.LOCK, deploy_history_dir=self.HIST, install_dir=self.INST,
                          deploy_hash_file="GearMeter.lua")
        self.set_world()

    def set_world(self, task="5", via="validation", rec_sha=None, inst_sha=None, diff_rc=0, dirty=False):
        d = self.deps
        d.texts[self.LOCK] = json.dumps({"task": task, "branch": "agent/5-x", "files": {"GearMeter.lua": self.SHA}})
        d.texts[self.REC] = json.dumps({"version": "1.2.3", "via": via, "commit": "abc1234",
                                        "shippedFilesDirty": dirty,
                                        "files": {"GearMeter.lua": rec_sha or self.SHA}})
        d.hashes[self.FILE] = inst_sha or self.SHA
        d.git_diff_rc = diff_rc

    def labeled(self):
        return "deployed" in (self.board.card(5).get("labels") or [])

    def start(self, status="Testing", **kw):
        self.board.cards.append(mkcard(5, status=status, **kw))
        self.tick()

    def test_all_hold_adds_label_and_one_comment_across_ticks(self):
        self.start()
        self.tick()
        self.tick()
        self.assertTrue(self.labeled())
        cm = self.board.comments(5)
        self.assertEqual(len(cm), 1)
        self.assertIn("Deployed for testing: `agent/5-x` installed as `1.2.3`, GearMeter.lua sha256 "
                      + self.SHA[:12] + " verified.", cm[0])
        self.assertEqual([e["event"] for e in self.ledger() if e["event"].startswith("deployed")], ["deployed_on"])

    def test_branch_moved_removes_label_with_comment_once(self):
        self.start()
        self.set_world(diff_rc=1)
        self.tick()
        self.tick()
        self.assertFalse(self.labeled())
        cm = self.board.comments(5)
        self.assertEqual(len(cm), 2)
        self.assertIn("branch moved", cm[1])
        self.assertIn("deployed_off", [e["event"] for e in self.ledger()])

    def test_diff_rc0_stays_deployed_when_other_files_changed(self):
        self.start()  # origin has later commits touching other files: file diff is quiet (rc 0)
        self.tick()
        self.assertTrue(self.labeled())
        diffs = [a for a, _ in self.deps.git_calls if a[0] == "diff"]
        self.assertEqual(diffs[0], ["diff", "--quiet", "abc1234", "origin/agent/5-x", "--", "GearMeter.lua"])
        self.assertEqual(len(self.board.comments(5)), 1)

    def test_branch_without_hash_file_not_added(self):
        self.deps.git_fail = "cat-file"  # e.g. a branch from before a file rename: diff would be quiet
        self.start()
        self.assertFalse(self.labeled())
        self.assertEqual(self.board.comments(5), [])

    def test_dirty_deploy_not_added(self):
        self.set_world(dirty=True)
        self.start()
        self.assertFalse(self.labeled())

    def test_diff_error_rc128_leaves_label_unchanged(self):
        self.start()
        self.set_world(diff_rc=128)
        self.tick()
        self.assertTrue(self.labeled())
        self.assertEqual(len(self.board.comments(5)), 1)

    def test_other_task_holds_lock_removes(self):
        self.start()
        self.set_world(task="6")
        self.tick()
        self.assertFalse(self.labeled())
        self.assertIn("another task", self.board.comments(5)[-1])

    def test_not_added_when_record_via_wrong_or_file_differs(self):
        self.set_world(via="manual")
        self.start()
        self.assertFalse(self.labeled())
        self.set_world(inst_sha="0" * 64)
        self.tick()
        self.assertFalse(self.labeled())
        self.set_world(rec_sha="1" * 64)
        self.tick()
        self.assertFalse(self.labeled())
        self.assertEqual(self.board.comments(5), [])

    def test_missing_or_corrupt_lock_means_not_deployed(self):
        self.deps.texts[self.LOCK] = "{not json"
        self.start()
        self.assertFalse(self.labeled())
        del self.deps.texts[self.LOCK]
        self.tick()
        self.assertFalse(self.labeled())

    def test_not_testing_not_added_and_removed_when_leaving(self):
        self.start(status="In progress")
        self.assertFalse(self.labeled())
        self.board.card(5)["status"] = "Testing"
        self.tick()
        self.assertTrue(self.labeled())
        n = len(self.board.comments(5))
        self.board.card(5)["status"] = "Ready"
        self.tick()
        self.assertFalse(self.labeled())
        self.assertEqual(len(self.board.comments(5)), n)

    def test_git_error_leaves_label_unchanged_and_ledgers_once(self):
        self.start()
        self.assertTrue(self.labeled())
        self.deps.git_fail = "fetch"
        self.tick()
        self.tick()
        self.assertTrue(self.labeled())
        self.assertEqual(len([e for e in self.ledger() if e["event"] == "deployed_check_failed"]), 1)
        self.deps.git_fail = None
        self.board.card(5)["labels"] = []
        self.deps.git_fail = "fetch"
        self.tick()
        self.assertFalse(self.labeled())

    def test_noop_when_config_absent(self):
        for k in ("validation_lock", "install_dir"):
            self.p.cfg[k] = None
        self.start()
        self.assertFalse(self.labeled())
        self.assertEqual(self.board.comments(5), [])
        self.assertFalse([c for c in self.board.calls if c[0] in ("add_label", "remove_label")])


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])  # run_all.py passes the addon path as argv[1]
