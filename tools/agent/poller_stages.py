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

AGENT = {"plan": "builder", "builder": "builder", "reviewer": "reviewer", "proof": "runner", "architect": "architect"}
ARCH_DEFAULTS = {"architect_model": "opus", "architect_effort": "medium", "architect_max_answers": 2}
PLAN_MARKER = "<!-- gm-agent plan -->"
PLAN_LABEL, APPROVED_LABEL = "plan-approval", "approved"
AWAITING = "Awaiting approval"
REPO_ROOT = os.path.dirname(os.path.dirname(HERE))


def implied_tests(scope, root):
    """Files under tests/ whose text names a non-test Scope file's module basename (plain text search, no
    imports). Files already in Scope are excluded. Implied tests never join the scope lock."""
    scoped = {s.replace("\\", "/").strip() for s in scope or [] if s and s.strip()}
    names = set()
    for s in scoped:
        if s.startswith("tests/"):
            continue
        base = os.path.splitext(os.path.basename(s))[0]
        if base:
            names.add(base)
    if not names:
        return []
    pats = [re.compile(r"(?<![A-Za-z0-9_])%s(?![A-Za-z0-9_])" % re.escape(n)) for n in names]
    out = []
    tdir = os.path.join(root, "tests")
    for dp, dns, fns in os.walk(tdir):
        dns[:] = [d for d in dns if d != "__pycache__"]
        for fn in fns:
            full = os.path.join(dp, fn)
            rel = os.path.relpath(full, root).replace("\\", "/")
            if rel in scoped:
                continue
            try:
                with open(full, encoding="utf-8", errors="ignore") as f:
                    text = f.read()
            except OSError:
                continue
            if any(p.search(text) for p in pats):
                out.append(rel)
    return sorted(out)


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
        elif stage == "plan":
            # Planning edits nothing, so the suite says nothing about it: a red or flaky suite must not fail it.
            cls, detail = P.classify(r.get("cli"), r.get("result_line"), True)
        else:
            cls, detail = (r.get("classify") or P.classify(r.get("cli"), r.get("result_line"),
                                                             r.get("verify_exit") == 0, r.get("verify_exit"),
                                                             r.get("test_tail")))
        if cls == "blocked" and stage != "reviewer" and r.get("result_tail"):
            # The question may continue past the RESULT line (bullets after it): use the whole tail,
            # cut after the last BLOCKED token on its first line (prose may precede it).
            tail = str(r["result_tail"]).strip()
            first, _, rest = tail.partition("\n")
            cut = first.rfind("RESULT: BLOCKED")
            if cut >= 0:
                tail = (first[cut + len("RESULT: BLOCKED"):] + ("\n" + rest if rest else "")).strip()
            detail = tail or detail
        if cls == "blocked" and stage == "builder":
            return self._blocked(cs, card, detail, r)
        if not (cls == "transient" and str(detail).startswith(P.VERIFY_INFRA)):
            self._vt_clear(cs, stage)  # only consecutive verify infra errors on a stage count toward blocking
        if cls != "ok":
            return self._failed(cs, card, cls, detail or r.get("error") or "", r)
        if stage == "plan":
            return self._plan_posted(cs, card, r)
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
            res = [l.strip() for l in str((r.get("cli") or {}).get("result") or "").splitlines()
                   if l.strip() and not l.strip().startswith("RESULT:")]
            cs["builder_result"] = (res[-1] if res else "")[:300]
            return self._start(cs, card, "reviewer")
        return self._publish(cs, card, r)

    def _vt_clear(self, cs, stage):
        vt = self.state.get("verify_transient") or {}
        seen = vt.get(str(cs["number"])) or []
        if stage in seen:
            seen.remove(stage)
        if not seen:
            vt.pop(str(cs["number"]), None)

    @staticmethod
    def _verify_info(r):
        """Verify exit and the last 3 lines of its output, for Blocked/poison comments; "" without a verify."""
        if not r or (r.get("verify_exit") is None and not r.get("test_tail")):
            return ""
        return "\n\nverify exit: %s\n```\n%s\n```" % (r.get("verify_exit"), P.tail_lines(r.get("test_tail"), 3))

    def _failed(self, cs, card, cls, detail, r=None):
        view = dict(card or {}, number=cs["number"], model=cs["model"], effort=cs["effort"],
                    attempts=cs.get("attempts", 0), escalated=cs.get("escalated", False),
                    tier=cs["tier"], type=(card or {}).get("type"), est_tokens=cs["est_tokens"])
        nxt = P.next_attempt(view, cls, self.pol)
        act = nxt["action"]
        self.ledger("failure", card=cs["number"], stage=cs["stage"], cls=cls, action=act, detail=str(detail)[:300])
        vinfo = self._verify_info(r)
        if cls == "transient" and str(detail).startswith(P.VERIFY_INFRA):
            # Kept in state, not cs: a requeued card is re-claimed with a fresh cs.
            seen = self.state.setdefault("verify_transient", {}).setdefault(str(cs["number"]), [])
            if cs["stage"] in seen:
                # Second verify infra error in a row on this stage: a human has to look, but it's not the card's fault.
                self._vt_clear(cs, cs["stage"])
                return self._block(cs, card, "verify could not run twice at stage %s: %s%s"
                                   % (cs["stage"], detail, vinfo), "transient — %s" % str(detail)[:80])
            seen.append(cs["stage"])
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
            full = str(detail) if cls == "blocked" else str(detail)[:500]
            return self._block(cs, card, "%s (%s): %s%s" % (cls, act, full, vinfo), short)
        if cs["stage"] != "builder":  # escalation is for the builder; reviewer/proof retry once, same model
            cs["attempts"] = cs.get("attempts", 0) + 1
            if cs["attempts"] >= 2:
                return self._block(cs, card, "stage %s failed twice: %s%s" % (cs["stage"], str(detail)[:400], vinfo))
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
            self.board.set_status(card["item_id"], "Blocked",
                                  why="Blocked: builder asked — %s" % str(question)[:80])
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

    def _block(self, cs, card, why, short=None):
        cs["active"] = False
        self._remember_session(cs, card)  # comments after the run resume this session (poller_resume)
        if card:
            self.board.set_status(card["item_id"], "Blocked",
                                  why="Blocked: " + (short or "stalled / budget / failed — " + why))
        self.say(cs["number"], "blocked: " + why, mention=True)
        self.ledger("blocked", card=cs["number"], why=why[:300])

    def _pr_body(self, cs, card, r):
        """What / how / why / verification from data the run already has; gaps read `(not recorded)`."""
        nr = "(not recorded)"
        n = cs["number"]
        card = card or {}
        level = str(card.get("level") or cs.get("level") or "").strip()
        goal = str(card.get("goal") or cs.get("goal") or "").strip() or nr
        result = str(cs.get("builder_result") or "").strip() or nr
        title = str(card.get("title") or "").strip() or nr
        stat = ""
        try:
            rc, out = self.deps.git(GIT_NOHOOKS + ["diff", "--stat", "origin/%s...FETCH_HEAD" % self.cfg["base_branch"]],
                                    self.cfg["source_repo"])
            if rc == 0:
                stat = str(out or "").strip()
        except Exception:
            stat = ""
        stat_lines = stat.splitlines()
        if len(stat_lines) > 25:
            stat_lines = stat_lines[:24] + ["... (%d more lines)" % (len(stat_lines) - 24)]
        reviews = [e for e in cs.get("history") or [] if e.get("stage") == "reviewer" and e.get("verdict")]
        verdict = reviews[-1]["verdict"] if reviews else nr
        proof = nr
        for src in (r.get("test_tail"), (r.get("cli") or {}).get("result")):
            m = re.search(r"^.*\d+/\d+ regression tests passed\.\s*$", str(src or ""), re.M)
            if m:
                proof = m.group(0).strip()
                break
        what = "none: dark slice" if level.lower() == "light" else "%s" % goal
        lines = ["## What", what, "Goal: " + goal, "Builder result: " + result, "",
                 "## How", "Files changed (git diff --stat against %s):" % self.cfg["base_branch"]]
        lines += ["    " + l for l in stat_lines] if stat_lines else ["    " + nr]
        lines += ["Builder result: " + result, "",
                  "## Why", "Card #%d: %s" % (n, title), "Closes #%d" % n, "",
                  "## Verification",
                  "Level: " + (level or nr),
                  "Review rounds: %s" % cs.get("round", nr),
                  "Reviewer verdict: " + verdict,
                  "Proof: " + proof]
        return "\n".join(lines[:60])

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
        try:
            body = self._pr_body(cs, card, r)
        except Exception:  # a missing field never fails PR creation
            body = "Card #%d\n\nCloses #%d" % (n, n)
        prs = self.gh_json(["pr", "list", "--repo", self.cfg["repo"], "--head", branch, "--state", "open",
                            "--json", "url"], [])
        if prs:
            url = prs[0].get("url")
            if url:  # rework round: refresh the description; a failed edit is not a failed publish
                self.deps.gh(["pr", "edit", url, "--repo", self.cfg["repo"], "--body", body])
        else:
            rc, out = self.deps.gh(["pr", "create", "--repo", self.cfg["repo"], "--head", branch,
                                    "--base", self.cfg["base_branch"], "--title", "%s (#%d)" % (card["title"], n),
                                    "--body", body])
            if rc != 0:
                return self._failed(cs, card, "fail", "gh pr create failed: " + str(out)[-300:])
            url = (out or "").strip().splitlines()[-1] if (out or "").strip() else ""
        cs["active"] = False
        cs["pr_url"] = url
        self.ledger("pr", card=n, branch=branch, url=url, head_sha=r.get("head_sha"))
        why = self._escalations(cs, card, url) if self._auto() else ["auto_merge is off"]
        if why:
            return self._escalate(cs, card, url, why)
        if cs.get("opus_review") and not self._opus_approved(cs):
            return self._opus_review_round(cs, card, url)
        cs.update(merge_pr=int(url.rstrip("/").rsplit("/", 1)[1]), merge_fails=0,
                  ci_fails=cs.get("ci_fails", 0))  # CI failures count across fix rounds
        self.say(n, "PR opened, auto-merging once CI passes: %s" % url)

    # ---- plan approval (#21): opt-in label plan-approval holds the card until the owner labels it approved ----
    @staticmethod
    def _wants_plan(cs, card):
        # a run already past its builder start (e.g. claimed before this gate existed) is never sent back to plan
        return (PLAN_LABEL in ((card or {}).get("labels") or []) and not cs.get("plan_ok")
                and not any(e.get("stage") == "builder" for e in cs.get("history") or []))

    def _plan_posted(self, cs, card, r):
        """Plan stage done: post it as one comment, park the card at Awaiting approval (inactive)."""
        n = cs["number"]
        text = str((r.get("cli") or {}).get("result") or "").strip()
        self.board.comment(n, "%s\n@%s Plan for #%d. Add the `%s` label to start implementation.\n\n%s"
                           % (PLAN_MARKER, self.cfg["owner"], n, APPROVED_LABEL, text))
        cs.update(active=False, plan_hold=True, plan_held_ts=self.now, attempt_id=None)
        self.board.set_status(card["item_id"], AWAITING, why="Awaiting approval: plan posted, needs `%s` label"
                              % APPROVED_LABEL)
        self.ledger("plan_posted", card=n, round=cs["round"])

    def _plan_gate(self, by_num, flags):
        """Per tick: held cards resume at builder once the owner's `approved` label postdates the latest plan."""
        for k, cs in list(self.state["cards"].items()):
            if not cs.get("plan_hold") or cs.get("plan_held_ts") == self.now:
                continue  # held this tick: this tick's board read still shows the pre-hold status
            card = by_num.get(int(k))
            if card is None or card.get("status") != AWAITING:
                cs["plan_hold"] = False  # dragged elsewhere: the human took over
                self.ledger("plan_hold_dropped", card=int(k), status=(card or {}).get("status"))
                continue
            self.guard(cs, card, self._plan_check, cs, card, flags)

    def _plan_check(self, cs, card, flags):
        n, owner = cs["number"], self.cfg["owner"]
        if APPROVED_LABEL not in (card.get("labels") or []):
            return
        added = [e for e in self.board.label_events(n) or []
                 if e.get("event") == "labeled" and (e.get("label") or {}).get("name") == APPROVED_LABEL]
        if not added:
            return  # label present but who added it is unreadable: stay held
        ev = max(added, key=lambda e: e.get("created_at") or "")
        actor, label_ts = (ev.get("actor") or {}).get("login"), ev.get("created_at") or ""
        if actor != owner:
            key = ev.get("id") or label_ts
            if cs.get("approval_ignored") != key:
                cs["approval_ignored"] = key
                self.say(n, "the `%s` label was added by %s, not the board owner: ignored. The plan still needs "
                         "approval." % (APPROVED_LABEL, actor), mention=True)
                self.ledger("approval_ignored", card=n, actor=actor)
            return
        plans = [c.get("created_at") or "" for c in self.comments_of(n) if PLAN_MARKER in (c.get("body") or "")]
        if not plans:
            return  # plan comment not readable: fail closed
        # Deliberate: approval is of a posted plan, so an `approved` label older than the latest plan is void,
        # including one put on the card before its first plan existed (a pre-labelled card).
        if max(plans) > label_ts:
            self.board.remove_label(n, APPROVED_LABEL)
            self.say(n, "a newer plan was posted after approval: removed `%s`, re-approval needed."
                     % APPROVED_LABEL, mention=True)
            self.ledger("approval_voided", card=n, label_ts=label_ts, plan_ts=max(plans))
            return
        if self._paused(flags):
            return
        cs.update(active=True, plan_hold=False, plan_ok=True)
        self.ledger("plan_approved", card=n, actor=actor)
        self.board.set_status(card["item_id"], "In progress", why="In progress: builder round %s" % cs["round"])
        self._start(cs, card, "builder")

    # ---- stage start ----
    def prompt(self, cs, card, stage):
        head = "Card #%d: %s\n\nGoal: %s\nScope: %s\nAcceptance: %s\n" % (
            cs["number"], card.get("title", ""), cs["goal"], ", ".join(cs["scope"]), cs["acceptance"])
        body = (card.get("body") or cs.get("body") or "").strip()
        if body:
            head += "\nCard details (issue body):\n%s\n" % body
        implied = implied_tests(cs["scope"], getattr(self, "root", None) or REPO_ROOT)
        if stage == "builder":
            p = head + "\nYou are the builder. Follow CLAUDE.md. Add a regression test, run the acceptance command, " \
                       "and commit nothing outside the scope.\n" \
                       "Run Python only as %s (CLAUDE.md's C:/Users/Amnon path is not readable here), one plain " \
                       "command per call: no pipes, no chaining, no redirects. Baseline: run tests/run_all.py once first.\n" \
                       % self.cfg["agent_python"]
            if cs.get("architect_qa"):
                p += "\nArchitect answers (binding):\n%s\n" % self._qa_text(cs)
            if implied:
                p += "Also in scope (tests that exercise scoped modules): %s. You may update assertions there that " \
                     "encode behavior this card changes. Do not delete tests or weaken unrelated assertions.\n" \
                     % ", ".join(implied)
            if cs.get("findings"):
                p += "\nReviewer findings from the previous round (fix these):\n%s\n" % cs["findings"]
            if cs.get("new_comments"):
                p += "\nComments from %s since the last run:\n%s\n" % (
                    self.cfg["owner"], "\n---\n".join(cs["new_comments"]))
            return p + "\nEnd your answer with one line: RESULT: DONE, or RESULT: BLOCKED <question>. " \
                       "It must be the last line, with the full question on that line.\n"
        if stage == "plan":
            p = head + "\nYou are the builder, planning only. Follow CLAUDE.md. Read the relevant code and write a " \
                       "short implementation plan: files, changes, regression tests. Do not edit files. Your answer " \
                       "is posted as the plan comment; implementation starts after the owner approves it.\n"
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
            r = head + "\nYou are the reviewer (round %d). Review the branch diff against the base for correctness, " \
                       "scope and tests. Do not edit files. List findings, then end with exactly one line: " \
                       "RESULT: APPROVE or RESULT: CHANGES. If you approve but a human should look before merge, " \
                       "add a line 'ESCALATE: <reason>' before the RESULT line.\n" % cs["round"]
            level = (card or {}).get("level") or cs.get("level") or "unknown"
            r += "Card level: %s; tier: %s.\n" % (level, (card or {}).get("tier") or cs.get("tier") or "unknown")
            if level == "light":
                # Light drops only the human's in-product check: the review must prove the slice is dark.
                r += "Light card: confirm the slice is dark (nothing reachable changes behavior; any new setting " \
                     "defaults off). A fixable leak (e.g. a setting defaulting on) is a CHANGES finding; a change " \
                     "meant to be visible gets 'ESCALATE: not dark, should be Full'.\n"
            r += "Implied in-scope tests (exercise scoped modules): %s.\n" % (", ".join(implied) or "none")
            return r + "A changed test file outside Scope that is not in the implied list is a CHANGES finding. " \
                       "A test removed from an implied file is a CHANGES finding.\n"
        return head + "\nRun the acceptance command once and report. Do not edit files. End with one line: RESULT: DONE.\n"

    def _accept_cmd(self, acceptance):
        argv = shlex.split(acceptance)
        # Any python: bare names, and absolute *python*.exe paths (an Amnon-profile one can't be spawned
        # by the agent user: WinError 5, verify never runs).
        a0 = argv[0].replace("\\", "/") if argv else ""
        base = a0.rsplit("/", 1)[-1].lower()
        if argv and (a0 in ("python", "python3")
                     or (("/" in a0 or ":" in a0) and "python" in base and base.endswith(".exe"))):
            argv[0] = self.cfg["agent_python"]
        return argv

    def _start(self, cs, card, stage):
        if stage == "builder" and self._wants_plan(cs, card):
            stage = "plan"  # opt-in cards plan first; builder waits for the owner's approval
        cs["stage"] = stage
        self._arch_sync(cs)  # a re-claimed card starts from a fresh cs: restore its architect history
        if stage in ("plan", "builder"):
            model, effort = cs["model"], cs["effort"]
        elif stage == "architect":
            model, effort = self._acfg("architect_model"), self._acfg("architect_effort")
        elif stage == "reviewer":
            model, effort = cs.get("review_model") or self.cfg["reviewer_model"], self.cfg["reviewer_effort"]
        else:
            model, effort = self.cfg["runner_model"], self.cfg["runner_effort"]
        suite = [self.cfg["agent_python"], "tests/run_all.py"]
        if stage == "proof":
            verify = self._accept_cmd(cs["acceptance"])
        elif stage == "plan":
            verify = [self.cfg["agent_python"], "-c", "pass"]  # no-op: the worker verifies every non-reviewer stage
        else:
            verify = suite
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
