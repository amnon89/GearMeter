#!/usr/bin/env python3
"""Launcher poller core (docs/phase-c5/launcher-v2.md s1-s4, s8 B4).

One tick = one board read, then: control flags, stop dragged-out cards, reap stale
claims, collect results and advance the Light pipeline (builder -> reviewer <-> builder
-> proof -> PR), claim Ready cards, and update the progress channel.

The handlers live in one module per group, mixed into Poller:
  poller_comments   gh/comment helpers, shared constants (MARKER, GIT_NOHOOKS, iso)
  poller_lifecycle  control flags, orphans, resume, won't-do, merge-on-done, stop/reap/finish
  poller_stages     collect/record/advance/fail/block/publish/prompt/start
  poller_claim      claiming Ready cards
  poller_progress   stage field + progress comment
  poller_resume     owner comments on a finished card -> peer send or headless resume of its session
  poller_testing    Testing column = validation deploy (deploy.ps1 -Task / -Release / -PostMerge)
This file keeps config, state/ledger, the tick loop, RealDeps and main(), and re-exports the
names tests and callers use (slugify, iso, MARKER, GIT_NOHOOKS, PROGRESS_MAX, AGENT, POLLER_ROOT).

Every side effect goes through `deps`:
  deps.git(argv, cwd)  -> (returncode, stdout)    argv excludes the leading "git"
  deps.gh(argv)        -> (returncode, stdout)    argv excludes the leading "gh"
  deps.clock()         -> epoch seconds
  deps.progress        -> module with control_flags, find_progress_comment, render_progress,
                          summarize_stream, stage_line, is_stalled, session_id_from_stream
Persistent state is JSON at cfg["state_path"]; the ledger is append-only JSONL.
"""
import hashlib
import json
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
POLLER_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import board as boardmod  # noqa: E402
import policy as P  # noqa: E402
import worker as W  # noqa: E402
from poller_comments import MARKER, GIT_NOHOOKS, iso, CommentsMixin  # noqa: E402,F401
from poller_claim import slugify, ClaimMixin, PlanMixin  # noqa: E402,F401
from poller_lifecycle import LifecycleMixin  # noqa: E402
from poller_merge import MergeMixin  # noqa: E402
from poller_progress import PROGRESS_MAX, ProgressMixin  # noqa: E402,F401
from poller_stages import AGENT, StagesMixin  # noqa: E402,F401
from poller_sessions import SessionsMixin  # noqa: E402
from poller_age import AgeMixin  # noqa: E402
from poller_deployed import DeployedMixin  # noqa: E402
from poller_resume import ResumeMixin  # noqa: E402
from poller_testing import TestingMixin  # noqa: E402

DEFAULTS = {
    "owner": "amnon89", "bot": "gearmeterbot", "repo": "amnon89/GearMeter", "project": 2,
    "job_dir": r"C:\agent\jobs", "agent_repo": r"C:\agent\GearMeter",
    "source_repo": r"C:\Users\Amnon\GearMeter",
    "state_path": r"C:\agent\state\poller-state.json",
    "ledger_path": r"C:\agent\state\ledger.jsonl",
    "pause_path": r"C:\agent\state\pause",
    "control_issue": None, "poll_s": 90, "quota_pause_min": 60,
    "agent_python": "C:/Users/gearmeter-agent/AppData/Local/Programs/Python/Python312/python.exe",
    "reviewer_model": "sonnet", "reviewer_effort": "medium",
    "runner_model": "haiku", "runner_effort": "low",
    "max_rounds": 5, "stall_s": 600, "stop_grace_s": 180, "max_budget_usd": 5, "timeout_s": 3000, "max_turns": 80,
    "auth_pause_min": 360, "stage_field": "Stage", "base_branch": "main",
    "wont_do_status": "Won't do",
    "lock_release_statuses": ["Blocked", "Backlog", "Triage"],  # an open PR holds its Scope lock unless its card is in one of these
    "gate_repo": None,  # checkout whose tools/ci/cli.py runs the gate; None = the checkout this poller runs from
    "merge_on_done": False,  # own kill switch: Done drag merges the card's PR (independent of AUTOMATION_ENABLED)
    "merge_queue": False,  # Done merges go through the serial rebase + full-suite queue (poller_merge.py)
    "done_status": "Done", "blocked_status": "Blocked",
    "session_mode": "worker",  # "worker" = claude -p stage jobs; "desktop" = unattended Desktop sessions
    "desktop_user": "amnon",  # desktop mode refuses to start as anyone else
    "deployed_label": "deployed",  # Testing card whose build is installed + verified; off unless all 4 paths are set
    "validation_lock": None, "deploy_history_dir": None, "install_dir": None, "deploy_hash_file": None,
    # comment resume (poller_resume.py): per-comment caps for a headless `claude --resume` run
    "comment_budget_usd": 1, "comment_max_turns": 25, "comment_timeout_s": 1200,
    "resume_claim_timeout_s": 1800,  # an unclaimed resume job file older than this is removed
    # Testing column (poller_testing.py): deploys only where config says the WoW install is
    "testing_status": "Testing", "testing_deploy": False, "wow_addons_dir": None,
    # deploy runs as the agent user: lock/history dirs must be the owner's, so they are required config
    # when testing_deploy is true (passed as -LockPath / -HistoryDir / -SavedVarsHistoryDir)
    "deploy_savedvars_dir": None,  # validation_lock and deploy_history_dir (above) are shared with the deployed label
    "testing_timeout_s": 900,  # suite / deploy subprocess cap in the Testing step
    "postmerge_repo": None,  # clean main checkout for -PostMerge; None = gate_repo or this poller's checkout
}


