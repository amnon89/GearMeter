#!/usr/bin/env python3
"""Pins tools/agent/plan_apply.py (card #14, task T8): plan schema limits, matrix and routing checks, the impact
search, the approval gate, issue-form parsing, and apply() through fake gh/board objects."""
import copy
import json
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "agent"))
import plan_apply as PA  # noqa: E402
import policy as P  # noqa: E402

POL = P.load_policy()


def task(**kw):
    t = {"title": "Do a thing", "goal": "g", "scope": ["tools/agent/board.py"], "anchors": ["Board.read"],
         "acceptance": "python tests/test_launcher_board.py", "tier": "medium", "type": "impl", "level": "light",
         "model": "sonnet", "effort": "medium", "est_tokens": 60000, "depends_on": [],
         "routing_reason": "medium impl, no hard-tier files", "baseline_passes": False}
    t.update(kw)
    return t


def plan(children=None, fields=None, **kw):
    p = {"kind": "self" if fields else "children", "changes": [], "impact": [], "excluded": [],
         "routing_reason": "split by file", "questions": []}
    if fields:
        p["fields"] = fields
    else:
        p["children"] = children if children is not None else [task()]
    p.update(kw)
    return p


class TestLimits(unittest.TestCase):
    def test_plan_apply_limits(self):
        self.assertEqual(PA.check(plan([task(title="t%d" % i) for i in range(8)]), POL), [])
        errs = PA.check(plan([task(title="t%d" % i) for i in range(9)]), POL)
        self.assertTrue(any("at most 8" in e for e in errs), errs)
        nested = plan([dict(task(), children=[task()])])
        self.assertTrue(any("unexpected 'children'" in e for e in PA.check(nested, POL)))
        self.assertTrue(PA.check(plan([]), POL))  # zero children is not a plan

    def test_schema_file_caps_children(self):
        s = PA.load_schema()
        self.assertEqual(s["properties"]["children"]["maxItems"], 8)
        self.assertIs(s["$defs"]["task"]["additionalProperties"], False)

    def test_failed_kind_is_rejected_with_questions(self):
        errs = PA.check(plan(kind="failed", questions=["which profile?"]), POL)
        self.assertEqual(len(errs), 1)
        self.assertIn("which profile?", errs[0])


class TestMatrix(unittest.TestCase):
    def test_plan_matrix_violation_is_failure(self):
        bad = task(model="haiku")  # haiku on a medium impl card
        p = plan([bad])
        before = copy.deepcopy(p)
        errs = PA.check(p, POL)
        self.assertTrue(any("haiku only" in e for e in errs), errs)
        self.assertEqual(p, before)  # never silently fixed
        self.assertTrue(PA.check(plan([task(effort="high")]), POL))  # effort high on impl
        self.assertTrue(PA.check(plan([task(acceptance="pytest -x")]), POL))

    def test_plan_routing_reason_required(self):
        errs = PA.check(plan([task(routing_reason="")]), POL)
        self.assertTrue(any("routing_reason" in e for e in errs), errs)
        no_top = plan()
        del no_top["routing_reason"]
        self.assertTrue(any("routing_reason" in e for e in PA.check(no_top, POL)))
        self.assertIn("split by file", PA.plan_comment(plan(), "Blocked", "Backlog", [61]))

    def test_plan_hard_scope_forces_opus(self):
        errs = PA.check(plan([task(scope=["tools/ci/gates.py"], model="sonnet", tier="hard")]), POL)
        self.assertTrue(any("opus" in e for e in errs), errs)
        errs = PA.check(plan([task(scope=["tools/ci/gates.py"], model="sonnet")]), POL)
        self.assertTrue(any("tier hard" in e for e in errs), errs)
        self.assertEqual(PA.check(plan([task(scope=["tools/ci/gates.py"], model="opus", tier="hard")]), POL), [])

    def test_routing_rules(self):
        self.assertTrue(PA.check(plan([task(type="bug")]), POL))  # bug needs effort high
        self.assertEqual(PA.check(plan([task(type="bug", effort="high")]), POL), [])
        self.assertTrue(PA.check(plan([task(type="docs", tier="easy")]), POL))  # easy docs -> haiku
        self.assertEqual(PA.check(plan([task(type="docs", tier="easy", model="haiku")]), POL), [])

    def test_baseline_passing_acceptance_rejected_unless_chore(self):
        self.assertTrue(any("already passes" in e for e in PA.check(plan([task(baseline_passes=True)]), POL)))
        self.assertEqual(PA.check(plan([task(baseline_passes=True, type="chore")]), POL), [])


