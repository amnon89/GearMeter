#!/usr/bin/env python3
"""The "Testing" board column is a validation deploy: PR head checked out in the card worktree, full
suite (X/Y with X = Y and All clear.), deploy.ps1 -Task <n>, version + MATCH lines on the issue.
Exit 2 -> Blocked naming the holder (lock untouched). Ready / Won't do -> -Release; Done -> merge, then
-PostMerge. Only on a host whose config names an existing WoW AddOns folder."""
import hashlib
import json
import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller as PO  # noqa: E402
import poller_testing as T  # noqa: E402
import test_launcher_poller as TP  # noqa: E402

BRANCH = "agent/7-card-7-title"
SHA = "a" * 40
TOC = "## Interface: 11508\r\n## Title: Addon\r\n## Version: 2.4.1\r\n## SavedVariables: X\r\n"


def stamped_sha(path, suffix="t7"):
    """What deploy.ps1 -Task 7 reports as the .toc's source sha256: the "## Version:" value stamped.
    Written independently of poller_testing.stamped_toc_sha on purpose."""
    with open(path, "rb") as f:
        data = f.read()
    return hashlib.sha256(data.replace(b"## Version: 2.4.1", b"## Version: 2.4.1-" + suffix.encode(), 1)).hexdigest()
OK = "61/61 regression tests passed.\nAll clear.\n"
HOLDER = "DEPLOY REFUSED: validation lock is held by task '9' (branch 'agent/9-x', since 2026-11-30T10:00:00Z)"


class Deps(TP.FakeDeps):
    def __init__(self):
        super().__init__()
        self.head, self.files, self.suite_res, self.deploys = SHA, [], (0, OK), []
        self.deploy_res, self.merged, self.porcelain = None, [], ""

    def gh(self, argv):
        a = list(argv)
        if a[:2] == ["pr", "view"]:
            self.gh_calls.append(a)
            return 0, json.dumps({"headRefOid": self.head, "files": [{"path": p} for p in self.files]})
        if a[:2] == ["pr", "list"] and "merged" in a:
            self.gh_calls.append(a)
            return 0, json.dumps([{"number": 5, "headRefName": h} for h in self.merged])
        return super().gh(argv)

    def git(self, argv, cwd):
        self.git_calls.append((list(argv), cwd))
        if argv[:2] == ["rev-parse", "HEAD"]:
            return 0, self.head + "\n"
        if argv[:2] == ["rev-parse", "--abbrev-ref"]:
            return 0, "main\n"
        if argv[:1] == ["status"]:
            return 0, self.porcelain
        return 0, ""

    def run_suite(self, cwd, timeout=None):
        self.suite_calls = getattr(self, "suite_calls", []) + [cwd]
        self.timeouts = getattr(self, "timeouts", []) + [timeout]
        return self.suite_res

    def deploy(self, root, args, timeout=None):
        self.deploys.append((root, list(args)))
        self.timeouts = getattr(self, "timeouts", []) + [timeout]
        if self.deploy_res:
            return self.deploy_res(root, args)
        lines = ["deploy -- VALIDATION", "  .toc version: 2.4.1-t7", ""]
        for f in (T.addon_files(root) or ()):
            path = os.path.join(root, f)
            h = (stamped_sha(path) if f.endswith(".toc") else T.sha256_file(path)) if os.path.exists(path) else "0" * 64
            lines += ["  " + f, "    source sha256:    " + h, "    installed sha256: " + h, "    -> MATCH"]
        return 0, "\n".join(lines) + "\n"


