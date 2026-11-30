"""Poller handler group: owner comments on a finished card reach its session.

A card that finished its run (Awaiting approval / Blocked / Testing, agent PR still open) keeps
cs["last_session"] = {sid, wt, model, effort, stage}. A new owner comment goes to that session:
live in the peer registry -> peer send; otherwise a headless `claude --resume <sid> -p` job for the
worker (it runs as the agent user, in the card's existing worktree, with a per-comment budget/turn
cap). The final answer is posted back on the issue as a poller comment.

Only a comment whose first word is FIX_CMD may edit: the worker commits, runs the suite, and the
poller pushes the result to the card's own agent branch (the PR head), never anywhere else. Any
other comment runs read-only (no Edit/Write/commit). Resumed sessions never push, merge or deploy.

Watermark semantics match forward_comments: cs["comment_wm"] is shared, first sight seeds it,
edits never move it, a comment that is still being answered holds it."""
import os
import uuid

from poller_comments import GIT_NOHOOKS, MAX_SEND_TRIES, iso
import policy as P
import worker as W

FIX_CMD = "/fix"
RESUME_STAGE = "comment"  # job file name: card-<n>-comment.*
AGENT_OF = {"plan": "builder", "builder": "builder", "reviewer": "reviewer", "proof": "runner"}


def is_fix(body):
    words = (body or "").split(None, 1)
    return bool(words) and words[0].lower() == FIX_CMD


