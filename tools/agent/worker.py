#!/usr/bin/env python3
"""Launcher worker: takes card jobs from a job dir, runs one `claude -p` stage in
a per-card worktree, commits locally, runs the verify command and writes a result.
Never pushes, no network, no credentials. The poller side uses write_job().

Files in the job dir, per card <n> and stage <stage>:
  card-<n>-<stage>.job.json      written by the poller (atomic)
  card-<n>-<stage>.running.json  the worker's claim: {pid, started, started_ts, host, card, stage}
  card-<n>-<stage>.result.json   written by the worker (atomic)
  card-<n>-<stage>.orphan-<time_ns>-<attempt_id>.json  a dead worker's claim, moved aside
  card-<n>.stop                  poller asks the worker to kill that card's run; only a stop
                                 newer than the claim counts
"""
import glob
import json
import os
import re
import socket
import subprocess
import sys
import tempfile
import threading
import time
import uuid

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import policy  # noqa: E402

DEFAULT_JOBS = r"C:\agent\jobs"
EMPTY_MCP = os.path.join(HERE, "empty-mcp.json")
REQUIRED = ["card", "slug", "stage", "agent", "model", "effort", "prompt", "base_bundle", "base_ref",
            "max_budget_usd", "timeout_s", "max_turns", "verify_cmd", "repo"]
_SETUP_LOCK = threading.Lock()
_SAFE_NAME = re.compile(r"[A-Za-z0-9_-]+")
ALLOWED = [
    "Bash(C:/Users/gearmeter-agent/AppData/Local/Programs/Python/Python312/python.exe tests/*)",
    "Bash(python tests/*)", "Bash(python3 tests/*)", "Bash(git add:*)", "Bash(git commit:*)",
    "Bash(git status:*)", "Bash(git diff:*)", "Bash(git log:*)",
    "Read", "Grep", "Glob", "Edit", "Write"]
DISALLOWED = ["Task", "WebFetch", "WebSearch", "mcp__*"]
GIT_ID = ["-c", "user.name=GearMeter agent", "-c", "user.email=agent@gearmeter.invalid",
          "-c", "commit.gpgsign=false", "-c", "core.hooksPath=" + os.devnull]


def _base(job_dir, card, stage):
    return os.path.join(job_dir, "card-%s-%s" % (card, stage))


def _atomic_json(path, obj, retries=0):
    """tmp + os.replace; retries PermissionError (a reader holding the target on Windows)."""
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(obj, f)
    for i in range(retries + 1):
        try:
            os.replace(tmp, path)
            return
        except PermissionError:
            if i == retries:
                try:
                    os.remove(tmp)
                except OSError:
                    pass
                raise
            time.sleep(0.2)


def write_job(job_dir, job):
    """Poller helper: validate and atomically publish a job. Returns the job path.
    Sets job["attempt_id"] (uuid4 hex) unless the caller supplied one; the worker copies it
    into the claim, heartbeat and result so stale files can't be mistaken for this attempt's."""
    missing = [k for k in REQUIRED if k not in job]
    if missing:
        raise ValueError("job missing fields: " + ", ".join(missing))
    if not job.get("attempt_id"):
        job["attempt_id"] = uuid.uuid4().hex
    # These end up in file names: no separators, no "..".
    for k in ("card", "stage", "attempt_id"):
        if not _SAFE_NAME.fullmatch(str(job[k])):
            raise ValueError("job %s %r must match [A-Za-z0-9_-]+" % (k, job[k]))
    os.makedirs(job_dir, exist_ok=True)
    path = _base(job_dir, job["card"], job["stage"]) + ".job.json"
    _atomic_json(path, job)
    return path


def stop_path(job_dir, card):
    return os.path.join(job_dir, "card-%s.stop" % card)


def request_stop(job_dir, card):
    """Poller helper: ask the worker to kill card's running process."""
    with open(stop_path(job_dir, card), "w") as f:
        f.write("stop")


