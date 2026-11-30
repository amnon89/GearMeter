"""Poller handler group: control flags, orphans, resume, won't-do, merge-on-done, stop/reap/finish."""
import fnmatch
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
            pending = (self.state["cards"].get(str(c["number"])) or {}).get("merge_pr")
            if c.get("status") == "In progress" and c["number"] not in act and not pending:
                self.board.set_status(c["item_id"], "Blocked", why="Blocked: stalled — poller lost track of this run")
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

    def _not_planned_closed(self, cards):
        """Numbers of board cards whose issue was closed as not planned on GitHub but whose Status is not yet
        Won't do. Asks GitHub only when such a card can exist (a closed issue outside Won't do / Done)."""
        skip = (self.cfg["wont_do_status"], self.cfg["done_status"])
        if not [c for c in cards if c.get("state") == "closed" and c.get("status") not in skip]:
            return set()
        return {i.get("number") for i in self.gh_json(
            ["issue", "list", "--repo", self.cfg["repo"], "--state", "closed", "--json", "number,stateReason",
             "--limit", "500"], []) if i.get("stateReason") == "NOT_PLANNED"}

    def _wont_do(self, cards):
        """Not planned (Status "Won't do", or the issue closed as not planned on GitHub): leave no trace.
        Stop its run, close its agent PR and branch, drop local state (releases the scope lock), close the
        issue as not planned, set Status Won't do, and remove it from every other card's Depends on.
        The issue close / Status write come last, so a partial failure is retried next tick."""
        wont = self.cfg["wont_do_status"]
        np_closed = self._not_planned_closed(cards)
        act = self.active(True)
        gone = set()
        for c in cards:
            n = c["number"]
            if c.get("status") != wont and not (c.get("state") == "closed" and n in np_closed):
                continue
            gone.add(n)
            try:
                if n in act:
                    self._wont_do_stop(c, act[n])  # cleanup runs once the run has ended
                elif c.get("state") == "open" or c.get("status") != wont or str(n) in self.state["cards"]:
                    self._wont_do_one(c)
            except Exception as e:
                self.ledger("error", card=n, error=repr(e)[:300])
        if gone:
            try:
                self._drop_deps(cards, gone)
            except Exception as e:
                self.ledger("error", error="drop deps: " + repr(e)[:300])

    def _wont_do_stop(self, c, cs):
        """An active run on a not-planned card: stop it and move the card to Won't do (so it is never
        mistaken for an orphan). Every tick re-requests the stop until the result arrives."""
        wont, n = self.cfg["wont_do_status"], c["number"]
        if c.get("status") != wont:
            self.board.set_status(c["item_id"], wont, why="Won't do: closed as not planned, stopping the run")
            c["status"] = wont
        if cs.get("desktop"):
            return  # a desktop session runs its own pipeline; cleanup waits until it is no longer active
        if not cs.get("stopped"):
            cs["stopped"] = "not planned"
            self.ledger("wont_do_stop", card=n, stage=cs.get("stage"))
        cs.setdefault("stopped_ts", self.now)
        os.makedirs(self.cfg["job_dir"], exist_ok=True)
        self._stop(n)
        self._save_state()

    def _drop_deps(self, cards, gone):
        """Remove not-planned cards from every other card's Depends on. A card Blocked only on dependencies
        goes back to Ready once none are left (same tick), else its why names the ones still open."""
        hit = [c for c in cards if c["number"] not in gone and any(d in gone for d in c.get("depends_on") or [])]
        if not hit:
            return
        dep_blocked = {c["number"] for c in self._dep_blocked(cards)}
        noted = self.state.get("dep_wontdo_noted") or []
        for c in hit:
            n, deps = c["number"], c["depends_on"]
            bad = [d for d in deps if d in gone]
            keep = [d for d in deps if d not in gone]
            self.board.set_field(c["item_id"], "depends_on",
                                 ", ".join("#%d" % d if isinstance(d, int) else str(d) for d in keep))
            c["depends_on"] = keep
            if n in noted:
                noted.remove(n)
            self.ledger("dep_dropped", card=n, deps=bad, left=keep)
            names = ", ".join("#%s" % d for d in bad)
            if n in dep_blocked and c.get("status") == "Blocked":
                if keep:
                    self.board.set_why(c["item_id"], "Blocked: dependency %s not done"
                                       % ", ".join("#%s" % d for d in keep))
                else:
                    self.board.set_status(c["item_id"], "Ready", why="Released: dependency %s not planned" % names)
                    c["status"] = "Ready"
                    self.ledger("dep_released", card=n, deps=bad)
            self.say(n, "dependency %s was closed as not planned: removed from Depends on" % names)
        self._save_state()

    def _wont_do_one(self, c):
        n, repo, wont = c["number"], self.cfg["repo"], self.cfg["wont_do_status"]
        branch = (self.state["cards"].get(str(n)) or {}).get("branch")
        open_heads = [p.get("headRefName") for p in self.gh_json(
            ["pr", "list", "--repo", repo, "--state", "open", "--json", "headRefName"], [])]
        heads = [h for h in open_heads if h and (h == branch or h.startswith("agent/%d-" % n))]
        for h in heads:
            rc, out = self.deps.gh(["pr", "close", h, "--repo", repo, "--delete-branch",
                                    "--comment", "Closed: card #%d is not planned (Won't do)." % n])
            if rc != 0:
                return self.ledger("wont_do_failed", card=n, step="pr close", detail=str(out)[-200:])
        if branch and not heads:  # no open PR: the pushed branch (if any) still goes
            rc, out = self.deps.git(GIT_NOHOOKS + ["push", "origin", "--delete", branch], self.cfg["source_repo"])
            if rc != 0:
                self.ledger("wont_do_branch_delete", card=n, branch=branch, detail=str(out)[-200:])  # may not exist
        if c.get("state") == "open":
            rc, out = self.deps.gh(["issue", "close", str(n), "--repo", repo, "--reason", "not planned"])
            if rc != 0:
                return self.ledger("wont_do_failed", card=n, step="issue close", detail=str(out)[-200:])
            c["state"] = "closed"
        if c.get("status") != wont:
            self.board.set_status(c["item_id"], wont, why="Won't do: closed as not planned")
            c["status"] = wont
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
                reasons = "; ".join(d.get("reasons") or [])
                self.board.set_status(c["item_id"], self.cfg["blocked_status"],
                                      why="Blocked: needs Amnon — merge gate: " + reasons)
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

    # ---- auto-merge (#29): gates pass -> merge; the listed exceptions wait for the owner ----
    ESCALATE_LABELS = ("risk:high", "plan-approval")
    ESCALATE_PATHS = ("GearMeter.toc", "tools/deploy*", "tools/*.ps1")
    # Source that a Light (dark-slice), non-hard card may merge without the owner, after an Opus review APPROVE.
    LIGHT_OK_PATHS = ("GearMeter.lua",)
    OPUS_REVIEW_MODEL = "opus"

    def _escalations(self, cs, card, url):
        """Reasons this card must not auto-merge; empty list = no human step. Unreadable input escalates.
        Sets cs["opus_review"] when the diff touches LIGHT_OK_PATHS on a Light, non-hard card: the caller
        must then see an Opus reviewer APPROVE (_opus_approved) before merging."""
        why = []
        cs["opus_review"] = False
        if not (url or "").rstrip("/").rsplit("/", 1)[-1].isdigit():
            why.append("no PR number in %r" % (url,))
        if cs.get("tier") == "hard":
            why.append("tier hard")
        data = self.gh_json(["issue", "view", str(cs["number"]), "--repo", self.cfg["repo"], "--json", "labels"], None)
        if data is None:
            why.append("could not read card labels")
        for l in (data or {}).get("labels") or []:
            if l.get("name") in self.ESCALATE_LABELS:
                why.append("label " + l["name"])
        info = self.gh_json(["pr", "view", url, "--repo", self.cfg["repo"], "--json", "files"], None)
        if info is None:
            why.append("could not read the PR diff")
        paths = [f.get("path") or "" for f in (info or {}).get("files") or []]
        hot = [p for p in paths if any(fnmatch.fnmatchcase(p, g) for g in self.ESCALATE_PATHS)]
        if hot:
            why.append("diff touches player-visible/deploy files: " + ", ".join(hot))
        lua = [p for p in paths if any(fnmatch.fnmatchcase(p, g) for g in self.LIGHT_OK_PATHS)]
        if lua:
            level = (card or {}).get("level") or cs.get("level")
            if not level:
                why.append("card level unreadable; diff touches " + ", ".join(lua))
            elif level != "light":
                why.append("level %s; diff touches %s" % (level, ", ".join(lua)))
            elif cs.get("tier") == "hard":
                why.append("tier hard; diff touches " + ", ".join(lua))
            else:
                cs["opus_review"] = True
        scope = [s.rstrip("/") for s in cs.get("scope") or []]
        out = [p for p in paths if not any(p == s or p.startswith(s + "/") for s in scope)]
        if out:
            why.append("diff outside Scope: " + ", ".join(out))
        if cs.get("escalate"):
            why.append("reviewer ESCALATE: " + cs["escalate"])
        return why

    def _opus_approved(self, cs):
        """True when the latest finished reviewer run approved on the architect's model (Opus)."""
        done = [e for e in cs.get("history") or [] if e.get("stage") == "reviewer" and e.get("outcome") != "running"]
        return bool(done) and done[-1].get("model") == self.OPUS_REVIEW_MODEL \
            and str(done[-1].get("verdict") or "").startswith("APPROVE")

    def _opus_review_round(self, cs, card, url):
        """Light card touching LIGHT_OK_PATHS whose approval came from a lower model: one more review round
        on Opus (same strictness) before auto-merge. Later reviewer rounds on this card stay on Opus."""
        cs.update(active=True, review_model=self.OPUS_REVIEW_MODEL, round=cs["round"] + 1, attempts=0,
                  findings="", merge_pr=None)
        self.ledger("opus_review", card=cs["number"], url=url)
        self.say(cs["number"], "PR %s touches GearMeter.lua on a Light card: running one more review round "
                 "on %s before auto-merge." % (url, self.OPUS_REVIEW_MODEL))
        self._start(cs, card, "reviewer")

    def _escalate(self, cs, card, url, why):
        """Awaiting approval + one comment saying why. Drag to Done stays the manual merge override."""
        cs["merge_pr"] = None
        self._remember_session(cs, card)  # comments after the run resume this session (poller_resume)
        self.board.set_status(card["item_id"], "Awaiting approval",
                              why="Awaiting approval: needs Amnon — " + "; ".join(why))
        self.say(cs["number"], "PR ready for review: %s. Not auto-merging: %s" % (url, "; ".join(why)), mention=True)
        self.ledger("escalated", card=cs["number"], url=url, why=why)

    def _auto_merge(self, by_num, flags):
        """One pending PR per tick, so merges are serial. Waits for CI; red CI is a builder fix round."""
        if flags.get("stop_all"):
            return
        for n, cs in sorted((int(k), v) for k, v in self.state["cards"].items()):
            pr = cs.get("merge_pr")
            if not pr or cs.get("active"):
                continue
            card = by_num.get(n)
            if card is None or card.get("status") != "In progress":
                cs["merge_pr"] = None  # dragged elsewhere: the human took over
                continue
            try:
                self._auto_merge_one(cs, card, pr)
            except Exception as e:
                self.ledger("error", card=n, error=repr(e)[:300])
                self._merge_fail(cs, card, "error: %r" % (e,))
            return

    def _merge_fail(self, cs, card, why):
        cs["merge_fails"] = cs.get("merge_fails", 0) + 1
        self.ledger("merge_failed", card=cs["number"], pr=cs["merge_pr"], detail=why[:200])
        if cs["merge_fails"] >= 2:
            self._escalate(cs, card, cs.get("pr_url"), ["merge failed twice: " + why[:200]])

    def _base_current(self, pr, repo):
        """True only when the PR's base commit is the base branch's current head and GitHub reports a
        clean state. BEHIND is only reported under branch protection, and UNKNOWN means still computing,
        so anything but CLEAN/HAS_HOOKS (or an unreadable answer) counts as moved."""
        try:
            rc, out = self.deps.gh(["pr", "view", str(pr), "--repo", repo, "--json",
                                    "mergeStateStatus,baseRefOid,baseRefName"])
            if rc != 0:
                return False
            d = json.loads(out)
            if d.get("mergeStateStatus") not in ("CLEAN", "HAS_HOOKS") or not d.get("baseRefOid"):
                return False
            rc, head = self.deps.gh(["api", "repos/%s/commits/%s" % (repo, d.get("baseRefName") or "main"),
                                     "--jq", ".sha"])
            return rc == 0 and head.strip() == d["baseRefOid"]
        except (ValueError, AttributeError, TypeError):
            return False

    def _auto_merge_one(self, cs, card, pr):
        n, repo = cs["number"], self.cfg["repo"]
        rc, out = self.deps.gate(pr, self.cfg["gate_repo"] or POLLER_ROOT)
        try:
            d = json.loads(out.strip().splitlines()[-1]) if rc == 0 else None
        except (ValueError, IndexError):
            d = None
        if not d or d.get("action") not in ("merge", "blocked", "wait"):
            self.ledger("merge_gate_failed", card=n, pr=pr, detail=str(out)[-200:])
            return self._merge_fail(cs, card, "gate output unusable")
        if d["action"] == "blocked":
            return self._escalate(cs, card, cs.get("pr_url"), ["merge gate: " + "; ".join(d.get("reasons") or [])])
        if d["action"] == "wait":
            if d.get("ci") != "red":
                return  # pending: retry next tick
            cs["ci_fails"] = cs.get("ci_fails", 0) + 1
            if cs["ci_fails"] >= 2:
                return self._escalate(cs, card, cs.get("pr_url"), ["CI failed twice"])
            if cs["round"] >= self.cfg["max_rounds"]:
                return self._block(cs, card, "CI red after %d rounds" % cs["round"])
            cs.update(merge_pr=None, active=True, round=cs["round"] + 1, attempts=0,
                      findings="CI checks failed on the PR (%s). Fix the failing checks." % cs.get("pr_url"))
            self.ledger("ci_red", card=n, pr=pr)
            return self._start(cs, card, "builder")
        if not self._base_current(pr, repo):  # main moved since the proof: no queue yet, so a human rebases and re-runs the suite
            return self._escalate(cs, card, cs.get("pr_url"), ["main moved since the proof (or state unreadable); rebase and re-run the suite"])
        rc, out = self.deps.gh(["pr", "merge", str(pr), "--repo", repo, "--merge", "--delete-branch"])
        if rc != 0:
            return self._merge_fail(cs, card, str(out)[-200:])
        self.deps.gh(["issue", "close", str(n), "--repo", repo])
        self.board.set_status(card["item_id"], self.cfg["done_status"], why="Done: PR #%s merged" % pr)
        self.ledger("auto_merged", card=n, pr=pr)
        self._clear_session(card)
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
            self.board.set_status(card["item_id"], "Blocked", why="Blocked: needs Amnon — stopped by stop-all")
            self.say(cs["number"], "stopped by stop-all; drag to Ready to rerun", mention=True)
        elif not cs.get("stopped") and card and card.get("status") == "In progress":
            # The worker reported a stop nobody here asked for: don't leave the card looking alive.
            self.board.set_status(card["item_id"], "Blocked", why="Blocked: stalled — run stopped outside the poller")
            self.say(cs["number"], "the run was stopped outside the poller; drag to Ready to rerun", mention=True)