class ResumeMixin:
    def _resume_statuses(self):
        return ("Awaiting approval", self.cfg["blocked_status"], self.cfg["testing_status"])

    def _card_wt(self, cs, n):
        return cs.get("worktree") or os.path.join(self.cfg["agent_repo"], "wt", "card-%d" % n)

    def _remember_session(self, cs, card=None):
        """Keep the card's last session id + worktree once its run ends. Prefers the latest builder/plan
        session (the one that wrote the code) over reviewer/proof; falls back to the board Session field."""
        if cs.get("last_session"):
            return cs["last_session"]
        n = cs.get("number")
        hist = [e for e in cs.get("history") or [] if e.get("session_id")]
        pick = next((e for e in reversed(hist) if e.get("stage") in ("builder", "plan")), None) \
            or (hist[-1] if hist else None)
        ls = None
        if pick:
            ls = {"sid": pick["session_id"], "wt": self._card_wt(cs, n), "stage": pick.get("stage") or "builder",
                  "model": pick.get("model") or cs.get("model") or "sonnet",
                  "effort": pick.get("effort") or cs.get("effort") or "medium"}
        else:
            parts = ((card or {}).get("session") or "").split(" ", 1)
            if parts[0]:
                ls = {"sid": parts[0], "wt": parts[1] if len(parts) > 1 else self._card_wt(cs, n),
                      "stage": cs.get("stage") or "builder", "model": cs.get("model") or "sonnet",
                      "effort": cs.get("effort") or "medium"}
        if ls:
            cs["last_session"] = ls
        return ls

    def resume_comments(self, cards):
        """Tick step after forward_comments: owner comments on inactive cards with an open agent PR."""
        statuses = self._resume_statuses()
        for card in cards:
            n = card["number"]
            cs = self.state["cards"].get(str(n))
            if not cs or cs.get("active") or cs.get("desktop") or card.get("status") not in statuses:
                continue
            try:
                self._resume_card(cs, card)
            except Exception as e:
                self.ledger("error", card=n, error="comment resume: " + repr(e)[:260])

    def _resume_card(self, cs, card):
        n = card["number"]
        if cs.get("resume"):
            self._resume_poll(cs, card)
            if cs.get("resume"):
                return  # still being answered: later comments wait behind it
        if not cs.get("resume_seeded"):  # migration: a stale comment_wm from before this path must not replay
            cs["resume_seeded"] = True
            cs["comment_wm"] = [iso(self.now), 1 << 62]
            self._save_state()
            return
        if "comment_wm" not in cs:  # first sight: only comments from now on
            cs["comment_wm"] = [iso(self.now), 1 << 62]
            self._save_state()
            return
        wm = tuple(cs["comment_wm"])
        new = sorted(((c.get("created_at") or "", c.get("id") or 0, c) for c in self.comments_of(n)
                      if (c.get("created_at") or "", c.get("id") or 0) > wm), key=lambda t: t[:2])
        for ts, cid, c in new:
            body, author = c.get("body") or "", (c.get("user") or {}).get("login") or ""
            if "<!-- gm-agent" in body:
                pass
            elif author != self.cfg["owner"]:
                self.ledger("comment_not_forwarded", card=n, comment=cid, author=author)
                self.say(n, "comment %s by @%s was not forwarded to the card session (only %s is)."
                         % (cid, author, self.cfg["owner"]))
            elif not self._resume_one(cs, card, ts, cid, body):
                return  # in flight or retrying: the watermark holds
            cs["comment_wm"] = [ts, cid]
            self._save_state()

    def _resume_one(self, cs, card, ts, cid, body):
        """True = this comment is settled (advance the watermark); False = hold it."""
        import peer_send as PS
        n = card["number"]
        pr, head = self._mq_pr(n)
        if pr is None:
            self.ledger("comment_no_pr", card=n, comment=cid)
            self.say(n, "comment %s was not sent to the card session: the card has no open agent PR." % cid)
            return True
        ls = self._remember_session(cs, card)
        if not ls:
            self.ledger("comment_no_session", card=n, comment=cid)
            self.say(n, "comment %s was not sent: no session was recorded for this card." % cid)
            return True
        sd = self.cfg.get("sessions_dir") or PS.default_sessions_dir()
        st, detail = PS.send_to_session(ls["sid"], PS.comment_message(n, body), getattr(self.deps, "claude", None), sd)
        if st == PS.OK:
            self.ledger("comment_forwarded", card=n, comment=cid, session=ls["sid"], cost=0.005)
            return True
        if st != PS.NOT_LIVE:
            return self._resume_try_failed(cs, n, cid, st, detail)
        if not os.path.isdir(ls["wt"]):
            self.ledger("comment_resume_gone", card=n, comment=cid, why="worktree")
            self.say(n, "comment %s: the card worktree %s is gone, so its session can't be resumed."
                     % (cid, ls["wt"]))
            return True
        fix = is_fix(body)
        cs["resume"] = {"cid": cid, "wm": [ts, cid], "fix": fix, "body": body, "branch": head, "pr": pr, "tries": 0}
        self._resume_publish(cs, n, ls)
        return False

    def _resume_prompt(self, n, body, fix, branch):
        head = "Comment from Amnon on #%d (your run has finished; this resumes your session):\n%s\n\n" % (n, body)
        if fix:
            return head + ("This is a %s request: make the change in this worktree and commit it. The poller runs "
                           "the suite and pushes your commit to %s only if it passes. Do not push, merge or "
                           "deploy yourself. End with a short summary of what you changed." % (FIX_CMD, branch))
        return head + ("Answer the comment. This run is read-only: do not edit files, commit, push, merge or "
                       "deploy. If a code change is needed, say so; Amnon can reply starting with %s to have "
                       "you make it." % FIX_CMD)

    def _resume_publish(self, cs, n, ls):
        rs = cs["resume"]
        py = self.cfg["agent_python"]
        job = {"card": n, "slug": cs.get("slug") or "card", "stage": RESUME_STAGE,
               "agent": AGENT_OF.get(ls.get("stage"), "builder"), "model": ls["model"], "effort": ls["effort"],
               "prompt": self._resume_prompt(n, rs["body"], rs["fix"], rs["branch"]),
               "base_bundle": cs.get("bundle") or "", "base_ref": "refs/remotes/origin/" + self.cfg["base_branch"],
               "max_budget_usd": self.cfg["comment_budget_usd"], "timeout_s": self.cfg["comment_timeout_s"],
               "max_turns": self.cfg["comment_max_turns"],
               "verify_cmd": [py, "tests/run_all.py"] if rs["fix"] else [py, "-c", "pass"],
               "repo": self.cfg["agent_repo"], "attempt_id": uuid.uuid4().hex,
               "resume_session": ls["sid"], "read_only": not rs["fix"], "worktree": ls["wt"]}
        rs.update(attempt_id=job["attempt_id"], ts=self.now)
        self._save_state()  # state first: a crash before write_job is caught by the no-result check
        W.write_job(self.cfg["job_dir"], job)
        self.ledger("comment_resume_start", card=n, comment=rs["cid"], session=ls["sid"], model=ls["model"],
                    fix=rs["fix"], attempt_id=job["attempt_id"])

    def _resume_poll(self, cs, card):
        rs, n, jd = cs["resume"], card["number"], self.cfg["job_dir"]
        r = W.read_result(jd, n, RESUME_STAGE)
        if not r or r.get("attempt_id") != rs.get("attempt_id"):
            base = os.path.join(jd, "card-%d-%s" % (n, RESUME_STAGE))
            if os.path.exists(base + ".running.json"):
                return
            if os.path.exists(base + ".job.json"):
                if self.now - rs.get("ts", self.now) < self.cfg["resume_claim_timeout_s"]:
                    return
                try:
                    os.remove(base + ".job.json")  # never claimed: no worker will run it
                except OSError:
                    return
                self.ledger("comment_resume_unclaimed", card=n, comment=rs["cid"])
                self.say(n, "comment %s was not answered: no worker picked up the resume job in %d minutes; "
                            "dropped it." % (rs["cid"], self.cfg["resume_claim_timeout_s"] // 60))
                return self._resume_settled(cs)
            if self.now - rs.get("ts", self.now) < self.cfg["stop_grace_s"]:
                return
            return self._resume_result_failed(cs, card, "the worker produced no result")
        err = str(r.get("error") or "")
        self.ledger("comment_resume_attempt", card=n, comment=rs["cid"], outcome=r.get("outcome"),
                    cost=(r.get("cli") or {}).get("total_cost_usd"), attempt=rs.get("tries", 0) + 1)
        usage = (r.get("cli") or {}).get("usage")
        if usage:  # every paid attempt counts toward the spend guard, like a stage run
            model = ls_model if (ls_model := (cs.get("last_session") or {}).get("model")) in self.pol["weights"]                 else "sonnet"
            self.state["spend"].append([self.now, int(P.set_tokens(usage, model, self.pol))])
            self._save_state()
        if err.startswith("gone: "):
            self.ledger("comment_resume_gone", card=n, comment=rs["cid"], why=err[6:200])
            self.say(n, "comment %s: %s, so the card session can't be resumed." % (rs["cid"], err[6:]))
            return self._resume_settled(cs)
        cli = r.get("cli") or {}
        if r.get("outcome") != "ok" or not cli or cli.get("is_error"):
            return self._resume_result_failed(cs, card, err or "outcome %s" % r.get("outcome"))
        answer = str(cli.get("result") or "").strip() or "(the session gave no answer)"
        note = self._resume_push(cs, n, r, rs) if rs["fix"] else ""
        self.say(n, "reply from the card session to comment %s:\n\n%s%s" % (rs["cid"], answer[:6000], note))
        self.ledger("comment_resumed", card=n, comment=rs["cid"], fix=rs["fix"],
                    turns=cli.get("num_turns"))
        self._resume_settled(cs)

    def _resume_push(self, cs, n, r, rs):
        """FIX_CMD only: push the worktree's branch to the PR head, which must be the card's agent branch."""
        if r.get("verify_exit") != 0:
            return "\n\n%s: the suite failed in the worktree, so nothing was pushed:\n```\n%s\n```" % (
                FIX_CMD, str(r.get("test_tail") or "")[-1500:])
        if r.get("start_sha") and r.get("head_sha") == r.get("start_sha"):
            self.ledger("comment_fix_no_changes", card=n)
            return "\n\n%s: no changes, nothing was pushed." % FIX_CMD
        branch = cs.get("branch")
        pr, head = self._mq_pr(n)
        if not branch or head != branch or not branch.startswith("agent/%d-" % n):
            return "\n\n%s: the open PR's head (%s) is not this card's agent branch (%s); nothing was pushed." % (
                FIX_CMD, head, branch)
        src = self.cfg["source_repo"]
        for name, argv in (("fetch", ["-c", "safe.directory=" + self.cfg["agent_repo"]] + GIT_NOHOOKS
                            + ["fetch", self.cfg["agent_repo"], branch]),
                           ("push", GIT_NOHOOKS + ["push", "origin", "FETCH_HEAD:refs/heads/" + branch])):
            rc, out = self.deps.git(argv, src)
            if rc != 0:
                self.ledger("comment_fix_push_failed", card=n, step=name, detail=str(out)[-200:])
                return "\n\n%s: git %s failed, nothing was pushed: %s" % (FIX_CMD, name, str(out)[-300:])
        self.ledger("comment_fix_pushed", card=n, branch=branch, head_sha=r.get("head_sha"))
        return "\n\n%s: pushed %s to %s (PR #%s)." % (FIX_CMD, str(r.get("head_sha") or "")[:12], branch, pr)

    def _resume_try_failed(self, cs, n, cid, st, detail):
        """Peer-send failure: same MAX_SEND_TRIES rule as forward_comments. True once dropped."""
        if cs.get("fwd_failed_for") != cid:
            cs["fwd_failed_for"], cs["fwd_tries"] = cid, 0
            self.say(n, "could not forward comment %s to the card session (%s): %s; retrying up to %d times, "
                        "then dropping it." % (cid, st, detail, MAX_SEND_TRIES), mention=True)
            self.ledger("comment_forward_failed", card=n, comment=cid, why=st)
        cs["fwd_tries"] = cs.get("fwd_tries", 0) + 1
        if cs["fwd_tries"] < MAX_SEND_TRIES:
            self._save_state()
            return False
        self.ledger("comment_forward_dropped", card=n, comment=cid, tries=cs["fwd_tries"])
        return True

    def _resume_result_failed(self, cs, card, why):
        """Headless resume failed: retried (a new paid run) up to MAX_SEND_TRIES in all, then dropped."""
        rs, n = cs["resume"], card["number"]
        rs["tries"] = rs.get("tries", 0) + 1
        if rs["tries"] == 1:
            self.say(n, "could not resume the card session for comment %s: %s; retrying up to %d times, then "
                        "dropping it." % (rs["cid"], why[:300], MAX_SEND_TRIES), mention=True)
            self.ledger("comment_resume_failed", card=n, comment=rs["cid"], why=why[:200])
        if rs["tries"] < MAX_SEND_TRIES:
            ls = cs.get("last_session") or self._remember_session(cs, card)
            return self._resume_publish(cs, n, ls)
        self.ledger("comment_forward_dropped", card=n, comment=rs["cid"], tries=rs["tries"])
        self._resume_settled(cs)

    def _resume_settled(self, cs):
        cs["comment_wm"] = cs["resume"]["wm"]
        cs.pop("resume", None)
        self._save_state()