class Base(TP.Base):
    ADDON = "UpgradeScout"  # subclasses re-run every test under the renamed addon

    def setUp(self):
        super().setUp()
        self.deps = Deps()
        self.repo = os.path.join(self.tmp, "agent")
        self.wt = os.path.join(self.repo, "wt", "card-7")
        os.makedirs(self.wt)
        self.shipped = (self.ADDON + ".lua", self.ADDON + ".toc")
        for f in self.shipped:
            with open(os.path.join(self.wt, f), "w", newline="") as fh:
                fh.write(TOC if f.endswith(".toc") else "content of " + f)
        self.wow = os.path.join(self.tmp, "AddOns")
        os.makedirs(self.wow)
        self.trusted = os.path.join(self.tmp, "trusted")
        self.lock = os.path.join(self.tmp, "owner", "validation.lock")
        self.hist = os.path.join(self.tmp, "owner", "hist")
        self.svh = os.path.join(self.tmp, "owner", "svhist")
        self.extra = ["-LockPath", self.lock, "-HistoryDir", self.hist, "-SavedVarsHistoryDir", self.svh]
        self.cfg.update(agent_repo=self.repo, testing_deploy=True, wow_addons_dir=self.wow, gate_repo=self.trusted,
                        postmerge_repo=self.trusted, validation_lock=self.lock, deploy_history_dir=self.hist,
                        deploy_savedvars_dir=self.svh, testing_timeout_s=77)
        self.deps.open_prs = [BRANCH]
        self.p = PO.Poller(self.board, self.cfg, self.deps, pol=TP.TEST_POL)
        self.p.now = self.deps.t
        self.board.cards = [TP.mkcard(7, status="Testing")]
        self.p.state["cards"]["7"] = {"number": 7, "active": False, "branch": BRANCH}

    def step(self):
        self.p._testing(self.board.read())

    def move(self, status):
        self.board.cards[0]["status"] = status

    def task_deploys(self):
        return [a for r, a in self.deps.deploys]


