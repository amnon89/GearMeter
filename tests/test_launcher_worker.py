#!/usr/bin/env python3
"""Pins the launcher worker (tools/agent/worker.py) with a fake `claude` and tiny
temp git repos. Exits non-zero on failure so run_all.py treats it as a static check."""
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import worker as W  # noqa: E402

FAKE = [sys.executable, os.path.join(HERE, "fake_claude.py")]
GIT = ["git", "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false"]


def git(cwd, *a):
    return subprocess.run(GIT + list(a), cwd=cwd, capture_output=True, text=True, check=True).stdout.strip()


class Env(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="gmw-")
        self.jobs = os.path.join(self.tmp, "jobs")
        os.makedirs(self.jobs)
        src = os.path.join(self.tmp, "src")  # the poller's repo
        os.makedirs(src)
        git(src, "init", "-q", "-b", "main")
        with open(os.path.join(src, "base.txt"), "w") as f:
            f.write("base\n")
        git(src, "add", "-A")
        git(src, "commit", "-q", "-m", "base")
        self.base_sha = git(src, "rev-parse", "HEAD")
        self.bundle = os.path.join(self.jobs, "base-1.bundle")
        git(src, "bundle", "create", "-q", self.bundle, "main")
        self.repo = os.path.join(self.tmp, "worker-repo")  # the worker's own repo
        os.makedirs(self.repo)
        git(self.repo, "init", "-q", "-b", "main")
        self.argv = os.path.join(self.tmp, "argv.json")
        os.environ["GM_FAKE_ARGV"] = self.argv
        self.addCleanup(os.environ.pop, "GM_FAKE_ARGV", None)
        self.addCleanup(os.environ.pop, "GM_FAKE_MODE", None)
        self.addCleanup(shutil.rmtree, self.tmp, True)

    def job(self, **kw):
        j = dict(card=1, slug="demo", stage="builder", agent="builder", model="sonnet", effort="medium",
                 prompt="do the thing", base_bundle=self.bundle, base_ref="main", max_budget_usd=2.5,
                 timeout_s=30, max_turns=40, verify_cmd=[sys.executable, "-c", "print('suite ok')"],
                 repo=self.repo)
        j.update(kw)
        return j

    def run_job(self, mode, **kw):
        os.environ["GM_FAKE_MODE"] = mode
        j = self.job(**kw)
        W.write_job(self.jobs, j)
        out = W.run_once(self.jobs, FAKE)
        self.assertIsNotNone(out)
        return W.read_result(self.jobs, j["card"], j["stage"])