def load_cfg(path=None):
    cfg = dict(DEFAULTS)
    with open(path or os.path.join(HERE, "poller.json"), encoding="utf-8") as f:
        cfg.update(json.load(f))
    cfg.setdefault("card_sessions_path", os.path.join(POLLER_ROOT, ".claude", "card-sessions.txt"))
    return cfg


class Poller(CommentsMixin, MergeMixin, LifecycleMixin, StagesMixin, ClaimMixin, PlanMixin, ProgressMixin,
             SessionsMixin, AgeMixin, DeployedMixin, ResumeMixin, TestingMixin):
    def __init__(self, board, cfg, deps, pol=None):
        self.board, self.deps = board, deps
        self.cfg = dict(DEFAULTS)
        self.cfg.update(cfg)
        if self.cfg["session_mode"] == "desktop":
            self._check_desktop_user()
        self.pol = pol or P.load_policy()
        self.state = self._load_state()
        self.now = 0.0

    # ---- state / ledger ----
    def _load_state(self):
        try:
            with open(self.cfg["state_path"], encoding="utf-8") as f:
                st = json.load(f)
        except (OSError, ValueError):
            st = {}
        st.setdefault("cards", {})
        st.setdefault("spend", [])
        st.setdefault("quota_until", 0)
        st.setdefault("top_hint", None)
        return st

    def _save_state(self):
        path = self.cfg["state_path"]
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        W._atomic_json(path, self.state, retries=5)

    def ledger(self, event, **kw):
        rec = {"ts": iso(self.now), "event": event}
        rec.update(kw)
        path = self.cfg["ledger_path"]
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        with open(path, "a", encoding="utf-8", newline="\n") as f:
            f.write(json.dumps(rec) + "\n")

    def _spent(self, window):
        return sum(t for ts, t in self.state["spend"] if ts >= self.now - window)

    def guard(self, cs, card, fn, *a):
        """Run one card's step; an exception blocks that card and the tick goes on."""
        try:
            return fn(*a)
        except Exception as e:
            cs["active"] = False
            try:
                self.ledger("error", card=cs["number"], error=repr(e)[:300])
                if card:
                    self.board.set_status(card["item_id"], "Blocked")
                self.say(cs["number"], "blocked: internal error: %r" % (e,), mention=True)
            except Exception:
                pass

    def active(self, desktop=False):
        """Active cards. Desktop-session cards run their own pipeline, so the worker-stage loops skip them
        unless desktop=True (claim caps, orphan check, progress, event delivery)."""
        return {int(n): cs for n, cs in self.state["cards"].items()
                if cs.get("active") and (desktop or not cs.get("desktop"))}

    def _stream(self, n, stage):
        return os.path.join(self.cfg["job_dir"], "card-%s-%s.stream.jsonl" % (n, stage))

    # ---- self-restart on code change ----
    def code_hash(self, code_dir=None):
        """SHA-256 over tools/agent/*.py, sorted by name (names and contents)."""
        d = code_dir or HERE
        h = hashlib.sha256()
        for name in sorted(n for n in os.listdir(d) if n.endswith(".py")):
            h.update(name.encode("utf-8") + b"\0")
            with open(os.path.join(d, name), "rb") as f:
                h.update(f.read() + b"\0")
        return h.hexdigest()

    def restart_due(self, code_dir=None):
        """True when our own code changed on disk and no card is mid-run (never exit mid-card).
        Logs the event to the ledger when it returns True."""
        start = getattr(self, "code_hash_start", None)
        if start is None:
            return False
        now = self.code_hash(code_dir)
        if now == start or self.active(desktop=True):
            return False
        self.ledger("code_changed_restart", old=start[:12], new=now[:12])
        return True

    # ---- launcher file sync (tools/agent/install_launcher.ps1 copies these into C:\agent\bin\launcher) ----
    LAUNCHER_FILES = ("worker.py", "policy.py", "policy.json", "empty-mcp.json")  # keep in step with the script

    def launcher_hash(self, src_dir=None):
        d = src_dir or HERE
        h = hashlib.sha256()
        for name in self.LAUNCHER_FILES:
            h.update(name.encode("utf-8") + b"\0")
            with open(os.path.join(d, name), "rb") as f:
                h.update(f.read() + b"\0")
        return h.hexdigest()

    def sync_launcher(self, src_dir=None):
        """Run install_launcher.ps1 when the launcher files changed since the last good install.
        Never raises (card processing goes on). A failed or MISMATCH install is ledgered and posted to the
        control issue once per distinct content; the poller does not restart for it."""
        try:
            d = src_dir or HERE
            now = self.launcher_hash(d)
            if now == self.state.get("launcher_hash") or now == self.state.get("launcher_failed_hash"):
                return
            rc, out = self.deps.install_launcher(os.path.join(d, "install_launcher.ps1"))
            ok = rc == 0 and "MISMATCH" not in out
            if ok:
                self.state["launcher_hash"] = now
                self.state.pop("launcher_failed_hash", None)
                self.ledger("launcher_sync", hash=now[:12], result="ok", output=out[-400:])
                self._save_state()
                return
            self.state["launcher_failed_hash"] = now
            self._save_state()
            self.ledger("launcher_sync_failed", hash=now[:12], rc=rc, output=out[-400:])
            if self.cfg.get("control_issue"):
                self.say(self.cfg["control_issue"], "launcher sync failed (rc=%s), not restarting:\n```\n%s\n```"
                         % (rc, out[-800:]), mention=True)
        except Exception as e:
            try:
                self.ledger("launcher_sync_failed", error=repr(e)[:300])
            except Exception:
                pass

    # ---- tick ----
    def tick(self):
        self.now = self.deps.clock()
        if not self.identity_ok():
            return
        before = set(self.active())  # cards that deactivate this tick get one final progress write
        try:
            cards = self.board.read()
            by_num = {c["number"]: c for c in cards}
            flags = self._control()
            self._orphans(cards)
            self._handle_dragged(by_num, flags)
            self._reap(by_num)
            self._note_verified()  # before _collect: advancing the stage replaces the attempt id it matches
            self._collect(by_num, flags)
            self._resume(by_num)
            self._plan_gate(by_num, flags)  # held plan-approval cards resume once the owner approves
            self._wont_do(cards)
            if self.cfg["merge_on_done"] and not flags.get("stop_all"):
                if self.cfg["merge_queue"]:
                    self._merge_queue(cards)
                else:
                    self._merge_done(cards)
            self._testing(cards, self._paused(flags))  # after the merge paths: Done -> -PostMerge needs the merge to have landed
            if not self._paused(flags):
                self.annotate_bot_cards(cards)
                self._claim(cards)
                self._plan_stage(cards)  # Planning cards: planner run, plan_apply, /approve gate (card #14)
            self._column_ages(cards)
            self._sync_deployed(cards)
            self._progress(by_num, before)
            if self._desktop():
                self._desktop_events()
            self._sync_sessions(by_num)
            self.forward_comments(cards)
            self.resume_comments(cards)
            self._write_card_sessions(cards)
        finally:
            self.state["spend"] = [s for s in self.state["spend"] if s[0] >= self.now - 7 * 86400]
            self._save_state()