class TestEnter(Base):
    def test_deploys_after_clean_suite_and_posts_version_and_match(self):
        self.step()
        self.assertEqual(self.deps.suite_calls, [self.wt])
        self.assertEqual(self.task_deploys(), [["-Task", "7"] + self.extra])
        self.assertEqual(self.deps.deploys[0][0], self.wt)
        ff = [a for a, cwd in self.deps.git_calls if "merge" in a]
        self.assertEqual(ff[0][-2:], ["--ff-only", SHA])
        posted = [b for b in self.board.comments(7) if "validation deploy" in b]
        self.assertEqual(len(posted), 1)
        self.assertIn(".toc version: 2.4.1-t7", posted[0])
        self.assertEqual(posted[0].count("-> MATCH"), 2)
        self.assertTrue(self.p.state["testing"]["7"]["locked"])
        self.step()  # same head: not redeployed
        self.assertEqual(len(self.deps.deploys), 1)

    def test_lockpath_is_the_shared_validation_lock_cfg(self):
        self.step()
        args = self.task_deploys()[0]
        self.assertEqual(args[args.index("-LockPath") + 1], self.p.cfg["validation_lock"])
        self.assertEqual(args[args.index("-HistoryDir") + 1], self.p.cfg["deploy_history_dir"])
        self.assertNotIn("deploy_lock_path", self.p.cfg)

    def test_new_pr_head_redeploys(self):
        self.step()
        self.deps.head = "b" * 40
        self.step()
        self.assertEqual(len(self.deps.deploys), 2)

    def test_suite_not_all_clear_blocks_without_deploy(self):
        for res in [(1, "60/61 regression tests passed.\nFAILED\n"), (0, "61/61 regression tests passed.\nFAILED\n"),
                    (0, "All clear.\n")]:
            self.p.state.pop("testing", None)
            self.move("Testing")
            self.deps.suite_res = res
            self.step()
            self.assertEqual(self.deps.deploys, [])
            self.assertEqual(self.board.cards[0]["status"], "Blocked")

    def test_lock_held_blocks_naming_holder_and_never_releases(self):
        self.deps.deploy_res = lambda root, args: (2, "deploy\n" + HOLDER + "\n")
        self.step()
        self.assertEqual(self.board.cards[0]["status"], "Blocked")
        self.assertTrue(any("task '9'" in b for b in self.board.comments(7)))
        self.assertTrue(any("task '9'" in w for _, w in self.board.whys))
        self.assertEqual(self.task_deploys(), [["-Task", "7"] + self.extra])
        self.step()  # Blocked: nothing else run, no release (this card never held the lock)
        self.move("Ready")
        self.step()
        self.assertEqual(len(self.deps.deploys), 1)

    def test_hash_mismatch_vs_verified_run_blocks(self):
        def bad(root, args):
            return 0, "  .toc version: x\n  %s\n    source sha256:    %s\n    installed sha256: %s\n" \
                      "    -> MATCH\n" % (self.shipped[0], "f" * 64, "f" * 64)
        self.deps.deploy_res = bad
        self.step()
        self.assertEqual(self.board.cards[0]["status"], "Blocked")
        self.assertTrue(any("hash mismatch" in b for b in self.board.comments(7)))

    def block(self, f, src, verdict="MATCH"):
        return "  %s\n    source sha256:    %s\n    installed sha256: %s\n    -> %s\n" % (f, src, src, verdict)

    def test_stamped_toc_hash_is_not_a_mismatch(self):
        # card #101, 2026-12-01: every file MATCHed and deploy.ps1 installed 0.29.0-t101, but the .toc's
        # reported source hash is the stamped file, so it never equals the worktree hash.
        lua, toc = (os.path.join(self.wt, f) for f in self.shipped)
        self.assertNotEqual(stamped_sha(toc), T.sha256_file(toc))
        self.deps.deploy_res = lambda root, args: (0, "  .toc version: 2.4.1-t7\n" + self.block(
            self.shipped[0], T.sha256_file(lua)) + self.block(self.shipped[1], stamped_sha(toc))
            + "Installed %s 2.4.1-t7 and verified by SHA-256.\n" % self.ADDON)
        self.step()
        self.assertEqual(self.board.cards[0]["status"], "Testing")
        self.assertFalse(any("hash mismatch" in b or "deploy failed" in b for b in self.board.comments(7)))
        self.assertTrue(any("validation deploy" in b for b in self.board.comments(7)))
        self.assertEqual(self.p.state["testing"]["7"]["version"], "2.4.1-t7")

    def test_lua_mismatch_still_blocks_with_a_correct_stamped_toc(self):
        toc = os.path.join(self.wt, self.shipped[1])
        self.deps.deploy_res = lambda root, args: (0, "  .toc version: 2.4.1-t7\n" + self.block(
            self.shipped[0], "f" * 64) + self.block(self.shipped[1], stamped_sha(toc)))
        self.step()
        self.assertEqual(self.board.cards[0]["status"], "Blocked")
        why = [b for b in self.board.comments(7) if "hash mismatch" in b]
        self.assertEqual(len(why), 1)
        self.assertIn("verified run: %s)" % self.shipped[0], why[0])

    def test_toc_must_carry_exactly_this_tasks_stamp(self):
        toc = os.path.join(self.wt, self.shipped[1])
        for src in (T.sha256_file(toc), stamped_sha(toc, "t8"), "f" * 64):  # unstamped, other task, edited
            with self.subTest(src=src):
                self.setUp()
                lua = os.path.join(self.wt, self.shipped[0])
                self.deps.deploy_res = lambda root, args, src=src: (0, self.block(
                    self.shipped[0], T.sha256_file(lua)) + self.block(self.shipped[1], src))
                self.step()
                self.assertEqual(self.board.cards[0]["status"], "Blocked")
                self.assertTrue(any("verified run: %s)" % self.shipped[1] in b for b in self.board.comments(7)))

    def test_toc_mismatch_verdict_still_blocks(self):
        lua, toc = (os.path.join(self.wt, f) for f in self.shipped)
        self.deps.deploy_res = lambda root, args: (0, self.block(self.shipped[0], T.sha256_file(lua))
                                                   + self.block(self.shipped[1], stamped_sha(toc), "MISMATCH"))
        self.step()
        self.assertEqual(self.board.cards[0]["status"], "Blocked")

    def test_not_the_wow_host_never_deploys(self):
        self.p.cfg.update(testing_deploy=False)
        self.step()
        self.assertEqual(self.deps.deploys, [])
        self.assertEqual(getattr(self.deps, "suite_calls", []), [])
        self.assertEqual(self.board.cards[0]["status"], "Testing")  # not configured: says so, no Block

    def test_missing_deploy_key_or_unwritable_dir_blocks_with_one_line(self):
        for key in T.DEPLOY_KEYS:
            self.p.state.pop("testing", None)
            self.move("Testing")
            saved = self.p.cfg[key]
            self.p.cfg[key] = None
            self.step()
            self.p.cfg[key] = saved
            self.assertEqual(self.deps.deploys, [], key)
            self.assertEqual(getattr(self.deps, "suite_calls", []), [], key)
            self.assertEqual(self.board.cards[0]["status"], "Blocked", key)
            self.assertTrue(any(key in b for b in self.board.comments(7)), key)
        self.p.state.pop("testing", None)
        self.move("Testing")
        self.p.cfg["wow_addons_dir"] = os.path.join(self.tmp, "nope")
        self.step()
        self.assertEqual(self.deps.deploys, [])
        self.assertEqual(self.board.cards[0]["status"], "Blocked")

    def test_never_passes_destination_and_passes_owner_dirs(self):
        self.step()
        args = self.task_deploys()[0]
        self.assertNotIn("-Destination", args)
        self.assertEqual(args, ["-Task", "7"] + self.extra)
        self.assertEqual(self.deps.timeouts, [77, 77])

    def test_paused_poller_does_not_run_suite_or_deploy(self):
        self.p.state["quota_until"] = self.p.now + 3600
        self.tick()
        self.assertEqual(self.deps.deploys, [])
        self.assertEqual(getattr(self.deps, "suite_calls", []), [])
        self.p.state["quota_until"] = 0
        self.tick()
        self.assertEqual(len(self.deps.deploys), 1)  # handled once unpaused: the head wasn't consumed

    def test_worktree_without_single_toc_blocks(self):
        os.remove(os.path.join(self.wt, self.shipped[1]))
        self.step()
        self.assertEqual(self.deps.deploys, [])
        self.assertEqual(self.board.cards[0]["status"], "Blocked")

    def test_pr_changing_deploy_scripts_blocks(self):
        self.deps.files = ["tools/deploy.ps1"]
        self.step()
        self.assertEqual(self.deps.deploys, [])
        self.assertEqual(self.board.cards[0]["status"], "Blocked")

    def test_dirty_worktree_blocks(self):
        self.deps.porcelain = " M UpgradeScout.lua\n"
        self.step()
        self.assertEqual(self.deps.deploys, [])
        self.assertEqual(self.board.cards[0]["status"], "Blocked")

    def test_no_open_pr_says_once(self):
        self.deps.open_prs = []
        self.step()
        self.step()
        self.assertEqual(self.deps.deploys, [])
        self.assertEqual(len([b for b in self.board.comments(7) if "no open agent PR" in b]), 1)


