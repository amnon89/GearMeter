"""Poller handler group: stage pipeline (collect, record, advance, fail, block, publish, start)."""
import os
import re
import shlex
import sys
import uuid

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import policy as P  # noqa: E402
import worker as W  # noqa: E402
from poller_comments import GIT_NOHOOKS, iso  # noqa: E402

AGENT = {"builder": "builder", "reviewer": "reviewer", "proof": "runner"}


class StagesMixin:
    def _collect(self, by_num, flags):
        for n, cs in self.active().items():
            r = W.read_result(self.cfg["job_dir"], n, cs["stage"])
            if not r or r.get("attempt_id") != cs.get("attempt_id"):
                continue
            card = by_num.get(n)
            self.guard(cs, card, self._collect_one, cs, card, r)
        if self._auto():  # no tick hook of its own: runs after collecting, before claiming
            self._auto_merge(by_num, flags)

    def _auto(self):
        return self.cfg.get("auto_merge", True)  # default on; poller.json can switch it off

    def _collect_one(self, cs, card, r):
        self._record(cs, r)
        if cs.get("stopped") or r.get("outcome") == "stopped":
            return self._finish(cs, card, "stopped")
        if card is None:
            return self._finish(cs, None, "gone")
        self._advance(cs, card, r)

    def _record(self, cs, r):
        cli = r.get("cli") or {}
        tokens = int(P.set_tokens(cli.get("usage"), cs["model"] if cs["model"] in self.pol["weights"] else "sonnet",
                                  self.pol))
        sid = self.deps.progress.session_id_from_stream(self._stream(cs["number"], cs["stage"])) \
            or cs.get("session_id")
        cs["tokens"] = cs.get("tokens", 0) + tokens
        self.state["spend"].append([self.now, tokens])
        ent = self._running(cs)
        if ent is None:
            ent = self._new_entry(cs, cs["stage"], cs["model"], None)
        ent.update(outcome=r.get("outcome") or "ok", tokens=tokens, session_id=sid or ent.get("session_id"),
                   ended_ts=self.now, verdict=(r.get("result_line") or "").replace("RESULT: ", "") or None,
                   head_sha=r.get("head_sha"))
        self.ledger("stage_done", card=cs["number"], stage=cs["stage"], round=cs["round"],
                    outcome=r.get("outcome"), tokens=tokens, classify=r.get("classify"))

    @staticmethod
    def _running(cs):
        for e in reversed(cs["history"]):
            if e.get("outcome") == "running":
                return e
        return None

    def _new_entry(self, cs, stage, model, effort):
        e = {"stage": stage, "round": cs["round"], "model": model, "effort": effort, "outcome": "running",
             "session_id": None, "tokens": None, "budget": P.attempt_budget(cs, self.pol),
             "started_ts": self.now, "ended_ts": None, "verdict": None, "attempt_id": cs.get("attempt_id")}
        cs["history"].append(e)
        return e

    # ---- pipeline ----
    def _advance(self, cs, card, r):
        stage = cs["stage"]
        if stage == "reviewer":
            # The worker's classify wants RESULT: DONE; for reviews only infrastructure errors matter.
            cls, detail = P.classify(r.get("cli"), "RESULT: DONE", True)
        else:
            cls, detail = (r.get("classify") or P.classify(r.get("cli"), r.get("result_line"),
                                                             r.get("verify_exit") == 0))
        if cls != "ok":
            return self._failed(cs, card, cls, detail or r.get("error") or "")
        if stage == "reviewer":
            verdict = (r.get("result_line") or "").strip()
            if verdict.startswith("RESULT: APPROVE"):
                cs["attempts"] = 0
                cs["findings"] = ""
                m = re.search(r"^\s*ESCALATE:\s*(.+?)\s*$", str((r.get("cli") or {}).get("result") or ""), re.M)
                cs["escalate"] = m.group(1) if m else ""
                return self._start(cs, card, "proof")
            if verdict.startswith("RESULT: CHANGES"):
                if cs["round"] >= self.cfg["max_rounds"]:
                    return self._block(cs, card, "reviewer still asks for changes after %d rounds" % cs["round"])
                cs["round"] += 1
                cs["attempts"] = 0
                cs["findings"] = str((r.get("cli") or {}).get("result") or "")
                return self._start(cs, card, "builder")
            return self._failed(cs, card, "fail", "reviewer gave no APPROVE/CHANGES verdict: %r" % verdict)
        cs["attempts"] = 0
        if cs["tokens"] > self.pol["per_card_all_attempts_mult"] * cs["est_tokens"]:
            return self._block(cs, card, "token budget for this card is used up (%d tokens)" % cs["tokens"])
        if stage == "builder":
            return self._start(cs, card, "reviewer")
        return self._publish(cs, card, r)

    def _failed(self, cs, card, cls, detail):
        view = dict(card or {}, number=cs["number"], model=cs["model"], effort=cs["effort"],
                    attempts=cs.get("attempts", 0), escalated=cs.get("escalated", False),
                    tier=cs["tier"], type=(card or {}).get("type"), est_tokens=cs["est_tokens"])
        nxt = P.next_attempt(view, cls, self.pol)
        act = nxt["action"]
        self.ledger("failure", card=cs["number"], stage=cs["stage"], cls=cls, action=act, detail=str(detail)[:300])
        if act in ("requeue", "pause_all"):
            mins = self.cfg["quota_pause_min"] if cls == "quota" else (
                self.cfg["auth_pause_min"] if act == "pause_all" else nxt["pause_min"])
            self.state["quota_until"] = max(self.state["quota_until"], self.now + mins * 60)
            self.state["top_hint"] = cs["number"]
            cs["active"] = False
            if card:
                self.board.set_status(card["item_id"], "Ready", why="Waiting: %s pause until %s"
                                      % (cls, iso(self.state["quota_until"])))
            self.say(cs["number"], "%s: card back to Ready, claiming paused until %s. %s"
                     % (cls, iso(self.state["quota_until"]), str(detail)[:300]), mention=True)
            return
        if act == "block" or act == "poison":
            short = ("%s asked — %s" % (cs["stage"], str(detail)[:80]) if cls == "blocked"
                     else "%s — %s" % (cls, str(detail)[:80]))
            return self._block(cs, card, "%s (%s): %s" % (cls, act, str(detail)[:500]), short)
        if cs["stage"] != "builder":  # escalation is for the builder; reviewer/proof retry once, same model
            cs["attempts"] = cs.get("attempts", 0) + 1
            if cs["attempts"] >= 2:
                return self._block(cs, card, "stage %s failed twice: %s" % (cs["stage"], str(detail)[:400]))
            return self._start(cs, card, cs["stage"])
        cs["attempts"] = nxt["attempts"]
        if act == "escalate":
            self.ledger("escalation", card=cs["number"], frm=cs["model"], to=nxt["model"], stage=cs["stage"])
            self.say(cs["number"], "two failed attempts at stage %s: escalating %s -> %s. Last failure: %s"
                     % (cs["stage"], cs["model"], nxt["model"], str(detail)[:300]), mention=True)
            cs["model"], cs["effort"], cs["escalated"] = nxt["model"], nxt["effort"], True
        self._start(cs, card, cs["stage"])

    def _block(self, cs, card, why, short=None):
        cs["active"] = False
        if card:
            self.board.set_status(card["item_id"], "Blocked",
                                  why="Blocked: " + (short or "stalled / budget / failed — " + why))
        self.say(cs["number"], "blocked: " + why, mention=True)
        self.ledger("blocked", card=cs["number"], why=why[:300])

    def _publish(self, cs, card, r):
        n, branch = cs["number"], cs["branch"]
        git = self.deps.git
        src = self.cfg["source_repo"]
        steps = [("fetch", ["-c", "safe.directory=" + self.cfg["agent_repo"]] + GIT_NOHOOKS
                  + ["fetch", self.cfg["agent_repo"], branch]),
                 ("push", GIT_NOHOOKS + ["push", "origin", "FETCH_HEAD:refs/heads/" + branch])]
        for name, argv in steps:
            rc, out = git(argv, src)
            if rc != 0:
                return self._failed(cs, card, "fail", "git %s failed: %s" % (name, str(out)[-300:]))
        url = None
        prs = self.gh_json(["pr", "list", "--repo", self.cfg["repo"], "--head", branch, "--state", "open",
                            "--json", "url"], [])
        if prs:
            url = prs[0].get("url")
        else:
            rc, out = self.deps.gh(["pr", "create", "--repo", self.cfg["repo"], "--head", branch,
                                    "--base", self.cfg["base_branch"], "--title", "%s (#%d)" % (card["title"], n),
                                    "--body", "Card #%d (Light pipeline, %d review round(s)).\n\nCloses #%d" % (n, cs["round"], n)])
            if rc != 0:
                return self._failed(cs, card, "fail", "gh pr create failed: " + str(out)[-300:])
            url = (out or "").strip().splitlines()[-1] if (out or "").strip() else ""
        cs["active"] = False
        cs["pr_url"] = url
        self.ledger("pr", card=n, branch=branch, url=url, head_sha=r.get("head_sha"))
        why = self._escalations(cs, card, url) if self._auto() else ["auto_merge is off"]
        if why:
            return self._escalate(cs, card, url, why)
        cs.update(merge_pr=int(url.rstrip("/").rsplit("/", 1)[1]), merge_fails=0,
                  ci_fails=cs.get("ci_fails", 0))  # CI failures count across fix rounds
        self.say(n, "PR opened, auto-merging once CI passes: %s" % url)

    # ---- stage start ----
    def prompt(self, cs, card, stage):
        head = "Card #%d: %s\n\nGoal: %s\nScope: %s\nAcceptance: %s\n" % (
            cs["number"], card.get("title", ""), cs["goal"], ", ".join(cs["scope"]), cs["acceptance"])
        body = (card.get("body") or cs.get("body") or "").strip()
        if body:
            head += "\nCard details (issue body):\n%s\n" % body
        if stage == "builder":
            p = head + "\nYou are the builder. Follow CLAUDE.md. Add a regression test, run the acceptance command, " \
                       "and commit nothing outside the scope.\n" \
                       "Run Python only as %s (CLAUDE.md's C:/Users/Amnon path is not readable here), one plain " \
                       "command per call: no pipes, no chaining, no redirects. Baseline: run tests/run_all.py once first.\n" \
                       % self.cfg["agent_python"]
            if cs.get("findings"):
                p += "\nReviewer findings from the previous round (fix these):\n%s\n" % cs["findings"]
            if cs.get("new_comments"):
                p += "\nComments from %s since the last run:\n%s\n" % (
                    self.cfg["owner"], "\n---\n".join(cs["new_comments"]))
            return p + "\nEnd your answer with one line: RESULT: DONE, or RESULT: BLOCKED <question>.\n"
        if stage == "reviewer":
            return head + "\nYou are the reviewer (round %d). Review the branch diff against the base for correctness, " \
                          "scope and tests. Do not edit files. List findings, then end with exactly one line: " \
                          "RESULT: APPROVE or RESULT: CHANGES. If you approve but a human should look before merge, " \
                          "add a line 'ESCALATE: <reason>' before the RESULT line.\n" % cs["round"]
        return head + "\nRun the acceptance command once and report. Do not edit files. End with one line: RESULT: DONE.\n"

    def _accept_cmd(self, acceptance):
        argv = shlex.split(acceptance)
        if argv and argv[0] in ("python", "python3"):
            argv[0] = self.cfg["agent_python"]
        return argv

    def _start(self, cs, card, stage):
        cs["stage"] = stage
        if stage == "builder":
            model, effort = cs["model"], cs["effort"]
        elif stage == "reviewer":
            model, effort = self.cfg["reviewer_model"], self.cfg["reviewer_effort"]
        else:
            model, effort = self.cfg["runner_model"], self.cfg["runner_effort"]
        suite = [self.cfg["agent_python"], "tests/run_all.py"]
        verify = self._accept_cmd(cs["acceptance"]) if stage == "proof" else suite
        job = {"card": cs["number"], "slug": cs["slug"], "stage": stage, "agent": AGENT[stage],
               "model": model, "effort": effort, "prompt": self.prompt(cs, card, stage),
               "base_bundle": cs["bundle"], "base_ref": "refs/remotes/origin/" + self.cfg["base_branch"],
               "max_budget_usd": self.cfg["max_budget_usd"], "timeout_s": self.cfg["timeout_s"],
               "max_turns": self.cfg["max_turns"], "verify_cmd": verify, "repo": self.cfg["agent_repo"],
               "attempt_id": uuid.uuid4().hex}
        while self._running(cs):  # a stage that never produced a result (stale claim, push failure)
            self._running(cs).update(outcome="failed", ended_ts=self.now)
        # State first, then the job: a crash in between leaves an attempt id the resume check can republish.
        cs.update(attempt_id=job["attempt_id"], stall_notified=False, last_sig=None, last_change_ts=None)
        self._new_entry(cs, stage, model, effort)
        self._save_state()
        W.write_job(self.cfg["job_dir"], job)
        self.ledger("stage_start", card=cs["number"], stage=stage, round=cs["round"], model=model,
                    attempt_id=job["attempt_id"])
        item_id = (card or {}).get("item_id") or cs.get("item_id")
        if item_id:
            try:  # Why is cosmetic: a board error must not break stage start
                self.board.set_why(item_id, "In progress: %s round %s" % (stage, cs["round"]))
            except Exception as e:
                self.ledger("error", card=cs["number"], error="set_why: " + repr(e)[:200])
