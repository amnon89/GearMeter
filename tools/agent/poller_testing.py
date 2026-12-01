"""Poller handler group: the "Testing" column is a validation deploy.

Owner drags a card with an open agent PR to Testing ->
  PR head checked out (fast-forward) in the card worktree -> full suite, which must print
  `X/Y regression tests passed.` with X == Y and `All clear.` -> SHA-256 of <addon>.lua/.toc (the
  addon name is the single root *.toc of the card worktree) recorded -> tools/deploy.ps1 -Task <n> -> its per-file source hashes must equal the recorded ones (the .toc: the
  recorded file with deploy.ps1's version stamp applied)
  and every file must MATCH -> version + MATCH lines posted on the issue.
deploy exit 2 (validation lock held by another task) -> card to Blocked naming the holder. The lock is
never deleted or forced here.
Leaving Testing for Ready / Won't do -> deploy.ps1 -Release -Task <n>.
Done -> today's merge path; once the PR is merged -> deploy.ps1 -PostMerge -Task <n> from the
cfg postmerge_repo (a separate clean main checkout, fast-forwarded to origin/main first; unset -> the
post-merge deploy is skipped with one line, the running poller checkout is never pulled).

Deploys only where config says this host has the WoW install: cfg testing_deploy true and
cfg wow_addons_dir an existing writable folder (never the hostname). The deploy runs as the agent user, so
cfg validation_lock / deploy_history_dir / deploy_savedvars_dir are required too (-LockPath, -HistoryDir,
-SavedVarsHistoryDir); anything missing or unwritable -> one line + Blocked, no deploy. -Destination is
never passed: deploy.ps1's own default names the addon folder. Suite + deploy run with a config timeout
(testing_timeout_s) and not while the poller is paused. Per-card record: state["testing"][n] =
{sha: PR head already handled, locked: this card holds the lock, ...}. A head is handled once
(pass or fail); a new PR head while in Testing, or re-entering Testing, runs again."""
import fnmatch
import glob
import hashlib
import os
import tempfile
import re

from poller_comments import GIT_NOHOOKS
from poller_lifecycle import POLLER_ROOT
from poller_merge import COUNT_RE

DEPLOY_KEYS = ("validation_lock", "deploy_history_dir", "deploy_savedvars_dir")
UNTRUSTED_DEPLOY = ("tools/deploy*", "tools/*.ps1")  # the deploy runs the worktree's copy: must equal main's
VERSION_RE = re.compile(r"^\s*\.toc version:\s*(\S+)", re.M)


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


# deploy.ps1's Get-StampedTocBytes: the value after the first "## Version:" line becomes
# "<version>-<suffix>" (suffix t<n> for a numeric task); every other byte is kept.
TOC_VERSION_RE = re.compile(rb"(?m)^(##\s*Version:\s*)(\S+)")


def stamped_toc_sha(path, task):
    """SHA-256 of the .toc as deploy.ps1 -Task <task> installs it, or None when it has no
    "## Version:" line (deploy.ps1 refuses that case)."""
    with open(path, "rb") as f:
        data = f.read()
    m = TOC_VERSION_RE.search(data)
    if not m:
        return None
    suffix = ("t%s" % task) if str(task).isdigit() else str(task)
    stamped = data[:m.start(2)] + m.group(2) + b"-" + suffix.encode("utf-8") + data[m.end(2):]
    return hashlib.sha256(stamped).hexdigest()


def addon_files(root):
    """(<name>.lua, <name>.toc) from the single root *.toc of root, or None when it isn't exactly one
    toc with a matching lua next to it."""
    tocs = glob.glob(os.path.join(glob.escape(root), "*.toc"))
    if len(tocs) != 1:
        return None
    name = os.path.splitext(os.path.basename(tocs[0]))[0]
    if not os.path.isfile(os.path.join(root, name + ".lua")):
        return None
    return (name + ".lua", name + ".toc")


def writable_dir(path, make=False):
    try:
        if make:
            os.makedirs(path, exist_ok=True)
        with tempfile.TemporaryFile(dir=path):
            pass
        return True
    except OSError:
        return False