class TestLeave(Base):
    def setUp(self):
        super().setUp()
        self.step()  # deployed, lock held by 7
        self.deps.deploys.clear()

    def test_ready_releases(self):
        self.move("Ready")
        self.step()
        self.assertEqual(self.deps.deploys, [(self.trusted, ["-Release", "-Task", "7"] + self.extra)])
        self.assertNotIn("7", self.p.state["testing"])
        self.step()
        self.assertEqual(len(self.deps.deploys), 1)

    def test_parked_statuses_never_release_validation_lock(self):
        # main's lock_release_statuses (Blocked/Backlog/Triage) frees the card's *Scope* lock in poller_claim;
        # the validation deploy lock has one owner (this step, on Ready/Won't do/Done), so no -Release here.
        for st in self.p.cfg["lock_release_statuses"]:
            self.move(st)
            self.step()
            self.step()
            self.assertEqual(self.deps.deploys, [], st)
            self.assertTrue(self.p.state["testing"]["7"]["locked"], st)
        self.move("Ready")
        self.step()
        self.step()
        self.assertEqual(len(self.deps.deploys), 1)  # released exactly once

    def test_wont_do_releases(self):
        self.move("Won't do")
        self.step()
        self.assertEqual(self.task_deploys()[0][:3], ["-Release", "-Task", "7"])

    def test_failed_release_reported_once_and_lock_kept(self):
        self.deps.deploy_res = lambda root, args: (1, "DEPLOY FAILED: x")
        self.move("Ready")
        self.step()
        self.step()
        self.assertEqual(len(self.deps.deploys), 1)
        self.assertIn("7", self.p.state["testing"])

    def test_postmerge_without_postmerge_repo_is_skipped_with_one_line(self):
        self.p.cfg["postmerge_repo"] = None
        self.move("Done")
        self.deps.merged = [BRANCH]
        self.step()
        self.step()
        self.assertEqual(self.deps.deploys, [])
        self.assertEqual([a for a, cwd in self.deps.git_calls if "pull" in a], [])
        self.assertEqual(len([b for b in self.board.comments(7) if "postmerge_repo" in b]), 1)
        self.assertTrue(self.p.state["testing"]["7"]["locked"])

    def test_done_waits_for_merge_then_postmerge(self):
        self.move("Done")
        self.step()
        self.assertEqual(self.deps.deploys, [])  # not merged yet
        self.deps.merged = [BRANCH]
        os.makedirs(self.trusted, exist_ok=True)
        for f in self.shipped:
            open(os.path.join(self.trusted, f), "w").close()
        self.step()
        self.assertEqual(self.task_deploys(), [["-PostMerge", "-Task", "7"] + self.extra])
        self.assertEqual(self.deps.deploys[0][0], self.trusted)
        pulls = [a for a, cwd in self.deps.git_calls if "pull" in a and cwd == self.trusted]
        self.assertEqual(pulls[0][-3:], ["--ff-only", "origin", "main"])
        self.assertNotIn("7", self.p.state["testing"])
        self.assertTrue(any("post-merge deploy done" in b for b in self.board.comments(7)))

    def test_postmerge_refused_keeps_lock_and_says_once(self):
        self.move("Done")
        self.deps.merged = [BRANCH]
        os.makedirs(self.trusted, exist_ok=True)
        self.deps.deploy_res = lambda root, args: (2, HOLDER)
        self.step()
        self.step()
        self.assertEqual(len(self.deps.deploys), 1)
        self.assertTrue(self.p.state["testing"]["7"]["locked"])

    def test_blocked_keeps_lock_and_reentry_redeploys(self):
        self.move("Blocked")
        self.step()
        self.assertEqual(self.deps.deploys, [])
        self.move("Testing")
        self.step()
        self.assertEqual(self.task_deploys()[0][:2], ["-Task", "7"])


