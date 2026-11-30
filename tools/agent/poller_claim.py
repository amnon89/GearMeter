"""Poller handler group: claiming Ready cards."""
import calendar
import json
import os
import re
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import policy as P  # noqa: E402
from poller_comments import iso  # noqa: E402


def slugify(title):
    s = re.sub(r"[^a-z0-9]+", "-", (title or "").lower()).strip("-")[:40].strip("-")
    return s or "card"


DEP_ERR = re.compile(r"^dependency #\d+ is not closed")
BLOCKING_EVENTS = ("lint_blocked", "blocked", "failure", "error", "merge_blocked", "merge_failed",
                   "merge_gate_failed", "stale_claim", "stopped", "orphan")


def _ts(s):
    try:
        return calendar.timegm(time.strptime(s, "%Y-%m-%dT%H:%M:%SZ"))
    except (TypeError, ValueError):
        return None


class ClaimMixin:
    def _last_block_events(self):
        """card number -> its latest blocking ledger event (the ledger is append-only, so last wins)."""
        last = {}
        try:
            with open(self.cfg["ledger_path"], encoding="utf-8") as f:
                for line in f:
                    try:
                        rec = json.loads(line)
                    except ValueError:
                        continue
                    if isinstance(rec, dict) and rec.get("event") in BLOCKING_EVENTS and rec.get("card") is not None:
                        last[rec["card"]] = rec
        except OSError:
            pass
        return last

    def _dep_blocked(self, cards):
        """Blocked cards whose latest block was a dependency-only lint failure that no human has since overridden."""
        blocked = [c for c in cards if c.get("status") == "Blocked" and c.get("depends_on")]
        if not blocked:
            return []
        last, out = self._last_block_events(), []
        for c in blocked:
            ev = last.get(c["number"])
            if not ev or ev.get("event") != "lint_blocked":
                continue
            errs = ev.get("errors") or []
            if not errs or not all(DEP_ERR.match(e) for e in errs):
                continue
            ev_ts, set_ts = _ts(ev.get("ts")), _ts(c.get("ready_since"))
            if ev_ts is None or set_ts is None or set_ts > ev_ts + 60:
                continue  # Status changed after the event: a human re-blocked it
            out.append(c)
        return out

    def _claim(self, cards):
        ready = [c for c in cards if c.get("status") == "Ready"]
        waiting = self._dep_blocked(cards)
        if not ready and not waiting:
            if self.state.get("deferred"):  # nothing is deferred any more
                self.state["deferred"] = {}
                self._save_state()
            return
        closed, not_planned = set(), set()
        for i in self.gh_json(
                ["issue", "list", "--repo", self.cfg["repo"], "--state", "closed", "--json", "number,stateReason",
                 "--limit", "500"], []):
            (not_planned if i.get("stateReason") == "NOT_PLANNED" else closed).add(i["number"])
        wont = self.cfg.get("wont_do_status", "Won't do")
        for c in cards:
            if c.get("status") == "Done":
                closed.add(c["number"])
            elif c.get("status") == wont:
                not_planned.add(c["number"])
        closed -= not_planned
        open_prs = set()
        for pr in self.gh_json(["pr", "list", "--repo", self.cfg["repo"], "--state", "open", "--json",
                                "headRefName", "--limit", "200"], []):
            m = re.match(r"agent/(\d+)-", pr.get("headRefName") or "")
            if m:
                open_prs.add(int(m.group(1)))
        # A card with an open agent PR keeps its Scope (read from the board) locked until the PR is merged/closed.
        pr_scope = {c["number"]: c["scope"] for c in cards if c["number"] in open_prs and c.get("scope")}

        def ctx(card):
            infl = dict(pr_scope)
            infl.update({n: cs["scope"] for n, cs in self.active(True).items()})
            infl.pop(card["number"], None)  # a card's own open PR is a rework, not a conflict
            return {"owner": self.cfg["owner"], "closed_issues": closed,
                    "open_agent_prs": open_prs - {card["number"]},
                    "inflight": [{"number": n, "scope": s} for n, s in infl.items()]}

        noted = self.state.setdefault("dep_wontdo_noted", [])
        for c in waiting:  # blocked only on a dependency: back to Ready once every dependency is Done
            deps = c["depends_on"]
            bad = [d for d in deps if d in not_planned]
            if bad:
                self.board.set_why(c["item_id"], "Blocked: needs Amnon — dependency %s closed as not planned"
                                   % ", ".join("#%s" % d for d in bad))
                if c["number"] not in noted:
                    noted.append(c["number"])
                    self.say(c["number"], "dependency %s was closed as not planned / Won't do: needs a human"
                             % ", ".join("#%s" % d for d in bad))
                    self._save_state()
                continue
            errs = P.lint(c, ctx(c), self.pol)
            if not [e for e in errs if not e.startswith("scope overlaps in-flight")]:
                names = ", ".join("#%s" % d for d in deps)
                self.board.set_status(c["item_id"], "Ready", why="Released: dependencies %s done" % names)
                self.say(c["number"], "released: dependencies %s done" % names)
                self.ledger("dep_released", card=c["number"], deps=list(deps))

        good = []
        self._deferred_now = set()
        for c in ready:
            errs = P.lint(c, ctx(c), self.pol)
            hard = [e for e in errs if not e.startswith("scope overlaps in-flight")]
            if hard:
                deps_only = all(DEP_ERR.match(e) for e in hard)
                why = ("Blocked: dependency %s not done" % ", ".join(re.findall(r"#\d+", " ".join(hard)))
                       if deps_only else "Blocked: lint — " + hard[0])
                self.board.set_status(c["item_id"], "Blocked", why=why)
                self.say(c["number"], "lint failed, not claimed:\n" + "\n".join("- " + e for e in hard))
                extra = {"reason": "deps"} if deps_only else {}
                self.ledger("lint_blocked", card=c["number"], errors=hard, **extra)
            elif not errs:
                good.append(c)
            else:
                self._defer_overlap(c, ctx(c))
        capped = None
        for c in P.order(good, self.state.get("top_hint")):
            if P.lint(c, ctx(c), self.pol):  # an overlap with a card claimed earlier this tick
                self._defer_overlap(c, ctx(c))
                continue
            if capped is None:
                infl = [{"est_tokens": cs["est_tokens"]} for cs in self.active(True).values()]
                ok, why, _warn = P.caps_ok(c, self._spent(86400), self._spent(7 * 86400), infl, self.pol)
                if ok:
                    self.state.get("deferred", {}).pop(str(c["number"]), None)
                    self._claim_one(c)
                    continue
                capped = why
            # No capacity: this card and every later one waits (the old loop stopped here).
            text = ("Waiting: max_parallel %s reached" % self.pol["max_parallel"]
                    if capped.startswith("max_parallel") else "Waiting: day/week token cap")
            self._defer(c, text, {"why": capped})
        # A card no longer deferred (claimed, blocked, moved off Ready) forgets its entry: a later
        # deferral logs again.
        seen = self.state.get("deferred", {})
        stale = [k for k in seen if k not in self._deferred_now]
        for k in stale:
            del seen[k]
        if stale:
            self._save_state()

    def _defer(self, c, text, extra):
        """Ready card that is not claimed: say why on the board; one claim_deferred per card per state change."""
        self.board.set_why(c["item_id"], text)
        self._deferred_now.add(str(c["number"]))
        seen = self.state.setdefault("deferred", {})
        sig = json.dumps([text, extra], sort_keys=True)
        if seen.get(str(c["number"])) != sig:
            seen[str(c["number"])] = sig
            self.ledger("claim_deferred", card=c["number"], **extra)
            self._save_state()

    def _defer_overlap(self, c, context):
        others, units = [], []
        for o in context["inflight"]:
            hit = [e for e in c["scope"] if P._scopes_overlap([e], o.get("scope") or [], self.pol["lock_units"])]
            if hit:
                others.append(o["number"])
                units += [e for e in hit if e not in units]
        if not others:  # overlap came from something that is no longer in flight: no stale "Waiting:"
            self.board.set_why(c["item_id"], "Ready: next tick")
            return
        text = "Waiting: scope overlaps %s (%s)" % (", ".join("#%s" % n for n in others),
                                                  ", ".join(os.path.basename(u.rstrip("/")) for u in units))
        self._defer(c, text, {"why": "scope overlap", "with": others, "units": units})

    def _claim_one(self, c):
        n = c["number"]
        old = self.state["cards"].get(str(n)) or {}
        slug = old.get("slug") or slugify(c.get("title"))  # a rework keeps its branch even if the title changed
        branch = old.get("branch") or "agent/%d-%s" % (n, slug)
        bundle = os.path.join(self.cfg["job_dir"], "card-%d-base.bundle" % n)
        self.board.set_status(c["item_id"], "In progress", why="In progress: builder round 1")
        self.ledger("claim", card=n, branch=branch, model=c["model"])
        cs = {"number": n, "active": False, "item_id": c["item_id"], "claimed_ts": self.now}
        try:
            self._claim_setup(c, old, cs, slug, branch, bundle)
        except Exception as e:
            cs["active"] = False
            self.ledger("error", card=n, error=repr(e)[:300])
            try:
                self.board.set_status(c["item_id"], "Blocked", why="Blocked: failed — could not start the run: %r" % (e,))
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
                self.board.set_status(c["item_id"], "Blocked", why="Blocked: failed — base bundle (git %s)" % argv[0])
                self.say(n, "could not prepare the base bundle (git %s): %s" % (argv[0], str(out)[-300:]), mention=True)
                self.ledger("blocked", card=n, why="bundle failed")
                return
        cs.update({"active": True, "stage": "builder", "attempt_id": None, "slug": slug, "branch": branch,
                   "bundle": bundle, "goal": c["goal"], "body": c.get("body") or "", "scope": c["scope"], "acceptance": c["acceptance"],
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
        if self.cfg.get("session_mode") == "desktop":
            self._start_desktop(cs, c)
        else:
            self._start(cs, c, "builder")
