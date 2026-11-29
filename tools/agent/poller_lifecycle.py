"""Poller handler group: control flags, orphans, resume, won't-do, merge-on-done, stop/reap/finish."""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
POLLER_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import worker as W  # noqa: E402
from poller_comments import MARKER, GIT_NOHOOKS  # noqa: E402


class LifecycleMixin:
    def _control(self):
        labels = []
        ci = self.cfg.get("control_issue")
        if ci:
            data = self.gh_json(["issue", "view", str(ci), "--repo", self.cfg["repo"], "--json", "labels"], {})
            labels = [l.get("name") for l in (data.get("labels") or [])]
        flags = dict(self.deps.progress.control_flags(labels) or {})
        if os.path.exists(self.cfg["pause_path"]):
            flags["pause"] = True
        return flags

    # ---- Session field: the one card -> session map; the poller is its only writer ----
    def _set_session(self, card, sid, wt=None):
        """Record '<sessionId> <worktree path>' on the card once its session is known.
        The path uses forward slashes (backslashes came back doubled from the board)."""
        wt = wt or os.path.join(self.cfg["agent_repo"], "wt", "card-%d" % card["number"])
        value = "%s %s" % (sid, wt.replace("\\", "/"))
        if card.get("session") == value:
            return
        self.board.set_field(card["item_id"], "session", value)
        card["session"] = value

    def _sync_sessions(self, by_num):
        """After progress has learned each running attempt's session id, record it on the card.
        A failed write is logged and retried next tick; it never aborts the tick."""
        for n, cs in self.active().items():
            card, run = by_num.get(n), self._running(cs)
            sid = run.get("session_id") if run else None
            if not card or not sid:
                continue
            try:
                self._set_session(card, sid)
            except Exception as e:
                self.ledger("error", card=n, error="session set: " + repr(e)[:260])

    def _clear_session(self, card):
        """Retire: empty the field (only if it holds something). Never raises: retirement must finish."""
        if not card.get("session"):
            return
        try:
            self.board.set_field(card["item_id"], "session", "")
            card["session"] = ""
        except Exception as e:
            self.ledger("error", card=card["number"], error="session clear: " + repr(e)[:260])

    def _write_card_sessions(self, cards):
        """Rebuild the local cache (for the SessionStart hook) from the board; never edited by hand.
        A cache failure (e.g. locked file on Windows) is logged, not raised."""
        path = self.cfg.get("card_sessions_path")
        if not path:
            return
        try:
            lines = ["%s\n" % c["session"] for c in sorted(cards, key=lambda x: x["number"]) if c.get("session")]
            os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
            tmp = path + ".tmp"
            with open(tmp, "w", encoding="utf-8", newline="\n") as f:
                f.writelines(lines)
            os.replace(tmp, path)
        except Exception as e:
            self.ledger("error", error="card sessions cache: " + repr(e)[:260])

    def _paused(self, flags):
        return bool(flags.get("pause") or flags.get("stop_all") or self.now < self.state["quota_until"])

    # ---- in-flight housekeeping ----
    def _orphans(self, cards):
        """In progress on the board but unknown to the state file: the poller died mid-claim."""
        act = self.active(True)
        for c in cards:
            if c.get("status") == "In progress" and c["number"] not in act:
                self.board.set_status(c["item_id"], "Blocked")
                self.say(c["number"], "poller lost track of this run; drag to Ready to rerun", mention=True)
                self.ledger("orphan", card=c["number"])

    def _resume(self, by_num):
        """An active attempt whose job was never published (crash between state save and write_job)."""
        jd = self.cfg["job_dir"]
        for n, cs in self.active().items():
            card = by_num.get(n)
            if not cs.get("attempt_id"):
                continue
            base = os.path.join(jd, "card-%d-%s" % (n, cs["stage"]))
            if cs.get("stopped"):
                # Stopped with neither a claim nor a result: no worker will ever answer. After a grace
                # period let the card go, so it doesn't sit in "In progress" forever.
                r = W.read_result(jd, n, cs["stage"])
                if os.path.exists(base + ".running.json") or (r and r.get("attempt_id") == cs["attempt_id"]):
                    continue
                if self.now - cs.get("stopped_ts", self.now) >= self.cfg["stop_grace_s"]:
                    try:
                        os.remove(base + ".job.json")  # unclaimed: make sure it can't start later
                    except OSError:
                        pass
                    self.ledger("stop_unclaimed", card=n, stage=cs["stage"])
                    self.guard(cs, card, self._finish, cs, card, "stopped")
                continue
            if not card:
                continue
            if any(os.path.exists(base + ext) for ext in (".job.json", ".running.json")):
                continue
            r = W.read_result(jd, n, cs["stage"])
            if r and r.get("attempt_id") == cs["attempt_id"]:
                continue
            if cs.get("history") and cs["history"][-1].get("started_ts") == self.now:
                continue
            self.ledger("resume_job", card=n, stage=cs["stage"])
            self.guard(cs, card, self._start, cs, card, cs["stage"])

    def _wont_do(self, cards):
        """Status "Won't do": close its agent PR and branch, then the issue as not planned.
        The issue closes last, so a partial failure is retried next tick (open issue = still pending)."""
        act = self.active()
        for c in cards:
            n = c["number"]
            if c.get("status") != self.cfg["wont_do_status"] or c.get("state") != "open" or n in act:
                continue  # an active run is stopped by the dragged-out path first
            try:
                self._wont_do_one(c)
            except Exception as e:
                self.ledger("error", card=n, error=repr(e)[:300])

    def _wont_do_one(self, c):
        n, repo = c["number"], self.cfg["repo"]
        branch = (self.state["cards"].get(str(n)) or {}).get("branch")
        open_heads = [p.get("headRefName") for p in self.gh_json(
            ["pr", "list", "--repo", repo, "--state", "open", "--json", "headRefName"], [])]
        heads = [h for h in open_heads if h and (h == branch or h.startswith("agent/%d-" % n))]
        for h in heads:
            rc, out = self.deps.gh(["pr", "close", h, "--repo", repo, "--delete-branch",
                                    "--comment", "Closed: card #%d moved to Won't do." % n])
            if rc != 0:
                return self.ledger("wont_do_failed", card=n, step="pr close", detail=str(out)[-200:])
        if branch and not heads:  # no open PR: the pushed branch (if any) still goes
            rc, out = self.deps.git(GIT_NOHOOKS + ["push", "origin", "--delete", branch], self.cfg["source_repo"])
            if rc != 0:
                self.ledger("wont_do_branch_delete", card=n, branch=branch, detail=str(out)[-200:])  # may not exist
        rc, out = self.deps.gh(["issue", "close", str(n), "--repo", repo, "--reason", "not planned"])
        if rc != 0:
            return self.ledger("wont_do_failed", card=n, step="issue close", detail=str(out)[-200:])
        self.ledger("wont_do", card=n, branches=heads or ([branch] if branch else []))
        self._clear_session(c)
        self._wont_do_cleanup(n, branch)

    def _wont_do_cleanup(self, n, branch):
        """Drop the local worktree, branch, base bundle and state so a re-Ready card starts fresh.
        Each step is logged on failure and never aborts the rest."""
        repo = self.cfg["agent_repo"]
        wt = os.path.join(repo, "wt", "card-%d" % n)
        steps = []
        if os.path.exists(wt):
            steps += [["worktree", "remove", "--force", wt], ["worktree", "prune"]]
        if branch:
            steps.append(["branch", "-D", branch])
        for argv in steps:
            try:
                rc, out = self.deps.git(GIT_NOHOOKS + argv, repo)
                if rc != 0:
                    self.ledger("wont_do_cleanup_failed", card=n, step=" ".join(argv[:2]), detail=str(out)[-200:])
            except Exception as e:
                self.ledger("wont_do_cleanup_failed", card=n, step=" ".join(argv[:2]), detail=repr(e)[:200])
        bundle = os.path.join(self.cfg["job_dir"], "card-%d-base.bundle" % n)
        try:
            if os.path.exists(bundle):
                os.remove(bundle)
        except OSError as e:
            self.ledger("wont_do_cleanup_failed", card=n, step="bundle", detail=repr(e)[:200])
        self.state["cards"].pop(str(n), None)
        self._save_state()

    def _merge_done(self, cards):
        """Done drag = human merge approval. Open issue + open PR headed agent/<n>- (exact prefix, so
        card 1 never matches agent/10-) -> trusted gate -> squash merge. Wait retries next tick."""
        act = self.active()
        for c in cards:
            n = c["number"]
            if c.get("status") != self.cfg["done_status"] or c.get("state") != "open" or n in act:
                continue
            try:
                self._merge_done_one(c)
            except Exception as e:
                self.ledger("error", card=n, error=repr(e)[:300])

    def _merge_done_one(self, c):
        n, repo = c["number"], self.cfg["repo"]
        prs = self.gh_json(["pr", "list", "--repo", repo, "--state", "open", "--json", "number,headRefName"], [])
        mine = [p for p in prs if (p.get("headRefName") or "").startswith("agent/%d-" % n)]
        for p in mine:
            pr = p["number"]
            # never agent_repo: that's the agents' work clone, where a card branch can be checked out
            rc, out = self.deps.gate(pr, self.cfg["gate_repo"] or POLLER_ROOT)
            try:
                d = json.loads(out.strip().splitlines()[-1]) if rc == 0 else None
            except (ValueError, IndexError):
                d = None
            if not d or d.get("action") not in ("merge", "blocked", "wait"):
                self.ledger("merge_gate_failed", card=n, pr=pr, detail=str(out)[-200:])
                continue
            if d["action"] == "wait":
                continue
            if d["action"] == "blocked":
                self.board.set_status(c["item_id"], self.cfg["blocked_status"])
                reasons = "; ".join(d.get("reasons") or [])
                self.deps.gh(["pr", "comment", str(pr), "--repo", repo, "--body",
                              MARKER + "\nMerge blocked on Done: " + reasons])
                self.say(n, "merge blocked: %s" % reasons, mention=True)
                self.ledger("merge_blocked", card=n, pr=pr, reasons=d.get("reasons"))
                continue
            rc, out = self.deps.gh(["pr", "merge", str(pr), "--repo", repo, "--squash", "--delete-branch"])
            if rc != 0:
                self.ledger("merge_failed", card=n, pr=pr, detail=str(out)[-200:])
                continue
            self.ledger("merged_on_done", card=n, pr=pr)
            self._clear_session(c)
            self.state["cards"].pop(str(n), None)
            self._save_state()

    def _stop(self, n):
        W.request_stop(self.cfg["job_dir"], n)

    def _handle_dragged(self, by_num, flags):
        for n, cs in self.active().items():
            c = by_num.get(n)
            if flags.get("stop_all"):
                cs["stopped"] = "stop-all"
            elif c is None or c.get("status") != "In progress":
                cs["stopped"] = "dragged"
            if cs.get("stopped"):
                cs.setdefault("stopped_ts", self.now)
                self._stop(n)  # every tick until the result arrives: only a stop newer than the claim counts

    def _reap(self, by_num):
        for claim in W.reap_stale(self.cfg["job_dir"], now=self.now):
            cs = self.state["cards"].get(str(claim.get("card")))
            if not cs or not cs.get("active") or claim.get("stage") != cs["stage"] \
                    or claim.get("attempt_id") != cs.get("attempt_id"):
                continue
            self.ledger("stale_claim", card=cs["number"], stage=cs["stage"])
            card = by_num.get(cs["number"])
            if cs.get("stopped"):
                self.guard(cs, card, self._finish, cs, card, "stopped")
                continue
            self.guard(cs, card, self._failed, cs, card, "fail", "worker died (stale claim)")

    def _finish(self, cs, card, why):
        cs["active"] = False
        self.ledger("stopped", card=cs["number"], why=why, reason=cs.get("stopped"))
        if cs.get("stopped") == "stop-all" and card and card.get("status") == "In progress":
            # Blocked, not Ready: removing the label must not silently rerun everything. Branch kept.
            self.board.set_status(card["item_id"], "Blocked")
            self.say(cs["number"], "stopped by stop-all; drag to Ready to rerun", mention=True)
        elif not cs.get("stopped") and card and card.get("status") == "In progress":
            # The worker reported a stop nobody here asked for: don't leave the card looking alive.
            self.board.set_status(card["item_id"], "Blocked")
            self.say(cs["number"], "the run was stopped outside the poller; drag to Ready to rerun", mention=True)
