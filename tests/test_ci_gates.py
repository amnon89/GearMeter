#!/usr/bin/env python3
"""Pins the CI/merge/board/notify decision rules (tools/ci/gates.py) and the
packaging/toc helpers (tools/ci/cli.py). Exits non-zero on failure so
run_all.py treats it like the other static checks."""
import datetime
import os
import subprocess
import sys
import tempfile
import unittest
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
sys.path.insert(0, os.path.join(ROOT, "tools", "ci"))
import gates  # noqa: E402

UTC = datetime.timezone.utc


def pr(**kw):
    base = dict(labels=["shift:auto"], paths=["GearMeter.lua", "tests/run99.lua"], ci_green=True, approved=True,
                cycles=1, weight_moves=[], weights_changed=False, cites_source=True, schema_changed=False,
                has_migration=False)
    base.update(kw)
    return base


class Merge(unittest.TestCase):
    def test_clean_merges(self):
        self.assertEqual(gates.merge_decision(pr())[0], "merge")

    def test_needs_label(self):
        self.assertEqual(gates.merge_decision(pr(labels=[]))[0], "wait")

    def test_done_drag_replaces_label_and_approval(self):
        self.assertEqual(gates.merge_decision(pr(labels=[], approved=False, human_approved=True))[0], "merge")
        self.assertEqual(gates.merge_decision(pr(approved=False, cycles=5, human_approved=True))[0], "merge")

    def test_done_drag_still_blocked_by_protected_weight_schema_and_ci(self):
        h = dict(labels=[], approved=False, human_approved=True)
        self.assertEqual(gates.merge_decision(pr(paths=["tools/ci/gates.py"], **h))[0], "blocked")
        self.assertEqual(gates.merge_decision(pr(weight_moves=[("x", 1, 2, 100.0)], **h))[0], "blocked")
        self.assertEqual(gates.merge_decision(pr(schema_changed=True, **h))[0], "blocked")
        self.assertEqual(gates.merge_decision(pr(ci_green=False, **h))[0], "wait")

    def test_ci_green_counts_skipped_and_neutral(self):
        ok = lambda c: {"status": "COMPLETED", "conclusion": c}
        self.assertTrue(gates.ci_green([ok("SUCCESS"), ok("SKIPPED"), ok("NEUTRAL")]))
        for bad in ("FAILURE", "CANCELLED", "TIMED_OUT", None):
            self.assertFalse(gates.ci_green([ok("SUCCESS"), ok(bad)]), bad)
        self.assertFalse(gates.ci_green([ok("SUCCESS"), {"status": "IN_PROGRESS", "conclusion": None}]))
        self.assertFalse(gates.ci_green([]))
        self.assertFalse(gates.ci_green(None))

    def test_protected_paths_block(self):
        for p in ("LICENSE", ".github/workflows/ci.yml", "tools/ci/gates.py"):
            a, why = gates.merge_decision(pr(paths=["GearMeter.lua", p]))
            self.assertEqual(a, "blocked", p)
            self.assertIn("protected", why[0])

    def test_ci_and_approval(self):
        self.assertEqual(gates.merge_decision(pr(ci_green=False))[0], "wait")
        self.assertEqual(gates.merge_decision(pr(approved=False))[0], "wait")

    def test_five_cycles_without_approval_blocks(self):
        self.assertEqual(gates.merge_decision(pr(approved=False, cycles=5))[0], "blocked")

    def test_weight_rules(self):
        self.assertEqual(gates.merge_decision(pr(weights_changed=True, cites_source=False))[0], "blocked")
        self.assertEqual(gates.merge_decision(pr(weight_moves=[("x", 1, 2, 100.0)]))[0], "blocked")

    def test_schema_needs_migration(self):
        self.assertEqual(gates.merge_decision(pr(schema_changed=True))[0], "blocked")
        self.assertEqual(gates.merge_decision(pr(schema_changed=True, has_migration=True))[0], "merge")


