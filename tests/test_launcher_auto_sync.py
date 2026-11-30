#!/usr/bin/env python3
"""Poller runs install_launcher.ps1 when the launcher files change (card #52)."""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import test_launcher_poller as TP  # noqa: E402


class TestAutoSync(TP.Base):
    def setUp(self):
        super().setUp()
        self.src = os.path.join(self.tmp, "src")
        os.makedirs(self.src)
        for f in self.p.LAUNCHER_FILES:
            self.write(f, "v1")
        self.calls = []
        self.result = (0, "worker.py SHA-256 MATCH abc")
        self.deps.install_launcher = self.fake_install

    def fake_install(self, script):
        self.calls.append(script)
        return self.result

    def write(self, name, text):
        with open(os.path.join(self.src, name), "w", encoding="utf-8") as f:
            f.write(text)

    def events(self):
        return [r["event"] for r in self.ledger()]

    def test_no_change_no_call(self):
        self.p.sync_launcher(self.src)
        self.assertEqual(len(self.calls), 1)  # first sight installs once
        self.p.sync_launcher(self.src)
        self.p.sync_launcher(self.src)
        self.assertEqual(len(self.calls), 1)

    def test_changed_file_calls_and_ledgers(self):
        self.p.sync_launcher(self.src)
        self.write("policy.json", "v2")
        self.p.sync_launcher(self.src)
        self.assertEqual(len(self.calls), 2)
        self.assertTrue(self.calls[1].endswith("install_launcher.ps1"))
        self.assertEqual(self.events().count("launcher_sync"), 2)

    def test_failed_install_reported_and_poller_continues(self):
        self.p.sync_launcher(self.src)
        self.p.cfg["control_issue"] = 9
        self.write("worker.py", "v2")
        self.result = (1, "worker.py SHA-256 MISMATCH src=a dest=b")
        self.p.sync_launcher(self.src)
        self.assertIn("launcher_sync_failed", self.events())
        self.assertTrue(any("MISMATCH" in str(c) for c in self.board.calls))
        self.p.sync_launcher(self.src)  # same content: no retry spam
        self.assertEqual(len(self.calls), 2)
        self.board.cards = [TP.mkcard(7)]
        self.tick()  # card processing unaffected
        self.assertEqual(self.board.statuses(7), ["In progress"])

    def test_install_exception_is_swallowed(self):
        def boom(script):
            raise OSError("no powershell")
        self.deps.install_launcher = boom
        self.p.sync_launcher(self.src)
        self.assertIn("launcher_sync_failed", self.events())

    def test_files_match_script(self):
        with open(os.path.join(HERE, "..", "tools", "agent", "install_launcher.ps1"), encoding="utf-8") as f:
            text = f.read()
        for name in self.p.LAUNCHER_FILES:
            self.assertIn("'%s'" % name, text)


if __name__ == "__main__":
    unittest.main()