class RealDeps:
    def __init__(self, progress):
        self.progress = progress

    @staticmethod
    def _run(argv, cwd=None):
        r = subprocess.run(argv, cwd=cwd, capture_output=True, encoding="utf-8", errors="replace", timeout=600)
        return r.returncode, (r.stdout or "") + ("" if r.returncode == 0 else (r.stderr or ""))

    def git(self, argv, cwd):
        return self._run(["git"] + list(argv), cwd)

    def gh(self, argv):
        return self._run(["gh"] + list(argv))

    def gate(self, pr, cwd):
        """Trusted merge gate: cli.py from the poller's own checkout, never the PR's copy."""
        return self._run([sys.executable, os.path.join(cwd, "tools", "ci", "cli.py"), "merge-gate", str(pr), "--done"], cwd)

    @staticmethod
    def lock_check_cmd(lock_path=None):
        """Read-only lock probe: exit 2 = held. A Stale lock (unreadable file older than the deploy's
        stale window, which the next deploy replaces) is not held, so it can't stall the queue."""
        lib = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "ValidationLock.ps1")
        arg = (" -LockPath '%s'" % lock_path.replace("'", "''")) if lock_path else ""
        return ["powershell", "-NoProfile", "-NonInteractive", "-Command",
                ". '%s'; $l = Get-ValidationLock%s; if ($l -and -not $l.Stale) { exit 2 } else { exit 0 }"
                % (lib.replace("'", "''"), arg)]

    def suite(self, cwd):
        """Full suite in the card's worktree; exit code 2 means the validation lock is held."""
        rc, out = self._run(self.lock_check_cmd(), cwd)
        if rc == 2:  # read-only check: held by a deploy; never take or delete the lock here
            return 2, "validation lock held"
        return self._run([sys.executable, os.path.join("tests", "run_all.py")], cwd)

    def _run_capped(self, argv, cwd, timeout):
        proc = subprocess.Popen(argv, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                encoding="utf-8", errors="replace")
        try:
            out, err = proc.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            self._kill_tree(proc)
            try:
                proc.communicate(timeout=10)
            except Exception:
                pass
            return 124, "timed out after %ss" % timeout
        return proc.returncode, (out or "") + ("" if proc.returncode == 0 else (err or ""))

    @staticmethod
    def _kill_tree(proc):
        """Whole process tree, not just the parent (powershell/python children keep running otherwise)."""
        if os.name == "nt":
            subprocess.run(["taskkill", "/T", "/F", "/PID", str(proc.pid)], capture_output=True)
        proc.kill()

    def run_suite(self, cwd, timeout=900):
        """Full suite, no lock probe: the Testing deploy runs it right before taking/refreshing the lock."""
        return self._run_capped([sys.executable, os.path.join("tests", "run_all.py")], cwd, timeout)

    def deploy(self, root, args, timeout=900):
        """<root>/tools/deploy.ps1 with args (-Task n / -Release -Task n / -PostMerge -Task n)."""
        return self._run_capped(["powershell", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                                 "-File", os.path.join(root, "tools", "deploy.ps1")] + list(args), root, timeout)

    def install_launcher(self, script):
        return self._run(["powershell", "-NoProfile", "-NonInteractive", "-File", script])

    @staticmethod
    def read_text(path):
        try:
            with open(path, encoding="utf-8-sig") as f:
                return f.read()
        except OSError:
            return None

    @staticmethod
    def file_sha256(path):
        try:
            with open(path, "rb") as f:
                return hashlib.sha256(f.read()).hexdigest()
        except OSError:
            return None

    def clock(self):
        return time.time()