class MergeGateDone(unittest.TestCase):
    """cli.merge_gate with fake sh/gh_json: the --done path diffs the PR head fetched into a named ref."""
    INFO = {"labels": [], "files": [{"path": "GearMeter.lua"}], "body": "", "reviews": [], "baseRefName": "main",
            "statusCheckRollup": [{"status": "COMPLETED", "conclusion": "SUCCESS"}]}

    def run_gate(self, done, fail_on=None):
        import io
        import contextlib
        import cli
        calls = []

        def sh(*cmd, check=True):
            calls.append((cmd, check))
            if fail_on and fail_on in cmd:
                raise SystemExit("failed")
            return ""
        saved = cli.sh, cli.gh_json
        cli.sh, cli.gh_json = sh, lambda *a: dict(self.INFO)
        out = io.StringIO()
        try:
            with contextlib.redirect_stdout(out):
                cli.merge_gate(5, done)
        finally:
            cli.sh, cli.gh_json = saved
        return calls, out.getvalue()

    def test_done_fetches_pr_head_and_diffs_that_ref_strictly(self):
        calls, out = self.run_gate(True)
        self.assertIn((("git", "fetch", "origin", "main", "+pull/5/head:refs/gate/pr-5"), True), calls)
        diff = [c for c in calls if c[0][:2] == ("git", "diff")][0]
        self.assertIn("origin/main...refs/gate/pr-5", diff[0])
        self.assertTrue(diff[1], "a missing ref must fail loudly, not pass as an empty diff")
        self.assertIn('"action": "merge"', out)  # human_approved, no label, no review

    def test_done_fetch_failure_aborts_before_any_decision(self):
        with self.assertRaises(SystemExit):
            self.run_gate(True, fail_on="fetch")

    def test_default_path_unchanged_diffs_head_without_fetch(self):
        calls, out = self.run_gate(False)
        self.assertFalse([c for c in calls if c[0][:2] == ("git", "fetch")])
        diff = [c for c in calls if c[0][:2] == ("git", "diff")][0]
        self.assertIn("origin/main...HEAD", diff[0])
        self.assertIn('"action": "wait"', out)  # no shift:auto label

    def test_done_flag_parsed_by_main(self):
        r = subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools", "ci", "cli.py"), "merge-gate"],
                           capture_output=True, text=True)
        self.assertNotEqual(r.returncode, 0)  # no PR arg: IndexError, proves dispatch reaches merge_gate
        import cli
        src = open(cli.__file__, encoding="utf-8").read()
        self.assertIn('merge_gate(a[0], "--done" in a[1:])', src)

    def test_gate_output_reports_ci_state(self):
        import cli
        ok = {"status": "COMPLETED", "conclusion": "SUCCESS"}
        self.assertEqual(cli.ci_state([ok]), "green")
        self.assertEqual(cli.ci_state([ok, {"status": "COMPLETED", "conclusion": "FAILURE"}]), "red")
        self.assertEqual(cli.ci_state([ok, {"status": "IN_PROGRESS", "conclusion": None}]), "pending")
        self.assertEqual(cli.ci_state([]), "pending")
        _, out = self.run_gate(True)
        self.assertIn('"ci": "green"', out)


class Weights(unittest.TestCase):
    def test_flags_big_move_only(self):
        d = "--- a\n+++ b\n-  esThreat = 2,   -- c\n+  esThreat = 3,\n-  fnUse = 0.5,\n+  fnUse = 0.52,\n"
        mv = gates.weight_moves(d)
        self.assertEqual([m[0] for m in mv], ["esThreat"])
        self.assertEqual(mv[0][3], 50.0)

    def test_ignores_expressions_and_comments(self):
        d = "-  x = 5 * y\n+  x = 50 * y\n-  z = 4 -- was 4\n+  z = 4 -- was 40\n"
        self.assertEqual(gates.weight_moves(d), [])


