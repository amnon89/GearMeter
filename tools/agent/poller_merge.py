"""Poller handler group: serial merge queue (#22). Cards dragged to Done merge one at a time:
rebase onto origin/main in the card's worktree, full suite with a matching count line, then merge.
A rebase conflict or suite failure sends the card back to its session as a debugger task and the
queue moves on. deps.suite() returning exit code 2 means the validation lock is held: the entry
stays queued and is retried next tick (the lock is never touched here)."""
import json
import os
import re

from poller_comments import MARKER, GIT_NOHOOKS
from poller_lifecycle import POLLER_ROOT
import worker as W

COUNT_RE = re.compile(r"(\d+)/(\d+) regression tests passed\.")
LOCK_HELD = 2
MAX_TRIES = 3
MAX_HELD = 30  # ticks the head entry may wait on a held validation lock before the card is escalated


class MergeMixin:
    def _note_verified(self):
        """Tick step before _collect (read-only on the result files): keep the Y of the last clean
        full-suite run on each card's files (builder/reviewer verify with tests/run_all.py; the
        worker's test_tail keeps its last 40 lines, which hold the count line). The queue checks the
        rebased Y against this."""
        for n, cs in self.active().items():
            r = W.read_result(self.cfg["job_dir"], n, cs.get("stage"))
            if r and r.get("attempt_id") == cs.get("attempt_id"):
                self._note_verified_one(cs, r)

    @staticmethod
    def _note_verified_one(cs, r):
        tail = r.get("test_tail") or ""
        m = COUNT_RE.findall(tail)
        if m and r.get("verify_exit") == 0 and "All clear." in tail and m[-1][0] == m[-1][1]:
            cs["verified_y"] = int(m[-1][1])
            cs["verified_sha"] = r.get("head_sha")

    def _mq(self):
        return self.state.setdefault("merge_queue", [])

    def _merge_queue(self, cards):
        """One tick step: refresh the FIFO from the board, then work the head entry only."""
        q = self._mq()
        by_num = {c["number"]: c for c in cards}
        act = self.active()
        q[:] = [e for e in q if (by_num.get(e["n"]) or {}).get("status") == self.cfg["done_status"]
                and by_num[e["n"]].get("state") == "open" and e["n"] not in act]
        queued = {e["n"] for e in q}
        new = [c for c in cards if c.get("status") == self.cfg["done_status"] and c.get("state") == "open"
               and c["number"] not in queued and c["number"] not in act]
        for c in sorted(new, key=lambda c: c["number"]):
            q.append({"n": c["number"], "ts": self.now})
        if not q:
            return
        e = q[0]
        try:
            self._merge_queue_one(e, by_num[e["n"]])
        except Exception as ex:
            self.ledger("error", card=e["n"], error=repr(ex)[:300])

    def _mq_pr(self, n):
        prs = self.gh_json(["pr", "list", "--repo", self.cfg["repo"], "--state", "open", "--json",
                            "number,headRefName"], [])
        mine = [p for p in prs if (p.get("headRefName") or "").startswith("agent/%d-" % n)]
        return (mine[0]["number"], mine[0]["headRefName"]) if mine else (None, None)

    def _mq_drop(self, e):
        q = self._mq()
        if e in q:
            q.remove(e)

    def _merge_queue_one(self, e, c):
        n, repo, base = e["n"], self.cfg["repo"], self.cfg["base_branch"]
        pr, branch = self._mq_pr(n)
        if pr is None:
            return self._mq_drop(e)  # no open PR: nothing to merge
        rc, out = self.deps.gate(pr, self.cfg["gate_repo"] or POLLER_ROOT)
        try:
            d = json.loads(out.strip().splitlines()[-1]) if rc == 0 else None
        except (ValueError, IndexError):
            d = None
        if not d or d.get("action") not in ("merge", "blocked", "wait"):
            self.ledger("merge_gate_failed", card=n, pr=pr, detail=str(out)[-200:])
            return
        if d["action"] == "wait":
            return
        if d["action"] == "blocked":
            self._mq_drop(e)
            self.board.set_status(c["item_id"], self.cfg["blocked_status"])
            reasons = "; ".join(d.get("reasons") or [])
            self.deps.gh(["pr", "comment", str(pr), "--repo", repo, "--body",
                          MARKER + "\nMerge blocked on Done: " + reasons])
            self.say(n, "merge blocked: %s" % reasons, mention=True)
            self.ledger("merge_blocked", card=n, pr=pr, reasons=d.get("reasons"))
            return
        cs = self.state["cards"].get(str(n)) or {}
        wt = cs.get("worktree") or os.path.join(self.cfg["agent_repo"], "wt", "card-%d" % n)
        git = self.deps.git
        vy = int(cs.get("verified_y") or 0)
        if not e.get("pushed") and vy <= 0:  # fail closed: without a verified Y the count rule can't be checked
            return self._mq_block(e, c, pr, "no verified suite count (Y) recorded for this card; re-run the "
                                            "pipeline's suite/proof or merge by hand")
        if not e.get("pushed"):  # already rebased, proven and pushed: only the merge itself is left
            rc, out = git(GIT_NOHOOKS + ["fetch", "origin"], wt)
            if rc != 0:
                return self._mq_fail(e, c, pr, "fetch: " + str(out)[-200:])
            # before the rebase: HEAD...origin/main = what main gained since this branch forked, or, on
            # a retry (lock held, failed push/merge), since the previous rebase. Accumulate it in the
            # entry: a retry's diff is empty unless main moved again, so it must not replace the total.
            rc, out = git(GIT_NOHOOKS + ["diff", "--name-status", "--no-renames", "HEAD...origin/" + base,
                                         "--", "tests"], wt)
            if rc != 0:
                return self._mq_fail(e, c, pr, "diff: " + str(out)[-200:])
            gained = self._tests_added(out)
            rc, out = git(GIT_NOHOOKS + ["rebase", "origin/" + base], wt)
            if rc != 0:
                git(GIT_NOHOOKS + ["rebase", "--abort"], wt)
                return self._mq_send_back(e, c, cs, "Rebase onto origin/%s conflicted:\n%s" % (base, self._excerpt(out)))
            e["added"] = added = e.get("added", 0) + gained  # the branch now sits on this origin/main
            rc, out = self.deps.suite(wt)
            if rc == LOCK_HELD:
                e["held"] = e.get("held", 0) + 1
                self.ledger("merge_queue_held", card=n, pr=pr, held=e["held"])
                if e["held"] >= MAX_HELD:  # a lock nobody releases must not stall the whole FIFO
                    return self._mq_block(e, c, pr, "validation lock still held after %d ticks; the lock "
                                                    "was left in place" % e["held"])
                return
            why = self._suite_problem(rc, out, vy + added)
            if why:
                return self._mq_send_back(e, c, cs, "%s\n%s" % (why, self._excerpt(out)))
            rc, out = git(GIT_NOHOOKS + ["push", "--force-with-lease", "origin", "HEAD:refs/heads/" + branch], wt)
            if rc != 0:
                return self._mq_fail(e, c, pr, "push: " + str(out)[-200:])
            e["pushed"] = True  # the gate result above predates the push: re-check it before merging
            rc, out = self.deps.gate(pr, self.cfg["gate_repo"] or POLLER_ROOT)
            try:
                act = json.loads(out.strip().splitlines()[-1]).get("action") if rc == 0 else None
            except (ValueError, IndexError, AttributeError):
                act = None
            if act != "merge":
                return  # CI on the new head is pending/red: retry only the gate next tick, no suite re-run
        rc, out = self.deps.gh(["pr", "merge", str(pr), "--repo", repo, "--squash", "--delete-branch"])
        if rc != 0:
            return self._mq_fail(e, c, pr, str(out)[-200:])
        self.ledger("merged_on_done", card=n, pr=pr, queue=True)
        self._mq_drop(e)
        self._clear_session(c)
        self.state["cards"].pop(str(n), None)
        self._save_state()

    def _mq_fail(self, e, c, pr, detail):
        """Transient fetch/push/merge failure: retry next tick, but give up (Blocked) after MAX_TRIES."""
        n = e["n"]
        e["tries"] = e.get("tries", 0) + 1
        e.pop("pushed", None)  # a failed merge may mean the head moved: redo the rebase and suite
        self.ledger("merge_failed", card=n, pr=pr, detail=detail)
        if e["tries"] >= MAX_TRIES:
            self._mq_drop(e)
            self.board.set_status(c["item_id"], self.cfg["blocked_status"])
            self.say(n, "merge failed %d times, giving up: %s" % (e["tries"], detail), mention=True)

    def _mq_block(self, e, c, pr, why):
        """Not a code fault the card's session can fix: drop it from the queue, Blocked, tell the owner."""
        self._mq_drop(e)
        self.board.set_status(c["item_id"], self.cfg["blocked_status"])
        self.say(e["n"], "merge queue: " + why, mention=True)
        self.ledger("merge_queue_blocked", card=e["n"], pr=pr, why=why[:300])

    @staticmethod
    def _tests_added(diff_out):
        """Net tests/run*.lua files main added (A minus D) in `git diff --name-status` output. This is
        the same set tests/run_all.py counts for Y (glob tests/run*.lua, top level only); its Python
        static checks are pass/fail gates on 'All clear.', not part of X/Y."""
        n = 0
        for line in (diff_out or "").splitlines():
            parts = line.split("\t")
            if len(parts) == 2 and re.fullmatch(r"tests/run[^/]*\.lua", parts[1].strip().replace("\\", "/")):
                n += {"A": 1, "D": -1}.get(parts[0].strip()[:1], 0)
        return n

    @staticmethod
    def _suite_problem(rc, out, expected_y):
        """None when the rebased suite is clean: exit 0, X == Y, Y == expected (verified Y + tests main
        added since; the caller blocks before this when no verified Y exists), ends All clear."""
        m = COUNT_RE.findall(out or "")
        if not m:
            return "suite printed no 'X/Y regression tests passed.' line (exit %s)" % rc
        x, y = int(m[-1][0]), int(m[-1][1])
        if x != y:
            return "suite count mismatch: %d/%d" % (x, y)
        if expected_y and y < expected_y:
            return "suite lost tests: Y=%d < expected Y=%d" % (y, expected_y)
        if expected_y and y != expected_y:
            return "suite count unexpected: Y=%d, expected Y=%d (verified Y + tests added on main)" % (y, expected_y)
        if rc != 0 or "All clear." not in out:
            return "suite not clean (exit %s, no 'All clear.')" % rc
        return None

    @staticmethod
    def _excerpt(out):
        lines = [l for l in (out or "").splitlines() if l.strip()]
        bad = [l for l in lines if re.search(r"FAIL|Error|CONFLICT|conflict", l)]
        return "\n".join((bad or lines)[-12:])[-1200:]

    def _mq_send_back(self, e, c, cs, detail):
        """Card back to In progress as a debugger task; the queue continues with the next entry."""
        n = e["n"]
        self._mq_drop(e)
        self.ledger("merge_queue_fail", card=n, detail=detail[:300])
        if not cs.get("slug") or not cs.get("bundle"):
            self.board.set_status(c["item_id"], self.cfg["blocked_status"])
            self.say(n, "merge queue failed and the card has no session state to resume: " + detail, mention=True)
            return
        self.board.set_status(c["item_id"], "In progress")
        self.say(n, "merge queue failed; sent back as a debugger task: " + detail, mention=True)
        cs.update(active=True, merge_pr=None, round=cs.get("round", 0) + 1, attempts=0,
                  findings="Debugger task: the Done merge failed after rebasing onto origin/%s. Fix it on the "
                           "rebased branch.\n%s" % (self.cfg["base_branch"], detail))
        self._start(cs, c, "builder")