def read_result(job_dir, card, stage):
    """The stage's result dict, or None. A `.result.failed.json` marker (the worker could not
    write the real result) reads as a crash result with result_write_failed set."""
    base = _base(job_dir, card, stage)
    p = base + ".result.json"
    if os.path.exists(p):
        with open(p, encoding="utf-8") as f:
            return json.load(f)
    if os.path.exists(base + ".result.failed.json"):
        with open(base + ".result.failed.json", encoding="utf-8") as f:
            m = json.load(f)
        r = _crash({"card": card, "stage": stage}, m.get("error", "result write failed"))
        r.update(attempt_id=m.get("attempt_id", ""), result_write_failed=True)
        return r
    return None


def pid_alive(pid):
    if not isinstance(pid, int) or pid <= 0:
        return False
    if sys.platform == "win32":
        import ctypes
        from ctypes import wintypes
        k = ctypes.WinDLL("kernel32", use_last_error=True)
        k.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
        k.OpenProcess.restype = ctypes.c_void_p
        k.GetExitCodeProcess.argtypes = [ctypes.c_void_p, ctypes.POINTER(wintypes.DWORD)]
        k.GetExitCodeProcess.restype = wintypes.BOOL
        k.CloseHandle.argtypes = [ctypes.c_void_p]
        k.CloseHandle.restype = wintypes.BOOL
        h = k.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
        if not h:
            return ctypes.get_last_error() == 5  # access denied: exists
        code = wintypes.DWORD()
        ok = k.GetExitCodeProcess(h, ctypes.byref(code))
        k.CloseHandle(h)
        return bool(ok) and code.value == 259  # STILL_ACTIVE
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


