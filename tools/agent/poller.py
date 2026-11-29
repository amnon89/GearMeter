#!/usr/bin/env python3
"""Launcher poller core (docs/phase-c5/launcher-v2.md s1-s4, s8 B4).

One tick = one board read, then: control flags, stop dragged-out cards, reap stale
claims, collect results and advance the Light pipeline (builder -> reviewer <-> builder
-> proof -> PR), claim Ready cards, and update the progress channel.

Every side effect goes through `deps`:
  deps.git(argv, cwd)  -> (returncode, stdout)    argv excludes the leading "git"
  deps.gh(argv)        -> (returncode, stdout)    argv excludes the leading "gh"
  deps.clock()         -> epoch seconds
  deps.progress        -> module with control_flags, find_progress_comment, render_progress,
                          summarize_stream, stage_line, is_stalled, session_id_from_stream
Persistent state is JSON at cfg["state_path"]; the ledger is append-only JSONL.
"""
import json
import os
import re
import shlex
import subprocess
import sys
import time
import uuid

HERE = os.path.dirname(os.path.abspath(__file__))
POLLER_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import board as boardmod  # noqa: E402
import policy as P  # noqa: E402
import worker as W  # noqa: E402

DEFAULTS = {
    "owner": "amnon89", "repo": "amnon89/GearMeter", "project": 2,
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
    "gate_repo": None,  # checkout whose tools/ci/cli.py runs the gate; None = the checkout this poller runs from
    "merge_on_done": False,  # own kill switch: Done drag merges the card's PR (independent of AUTOMATION_ENABLED)
    "done_status": "Done", "blocked_status": "Blocked",
}
MARKER = "<!-- gm-agent:poller -->"
GIT_NOHOOKS = ["-c", "core.hooksPath=NUL"]
PROGRESS_MAX = 59000  # GitHub rejects comment bodies of 65536+ chars; stay well below
AGENT = {"builder": "builder", "reviewer": "reviewer", "proof": "runner"}


def load_cfg(path=None):
    cfg = dict(DEFAULTS)
    with open(path or os.path.join(HERE, "poller.json"), encoding="utf-8") as f:
        cfg.update(json.load(f))
    return cfg


def slugify(title):
    s = re.sub(r"[^a-z0-9]+", "-", (title or "").lower()).strip("-")[:40].strip("-")
    return s or "card"


def iso(ts):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(ts))