class Board(unittest.TestCase):
    def test_events(self):
        self.assertEqual(gates.card_status("pr_opened"), "In review")
        self.assertEqual(gates.card_status("pr_merged"), "Done")
        self.assertIsNone(gates.card_status("ci_failed", {"ci_failures": 0}))
        self.assertEqual(gates.card_status("ci_failed", {"ci_failures": 1}), "Blocked")

    def test_stuck(self):
        self.assertTrue(gates.is_stuck("In progress", "2026-11-27T00:00:00Z", "2026-11-27T03:00:01Z"))
        self.assertFalse(gates.is_stuck("In progress", "2026-11-27T00:00:00Z", "2026-11-27T02:59:00Z"))
        self.assertFalse(gates.is_stuck("In review", "2026-11-27T00:00:00Z", "2026-11-28T00:00:00Z"))


class Notify(unittest.TestCase):
    def at(self, h, m=0):  # UTC hour; Israel is UTC+2 in winter (tz_offset default)
        return datetime.datetime(2026, 11, 27, h, m, tzinfo=UTC)

    def test_only_blocked_and_failed_release(self):
        self.assertEqual(gates.notify_decision("other", self.at(12), {})[0], "drop")

    def test_quiet_hours_hold_and_urgent_passes(self):
        self.assertEqual(gates.notify_decision("blocked", self.at(23), {})[0], "hold")  # 01:00 local
        self.assertEqual(gates.notify_decision("blocked", self.at(23), {}, urgent=True)[0], "send")
        self.assertEqual(gates.notify_decision("blocked", self.at(12), {})[0], "send")

    def test_batching(self):
        st = {"last_sent": self.at(12, 0).isoformat()}
        self.assertEqual(gates.notify_decision("blocked", self.at(12, 10), st)[0], "hold")
        self.assertEqual(gates.notify_decision("blocked", self.at(12, 31), st)[0], "send")

    def test_eta_overrides_quiet_hours(self):
        eta = self.at(18).isoformat()
        self.assertEqual(gates.notify_decision("blocked", self.at(12), {}, quiet_until=eta)[0], "hold")
        self.assertEqual(gates.notify_decision("blocked", self.at(19), {}, quiet_until=eta)[0], "send")


class Verdict(unittest.TestCase):
    def test_body_verdict_and_cycles(self):
        rv = [{"state": "COMMENTED", "body": "CHANGES_REQUESTED\n- a:1 bug"}, {"state": "COMMENTED", "body": "noise"},
              {"state": "COMMENTED", "body": "APPROVE\nok"}]
        self.assertEqual(gates.latest_verdict(rv), ("APPROVE", 2))
        self.assertEqual(gates.latest_verdict([]), (None, 0))
        self.assertEqual(gates.latest_verdict([{"state": "APPROVED", "body": ""}]), ("APPROVE", 1))


class Rollback(unittest.TestCase):
    def test_closure_newest_first(self):
        merged = [10, 11, 12, 13]
        dep = {12: [11], 13: [12], 11: []}
        self.assertEqual(gates.revert_order([11], merged, dep), ([13, 12, 11], [13, 12]))
        self.assertEqual(gates.revert_order([10], merged, dep), ([10], []))

    def test_depends_on_parse(self):
        self.assertEqual(gates.depends_on("x\nDepends on #4\n depends on #9"), [4, 9])


class Package(unittest.TestCase):
    def run_cli(self, *a):
        return subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools", "ci", "cli.py"), *a],
                              capture_output=True, text=True)

    def test_toc_check_passes_on_repo(self):
        r = self.run_cli("toc-check")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_zip_has_addon_files_only(self):
        with tempfile.TemporaryDirectory() as d:
            r = self.run_cli("package", d)
            self.assertEqual(r.returncode, 0, r.stderr)
            names = zipfile.ZipFile(r.stdout.strip()).namelist()
            profiles = sorted("GearMeter/Profiles/" + f for f in os.listdir(os.path.join(ROOT, "Profiles")))
            self.assertTrue(profiles)
            self.assertEqual(sorted(names), ["GearMeter/GearMeter.lua", "GearMeter/GearMeter.toc",
                                           "GearMeter/Media/GearMeter-icon.tga",
                                           "GearMeter/Media/GearMeter-minimap.tga"] + profiles)


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]], verbosity=1)  # ignore run_all's lua-path arg
