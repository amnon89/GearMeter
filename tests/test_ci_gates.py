#!/usr/bin/env python3
"""Pins the CI weight-drift/notify/rollback decision rules (tools/ci/gates.py) and the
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


class Weights(unittest.TestCase):
    def test_flags_big_move_only(self):
        d = "--- a\n+++ b\n-  esThreat = 2,   -- c\n+  esThreat = 3,\n-  fnUse = 0.5,\n+  fnUse = 0.52,\n"
        mv = gates.weight_moves(d)
        self.assertEqual([m[0] for m in mv], ["esThreat"])
        self.assertEqual(mv[0][3], 50.0)

    def test_ignores_expressions_and_comments(self):
        d = "-  x = 5 * y\n+  x = 50 * y\n-  z = 4 -- was 4\n+  z = 4 -- was 40\n"
        self.assertEqual(gates.weight_moves(d), [])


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