class TestImpact(unittest.TestCase):
    def test_plan_rejects_unaccounted_impact(self):
        hit = {"term": "Planning", "file": "tests/test_launcher_poller.py", "why": "asserts the old status"}
        errs = PA.check(plan(impact=[hit]), POL)
        self.assertTrue(any("tests/test_launcher_poller.py" in e for e in errs), errs)
        ok = plan(impact=[hit], excluded=[{"file": "tests/test_launcher_poller.py", "reason": "unchanged asserts"}])
        self.assertEqual(PA.check(ok, POL), [])
        self.assertEqual(PA.check(plan([task(scope=["tests/test_launcher_poller.py"])], impact=[hit]), POL), [])

    def test_impact_matches_lock_units(self):
        hit = {"term": "Cal.Avoid", "file": "UpgradeScout.lua", "why": "x"}
        p = plan([task(scope=["UpgradeScout.lua:Cal"], tier="hard", model="opus")], impact=[hit])
        self.assertEqual(PA.check(p, POL), [])

    def test_card40_blocked_change_needs_poller_tests_in_scope(self):
        """#40 changed BLOCKED handling and was blocked twice asking to widen Scope: the re-run impact search
        must force tests/test_launcher_poller.py into Scope."""
        hits = PA.impact_search(["BLOCKED"], ROOT)
        files = sorted({h["file"] for h in hits})
        self.assertIn("tests/test_launcher_poller.py", files)
        others = [{"file": f, "reason": "mentions the term, behavior unchanged"} for f in files
                  if f != "tests/test_launcher_poller.py"]
        card40 = plan([task(scope=["tools/agent/poller_stages.py"], tier="medium")], changes=["BLOCKED"],
                      excluded=others)
        errs = PA.check(card40, POL, ROOT)
        self.assertTrue(any("tests/test_launcher_poller.py" in e for e in errs), errs)
        card40["children"][0]["scope"].append("tests/test_launcher_poller.py")
        self.assertEqual(PA.check(card40, POL, ROOT), [])


class FakeBoard:
    def __init__(self):
        self.calls = []

    def set_field(self, item_id, key, value):
        self.calls.append((item_id, key, value))