def match_blocks(out):
    """deploy.ps1's verification blocks, by whatever file names it prints:
    {file: (source_sha, installed_sha, MATCH|MISMATCH)} + the raw lines."""
    lines, res, raw = (out or "").splitlines(), {}, []
    for i, l in enumerate(lines):
        if i + 3 < len(lines) and "source sha256:" in lines[i + 1] and "installed sha256:" in lines[i + 2]:
            src = lines[i + 1].split(":", 1)[1].strip().lower()
            dst = lines[i + 2].split(":", 1)[1].strip().lower()
            verdict = lines[i + 3].strip().lstrip("->").strip()
            res[l.strip()] = (src, dst, verdict)
            raw += [x.rstrip() for x in lines[i:i + 4]]
    return res, raw


def refusal_line(out):
    for l in (out or "").splitlines():
        if "DEPLOY REFUSED:" in l or "DEPLOY FAILED:" in l:
            return l.strip()
    return str(out or "").strip()[-300:]


class TestingMixin:
    def _trec(self):
        return self.state.setdefault("testing", {})

    def _deploy_problem(self):
        """Why this host can't run the validation deploy as configured, or None."""
        c = self.cfg
        missing = [k for k in DEPLOY_KEYS if not c.get(k)]
        if missing:
            return "poller config is missing %s (the deploy runs as the agent user, which can't see the " \
                   "owner's lock/history folders)" % ", ".join(missing)
        d = c.get("wow_addons_dir")
        if not d or not os.path.isdir(d) or not writable_dir(d):
            return "wow_addons_dir %r is not a writable folder" % d
        for k in ("deploy_history_dir", "deploy_savedvars_dir"):
            if not writable_dir(c[k], make=True):
                return "%s %r is not writable" % (k, c[k])
        lock_dir = os.path.dirname(os.path.abspath(c["validation_lock"]))
        if not writable_dir(lock_dir, make=True):
            return "validation_lock folder %r is not writable" % lock_dir
        return None

    def _deploy_args(self, *args):
        a = list(args)
        for flag, key in (("-LockPath", "validation_lock"), ("-HistoryDir", "deploy_history_dir"),
                          ("-SavedVarsHistoryDir", "deploy_savedvars_dir")):
            if self.cfg.get(key):
                a += [flag, self.cfg[key]]
        return a

    def _testing(self, cards, paused=False):
        """Tick step: enter/leave Testing for every card. While paused nothing new is entered."""
        act = self.active(True)
        for c in cards:
            n = c["number"]
            rec = self._trec().get(str(n))
            try:
                if c.get("status") == self.cfg["testing_status"] and c.get("state") == "open" and n not in act:
                    if not paused:
                        self._testing_enter(c)
                elif rec is not None:
                    self._testing_leave(c, rec)
            except Exception as e:
                self.ledger("error", card=n, error="testing: " + repr(e)[:260])

    # ---- entering Testing ----
    def _testing_enter(self, c):
        n, repo = c["number"], self.cfg["repo"]
        rec = self._trec().get(str(n)) or {}
        pr, branch = self._mq_pr(n)
        if pr is None:
            if not self.cfg.get("testing_deploy"):
                return  # not the install host: stay silent (the deployed-label step also watches Testing cards)
            if rec.get("sha") != "no-pr":
                self._trec()[str(n)] = dict(rec, sha="no-pr")
                self._save_state()
                self.say(n, "moved to Testing, but the card has no open agent PR: nothing deployed.")
            return
        info = self.gh_json(["pr", "view", str(pr), "--repo", repo, "--json", "headRefOid,files"], None)
        sha = (info or {}).get("headRefOid")
        if not sha or rec.get("sha") == sha:
            return  # unreadable (retry next tick) or this head was already handled
        rec = self._trec().setdefault(str(n), {})
        rec.update(sha=sha, pr=pr)
        self._save_state()
        if not self.cfg.get("testing_deploy"):
            self.ledger("testing_not_deploy_host", card=n)
            return self.say(n, "moved to Testing, but this poller host is not configured as the WoW install "
                               "(testing_deploy / wow_addons_dir): nothing deployed.")
        problem = self._deploy_problem()
        if problem:
            return self._testing_block(c, problem)
        hot = [f.get("path") for f in (info.get("files") or [])
               if any(fnmatch.fnmatchcase(f.get("path") or "", g) for g in UNTRUSTED_DEPLOY)]
        if hot:
            return self._testing_block(c, "the PR changes deploy scripts (%s); validate it by hand" % ", ".join(hot))
        cs = self.state["cards"].get(str(n)) or {}
        wt = self._card_wt(cs, n)
        if not os.path.isdir(wt):
            return self._testing_block(c, "the card worktree %s is gone" % wt)
        why = self._testing_checkout(wt, branch, sha)
        if why:
            return self._testing_block(c, why)
        shipped = addon_files(wt)
        if not shipped:
            return self._testing_block(c, "the card worktree has no single root *.toc with a matching .lua")
        rc, out = self.deps.run_suite(wt, timeout=self.cfg["testing_timeout_s"])
        m = COUNT_RE.findall(out or "")
        if rc != 0 or not m or m[-1][0] != m[-1][1] or "All clear." not in (out or ""):
            tail = "\n".join((out or "").strip().splitlines()[-15:])
            return self._testing_block(c, "suite not clean on %s (need X/Y with X = Y and All clear.):\n```\n%s\n```"
                                       % (sha[:12], tail))
        hashes = {f: sha256_file(os.path.join(wt, f)) for f in shipped}
        self.ledger("testing_suite_ok", card=n, sha=sha, counts="%s/%s" % m[-1], hashes=hashes)
        rc, out = self.deps.deploy(wt, self._deploy_args("-Task", str(n)), timeout=self.cfg["testing_timeout_s"])
        if rc == 2:
            holder = refusal_line(out)
            self.ledger("testing_lock_held", card=n, detail=holder[:300])
            return self._testing_block(c, "validation lock held by another task, lock left in place: " + holder)
        blocks, raw = match_blocks(out)
        # deploy.ps1 -Task reports the stamped .toc as its source: expect exactly that stamp of the
        # verified file; every other shipped file must equal the verified hash byte for byte.
        want = dict(hashes)
        want[shipped[1]] = stamped_toc_sha(os.path.join(wt, shipped[1]), n)
        bad = [f for f in shipped if f not in blocks or blocks[f][2] != "MATCH" or blocks[f][0] != want[f]]
        if rc != 0 or bad:
            if rc in (0, 124):  # hashes off, or timed out after deploy.ps1 may have taken the lock
                rec["locked"] = True  # -Release on a lock this task doesn't hold is harmless
            self._save_state()
            return self._testing_block(c, "deploy failed (exit %s%s):\n```\n%s\n```" % (
                rc, "; hash mismatch vs the verified run: " + ", ".join(bad) if bad else "",
                str(out or "").strip()[-1500:]))
        ver = VERSION_RE.findall(out or "")
        rec.update(locked=True, version=ver[-1] if ver else None, hashes=hashes)
        self._save_state()
        self.ledger("testing_deployed", card=n, pr=pr, sha=sha, version=rec["version"])
        self.say(n, "validation deploy of PR #%s (%s): suite %s/%s, All clear.\n.toc version: %s\n```\n%s\n```"
                 % (pr, sha[:12], m[-1][0], m[-1][1], rec["version"], "\n".join(raw)), mention=True)

    def _testing_checkout(self, wt, branch, sha):
        """Bring the card worktree to the PR head (fast-forward only; local work is never discarded)."""
        git = self.deps.git
        rc, out = git(GIT_NOHOOKS + ["fetch", "origin", branch], wt)
        if rc != 0:
            return "fetch of %s failed: %s" % (branch, str(out)[-200:])
        rc, out = git(GIT_NOHOOKS + ["merge", "--ff-only", sha], wt)
        if rc != 0:
            return "the card worktree can't fast-forward to the PR head %s: %s" % (sha[:12], str(out)[-200:])
        rc, out = git(["status", "--porcelain"], wt)
        if rc != 0 or (out or "").strip():
            return "the card worktree has uncommitted changes:\n%s" % str(out)[:300]
        rc, out = git(["rev-parse", "HEAD"], wt)
        if rc != 0 or (out or "").strip() != sha:
            return "the card worktree is at %s, not the PR head %s" % ((out or "").strip()[:12], sha[:12])
        return None

    def _testing_block(self, c, why):
        n = c["number"]
        self.board.set_status(c["item_id"], self.cfg["blocked_status"], why="Blocked: Testing — " + why[:120])
        self.say(n, "Testing: not deployed: " + why, mention=True)
        self.ledger("testing_blocked", card=n, why=why[:300])

    # ---- leaving Testing ----
    def _testing_leave(self, c, rec):
        n, st = c["number"], c.get("status")
        if st in ("Ready", self.cfg["wont_do_status"]):
            if rec.get("locked") and not rec.get("release_failed"):
                rc, out = self.deps.deploy(self._trusted_root(), self._deploy_args("-Release", "-Task", str(n)),
                                           timeout=self.cfg["testing_timeout_s"])
                if rc != 0:
                    rec["release_failed"] = True
                    self._save_state()
                    self.ledger("testing_release_failed", card=n, rc=rc, detail=str(out)[-300:])
                    return self.say(n, "could not release the validation lock (exit %s), left in place:\n```\n%s\n```"
                                    % (rc, str(out).strip()[-800:]), mention=True)
                self.ledger("testing_released", card=n)
                self.say(n, "left Testing: validation lock released.")
            if not rec.get("release_failed"):
                self._trec().pop(str(n), None)
            self._save_state()
        elif st == self.cfg["done_status"]:
            if not rec.get("locked"):
                self._trec().pop(str(n), None)
                return self._save_state()
            if rec.get("postmerge_failed") or not self._pr_merged(n):
                return  # merge pending (today's Done path), or already reported
            self._testing_postmerge(c, rec)
        else:  # Blocked / Awaiting approval / In progress: keep the lock; re-entering Testing re-runs
            if rec.get("sha"):
                rec.pop("sha", None)
                self._save_state()
            if not rec.get("locked"):
                self._trec().pop(str(n), None)
                self._save_state()

    def _trusted_root(self):
        return self.cfg.get("postmerge_repo") or self.cfg["gate_repo"] or POLLER_ROOT

    def _pr_merged(self, n):
        prs = self.gh_json(["pr", "list", "--repo", self.cfg["repo"], "--state", "merged", "--limit", "50",
                            "--json", "number,headRefName"], [])
        return any((p.get("headRefName") or "").startswith("agent/%d-" % n) for p in prs)

    def _testing_postmerge(self, c, rec):
        n, root, git = c["number"], self.cfg.get("postmerge_repo"), self.deps.git
        base = self.cfg["base_branch"]
        why = None
        rc = rc2 = 0
        cur = dirty = ""
        if not root or not os.path.isdir(root):
            why = "postmerge_repo is not configured (a separate clean main checkout); the running poller " \
                  "checkout is never pulled"
        else:
            rc, out = git(["rev-parse", "--abbrev-ref", "HEAD"], root)
            cur = (out or "").strip()
            rc2, dirty = git(["status", "--porcelain", "--untracked-files=no"], root)
        if why:
            pass
        elif rc != 0 or cur != base:
            why = "%s is on %r, not %s" % (root, cur, base)
        elif rc2 != 0 or (dirty or "").strip():
            why = "%s has uncommitted changes" % root
        else:
            rc, out = git(GIT_NOHOOKS + ["pull", "--ff-only", "origin", base], root)
            if rc != 0:
                why = "pull --ff-only in %s failed: %s" % (root, str(out)[-200:])
        if why is None:
            rc, out = self.deps.deploy(root, self._deploy_args("-PostMerge", "-Task", str(n)),
                                       timeout=self.cfg["testing_timeout_s"])
            if rc == 0:
                blocks, raw = match_blocks(out)
                ver = VERSION_RE.findall(out or "")
                self._trec().pop(str(n), None)
                self._save_state()
                self.ledger("testing_postmerge", card=n, version=ver[-1] if ver else None)
                return self.say(n, "merged: post-merge deploy done, validation lock released.\n.toc version: %s\n"
                                   "```\n%s\n```" % (ver[-1] if ver else "?", "\n".join(raw)))
            why = "deploy.ps1 -PostMerge exit %s:\n```\n%s\n```" % (rc, str(out).strip()[-1200:])
        rec["postmerge_failed"] = True
        self._save_state()
        self.ledger("testing_postmerge_failed", card=n, why=why[:300])
        self.say(n, "merged, but the post-merge deploy did not run: %s\nThe validation lock is left in place; run "
                    "`tools/deploy.ps1 -PostMerge -Task %d` from a clean main." % (why, n), mention=True)