class TestTimeout(Base):
    def test_deploy_timeout_keeps_lock_so_ready_releases(self):
        self.deps.deploy_res = lambda root, args: (124, "timed out after 77s")
        self.step()
        self.assertEqual(self.board.cards[0]["status"], "Blocked")
        self.assertTrue(self.p.state["testing"]["7"]["locked"])
        self.deps.deploys.clear()
        self.deps.deploy_res = None
        self.move("Ready")
        self.step()
        self.assertEqual(self.deps.deploys, [(self.trusted, ["-Release", "-Task", "7"] + self.extra)])

    def test_run_capped_times_out_with_124_and_kills_tree(self):
        import time
        code = ("import subprocess,sys,time;"
                "subprocess.Popen([sys.executable,'-c','import time;time.sleep(60)']);time.sleep(60)")
        t = time.time()
        rc, out = PO.RealDeps(None)._run_capped([sys.executable, "-c", code], None, 2)
        self.assertEqual(rc, 124)
        self.assertLess(time.time() - t, 30)


class TestEnterGearMeter(TestEnter):
    ADDON = "GearMeter"


class TestLeaveGearMeter(TestLeave):
    ADDON = "GearMeter"


class TestMatchBlocks(unittest.TestCase):
    def test_any_file_names(self):
        out = "  GearMeter.lua\n    source sha256:    AA\n    installed sha256: aa\n    -> MATCH\n"
        res, raw = T.match_blocks(out)
        self.assertEqual(res, {"GearMeter.lua": ("aa", "aa", "MATCH")})
        self.assertEqual(len(raw), 4)


class TestStampedTocSha(unittest.TestCase):
    """Mirror of deploy.ps1 Get-StampedTocBytes: only the first "## Version:" value changes, every other
    byte (BOM, CRLF, later lines) is kept; t<n> for a numeric task, the task id as-is otherwise."""

    def sha_of(self, data, task):
        with tempfile.NamedTemporaryFile(delete=False) as f:
            f.write(data)
        try:
            return T.stamped_toc_sha(f.name, task)
        finally:
            os.remove(f.name)

    def test_stamps_first_version_line_only(self):
        src = b"\xef\xbb\xbf## Interface: 11508\r\n##  Version:\t0.29.0\r\n# ## Version: 9\r\n## Version: 1.0\r\n"
        want = b"\xef\xbb\xbf## Interface: 11508\r\n##  Version:\t0.29.0-t101\r\n# ## Version: 9\r\n## Version: 1.0\r\n"
        self.assertEqual(self.sha_of(src, 101), hashlib.sha256(want).hexdigest())
        self.assertEqual(self.sha_of(src, "hotfix"), hashlib.sha256(want.replace(b"t101", b"hotfix")).hexdigest())

    def test_no_version_line_is_none(self):
        self.assertIsNone(self.sha_of(b"## Interface: 11508\n## Title: X\n", 7))


class TestTick(Base):
    def test_tick_runs_testing_step(self):
        self.board.cards = [TP.mkcard(7, status="Testing")]
        self.tick()
        self.assertEqual(len(self.deps.deploys), 1)


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