class Poller:
    def __init__(self, board, cfg, deps, pol=None):
        self.board, self.deps = board, deps
        self.cfg = dict(DEFAULTS)
        self.cfg.update(cfg)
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

    # ---- small helpers ----
    def say(self, n, body, mention=False):
        pre = "@%s " % self.cfg["owner"] if mention else ""
        self.board.comment(n, MARKER + "\n" + pre + body)

    def gh_json(self, argv, default):
        rc, out = self.deps.gh(argv)
        if rc != 0:
            return default
        try:
            return json.loads(out) if (out or "").strip() else default
        except ValueError:
            return default

    def gh_pages(self, path):
        """GET a list endpoint with --paginate; gh prints one JSON array per page, back to back."""
        rc, out = self.deps.gh(["api", "--paginate", path])
        if rc != 0:
            return []
        dec, i, items, out = json.JSONDecoder(), 0, [], (out or "")
        try:
            while True:
                while i < len(out) and out[i].isspace():
                    i += 1
                if i >= len(out):
                    return items
                val, i = dec.raw_decode(out, i)
                items.extend(val if isinstance(val, list) else [val])
        except ValueError:
            return items

    def comments_of(self, n):
        return self.gh_pages("repos/%s/issues/%d/comments" % (self.cfg["repo"], n))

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

    def active(self):
        return {int(n): cs for n, cs in self.state["cards"].items() if cs.get("active")}

    def _stream(self, n, stage):
        return os.path.join(self.cfg["job_dir"], "card-%s-%s.stream.jsonl" % (n, stage))

    # ---- tick ----
    def tick(self):
        self.now = self.deps.clock()
        before = set(self.active())  # cards that deactivate this tick get one final progress write
        try:
            cards = self.board.read()
            by_num = {c["number"]: c for c in cards}
            flags = self._control()
            self._orphans(cards)
            self._handle_dragged(by_num, flags)
            self._reap(by_num)
            self._collect(by_num, flags)
            self._resume(by_num)
            self._wont_do(cards)
            if self.cfg["merge_on_done"] and not flags.get("stop_all"):
                self._merge_done(cards)
            if not self._paused(flags):
                self._claim(cards)
            self._progress(by_num, before)
        finally:
            self.state["spend"] = [s for s in self.state["spend"] if s[0] >= self.now - 7 * 86400]
            self._save_state()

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

    def _paused(self, flags):
        return bool(flags.get("pause") or flags.get("stop_all") or self.now < self.state["quota_until"])

    # ---- in-flight housekeeping ----
    def _orphans(self, cards):
        """In progress on the board but unknown to the state file: the poller died mid-claim."""
        act = self.active()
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

    def _collect(self, by_num, flags):
        for n, cs in self.active().items():
            r = W.read_result(self.cfg["job_dir"], n, cs["stage"])
            if not r or r.get("attempt_id") != cs.get("attempt_id"):
                continue
            card = by_num.get(n)
            self.guard(cs, card, self._collect_one, cs, card, r)

    def _collect_one(self, cs, card, r):
        self._record(cs, r)
        if cs.get("stopped") or r.get("outcome") == "stopped":
            return self._finish(cs, card, "stopped")
        if card is None:
            return self._finish(cs, None, "gone")
        self._advance(cs, card, r)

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
        self.board.set_status(card["item_id"], "Awaiting approval")
        self.say(n, "PR ready for review: %s" % url, mention=True)
        self.ledger("pr", card=n, branch=branch, url=url, head_sha=r.get("head_sha"))

    # ---- stage start ----
    def _owner_comments(self, n, since):
        out = []
        for c in self.comments_of(n):
            body = c.get("body") or ""
            if (c.get("user") or {}).get("login") != self.cfg["owner"] or "<!-- gm-agent" in body:
                continue
            if (c.get("created_at") or "") > (since or ""):
                out.append(body)
        return out

    def prompt(self, cs, card, stage):
        head = "Card #%d: %s\n\nGoal: %s\nScope: %s\nAcceptance: %s\n" % (
            cs["number"], card.get("title", ""), cs["goal"], ", ".join(cs["scope"]), cs["acceptance"])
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
                          "RESULT: APPROVE or RESULT: CHANGES.\n" % cs["round"]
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

    # ---- claiming ----
    def _claim(self, cards):
        ready = [c for c in cards if c.get("status") == "Ready"]
        if not ready:
            return
        closed = {c["number"] for c in self.gh_json(
            ["issue", "list", "--repo", self.cfg["repo"], "--state", "closed", "--json", "number", "--limit", "500"], [])}
        open_prs = set()
        for pr in self.gh_json(["pr", "list", "--repo", self.cfg["repo"], "--state", "open", "--json",
                                "headRefName", "--limit", "200"], []):
            m = re.match(r"agent/(\d+)-", pr.get("headRefName") or "")
            if m:
                open_prs.add(int(m.group(1)))

        def ctx(card):
            # A card's own open agent PR is a rework, not a conflict: it reuses that branch and PR.
            return {"owner": self.cfg["owner"], "closed_issues": closed,
                    "open_agent_prs": open_prs - {card["number"]},
                    "inflight": [{"number": n, "scope": cs["scope"]} for n, cs in self.active().items()]}

        good = []
        for c in ready:
            errs = P.lint(c, ctx(c), self.pol)
            hard = [e for e in errs if not e.startswith("scope overlaps in-flight")]
            if hard:
                self.board.set_status(c["item_id"], "Blocked")
                self.say(c["number"], "lint failed, not claimed:\n" + "\n".join("- " + e for e in hard))
                self.ledger("lint_blocked", card=c["number"], errors=hard)
            elif not errs:
                good.append(c)
        for c in P.order(good, self.state.get("top_hint")):
            if P.lint(c, ctx(c), self.pol):  # an overlap with a card claimed earlier this tick
                continue
            infl = [{"est_tokens": cs["est_tokens"]} for cs in self.active().values()]
            ok, why, _warn = P.caps_ok(c, self._spent(86400), self._spent(7 * 86400), infl, self.pol)
            if not ok:
                self.ledger("claim_deferred", card=c["number"], why=why)
                break
            self._claim_one(c)

    def _claim_one(self, c):
        n = c["number"]
        old = self.state["cards"].get(str(n)) or {}
        slug = old.get("slug") or slugify(c.get("title"))  # a rework keeps its branch even if the title changed
        branch = old.get("branch") or "agent/%d-%s" % (n, slug)
        bundle = os.path.join(self.cfg["job_dir"], "card-%d-base.bundle" % n)
        self.board.set_status(c["item_id"], "In progress")
        self.ledger("claim", card=n, branch=branch, model=c["model"])
        cs = {"number": n, "active": False, "item_id": c["item_id"]}
        try:
            self._claim_setup(c, old, cs, slug, branch, bundle)
        except Exception as e:
            cs["active"] = False
            self.ledger("error", card=n, error=repr(e)[:300])
            try:
                self.board.set_status(c["item_id"], "Blocked")
                self.say(n, "blocked: could not start the run: %r" % (e,), mention=True)
            except Exception:
                pass
            self._save_state()

    def _claim_setup(self, c, old, cs, slug, branch, bundle):
        n = c["number"]
        os.makedirs(self.cfg["job_dir"], exist_ok=True)
        src, base = self.cfg["source_repo"], self.cfg["base_branch"]
        for argv in (["fetch", "origin", base], ["bundle", "create", bundle, "origin/" + base]):
            rc, out = self.deps.git(argv, src)
            if rc != 0:
                self.board.set_status(c["item_id"], "Blocked")
                self.say(n, "could not prepare the base bundle (git %s): %s" % (argv[0], str(out)[-300:]), mention=True)
                self.ledger("blocked", card=n, why="bundle failed")
                return
        cs.update({"active": True, "stage": "builder", "attempt_id": None, "slug": slug, "branch": branch,
                   "bundle": bundle, "goal": c["goal"], "scope": c["scope"], "acceptance": c["acceptance"],
                   "tier": c["tier"], "est_tokens": c["est_tokens"], "model": c["model"], "effort": c["effort"],
                   "round": 1, "attempts": 0, "escalated": False, "tokens": 0, "history": [],
                   "findings": "", "last_stage_text": None,
                   "progress_comment_id": None, "progress_body": None,
                   "new_comments": self._owner_comments(n, old.get("last_run_iso")),
                   "last_run_iso": iso(self.now)})
        self.state["cards"][str(n)] = cs
        if self.state.get("top_hint") == n:
            self.state["top_hint"] = None
        self._save_state()  # claimed and remembered before any job exists
        self._start(cs, c, "builder")

    # ---- progress channel ----
    def _progress(self, by_num, before=()):
        pr = self.deps.progress
        for n, cs in self.active().items():
            card = by_num.get(n)
            if cs.get("stopped") or not card:
                continue
            try:
                self._progress_one(pr, n, cs, card)
            except Exception as e:  # a progress failure never stops the pipeline
                self.ledger("progress_error", card=n, error=repr(e)[:300])
        for n in before:  # deactivated this tick (published, blocked, stopped, requeued): final write
            cs = self.state["cards"].get(str(n))
            if not cs or cs.get("active") or not cs.get("history"):
                continue
            try:
                self._progress_final(pr, n, cs, by_num.get(n))
            except Exception as e:
                self.ledger("progress_error", card=n, error=repr(e)[:300])

    def _progress_final(self, pr, n, cs, card):
        item_id = (card or {}).get("item_id") or cs.get("item_id")
        if item_id and cs.get("last_stage_text") != "idle":
            self.board.set_field(item_id, self.cfg["stage_field"], "idle")
            cs["last_stage_text"] = "idle"
        hist = [dict(e, outcome="ended") if e.get("outcome") == "running" else e for e in cs["history"]]
        head = {"number": n, "title": (card or {}).get("title"), "level": (card or {}).get("level")}
        self._write_progress(pr, n, cs, self._progress_body(pr, n, head, hist, None, False))

    def _progress_body(self, pr, n, head, history, hb, stalled):
        body = pr.render_progress(head, history, hb, self.now, stalled=stalled)
        latest = {}  # rounds share one stream path per stage: summarize only the latest attempt of each
        for e in history:
            if e.get("outcome") != "running":
                latest[e["stage"]] = e
        parts = [str(pr.summarize_stream(self._stream(n, st)) or "") for st in latest]
        limit = PROGRESS_MAX
        body = body[:limit]
        for part in parts:
            if len(body) + 2 + len(part) > limit:
                break
            body += "\n\n" + part
        return body

    def _write_progress(self, pr, n, cs, body):
        if body == cs.get("progress_body"):
            return
        repo = self.cfg["repo"]
        if not cs.get("progress_comment_id"):
            cs["progress_comment_id"] = pr.find_progress_comment(self.comments_of(n))
        ok = False
        if cs.get("progress_comment_id"):
            rc, _ = self.deps.gh(["api", "-X", "PATCH",
                                  "repos/%s/issues/comments/%s" % (repo, cs["progress_comment_id"]),
                                  "-f", "body=" + body])
            ok = rc == 0
        else:
            rc, out = self.deps.gh(["api", "-X", "POST", "repos/%s/issues/%d/comments" % (repo, n),
                                    "-f", "body=" + body])
            try:
                cs["progress_comment_id"] = json.loads(out).get("id") if rc == 0 else None
                ok = rc == 0
            except ValueError:
                pass
        if ok:  # a failed write is retried next tick
            cs["progress_body"] = body

    def _progress_one(self, pr, n, cs, card):
        jd, stage = self.cfg["job_dir"], cs["stage"]
        hb = W.read_heartbeat(jd, n, stage)
        if isinstance(hb, dict) and hb.get("attempt_id") != cs.get("attempt_id"):
            hb = None  # a previous attempt's heartbeat (same path): no stale stage, tokens or stall
        run = self._running(cs)
        if run is not None:
            sid = pr.session_id_from_stream(self._stream(n, stage))
            if sid and not run.get("session_id"):
                run["session_id"] = sid
        sig = pr.hb_signature(hb)
        sig = list(sig) if sig is not None else None
        if cs.get("last_change_ts") is None or sig != cs.get("last_sig"):
            cs["last_sig"], cs["last_change_ts"] = sig, self.now
        stalled = bool(pr.is_stalled(cs["last_change_ts"], self.now, self.cfg["stall_s"]))
        text = pr.stage_line(cs["history"], hb, self.now, stalled=stalled)
        if text != cs.get("last_stage_text"):
            self.board.set_field(card["item_id"], self.cfg["stage_field"], text)
            cs["last_stage_text"] = text
        body = self._progress_body(pr, n, {"number": n, "title": card.get("title"), "level": card.get("level")},
                                   cs["history"], hb, stalled)
        self._write_progress(pr, n, cs, body)
        if stalled:
            if not cs.get("stall_notified"):
                cs["stall_notified"] = True
                self.say(n, "stage %s looks stalled: no heartbeat change for %d min" % (stage, self.cfg["stall_s"] // 60),
                         mention=True)
        else:
            cs["stall_notified"] = False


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
    board = boardmod.Board(boardmod.gh_transport(), bcfg, rest=boardmod.gh_rest())
    poller = Poller(board, cfg, RealDeps(progress))
    while True:
        try:
            poller.tick()
        except Exception as e:  # keep the loop alive
            print("poller error: %r" % e, file=sys.stderr)
        if a.once:
            return 0
        time.sleep(cfg["poll_s"])


if __name__ == "__main__":
    sys.exit(main())