class WorkerTests(Env):
    def test_write_job_requires_fields_and_is_atomic(self):
        j = self.job()
        del j["prompt"]
        with self.assertRaises(ValueError):
            W.write_job(self.jobs, j)
        p = W.write_job(self.jobs, self.job())
        self.assertTrue(p.endswith("card-1-builder.job.json"))
        self.assertFalse([f for f in os.listdir(self.jobs) if f.endswith(".tmp")])

    def test_ok_end_to_end(self):
        r = self.run_job("write")
        self.assertEqual(r["outcome"], "ok")
        self.assertEqual(r["result_line"], "RESULT: DONE built hello.txt")
        self.assertEqual(r["verify_exit"], 0)
        self.assertIn("suite ok", r["test_tail"])
        self.assertEqual(r["changed_files"], ["hello.txt"])
        self.assertEqual(r["classify"], ["ok", ""])
        self.assertEqual(r["escalations"], [])
        self.assertEqual(r["cli"]["num_turns"], 2)
        wt = os.path.join(self.repo, "wt", "card-1")
        self.assertEqual(git(wt, "rev-parse", "--abbrev-ref", "HEAD"), "agent/1-demo")
        self.assertEqual(git(wt, "log", "-1", "--format=%s"), "card 1 builder")
        self.assertEqual(git(wt, "rev-parse", "HEAD"), r["head_sha"])
        self.assertEqual(git(wt, "rev-parse", "HEAD~1"), self.base_sha)

    def test_blocked_with_clean_tree_makes_no_commit(self):
        r = self.run_job("blocked")
        self.assertEqual(r["classify"][0], "blocked")
        self.assertEqual(r["head_sha"], self.base_sha)
        self.assertEqual(r["changed_files"], [])

    def test_result_tail_keeps_lines_after_result(self):
        text = ("RESULT: BLOCKED not done. I haven't changed anything.\n"
                "- Which files or lock units should I add to Scope?\n- Or split the card?")
        line, tail = W.result_parts("preamble\n" + text)
        self.assertEqual(line, "RESULT: BLOCKED not done. I haven't changed anything.")
        self.assertEqual(tail, text)
        self.assertIn("Which files or lock units", tail)
        self.assertEqual(len(W.result_parts("RESULT: BLOCKED " + "q" * 5000)[1]), 2000)
        self.assertEqual(W.result_parts("no verdict here"), ("", ""))

    def test_reviewer_verdict_classifies_ok(self):
        # A review verdict is not pass/fail; the result's classify must match what the poller acts on.
        for mode in ("approve", "changes"):
            r = self.run_job(mode, stage="reviewer", agent="reviewer")
            self.assertTrue(r["result_line"].startswith("RESULT: "), r["result_line"])
            self.assertEqual(r["classify"], ["ok", ""], mode)

    def test_reviewer_ratelimit_still_quota(self):
        r = self.run_job("ratelimit", stage="reviewer", agent="reviewer")
        self.assertEqual(r["classify"][0], "quota")

    def test_failing_verify_is_fail(self):
        r = self.run_job("write", verify_cmd=[sys.executable, "-c", "import sys; print('boom'); sys.exit(3)"])
        self.assertEqual(r["verify_exit"], 3)
        self.assertIn("boom", r["test_tail"])
        self.assertEqual(r["classify"][0], "fail")

    def test_test_tail_is_last_40_lines(self):
        r = self.run_job("write", verify_cmd=[sys.executable, "-c", "print('\\n'.join(str(i) for i in range(100)))"])
        lines = r["test_tail"].splitlines()
        self.assertEqual(len(lines), 40)
        self.assertEqual(lines[-1], "99")

    def test_ratelimit_classified_quota(self):
        r = self.run_job("ratelimit")
        self.assertEqual(r["outcome"], "ok")
        self.assertEqual(r["classify"][0], "quota")

    def test_garbage_is_crash(self):
        r = self.run_job("garbage")
        self.assertEqual(r["outcome"], "crash")
        self.assertIsNone(r["cli"])
        self.assertEqual(r["classify"][0], "fail")

    def test_missing_executable_is_crash(self):
        j = self.job()
        W.write_job(self.jobs, j)
        W.run_once(self.jobs, [os.path.join(self.tmp, "no-such-claude")])
        r = W.read_result(self.jobs, 1, "builder")
        self.assertEqual(r["outcome"], "crash")
        self.assertIn("spawn failed", r["stderr_tail"])

    def test_bad_bundle_ref_is_crash_with_error(self):
        r = self.run_job("write", base_ref="nope")
        self.assertEqual(r["outcome"], "crash")
        self.assertIn("error", r)

    def test_argv_flags(self):
        self.run_job("write")
        with open(self.argv) as f:
            rec = json.load(f)
        a = rec["argv"]
        self.assertEqual(a[0], "-p")
        self.assertNotIn("do the thing", a)  # prompt travels on stdin
        self.assertEqual(rec["prompt"], "do the thing")
        for flag, val in [("--agent", "builder"), ("--model", "sonnet"), ("--effort", "medium"),
                          ("--output-format", "stream-json"),("--max-budget-usd", "2.5"), ("--max-turns", "40")]:
            self.assertEqual(a[a.index(flag) + 1], val, flag)
        self.assertIn("--verbose", a)
        self.assertIn("--strict-mcp-config", a)
        self.assertEqual(a[a.index("--mcp-config") + 1], W.EMPTY_MCP)
        i = a.index("--disallowedTools")
        self.assertEqual(a[i + 1:], ["Task", "WebFetch", "WebSearch", "mcp__*"])
        self.assertNotIn("--json-schema", a)
        self.assertEqual(rec["gm_card_run"], "1")
        self.assertEqual(os.path.realpath(rec["cwd"]), os.path.realpath(os.path.join(self.repo, "wt", "card-1")))

    def test_atomic_claim_one_job_two_workers(self):
        os.environ["GM_FAKE_MODE"] = "write"
        W.write_job(self.jobs, self.job())
        first = W.run_once(self.jobs, FAKE)
        second = W.run_once(self.jobs, FAKE)
        self.assertIsNotNone(first)
        self.assertIsNone(second)
        # a job already claimed by someone else is skipped
        W.write_job(self.jobs, self.job(card=2))
        os.rename(os.path.join(self.jobs, "card-2-builder.job.json"), os.path.join(self.jobs, "card-2-builder.running.json"))
        self.assertIsNone(W.run_once(self.jobs, FAKE))

    def test_timeout_kills_run(self):
        t0 = time.time()
        r = self.run_job("sleep", timeout_s=1)
        self.assertLess(time.time() - t0, 20)
        self.assertEqual(r["outcome"], "timeout")
        self.assertIsNone(r["verify_exit"])
        self.assertEqual(r["classify"][0], "fail")

    def test_stop_file_kills_run(self):
        os.environ["GM_FAKE_MODE"] = "sleep"
        W.write_job(self.jobs, self.job(timeout_s=60))
        threading.Timer(1.0, W.request_stop, (self.jobs, 1)).start()
        t0 = time.time()
        W.run_once(self.jobs, FAKE)
        self.assertLess(time.time() - t0, 30)
        r = W.read_result(self.jobs, 1, "builder")
        self.assertEqual(r["outcome"], "stopped")
        self.assertFalse(os.path.exists(W.stop_path(self.jobs, 1)))

    def test_rework_reuses_branch_and_keeps_commits(self):
        r1 = self.run_job("write")
        self.assertEqual(r1["changed_files"], ["hello.txt"])
        wt = os.path.join(self.repo, "wt", "card-1")
        with open(os.path.join(wt, "hello.txt"), "w") as f:
            f.write("edited by first run\n")
        git(wt, "commit", "-q", "-am", "manual")
        os.environ["GM_FAKE_MODE"] = "blocked"
        W.write_job(self.jobs, self.job(stage="reviewer"))
        W.run_once(self.jobs, FAKE)
        r2 = W.read_result(self.jobs, 1, "reviewer")
        self.assertEqual(git(wt, "log", "--format=%s", "-3"), "manual\ncard 1 builder\nbase")
        self.assertEqual(r2["changed_files"], ["hello.txt"])
        self.assertNotEqual(r2["head_sha"], self.base_sha)

    def test_rework_after_worktree_removed_reuses_branch(self):
        r1 = self.run_job("write")
        wt = os.path.join(self.repo, "wt", "card-1")
        git(self.repo, "worktree", "remove", "--force", wt)
        os.environ["GM_FAKE_MODE"] = "blocked"
        W.write_job(self.jobs, self.job(stage="reviewer"))
        W.run_once(self.jobs, FAKE)
        r2 = W.read_result(self.jobs, 1, "reviewer")
        self.assertEqual(r2["head_sha"], r1["head_sha"])

    # --- review round 1 ---

    def claim_file(self, pid, card=1, stage="builder", **kw):
        p = os.path.join(self.jobs, "card-%d-%s.running.json" % (card, stage))
        c = {"pid": pid, "started": "x", "started_ts": time.time(), "host": socket.gethostname(),
             "timeout_s": 60, "verify_timeout_s": 60, "attempt_id": "a1", "card": card, "stage": stage}
        c.update(kw)
        with open(p, "w") as f:
            json.dump(c, f)
        return p

    def dead_pid(self):
        p = subprocess.Popen([sys.executable, "-c", "pass"])
        p.wait()
        return p.pid

    def test_claim_records_pid_started_host(self):
        os.environ["GM_FAKE_MODE"] = "sleep"
        W.write_job(self.jobs, self.job(timeout_s=60))
        t = threading.Thread(target=W.run_once, args=(self.jobs, FAKE))
        t.start()
        p = os.path.join(self.jobs, "card-1-builder.running.json")
        c = None
        for _ in range(100):
            c = W._read_claim(p) if os.path.exists(p) else None
            if c and "pid" in c:
                break
            time.sleep(0.05)
        self.assertEqual(c["pid"], os.getpid())
        self.assertTrue(c["started"].endswith("Z"))
        self.assertTrue(c["host"])
        self.assertEqual(W.stale_claims(self.jobs), [])  # alive
        self.assertEqual(len(W.stale_claims(self.jobs, is_alive=lambda pid: False)), 1)
        W.request_stop(self.jobs, 1)
        t.join(30)

    def test_stale_claims_lists_dead_pid_without_result(self):
        self.claim_file(self.dead_pid())
        self.claim_file(os.getpid(), card=2)
        got = W.stale_claims(self.jobs)
        self.assertEqual([c["card"] for c in got], [1])

    def test_exception_in_run_writes_crash_result(self):
        os.environ["GM_FAKE_MODE"] = "write"
        j = self.job()
        del j["verify_cmd"]  # run_job raises KeyError
        with open(os.path.join(self.jobs, "card-1-builder.job.json"), "w") as f:
            json.dump(j, f)
        out = W.run_once(self.jobs, FAKE)
        r = W.read_result(self.jobs, 1, "builder")
        self.assertIsNotNone(out)
        self.assertEqual(r["outcome"], "crash")
        self.assertIn("KeyError", r["error"])
        self.assertFalse(os.path.exists(os.path.join(self.jobs, "card-1-builder.running.json")))

    def test_live_existing_claim_leaves_job_unclaimed(self):
        W.write_job(self.jobs, self.job())
        self.claim_file(os.getpid())
        self.assertIsNone(W.run_once(self.jobs, FAKE))
        self.assertTrue(os.path.exists(os.path.join(self.jobs, "card-1-builder.job.json")))

    def test_worker_skips_dead_claim_and_poller_reaps_it(self):
        os.environ["GM_FAKE_MODE"] = "blocked"
        j = self.job()
        W.write_job(self.jobs, j)
        self.claim_file(self.dead_pid(), attempt_id="dead1")
        self.assertIsNone(W.run_once(self.jobs, FAKE))  # workers never take over a claim
        self.assertTrue(os.path.exists(os.path.join(self.jobs, "card-1-builder.job.json")))
        reaped = W.reap_stale(self.jobs)
        self.assertEqual([c["card"] for c in reaped], [1])
        orphans = [n for n in os.listdir(self.jobs) if ".orphan-" in n]
        self.assertEqual(len(orphans), 1)
        self.assertTrue(orphans[0].endswith("-dead1.json"))
        self.assertFalse(os.path.exists(os.path.join(self.jobs, "card-1-builder.running.json")))
        self.assertIsNotNone(W.run_once(self.jobs, FAKE))
        self.assertEqual(W.read_result(self.jobs, 1, "builder")["classify"][0], "blocked")

    def test_reap_stale_leaves_live_claims(self):
        self.claim_file(os.getpid())
        self.assertEqual(W.reap_stale(self.jobs), [])

    def test_empty_claim_reaped_after_grace(self):
        # Worker died between the O_EXCL create and the JSON dump: a zero-byte claim.
        p = os.path.join(self.jobs, "card-1-builder.running.json")
        open(p, "w").close()
        self.assertEqual(W.stale_claims(self.jobs), [])  # fresh: still being written
        old = time.time() - W.EMPTY_CLAIM_GRACE_S - 5
        os.utime(p, (old, old))
        reaped = W.reap_stale(self.jobs)
        self.assertEqual(len(reaped), 1)
        self.assertFalse(os.path.exists(p))
        self.assertTrue(any(n.endswith("-none.json") for n in os.listdir(self.jobs)))

    def test_write_job_rejects_unsafe_names(self):
        for k, v in (("attempt_id", "../x"), ("stage", "a/b"), ("card", "1 2")):
            with self.assertRaises(ValueError):
                W.write_job(self.jobs, dict(self.job(), **{k: v}))

    def test_claim_without_started_ts_is_not_aged(self):
        self.claim_file(os.getpid(), started_ts=None)
        self.assertEqual(W.stale_claims(self.jobs, now=time.time() + 10 ** 7), [])
        self.assertEqual(len(W.stale_claims(self.jobs, is_alive=lambda p: False)), 1)

    def test_stale_stop_is_ignored(self):
        W.request_stop(self.jobs, 1)
        time.sleep(0.05)
        r = self.run_job("write")
        self.assertEqual(r["outcome"], "ok")
        self.assertTrue(r["stale_stop_ignored"])
        self.assertFalse(os.path.exists(W.stop_path(self.jobs, 1)))

    def test_big_prompt_reaches_stdin_intact(self):
        prompt = ("line of prompt é\n" * 2500)[:40000]
        self.run_job("blocked", prompt=prompt)
        with open(self.argv) as f:
            self.assertEqual(json.load(f)["prompt"], prompt)

    def test_cmd_shim_refused(self):
        W.write_job(self.jobs, self.job())
        W.run_once(self.jobs, [os.path.join(self.tmp, "claude.cmd")])
        r = W.read_result(self.jobs, 1, "builder")
        self.assertEqual(r["outcome"], "crash")
        self.assertIn(".cmd", r["error"])
        self.assertFalse(os.path.exists(os.path.join(self.repo, "wt")))

    def test_missing_bundle_is_crash_no_run(self):
        count = os.path.join(self.tmp, "count.txt")
        os.environ["GM_FAKE_COUNT"] = count
        self.addCleanup(os.environ.pop, "GM_FAKE_COUNT", None)
        r = self.run_job("write", base_bundle=os.path.join(self.jobs, "gone.bundle"))
        self.assertEqual(r["outcome"], "crash")
        self.assertEqual(r["error"].split(":")[0], "base bundle missing")
        self.assertFalse(os.path.exists(count))

    def test_two_threads_one_job_runs_once(self):
        count = os.path.join(self.tmp, "count.txt")
        os.environ["GM_FAKE_COUNT"] = count
        self.addCleanup(os.environ.pop, "GM_FAKE_COUNT", None)
        os.environ["GM_FAKE_MODE"] = "write"
        W.write_job(self.jobs, self.job())
        got = []
        ts = [threading.Thread(target=lambda: got.append(W.run_once(self.jobs, FAKE))) for _ in range(2)]
        for t in ts:
            t.start()
        for t in ts:
            t.join(60)
        self.assertEqual(len([g for g in got if g]), 1)
        with open(count) as f:
            self.assertEqual(len(f.read().splitlines()), 1)
        self.assertEqual(len([n for n in os.listdir(self.jobs) if n.endswith(".result.json")]), 1)

    def test_timeout_kills_grandchild(self):
        pidfile = os.path.join(self.tmp, "gc.pid")
        os.environ["GM_FAKE_PIDFILE"] = pidfile
        self.addCleanup(os.environ.pop, "GM_FAKE_PIDFILE", None)
        r = self.run_job("grandchild", timeout_s=3)
        self.assertEqual(r["outcome"], "timeout")
        self.assertNotIn("kill_error", r)
        with open(pidfile) as f:
            gc = int(f.read())
        for _ in range(40):
            if not W.pid_alive(gc):
                break
            time.sleep(0.1)
        self.assertFalse(W.pid_alive(gc))

    def test_verify_timeout_is_killed_and_recorded(self):
        r = self.run_job("blocked", verify_timeout_s=1,
                         verify_cmd=[sys.executable, "-c", "import time; print('start', flush=True); time.sleep(3600)"])
        self.assertEqual(r["verify_exit"], -1)
        self.assertIn("verify timeout", r["test_tail"])
        self.assertNotEqual(r["classify"][0], "ok")

    def test_rework_with_new_bundle_keeps_branch_commits(self):
        r1 = self.run_job("write")
        src = os.path.join(self.tmp, "src")
        with open(os.path.join(src, "newbase.txt"), "w") as f:
            f.write("moved\n")
        git(src, "add", "-A")
        git(src, "commit", "-q", "-m", "moved base")
        new_sha = git(src, "rev-parse", "HEAD")
        bundle2 = os.path.join(self.jobs, "base-2.bundle")
        git(src, "bundle", "create", "-q", bundle2, "main")
        os.environ["GM_FAKE_MODE"] = "blocked"
        W.write_job(self.jobs, self.job(stage="reviewer", base_bundle=bundle2))
        W.run_once(self.jobs, FAKE)
        r2 = W.read_result(self.jobs, 1, "reviewer")
        self.assertEqual(git(self.repo, "rev-parse", "refs/gm/card-1-base"), new_sha)
        wt = os.path.join(self.repo, "wt", "card-1")
        self.assertEqual(git(wt, "rev-parse", "HEAD"), r1["head_sha"])  # old commits survive
        self.assertEqual(r2["head_sha"], r1["head_sha"])

    # --- round 2: attempt ids, claim staleness, stop in verify, result write, heartbeat close ---

    def write_result_file(self, attempt_id, card=1, stage="builder"):
        with open(os.path.join(self.jobs, "card-%d-%s.result.json" % (card, stage)), "w") as f:
            json.dump({"card": card, "stage": stage, "attempt_id": attempt_id}, f)

    def test_attempt_id_flows_to_claim_hb_and_result(self):
        j = self.job()
        W.write_job(self.jobs, j)
        self.assertEqual(len(j["attempt_id"]), 32)
        os.environ["GM_FAKE_MODE"] = "sleep"
        t = threading.Thread(target=W.run_once, args=(self.jobs, FAKE))
        t.start()
        hb = claim = None
        for _ in range(200):
            hb = W.read_heartbeat(self.jobs, 1, "builder")
            claim = W._read_claim(os.path.join(self.jobs, "card-1-builder.running.json"))
            if hb and hb["events"] >= 1 and claim:
                break
            time.sleep(0.05)
        W.request_stop(self.jobs, 1)
        t.join(30)
        self.assertEqual(hb["attempt_id"], j["attempt_id"])
        self.assertEqual(claim["attempt_id"], j["attempt_id"])
        self.assertEqual(W.read_result(self.jobs, 1, "builder")["attempt_id"], j["attempt_id"])

    def test_claim_deletes_old_result_and_hb(self):
        self.write_result_file("old")
        with open(os.path.join(self.jobs, "card-1-builder.hb.json"), "w") as f:
            f.write("{}")
        r = self.run_job("blocked")
        self.assertNotEqual(r["attempt_id"], "old")
        self.assertEqual(r["outcome"], "ok")
        self.assertFalse(os.path.exists(os.path.join(self.jobs, "card-1-builder.hb.json")))

    def test_old_result_does_not_hide_stale_claim(self):
        self.claim_file(self.dead_pid(), attempt_id="new")
        self.write_result_file("old")
        self.assertEqual(len(W.stale_claims(self.jobs)), 1)
        self.write_result_file("new")
        self.assertEqual(W.stale_claims(self.jobs), [])

    def test_aged_claim_with_live_pid_is_stale(self):
        self.claim_file(os.getpid(), started_ts=time.time() - 5000, timeout_s=10, verify_timeout_s=10)
        self.assertEqual(len(W.stale_claims(self.jobs)), 1)
        self.claim_file(os.getpid(), card=2, started_ts=time.time() - 5000, timeout_s=10, verify_timeout_s=10,
                        host="some-other-host")
        self.assertEqual([c["card"] for c in W.stale_claims(self.jobs, is_alive=lambda p: False)
                          if c["host"] == "some-other-host"], [])  # other host's claims are never judged

    def test_foreign_host_claim_blocks_claiming(self):
        W.write_job(self.jobs, self.job())
        self.claim_file(self.dead_pid(), host="some-other-host")
        self.assertIsNone(W.run_once(self.jobs, FAKE))

    def test_pid_alive_real_checks(self):
        self.assertTrue(W.pid_alive(os.getpid()))
        self.assertFalse(W.pid_alive(self.dead_pid()))
        self.assertFalse(W.pid_alive(None))

    def test_stop_during_verify(self):
        os.environ["GM_FAKE_MODE"] = "blocked"
        W.write_job(self.jobs, self.job(verify_timeout_s=60,
                                        verify_cmd=[sys.executable, "-c", "import time; time.sleep(3600)"]))
        threading.Timer(2.5, W.request_stop, (self.jobs, 1)).start()
        t0 = time.time()
        W.run_once(self.jobs, FAKE)
        self.assertLess(time.time() - t0, 30)
        r = W.read_result(self.jobs, 1, "builder")
        self.assertEqual(r["outcome"], "stopped")
        self.assertEqual(r["verify_exit"], -1)
        self.assertFalse(os.path.exists(W.stop_path(self.jobs, 1)))

    def test_result_write_retries_permission_error(self):
        real, calls = os.replace, []

        def flaky(src, dst):
            if str(dst).endswith(".result.json") and not calls:
                calls.append(1)
                raise PermissionError("held by a reader")
            return real(src, dst)
        os.replace = flaky
        self.addCleanup(setattr, os, "replace", real)
        r = self.run_job("blocked")
        self.assertEqual(calls, [1])
        self.assertEqual(r["outcome"], "ok")
        self.assertFalse(os.path.exists(os.path.join(self.jobs, "card-1-builder.running.json")))

    def test_result_write_failure_leaves_failed_marker(self):
        real = os.replace
        block = {"suffixes": (".result.json",)}

        def broken(src, dst):
            if str(dst).endswith(block["suffixes"]):
                raise PermissionError("always")
            return real(src, dst)
        os.replace = broken
        self.addCleanup(setattr, os, "replace", real)
        os.environ["GM_FAKE_MODE"] = "blocked"
        j = self.job()
        W.write_job(self.jobs, j)
        out = W.run_once(self.jobs, FAKE)
        self.assertTrue(out.endswith(".result.failed.json"))
        self.assertFalse(os.path.exists(os.path.join(self.jobs, "card-1-builder.running.json")))
        self.assertFalse([n for n in os.listdir(self.jobs) if n.endswith(".tmp")])  # tmp cleaned up
        r = W.read_result(self.jobs, 1, "builder")
        self.assertTrue(r["result_write_failed"])
        self.assertEqual(r["attempt_id"], j["attempt_id"])
        # a failed marker is a finished attempt, so a leftover claim for it is not stale
        self.claim_file(self.dead_pid(), attempt_id=j["attempt_id"])
        self.assertEqual(W.stale_claims(self.jobs), [])
        os.remove(os.path.join(self.jobs, "card-1-builder.running.json"))
        # neither file writable: the claim stays, and the age rule flags it
        block["suffixes"] = (".result.json", ".result.failed.json")
        W.write_job(self.jobs, self.job(card=2))
        self.assertIsNone(W.run_once(self.jobs, FAKE))
        self.assertTrue(os.path.exists(os.path.join(self.jobs, "card-2-builder.running.json")))
        self.assertEqual(len(W.stale_claims(self.jobs, now=time.time() + 10 ** 5)), 1)

    def test_heartbeat_not_recreated_after_close(self):
        p = os.path.join(self.tmp, "hb.json")
        hb = W.Heartbeat(p, time.time(), "x")
        hb.tick()
        self.assertTrue(os.path.exists(p))
        hb.close()
        os.remove(p)
        hb.tick()
        hb.event({"type": "assistant"})
        self.assertFalse(os.path.exists(p))

    # --- stream-json and heartbeat ---

    def test_result_parsed_from_stream_and_log_written(self):
        r = self.run_job("write")
        self.assertEqual(r["cli"]["type"], "result")
        self.assertEqual(r["cli"]["usage"]["output_tokens"], 5)
        with open(os.path.join(self.jobs, "card-1-builder.stream.jsonl")) as f:
            types = [json.loads(line)["type"] for line in f]
        self.assertEqual(types, ["system", "assistant", "user", "result"])
        self.assertEqual(sorted(os.listdir(self.jobs)),
                         ["base-1.bundle", "card-1-builder.result.json", "card-1-builder.stream.jsonl"])
        self.assertEqual(W.stale_claims(self.jobs), [])
        with open(W.EMPTY_MCP) as f:
            self.assertEqual(json.load(f), {"mcpServers": {}})

    def test_missing_result_event_is_crash(self):
        r = self.run_job("noresult")
        self.assertEqual(r["outcome"], "crash")
        self.assertEqual(r["error"], "no result event")
        self.assertIsNone(r["cli"])
        self.assertEqual(r["classify"][0], "fail")

    def test_heartbeat_mid_run_grows_and_is_removed(self):
        os.environ["GM_FAKE_MODE"] = "slow"
        W.write_job(self.jobs, self.job())
        t = threading.Thread(target=W.run_once, args=(self.jobs, FAKE))
        t.start()
        seen = []
        for _ in range(200):
            hb = W.read_heartbeat(self.jobs, 1, "builder")
            if hb and (not seen or hb["events"] != seen[-1]["events"]):
                seen.append(hb)
            if len(seen) >= 3 or not t.is_alive():
                break
            time.sleep(0.05)
        t.join(30)
        self.assertGreaterEqual(len(seen), 2)
        self.assertGreater(seen[-1]["events"], seen[0]["events"])
        last = seen[-1]
        self.assertEqual(last["pid"], os.getpid())
        self.assertTrue(any("assistant tool_use Read" == s["last_event"] for s in seen))
        self.assertTrue(last["steps"][-1].startswith("Read {"))
        self.assertLessEqual(len(last["steps"]), 5)
        self.assertEqual(last["tokens"] % 115, 0)  # 10 + 100 + 5 per assistant event
        self.assertGreater(last["tokens"], 0)
        for k in ("started", "updated", "elapsed_s"):
            self.assertIn(k, last)
        self.assertIsNone(W.read_heartbeat(self.jobs, 1, "builder"))
        self.assertTrue(os.path.exists(os.path.join(self.jobs, "card-1-builder.result.json")))

    def test_heartbeat_names_last_tool_while_hung(self):
        os.environ["GM_FAKE_MODE"] = "sleep"
        W.write_job(self.jobs, self.job(timeout_s=60))
        t = threading.Thread(target=W.run_once, args=(self.jobs, FAKE))
        t.start()
        hb = None
        for _ in range(200):
            hb = W.read_heartbeat(self.jobs, 1, "builder")
            if hb and hb["events"] >= 3:
                break
            time.sleep(0.05)
        W.request_stop(self.jobs, 1)
        t.join(30)
        self.assertEqual(hb["events"], 3)  # init, assistant, user
        self.assertEqual(hb["last_event"], "user")
        self.assertEqual(hb["steps"], ['Bash {"command": "sleep 3600"}'])
        self.assertIsNone(W.read_heartbeat(self.jobs, 1, "builder"))
        self.assertEqual(W.read_result(self.jobs, 1, "builder")["outcome"], "stopped")

    def test_heartbeat_ticks_without_events(self):
        old = W.HB_INTERVAL
        W.HB_INTERVAL = 0.2
        self.addCleanup(setattr, W, "HB_INTERVAL", old)
        os.environ["GM_FAKE_MODE"] = "sleep"
        W.write_job(self.jobs, self.job(timeout_s=60))
        t = threading.Thread(target=W.run_once, args=(self.jobs, FAKE))
        t.start()
        stamps = set()
        for _ in range(100):
            hb = W.read_heartbeat(self.jobs, 1, "builder")
            if hb and hb["events"] >= 3:
                stamps.add(hb["elapsed_s"])
            if len(stamps) >= 2:
                break
            time.sleep(0.1)
        W.request_stop(self.jobs, 1)
        t.join(30)
        self.assertGreaterEqual(len(stamps), 2)

    def test_build_cmd_permission_flags(self):
        cmd = W.build_cmd(self.job(), ["claude"], "mcp.json")
        i = cmd.index("--permission-mode")
        self.assertEqual(cmd[i + 1], "acceptEdits")
        a = cmd.index("--allowedTools")
        d = cmd.index("--disallowedTools")
        self.assertEqual(cmd[a + 1:d], [
            "Bash(C:/Users/gearmeter-agent/AppData/Local/Programs/Python/Python312/python.exe tests/*)",
            "Bash(python tests/*)", "Bash(python3 tests/*)", "Bash(git add:*)", "Bash(git commit:*)",
            "Bash(git status:*)", "Bash(git diff:*)", "Bash(git log:*)",
            "Read", "Grep", "Glob", "Edit", "Write"])
        self.assertEqual(cmd[d + 1:], ["Task", "WebFetch", "WebSearch", "mcp__*"])
        joined = " ".join(cmd)
        self.assertNotIn("bypassPermissions", joined)
        self.assertNotIn("dangerously", joined)

    def _newer_bundle(self):
        src = os.path.join(self.tmp, "src")
        with open(os.path.join(src, "new.txt"), "w") as f:
            f.write("new\n")
        git(src, "add", "-A")
        git(src, "commit", "-q", "-m", "newer")
        git(src, "bundle", "create", "-q", self.bundle, "main")
        return git(src, "rev-parse", "HEAD")

    def test_stale_worktree_without_agent_work_is_recreated(self):
        wt, old = W.prepare_worktree(self.job())
        new = self._newer_bundle()
        self.assertNotEqual(old, new)
        wt2, base = W.prepare_worktree(self.job())
        self.assertEqual(base, new)
        self.assertEqual(git(wt2, "rev-parse", "HEAD"), new)
        self.assertTrue(os.path.exists(os.path.join(wt2, "new.txt")))

    def test_stale_worktree_with_agent_commits_is_kept(self):
        wt, old = W.prepare_worktree(self.job())
        with open(os.path.join(wt, "work.txt"), "w") as f:
            f.write("w\n")
        git(wt, "add", "-A")
        git(wt, "commit", "-q", "-m", "agent")
        mine = git(wt, "rev-parse", "HEAD")
        self._newer_bundle()
        wt2, _ = W.prepare_worktree(self.job())
        self.assertEqual(git(wt2, "rev-parse", "HEAD"), mine)