class TestApply(unittest.TestCase):
    CFG = {"repo": "amnon89/GearMeter", "project": 2, "owner": "amnon89"}

    def _gh(self):
        made = []

        def gh(argv):
            made.append(argv)
            if argv[:2] == ["issue", "create"]:
                return 0, "https://github.com/amnon89/GearMeter/issues/%d\n" % (70 + len([a for a in made if a[1] == "create"]))
            if argv[:2] == ["project", "item-add"]:
                return 0, json.dumps({"id": "PVTI_%d" % len(made)})
            return 0, ""
        return gh, made

    def test_children_backlog_unless_auto_ready(self):
        self.assertEqual(PA.gate(plan([task(), task()]), []), ("Blocked", "Backlog"))
        self.assertEqual(PA.gate(plan([task(), task()]), [PA.AUTO_READY]), ("Blocked", "Ready"))
        self.assertEqual(PA.gate(plan(fields=task(tier="easy")), []), ("Ready", None))
        self.assertEqual(PA.gate(plan(fields=task(tier="medium")), []), ("Blocked", None))
        for labels, want in (([], "Backlog"), ([PA.AUTO_READY], "Ready")):
            gh, made = self._gh()
            b = FakeBoard()
            res = PA.apply(plan([task(title="a"), task(title="b", after=[0])]),
                           {"number": 14, "item_id": "P14", "labels": labels}, gh, b, self.CFG)
            self.assertEqual([c["number"] for c in res["children"]], [71, 72])
            st = [v for _, k, v in b.calls if k == "status"]
            self.assertEqual(st, [want, want])
            self.assertIn(("PVTI_5", "depends_on", "#71"), b.calls)  # 'after' resolved to the sibling issue
            body = made[0][made[0].index("--body") + 1]
            self.assertEqual(PA.parse_form(body)["parent"], 14)

    def test_self_plan_fills_parent_fields(self):
        gh, made = self._gh()
        b = FakeBoard()
        res = PA.apply(plan(fields=task(tier="easy")), {"number": 14, "item_id": "P14"}, gh, b, self.CFG)
        self.assertEqual(made, [])
        self.assertEqual(res["parent_status"], "Ready")
        self.assertIn(("P14", "scope", "tools/agent/board.py"), b.calls)

    def test_create_failure_raises(self):
        b = FakeBoard()
        with self.assertRaises(RuntimeError):
            PA.apply(plan(), {"number": 14, "item_id": "P14"}, lambda argv: (1, "HTTP 403"), b, self.CFG)

    def test_extract_plan(self):
        p = plan()
        self.assertEqual(PA.extract_plan({"structured_output": p}), p)
        self.assertEqual(PA.extract_plan({"result": "x\n```json\n%s\n```\nRESULT: DONE" % json.dumps(p)}), p)
        self.assertIsNone(PA.extract_plan({"result": "no plan"}))


class TestForms(unittest.TestCase):
    def test_form_parse_roundtrip(self):
        vals = {"goal": "Fix the thing", "scope": ["tools/agent/board.py", "tests/test_launcher_board.py"],
                "anchors": ["Board.read"], "out_of_scope": "UI", "acceptance": "python tests/test_launcher_board.py",
                "tier": "medium", "type": "impl", "level": "light", "model": "sonnet", "effort": "medium",
                "est_tokens": 60000, "depends_on": [3, 12], "batchable": True, "parent": 14}
        self.assertEqual(PA.parse_form(PA.render_form(vals)), vals)
        empty = PA.parse_form(PA.render_form({}))
        self.assertEqual((empty["goal"], empty["scope"], empty["batchable"], empty["parent"]), ("", [], False, None))

    def test_task_form_labels_match_parser(self):
        labels = PA.form_labels(os.path.join(ROOT, ".github", "ISSUE_TEMPLATE", "task.yml"))
        self.assertEqual(labels, [l for _, l in PA.FORM_LABELS])

    def test_epic_and_bug_forms(self):
        d = os.path.join(ROOT, ".github", "ISSUE_TEMPLATE")
        self.assertIn("Definition of done", PA.form_labels(os.path.join(d, "epic.yml")))
        with open(os.path.join(d, "epic.yml"), encoding="utf-8") as f:
            self.assertIn(PA.AUTO_READY, f.read())
        self.assertEqual(PA.form_labels(os.path.join(d, "bug.yml")), ["Repro", "Expected", "Item link or ID", "Profile"])
        with open(os.path.join(d, "bug.yml"), encoding="utf-8") as f:
            self.assertIn("triage", f.read())  # bugs land in Triage, never auto-launched


class TestPolicySplit(unittest.TestCase):
    def test_split_lint(self):
        c = {"number": 1, "state": "open", "author": "amnon89", "goal": "", "scope": ["a.py"], "acceptance": "x",
             "tier": "medium", "level": "light", "model": "sonnet", "effort": "medium", "est_tokens": 1,
             "depends_on": [9]}
        errs = P.lint(c, {"owner": "amnon89"}, POL)
        planning, hard = P.split_lint(errs, c, POL)
        self.assertTrue(planning and all("missing field" in e or "acceptance" in e for e in planning), planning)
        self.assertEqual(hard, ["dependency #9 is not closed: wait for it or remove it"])
        self.assertEqual(sorted(planning + hard), sorted(errs))


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
