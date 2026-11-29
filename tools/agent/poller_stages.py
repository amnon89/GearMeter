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

sys.path.insert(0, os.path.join(HERE, "..", "ci"))
import gates as G  # noqa: E402  (protected-path globs: one source of truth)

AGENT = {"builder": "builder", "reviewer": "reviewer", "proof": "runner", "architect": "architect"}
ARCH_DEFAULTS = {"architect_model": "opus", "architect_effort": "medium", "architect_max_answers": 2}


class StagesMixin:
    def _collect(self, by_num, flags):
        for n, cs in self.active().items():
            if cs.get("waiting_scope"):  # architect answered, its SCOPE+ is waiting for a free lock
                self.guard(cs, by_num.get(n), self._retry_scope, cs, by_num.get(n))
                continue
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
        wmodel = self._acfg("architect_model") if cs["stage"] == "architect" else cs["model"]  # Opus weight
        tokens = int(P.set_tokens(cli.get("usage"), wmodel if wmodel in self.pol["weights"] else "sonnet", self.pol))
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
        if stage == "architect":
            return self._architect_done(cs, card, r)
        if stage == "reviewer":
            # The worker's classify wants RESULT: DONE; for reviews only infrastructure errors matter.
            cls, detail = P.classify(r.get("cli"), "RESULT: DONE", True)
        else:
            cls, detail = (r.get("classify") or P.classify(r.get("cli"), r.get("result_line"),
                                                             r.get("verify_exit") == 0))
        if cls == "blocked" and stage == "builder":
            return self._blocked(cs, card, detail, r)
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
                self.board.set_status(card["item_id"], "Ready")
            self.say(cs["number"], "%s: card back to Ready, claiming paused until %s. %s"
                     % (cls, iso(self.state["quota_until"]), str(detail)[:300]), mention=True)
            return
        if act == "block" or act == "poison":
            return self._block(cs, card, "%s (%s): %s" % (cls, act, str(detail)[:500]))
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

    # ---- architect: answers a blocked builder through the card ----
    def _acfg(self, key):
        return self.cfg.get(key, ARCH_DEFAULTS[key])

    def _arch_sync(self, cs):
        m = self.state.setdefault("architect", {}).get(str(cs["number"]))
        if m and "architect_answers" not in cs:
            cs["architect_answers"], cs["architect_qa"] = m["answers"], list(m["qa"])
        cs.setdefault("architect_answers", 0)
        cs.setdefault("architect_qa", [])

    def _arch_save(self, cs):
        self.state.setdefault("architect", {})[str(cs["number"])] = {
            "answers": cs["architect_answers"], "qa": list(cs["architect_qa"])}

    @staticmethod
    def _qa_text(cs):
        return "\n".join("%d. Q: %s\n   A: %s" % (i, q["q"], q["a"]) for i, q in enumerate(cs["architect_qa"], 1))

    @staticmethod
    def _norm_q(s):
        return " ".join(str(s).lower().split())

    def _blocked(self, cs, card, question, r):
        cs["attempts"] = 0
        if cs["tokens"] > self.pol["per_card_all_attempts_mult"] * cs["est_tokens"]:
            return self._block(cs, card, "token budget for this card is used up (%d tokens)" % cs["tokens"])
        self._arch_sync(cs)
        q = self._norm_q(question)
        if cs["architect_answers"] >= self._acfg("architect_max_answers"):
            return self._escalate_architect(cs, card, question, "cap")
        if q and any(self._norm_q(x["q"]) and (q in self._norm_q(x["q"]) or self._norm_q(x["q"]) in q)
                     for x in cs["architect_qa"]):
            return self._escalate_architect(cs, card, question, "repeat")
        cs.update(question=question, builder_head=r.get("head_sha"),
                  last_summary=str((r.get("cli") or {}).get("result") or "")[-3000:],
                  recent_comments=[str(c.get("body") or "")[:1500] for c in self.comments_of(cs["number"])[-8:]])
        self._start(cs, card, "architect")

    def _escalate_architect(self, cs, card, question, reason, detail=""):
        cs["active"] = False
        cs.pop("waiting_scope", None)
        if card:
            self.board.set_status(card["item_id"], "Blocked")
        body = "needs you: %s" % question
        if detail:
            body += "\n\n(%s)" % detail
        if cs.get("architect_qa"):
            body += "\n\nEarlier architect answers:\n%s" % self._qa_text(cs)
        self.say(cs["number"], body, mention=True)
        self.ledger("architect_escalate", card=cs["number"], reason=reason, why=str(question)[:300])

    def _architect_done(self, cs, card, r):
        question = cs.get("question", "")
        cls, detail = P.classify(r.get("cli"), "RESULT: DONE", True)  # only infrastructure errors matter here
        if cs["tokens"] > self.pol["per_card_all_attempts_mult"] * cs["est_tokens"]:
            return self._block(cs, card, "token budget for this card is used up (%d tokens)" % cs["tokens"])
        if cls in ("quota", "transient", "auth"):
            return self._failed(cs, card, cls, detail or r.get("error") or "")
        problem = None
        text = str((r.get("cli") or {}).get("result") or "")
        results = [l.strip() for l in text.splitlines() if l.strip().startswith("RESULT")]
        line = (r.get("result_line") or "").strip()
        head, base = r.get("head_sha"), cs.get("builder_head")
        if cls != "ok":
            problem = "architect run failed: %s" % (detail or r.get("error") or cls)
        elif head and base and head != base:
            problem = "architect edited the branch (head %s -> %s)" % (base[:8], head[:8])
        elif len(results) != 1 or results[0] != line:
            problem = "architect result line missing or not unique: %r" % line
        elif line.startswith("RESULT: NEEDS_AMNON") and line[len("RESULT: NEEDS_AMNON"):].strip():
            self._arch_sync(cs)
            return self._escalate_architect(cs, card, line[len("RESULT: NEEDS_AMNON"):].strip(), "architect")
        elif line.startswith("RESULT: ANSWER"):
            body = [l for l in text.splitlines() if not l.strip().startswith(("RESULT", "SCOPE+:"))]
            answer = "\n".join(body + [line[len("RESULT: ANSWER"):]]).strip()
            if answer:
                m = re.search(r"^\s*SCOPE\+:\s*(.+?)\s*$", text, re.M)
                add = [u.strip() for u in m.group(1).split(",") if u.strip()] if m else []
                return self._answered(cs, card, question, answer, add)
            problem = "architect answered with no text"
        else:
            problem = "architect result is not ANSWER or NEEDS_AMNON: %r" % line
        self._arch_sync(cs)
        cs["architect_answers"] += 1  # a failed run uses one of the card's answers
        self._arch_save(cs)
        return self._escalate_architect(cs, card, question, "failed", problem)

    def _answered(self, cs, card, question, answer, add):
        add = [u for u in add if u not in cs["scope"]]
        bad = [u for u in add if P._scope_unit(u, self.pol["lock_units"])[1] or G.protected_hits([u])]
        if bad:
            return self._escalate_architect(cs, card, question, "architect",
                                            "the architect's answer needs Scope the poller won't add: " + ", ".join(bad))
        cs["pending_answer"] = {"q": question, "a": answer, "add": add}
        self._retry_scope(cs, card)

    def _retry_scope(self, cs, card):
        pend = cs["pending_answer"]
        if cs.get("stopped"):
            cs.pop("waiting_scope", None)
            return self._finish(cs, card, "stopped")
        if card is None:
            return self._finish(cs, None, "gone")
        others = [o.get("scope") or [] for n, o in self.active(True).items() if n != cs["number"]]
        if pend["add"] and any(P._scopes_overlap(pend["add"], o, self.pol["lock_units"]) for o in others):
            cs["waiting_scope"] = True  # no mention, no added count: retried every tick
            return
        cs.pop("waiting_scope", None)
        if pend["add"]:
            cs["scope"] = list(cs["scope"]) + pend["add"]
            self.board.set_field(card["item_id"], "scope", ", ".join(cs["scope"]))
        self._arch_sync(cs)
        cs["architect_answers"] += 1
        cs["architect_qa"].append({"q": pend["q"], "a": pend["a"]})
        self._arch_save(cs)
        cs.pop("pending_answer", None)
        self.say(cs["number"], "Architect (answer %d/%d):\n%s" % (
            cs["architect_answers"], self._acfg("architect_max_answers"), pend["a"]))
        self.ledger("architect_answer", card=cs["number"], n=cs["architect_answers"])
        self._start(cs, card, "builder")

    def _block(self, cs, card, why):
        cs["active"] = False
        if card:
            self.board.set_status(card["item_id"], "Blocked")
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
            if cs.get("architect_qa"):
                p += "\nArchitect answers (binding):\n%s\n" % self._qa_text(cs)
            if cs.get("findings"):
                p += "\nReviewer findings from the previous round (fix these):\n%s\n" % cs["findings"]
            if cs.get("new_comments"):
                p += "\nComments from %s since the last run:\n%s\n" % (
                    self.cfg["owner"], "\n---\n".join(cs["new_comments"]))
            return p + "\nEnd your answer with one line: RESULT: DONE, or RESULT: BLOCKED <question>.\n"
        if stage == "architect":
            p = head + "\nTier: %s. CLAUDE.md applies.\n" % cs.get("tier")
            if cs.get("recent_comments"):
                p += "\nRecent comments on the card:\n%s\n" % "\n---\n".join(cs["recent_comments"])
            if cs.get("architect_qa"):
                p += "\nEarlier architect Q/A on this card:\n%s\n" % self._qa_text(cs)
            p += "\nThe builder is blocked and asks:\n%s\n" % cs.get("question", "")
            p += "\nBuilder's last summary:\n%s\n" % cs.get("last_summary", "")
            p += "\nBranch diff so far: run `git diff refs/remotes/origin/main` in the worktree.\n"
            return p + (
                "\nYou are the architect. Answer the question. Read-only: no file edits, no commits.\n"
                "End with exactly one of:\n"
                "RESULT: ANSWER (put the answer text above that line; optionally one line "
                "'SCOPE+: <comma-separated lock units>' to add files to the card's Scope)\n"
                "RESULT: NEEDS_AMNON <question with your recommended default>\n"
                "Choose NEEDS_AMNON, never ANSWER, when the answer would: widen a non-hard card into Hard-tier "
                "code (CLAUDE.md 'Hard tier'), change the card's tier or level, touch a protected path or "
                "weights, need a commit/push/deploy approval, or depend on a product decision the card "
                "doesn't settle.\n")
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
        self._arch_sync(cs)  # a re-claimed card starts from a fresh cs: restore its architect history
        if stage == "builder":
            model, effort = cs["model"], cs["effort"]
        elif stage == "architect":
            model, effort = self._acfg("architect_model"), self._acfg("architect_effort")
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