class ParallelTests(Env):
    def test_slots_run_jobs_concurrently(self):
        live, peak, lock = [0], [0], threading.Lock()

        def fake_run_job(job, job_dir, claude, empty_mcp=None, started=None):
            with lock:
                live[0] += 1
                peak[0] = max(peak[0], live[0])
            time.sleep(0.6)
            with lock:
                live[0] -= 1
            return {"card": job["card"], "stage": job["stage"], "outcome": "ok",
                    "attempt_id": job.get("attempt_id", "")}
        orig = W.run_job
        W.run_job = fake_run_job
        self.addCleanup(setattr, W, "run_job", orig)
        for n in (1, 2, 3):
            W.write_job(self.jobs, self.job(card=n, slug="d%d" % n))
        out = W.run_slots(self.jobs, FAKE, slots=2)
        self.assertEqual(len(out), 2)  # one pass: only 2 slots, third job waits
        self.assertEqual(peak[0], 2)
        self.assertEqual(len([n for n in os.listdir(self.jobs) if n.endswith(".job.json")]), 1)

    def test_slots_one_is_serial(self):
        os.environ["GM_FAKE_MODE"] = "write"
        for n in (1, 2):
            W.write_job(self.jobs, self.job(card=n, slug="d%d" % n))
        self.assertEqual(len(W.run_slots(self.jobs, FAKE, slots=1)), 1)

    def test_two_real_cards_build_in_parallel(self):
        os.environ["GM_FAKE_MODE"] = "write"
        for n in (1, 2):
            W.write_job(self.jobs, self.job(card=n, slug="d%d" % n))
        out = W.run_slots(self.jobs, FAKE, slots=2)
        self.assertEqual(len(out), 2)
        for n in (1, 2):
            r = W.read_result(self.jobs, n, "builder")
            self.assertEqual(r["outcome"], "ok", r)
            self.assertEqual(r["verify_exit"], 0)

    def _stub_run_job(self, delay=0.5):
        claimed, lock = [], threading.Lock()

        def fake_run_job(job, job_dir, claude, empty_mcp=None, started=None):
            with lock:
                claimed.append(job["card"])
            time.sleep(delay)
            return {"card": job["card"], "stage": job["stage"], "outcome": "ok",
                    "attempt_id": job.get("attempt_id", "")}
        orig = W.run_job
        W.run_job = fake_run_job
        self.addCleanup(setattr, W, "run_job", orig)
        return claimed

    def test_two_jobs_two_separate_runs_each_claim_one(self):
        # what two per-minute run-card.ps1 invocations (one slot each) do
        claimed = self._stub_run_job()
        for n in (1, 2):
            W.write_job(self.jobs, self.job(card=n, slug="d%d" % n))
        got = []
        ts = [threading.Thread(target=lambda: got.append(W.run_slots(self.jobs, FAKE, slots=1))) for _ in range(2)]
        for t in ts:
            t.start()
        for t in ts:
            t.join(30)
        self.assertEqual(sorted(claimed), [1, 2])
        self.assertEqual([len(g) for g in got], [1, 1])

    def test_one_job_per_run(self):
        claimed = self._stub_run_job(0)
        for n in (1, 2, 3):
            W.write_job(self.jobs, self.job(card=n, slug="d%d" % n))
        self.assertEqual(len(W.run_slots(self.jobs, FAKE)), 1)  # default run, as run-card.ps1 calls it
        self.assertEqual(len(claimed), 1)
        self.assertEqual(len([n for n in os.listdir(self.jobs) if n.endswith(".job.json")]), 2)

    def test_same_job_never_claimed_twice(self):
        claimed = self._stub_run_job(0.3)
        W.write_job(self.jobs, self.job())
        got = []
        ts = [threading.Thread(target=lambda: got.append(W.run_slots(self.jobs, FAKE, slots=1))) for _ in range(4)]
        for t in ts:
            t.start()
        for t in ts:
            t.join(30)
        self.assertEqual(claimed, [1])
        self.assertEqual(sum(len(g) for g in got), 1)

    def test_slot_count_follows_max_parallel(self):
        self.assertEqual(W.slot_count(), W.policy.load_policy()["max_parallel"])
        for n, want in ((3, 3), (1, 1), (0, 1)):
            p = os.path.join(self.tmp, "policy%d.json" % n)
            with open(p, "w") as f:
                json.dump({"max_parallel": n}, f)
            self.assertEqual(W.slot_count(p), want)
        r = subprocess.run([sys.executable, "-I", os.path.join(HERE, "..", "tools", "agent", "worker.py"),
                            "--print-slots"], capture_output=True, text=True)
        self.assertEqual(int(r.stdout.strip()), W.slot_count())

    def test_run_card_ps1_uses_per_slot_mutex_and_one_job(self):
        with open(os.path.join(HERE, "..", "tools", "agent", "run-card.ps1"), encoding="utf-8") as f:
            ps = f.read()
        self.assertIn("Local\\GearMeterCardWorker-$i", ps)
        self.assertNotIn("Local\\GearMeterCardWorker'", ps)  # the old single global mutex
        self.assertIn("--print-slots", ps)
        self.assertIn("AbandonedMutexException", ps)
        self.assertNotIn("--loop", ps)
        self.assertNotIn("--slots", ps)
        self.assertIn("VERIFY", ps)

    def test_install_launcher_ps1_hash_checks(self):
        with open(os.path.join(HERE, "..", "tools", "agent", "install_launcher.ps1"), encoding="utf-8") as f:
            ps = f.read()
        self.assertIn("Get-FileHash -Algorithm SHA256", ps)
        self.assertIn("SHA-256 MATCH", ps)
        for name in ("worker.py", "policy.py", "policy.json", "empty-mcp.json"):
            self.assertIn(name, ps)
            self.assertTrue(os.path.exists(os.path.join(HERE, "..", "tools", "agent", name)))

    def test_loop_stops_on_event(self):
        stop = threading.Event()
        res = []
        t = threading.Thread(target=lambda: res.append(W.run_slots(self.jobs, FAKE, 2, True, 0.05, stop=stop)))
        t.start()
        time.sleep(0.3)
        stop.set()
        t.join(10)
        self.assertFalse(t.is_alive())
        self.assertEqual(res, [[]])


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])  # run_all.py passes the addon path as argv[1]