def main(argv=None):
    import argparse
    ap = argparse.ArgumentParser(description="GearMeter launcher poller")
    ap.add_argument("--once", action="store_true", help="run one tick and exit")
    ap.add_argument("--config", default=None)
    a = ap.parse_args(argv)
    cfg = load_cfg(a.config)
    import progress  # noqa: E402  (written by a parallel card)
    bcfg = boardmod.load_config()
    bcfg.update(owner=cfg["owner"], repo=cfg["repo"], project_number=cfg["project"])
    board = boardmod.Board(boardmod.gh_transport(), bcfg, rest=boardmod.gh_rest(), api=boardmod.gh_api())
    poller = Poller(board, cfg, RealDeps(progress))
    poller.now = time.time()
    poller.code_hash_start = poller.code_hash()
    if not poller.identity_ok(startup=True):
        print("poller refuses to start: gh identity is neither owner nor bot", file=sys.stderr)
        return 1
    while True:
        try:
            poller.tick()
        except Exception as e:  # keep the loop alive
            print("poller error: %r" % e, file=sys.stderr)
        poller.sync_launcher()  # never raises
        if a.once:
            return 0
        try:
            if poller.restart_due():
                print("poller code changed; exiting so run-poller.ps1 restarts it", file=sys.stderr)
                return 0  # the wrapper restarts after any exit
        except Exception as e:
            print("poller restart check error: %r" % e, file=sys.stderr)
        time.sleep(cfg["poll_s"])


if __name__ == "__main__":
    sys.exit(main())