def _read_claim(path):
    try:
        with open(path, encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else None
    except (OSError, ValueError):
        return None


def _claim_dead(c, is_alive=pid_alive, now=None):
    """True if the claim's worker is gone: pid dead, or the claim is older than the job could
    legitimately run (covers pid reuse). A claim from another host is never judged."""
    if not isinstance(c.get("pid"), int) or c.get("host") != socket.gethostname():
        return False
    if not is_alive(c["pid"]):
        return True
    ts = c.get("started_ts")
    if not ts:
        return False  # no start time: only a dead pid counts
    limit = (c.get("timeout_s") or 0) + (c.get("verify_timeout_s") or 900) + 300
    return (time.time() if now is None else now) - ts > limit


EMPTY_CLAIM_GRACE_S = 60


def stale_claims(job_dir, is_alive=pid_alive, now=None):
    """Poller helper: claims whose worker is dead (or too old) and that have no result (or
    .result.failed.json marker) for the same attempt_id."""
    out = []
    for p in sorted(glob.glob(os.path.join(job_dir, "card-*.running.json"))):
        c = _read_claim(p)
        if not c:
            # Empty/unreadable: the worker died between the O_EXCL create and the dump.
            # Past a grace period nobody will ever finish writing it, so it's dead.
            try:
                age = (time.time() if now is None else now) - os.path.getmtime(p)
            except OSError:
                continue
            if age > EMPTY_CLAIM_GRACE_S:
                out.append({"path": p, "attempt_id": None, "unreadable": True})
            continue
        base = p[:-len(".running.json")]
        for rp in (base + ".result.json", base + ".result.failed.json"):
            if os.path.exists(rp):
                r = _read_claim(rp)
                if r is None or not c.get("attempt_id") or r.get("attempt_id") == c["attempt_id"]:
                    break  # finished (or being finished)
        else:
            if _claim_dead(c, is_alive, now):
                c["path"] = p
                out.append(c)
    return out


def reap_stale(job_dir, is_alive=pid_alive, now=None):
    """Poller helper (single process, so no race): move each stale claim aside to
    card-<n>-<stage>.orphan-<time_ns>-<attempt_id>.json and return the claims. Workers never
    take over a claim; after this the card-stage's job (if rewritten) can be claimed again."""
    out = []
    for c in stale_claims(job_dir, is_alive, now):
        base = c["path"][:-len(".running.json")]
        aid = re.sub(r"[^A-Za-z0-9_-]", "_", str(c.get("attempt_id") or "none"))
        dest = "%s.orphan-%d-%s.json" % (base, time.time_ns(), aid)
        try:
            os.rename(c["path"], dest)
        except OSError:
            continue
        c["orphan"] = dest
        out.append(c)
    return out


def _git(cwd, *args, check=True):
    r = subprocess.run(["git"] + GIT_ID + list(args), cwd=cwd, capture_output=True, text=True,
                       encoding="utf-8", errors="replace")
    if check and r.returncode != 0:
        raise RuntimeError("git %s failed (%d): %s" % (" ".join(args), r.returncode, (r.stderr or r.stdout).strip()))
    return r


def _tail(text, n=40):
    return "\n".join((text or "").splitlines()[-n:])


def prepare_worktree(job):
    """Fetch the poller's bundle, create or reuse wt/card-<n> on agent/<n>-<slug>."""
    repo, n = job["repo"], job["card"]
    base_ref = "refs/gm/card-%s-base" % n
    branch = "agent/%s-%s" % (n, job["slug"])
    wt = os.path.join(repo, "wt", "card-%s" % n)
    if not os.path.exists(job["base_bundle"]):
        raise RuntimeError("base bundle missing: %s" % job["base_bundle"])
    old = _git(repo, "rev-parse", "--verify", "--quiet", base_ref, check=False)
    old_base = old.stdout.strip() if old.returncode == 0 else None
    _git(repo, "fetch", "--quiet", job["base_bundle"], "+%s:%s" % (job["base_ref"], base_ref))
    base_sha = _git(repo, "rev-parse", "--verify", base_ref).stdout.strip()
    _git(repo, "worktree", "prune")
    if os.path.isdir(wt) and old_base and old_base != base_sha:
        # Stale worktree from a previous attempt on an older base. No agent commits (HEAD is
        # reachable from the old base) and not on the new base -> discard and recreate.
        head = _git(wt, "rev-parse", "HEAD", check=False).stdout.strip()
        on_new = _git(repo, "merge-base", "--is-ancestor", base_sha, head, check=False).returncode == 0
        no_work = _git(repo, "merge-base", "--is-ancestor", head, old_base, check=False).returncode == 0
        if head and not on_new and no_work:
            _git(repo, "worktree", "remove", "--force", wt)
            _git(repo, "branch", "-D", branch, check=False)
    if not os.path.isdir(wt):
        os.makedirs(os.path.dirname(wt), exist_ok=True)
        if _git(repo, "rev-parse", "--verify", "--quiet", "refs/heads/" + branch, check=False).returncode == 0:
            _git(repo, "worktree", "add", wt, branch)  # rework: keep the branch's commits
        else:
            _git(repo, "worktree", "add", "-b", branch, wt, base_ref)
    return wt, base_sha


# A resumed card session answering a comment (job "read_only"): it may read and run the suite, never edit
# or commit. `/fix` comments run with the normal ALLOWED set; the worker still never pushes.
READ_ONLY_ALLOWED = [a for a in ALLOWED if a not in ("Edit", "Write", "Bash(git add:*)", "Bash(git commit:*)")]
READ_ONLY_DISALLOWED = DISALLOWED + ["Edit", "Write", "NotebookEdit", "Bash(git add:*)", "Bash(git commit:*)",
                                     "Bash(git push:*)"]


def build_cmd(job, claude, empty_mcp):
    """The prompt goes on stdin (`-p` with no prompt argument), not argv.
    job["resume_session"] resumes that session (`--resume <id>`); job["read_only"] narrows its tools."""
    ro = bool(job.get("read_only"))
    resume = ["--resume", job["resume_session"]] if job.get("resume_session") else []
    return list(claude) + ["-p"] + resume + [
        "--agent", job["agent"], "--model", job["model"], "--effort", job["effort"],
        "--output-format", "stream-json", "--verbose", "--max-budget-usd", str(job["max_budget_usd"]),
        "--max-turns", str(job["max_turns"]), "--strict-mcp-config", "--mcp-config", empty_mcp,
        "--permission-mode", "default" if ro else "acceptEdits",
        "--allowedTools"] + (READ_ONLY_ALLOWED if ro else ALLOWED) +         ["--disallowedTools"] + (READ_ONLY_DISALLOWED if ro else DISALLOWED)


def transcript_exists(session_id, projects_dir=None):
    """True when a saved transcript for session_id exists under ~/.claude/projects/*/ (this user's)."""
    root = projects_dir or os.path.join(os.environ.get("CLAUDE_CONFIG_DIR") or
                                        os.path.join(os.path.expanduser("~"), ".claude"), "projects")
    return bool(glob.glob(os.path.join(glob.escape(root), "*", glob.escape(session_id) + ".jsonl")))


def resume_worktree(job, projects_dir=None):
    """Resume jobs reuse the card's existing worktree and never recreate it. Raises Gone when the
    worktree or the session transcript no longer exists."""
    wt = job.get("worktree") or os.path.join(job["repo"], "wt", "card-%s" % job["card"])
    if not os.path.isdir(wt):
        raise Gone("the card worktree %s is gone" % wt)
    if not transcript_exists(job["resume_session"], projects_dir):
        raise Gone("the transcript of session %s is gone" % job["resume_session"])
    r = _git(job["repo"], "rev-parse", "--verify", "--quiet", "refs/gm/card-%s-base" % job["card"], check=False)
    base = r.stdout.strip() if r.returncode == 0 else _git(wt, "rev-parse", "HEAD").stdout.strip()
    return wt, base


class Gone(RuntimeError):
    pass


def _kill(proc):
    """Kill proc and its children. Returns an error string or None."""
    note = None
    if sys.platform == "win32":
        r = subprocess.run(["taskkill", "/F", "/T", "/PID", str(proc.pid)], capture_output=True, text=True)
        if r.returncode != 0:
            note = "taskkill exit %d: %s" % (r.returncode, (r.stderr or r.stdout).strip())
            proc.kill()
    else:
        import signal
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except OSError as e:
            note = "killpg failed: %s" % e
            proc.kill()
    try:
        proc.wait(timeout=10)
    except subprocess.TimeoutExpired:
        pass
    if proc.poll() is None:  # only a kill that left the process running is an error
        return (note + "; " if note else "") + "process still alive after kill"
    return None


HB_INTERVAL = 15.0  # seconds between heartbeat writes when no events arrive


def hb_path(job_dir, card, stage):
    return _base(job_dir, card, stage) + ".hb.json"


def read_heartbeat(job_dir, card, stage):
    """Poller helper: the running stage's heartbeat dict, or None."""
    try:
        with open(hb_path(job_dir, card, stage), encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def _iso(ts):
    return time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(ts)) + "Z"


class Heartbeat:
    """Tracks stream-json events and keeps the .hb.json file current (thread-safe)."""

    def __init__(self, path, started, attempt_id=""):
        import threading
        self.path, self.started, self.lock = path, started, threading.Lock()
        self.attempt_id, self.closed = attempt_id, False
        self.events, self.tokens, self.last_event, self.steps = 0, 0, "", []

    def close(self):
        """No further writes; call before the file is removed so a late event can't recreate it."""
        with self.lock:
            self.closed = True

    def event(self, ev):
        with self.lock:
            self.events += 1
            t = str(ev.get("type"))
            self.last_event = t
            if t == "assistant" and isinstance(ev.get("message"), dict):
                msg = ev["message"]
                u = msg.get("usage") or {}
                self.tokens += sum(int(u.get(k) or 0) for k in
                                   ("input_tokens", "cache_creation_input_tokens", "output_tokens"))
                for c in msg.get("content") or []:
                    if isinstance(c, dict) and c.get("type") == "tool_use":
                        name = str(c.get("name"))
                        self.last_event = ("%s tool_use %s" % (t, name))[:120]
                        self.steps = (self.steps + ["%s %s" % (name, json.dumps(c.get("input"), default=str)[:80])])[-5:]
            self._write()

    def tick(self):
        with self.lock:
            self._write()

    def _write(self):
        if self.closed:
            return
        now = time.time()
        try:
            _atomic_json(self.path, {"attempt_id": self.attempt_id, "pid": os.getpid(),"started": _iso(self.started), "updated": _iso(now),
                                     "elapsed_s": round(now - self.started, 1), "events": self.events,
                                     "tokens": self.tokens, "last_event": self.last_event, "steps": self.steps})
        except OSError:
            pass  # a heartbeat must never fail the run


def _run(cmd, cwd, timeout_s, stdin=None, env=None, stopfile=None, started=0.0, on_line=None, tick=None):
    """Run cmd with a tree kill on timeout or fresh stop file. stdout is read line by line in a
    reader thread (on_line gets each decoded line); tick() is called every HB_INTERVAL.
    Returns (outcome, stdout, stderr, kill_error, returncode); outcome in ok/timeout/stopped/crash."""
    import threading
    extra = {} if sys.platform == "win32" else {"start_new_session": True}
    lines = []
    with tempfile.TemporaryFile() as err:
        try:
            proc = subprocess.Popen(cmd, cwd=cwd, env=env, stdin=stdin if stdin is not None else subprocess.DEVNULL,
                                    stdout=subprocess.PIPE, stderr=err, **extra)
        except OSError as e:
            return "crash", "", "spawn failed: %s" % e, None, None

        def reader():
            for raw in proc.stdout:
                line = raw.decode("utf-8", "replace")
                lines.append(line)
                if on_line:
                    try:
                        on_line(line)
                    except Exception:
                        pass
        th = threading.Thread(target=reader, daemon=True)
        th.start()
        deadline = time.time() + timeout_s
        last_tick = time.time()
        outcome, kill_err = "ok", None
        while proc.poll() is None:
            if stopfile and os.path.exists(stopfile) and _mtime(stopfile) > started:
                outcome = "stopped"
            elif time.time() >= deadline:
                outcome = "timeout"
            if outcome != "ok":
                kill_err = _kill(proc)
                break
            if tick and time.time() - last_tick >= HB_INTERVAL:
                tick()
                last_tick = time.time()
            time.sleep(0.05)
        th.join(10)
        if not th.is_alive():  # never close the pipe under a reader still blocked on it
            proc.stdout.close()
        if outcome == "stopped":
            try:
                os.remove(stopfile)
            except OSError:
                pass
        err.seek(0)
        return outcome, "".join(lines), err.read().decode("utf-8", "replace"), kill_err, proc.returncode


def _mtime(path):
    try:
        return os.path.getmtime(path)
    except OSError:
        return 0.0


def _crash(job, error):
    return {"card": job.get("card"), "stage": job.get("stage"), "outcome": "crash", "cli": None,
            "stderr_tail": "", "result_line": "", "result_tail": "", "verify_exit": None, "test_tail": "", "head_sha": None,
            "changed_files": [], "classify": list(policy.classify(None, "", False)), "escalations": [],
            "error": error}


def run_job(job, job_dir, claude, empty_mcp=EMPTY_MCP, started=None):
    """Run one stage; returns the result dict (also written by run_once)."""
    started = time.time() if started is None else started
    hb = Heartbeat(hb_path(job_dir, job["card"], job["stage"]), started, job.get("attempt_id", ""))
    try:
        res = _run_job(job, job_dir, claude, empty_mcp, started, hb)
    finally:
        hb.close()  # before run_once removes the file, so a late event can't recreate it
    res["attempt_id"] = job.get("attempt_id", "")
    return res


def _run_job(job, job_dir, claude, empty_mcp, started, hb):
    res = _crash(job, "")
    del res["error"]
    if os.path.splitext(str(claude[0]))[1].lower() in (".cmd", ".bat"):
        return _crash(job, "claude must be the real executable, not a .cmd/.bat shim: %s" % claude[0])
    try:
        if job.get("resume_session"):
            wt, base_sha = resume_worktree(job, job.get("projects_dir"))
        else:
            with _SETUP_LOCK:  # parallel slots share one repo: serialize fetch/worktree add
                wt, base_sha = prepare_worktree(job)
    except Gone as e:  # the poller posts this on the card instead of retrying
        return _crash(job, "gone: %s" % e)
    except Exception as e:  # setup failure: nothing ran
        return _crash(job, str(e))
    start_sha = _git(wt, "rev-parse", "HEAD", check=False).stdout.strip() if job.get("resume_session") else None
    stopfile = stop_path(job_dir, job["card"])
    stale = os.path.exists(stopfile) and _mtime(stopfile) <= started
    if stale:  # older than the claim: meant for an earlier run
        os.remove(stopfile)
        res["stale_stop_ignored"] = True
    with tempfile.TemporaryFile() as prompt:
        prompt.write(job["prompt"].encode("utf-8"))
        prompt.seek(0)
        env = dict(os.environ, GM_CARD_RUN="1")
        hb.tick()
        with open(_base(job_dir, job["card"], job["stage"]) + ".stream.jsonl", "w", encoding="utf-8", newline="\n") as log:
            events = []

            def on_line(line):
                log.write(line.rstrip("\r\n") + "\n")
                log.flush()
                try:
                    ev = json.loads(line)
                except ValueError:
                    return
                if isinstance(ev, dict):
                    events.append(ev)
                    hb.event(ev)
            outcome, out, err, kill_err, _ = _run(build_cmd(job, claude, empty_mcp), wt, job["timeout_s"],
                                                  stdin=prompt, env=env, stopfile=stopfile, started=started,
                                                  on_line=on_line, tick=hb.tick)
    if kill_err:
        res["kill_error"] = kill_err
    cli = None
    for ev in reversed(events):
        if ev.get("type") == "result":
            cli = ev
            break
    if cli is None:
        res["stderr_tail"] = _tail(err)
        if outcome == "ok":
            outcome = "crash"
            res["error"] = "no result event"
    res["outcome"], res["cli"] = outcome, cli
    if cli:
        res["result_line"], res["result_tail"] = result_parts(cli.get("result"))
    try:
        if not job.get("read_only"):
            _git(wt, "add", "-A")
        if not job.get("read_only") and _git(wt, "status", "--porcelain").stdout.strip():
            _git(wt, "commit", "-q", "-m", "card %s %s" % (job["card"], job["stage"]))
        res["head_sha"] = _git(wt, "rev-parse", "HEAD").stdout.strip()
        if start_sha:  # resume jobs: lets the poller tell "made a commit" from "changed nothing"
            res["start_sha"] = start_sha
        res["changed_files"] = _git(wt, "diff", "--name-only", base_sha, "HEAD").stdout.split()
    except Exception as e:
        res["error"] = str(e)
    if outcome == "ok" and "error" not in res:
        vt = job.get("verify_timeout_s", 900)
        vo, vout, verr, vkill, vrc = _run(job["verify_cmd"], wt, vt, stopfile=stopfile, started=started,
                                          tick=hb.tick)
        if vo == "stopped":
            res["outcome"] = "stopped"
        if vkill:
            res["kill_error"] = (res.get("kill_error", "") + " " + vkill).strip()
        res["test_tail"] = _tail(vout + verr)
        if vo == "ok":
            res["verify_exit"] = vrc
        else:
            res["verify_exit"] = -1
            res["test_tail"] = _tail("verify %s after %ss\n%s" % (vo, vt, res["test_tail"]))
    # A review's verdict (APPROVE / CHANGES) is not a pass/fail signal; only infrastructure errors count,
    # same rule the poller applies in _advance.
    if job.get("stage") == "reviewer":
        res["classify"] = list(policy.classify(cli, "RESULT: DONE", True))
    else:
        res["classify"] = list(policy.classify(cli, res["result_line"], res["verify_exit"] == 0,
                                               res["verify_exit"], res["test_tail"]))
    return res



def result_parts(text):
    """(last RESULT line, text from that line to the end capped at 2000 chars); ("", "") if none."""
    lines = str(text or "").splitlines()
    for i in range(len(lines) - 1, -1, -1):
        if lines[i].strip().startswith("RESULT"):
            return lines[i].strip(), "\n".join(lines[i:]).strip()[:2000]
    return "", ""


def _take_job(job_path):
    """Delete the job file once claimed. False if it was already gone."""
    for _ in range(40):
        try:
            os.remove(job_path)
            return True
        except FileNotFoundError:
            return False
        except PermissionError:  # another worker is momentarily reading it (Windows)
            time.sleep(0.05)
    return False


def run_once(job_dir=DEFAULT_JOBS, claude=("claude",), empty_mcp=EMPTY_MCP):
    """Claim and run the oldest claimable job. Returns its result path, or None."""
    for job_path in sorted(glob.glob(os.path.join(job_dir, "card-*.job.json"))):
        base = job_path[:-len(".job.json")]
        running, result = base + ".running.json", base + ".result.json"
        if os.path.exists(running):
            continue  # claimed; only the poller's reap_stale() clears dead claims
        try:
            with open(job_path, encoding="utf-8") as f:
                raw = f.read()
        except OSError:
            continue  # gone: someone else took it
        # Claim = exclusive create of the .running.json (renames are not reliably exclusive on
        # Windows: two concurrent renames of one source both reported success in testing).
        started = time.time()
        try:
            fd = os.open(running, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
        except OSError:
            continue
        try:
            jd = json.loads(raw)
        except ValueError:
            jd = None
        jd = jd if isinstance(jd, dict) else {}
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump({"pid": os.getpid(), "started": _iso(started), "started_ts": started,
                       "host": socket.gethostname(), "job": os.path.basename(job_path),
                       "card": jd.get("card"), "stage": jd.get("stage"),
                       "attempt_id": jd.get("attempt_id", ""),"timeout_s": jd.get("timeout_s", 0),
                       "verify_timeout_s": jd.get("verify_timeout_s", 900)}, f)
        if not _take_job(job_path):  # finished by an earlier claimant while we were reading
            os.remove(running)
            continue
        failed = base + ".result.failed.json"
        written = None
        try:
            for p in (result, failed, base + ".hb.json"):  # leftovers from an earlier attempt
                try:
                    os.remove(p)
                except OSError:
                    pass
            try:
                res = run_job(json.loads(raw), job_dir, list(claude), empty_mcp, started)
            except Exception as e:
                res = _crash(jd, repr(e))
                res["attempt_id"] = jd.get("attempt_id", "")
            try:
                _atomic_json(result, res, retries=5)
                written = result
            except OSError as e:  # leave a marker so the poller sees a finished, failed attempt
                try:
                    _atomic_json(failed, {"attempt_id": jd.get("attempt_id", ""),
                                          "error": "result write failed: %r" % e}, retries=2)
                    written = failed
                except OSError:
                    pass
        finally:
            try:
                os.remove(base + ".hb.json")
            except OSError:
                pass
            if written:  # no result and no marker: keep the claim; the age rule flags it
                try:
                    os.remove(running)
                except OSError:
                    pass
        return written
    return None



def run_slots(job_dir=DEFAULT_JOBS, claude=("claude",), slots=1, loop=False, interval=5.0,
              empty_mcp=EMPTY_MCP, stop=None):
    """Run up to `slots` card jobs at once (one thread per slot, each calling run_once; the
    exclusive .running.json claim keeps two slots off one job). Without loop, each slot makes
    one pass and the result paths are returned. With loop, slots poll until `stop` (a
    threading.Event) is set."""
    import threading
    slots = max(1, int(slots))
    results, rlock = [], threading.Lock()

    def slot():
        while not (stop and stop.is_set()):
            try:
                done = run_once(job_dir, list(claude), empty_mcp)
            except Exception as e:  # keep the slot alive
                print("worker error: %r" % e, file=sys.stderr)
                done = None
            if done:
                with rlock:
                    results.append(done)
            if not loop:
                return
            if done is None:
                if stop:
                    stop.wait(interval)
                else:
                    time.sleep(interval)
    ts = [threading.Thread(target=slot, daemon=True) for _ in range(slots)]
    for t in ts:
        t.start()
    for t in ts:
        while t.is_alive():
            t.join(0.5)
    return results


def slot_count(policy_path=None):
    """Number of run slots = policy.json max_parallel (at least 1). run-card.ps1 takes one
    Local\\GearMeterCardWorker-<i> mutex per run, i in 0..slot_count-1."""
    return max(1, int(policy.load_policy(policy_path)["max_parallel"]))


def main(argv=None):
    import argparse
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--print-slots", action="store_true", help="print the slot count (max_parallel) and exit")
    ap.add_argument("--jobs", default=DEFAULT_JOBS)
    ap.add_argument("--claude", default="claude")
    ap.add_argument("--loop", action="store_true", help="keep polling for jobs")
    ap.add_argument("--interval", type=float, default=5.0)
    ap.add_argument("--slots", type=int, default=1, help="jobs to run concurrently (poller's max_parallel)")
    a = ap.parse_args(argv)
    if a.print_slots:
        print(slot_count())
        return 0
    run_slots(a.jobs, [a.claude], a.slots, a.loop, a.interval)
    return 0


if __name__ == "__main__":
    sys.exit(main())
