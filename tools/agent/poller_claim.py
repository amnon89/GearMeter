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
import hashlib  # noqa: E402
import uuid  # noqa: E402

import plan_apply as PA  # noqa: E402
import policy as P  # noqa: E402
import worker as W  # noqa: E402
from poller_comments import iso  # noqa: E402


def slugify(title):
    s = re.sub(r"[^a-z0-9]+", "-", (title or "").lower()).strip("-")[:40].strip("-")
    return s or "card"


DEP_ERR = re.compile(r"^dependency #\d+ is not closed")
PLANNING = "Planning"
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

    def _sync_dep_labels(self, cards):
        """Purely visual: `blocked:dep` is on a card exactly when it is Blocked and a dependency is still open."""
        label = "blocked:dep"
        want = [c for c in cards if c.get("status") == "Blocked" and c.get("depends_on")]
        have = [c for c in cards if label in (c.get("labels") or [])]
        if not want and not have:
            return
        closed, not_planned = set(), set()  # same rule as _claim: not-planned / Won't-do is not "closed"
        for i in self.gh_json(["issue", "list", "--repo", self.cfg["repo"], "--state", "closed", "--json",
                               "number,stateReason", "--limit", "500"], []):
            (not_planned if i.get("stateReason") == "NOT_PLANNED" else closed).add(i["number"])
        wont = self.cfg.get("wont_do_status", "Won't do")
        for c in cards:
            if c.get("status") == "Done":
                closed.add(c["number"])
            elif c.get("status") == wont:
                not_planned.add(c["number"])
        closed -= not_planned
        want_nums = {c["number"] for c in want if any(d not in closed for d in c["depends_on"])}
        for c in cards:
            n, has = c["number"], label in (c.get("labels") or [])
            if n in want_nums and not any(d in not_planned for d in c["depends_on"]):
                try:  # visible reason on the board: only the dependencies still open, no comment
                    self.board.set_why(c["item_id"], "Waiting on " + ", ".join(
                        "#%s" % d for d in c["depends_on"] if d not in closed))
                except Exception:
                    pass
            try:
                if n in want_nums and not has:
                    self.board.add_label(n, label)
                elif n not in want_nums and has:
                    self.board.remove_label(n, label)
            except Exception as e:  # never block a tick over a label
                if not getattr(self, "_dep_label_warned", False):
                    self._dep_label_warned = True
                    self.ledger("dep_label_failed", card=n, error=str(e)[:200])

    def _claim(self, cards):
        self._sync_dep_labels(cards)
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
        # A card with an open agent PR keeps its Scope (read from the board) locked until the PR is merged/closed,
        # unless its board Status is in lock_release_statuses (parked: Blocked, Backlog, Triage by default).
        release = set(self.cfg.get("lock_release_statuses") or [])
        pr_scope = {c["number"]: c["scope"] for c in cards
                    if c["number"] in open_prs and c.get("scope") and c.get("status") not in release}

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
            planning, real = P.split_lint(errs, c, self.pol)
            if planning and not real and self._to_planning(c, planning):
                continue  # only planning fields missing: the planner fills them, not a human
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

    def _to_planning(self, c, planning):
        """Ready card whose only lint errors are planning fields -> Planning. False if the board has no
        Planning column (the card is then Blocked the old way)."""
        try:
            self.board.set_status(c["item_id"], PLANNING, why="Planning: " + planning[0])
        except ValueError:
            return False
        self.say(c["number"], "needs planning, not claimed:\n" + "\n".join("- " + e for e in planning))
        self.ledger("to_planning", card=c["number"], errors=planning)
        return True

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


PLAN_KEY_FIELDS = ("title", "body", "goal", "scope", "acceptance", "tier", "level", "type", "model", "effort",
                   "est_tokens", "depends_on")


def plan_key(c):
    """One planner run per issue edit: a hash of everything a human edits on the issue or its fields."""
    blob = json.dumps([c.get(k) for k in PLAN_KEY_FIELDS], sort_keys=True, default=str)
    return hashlib.sha256(blob.encode("utf-8")).hexdigest()[:16]


class PlanMixin:
    """Planner stage (card #14, launcher-design s4.3): Planning cards get one Opus planner run per issue edit;
    plan_apply validates and applies its plan; the parent waits on Blocked ("approve plan") for `/approve`."""

    def _plans(self):
        return self.state.setdefault("plans", {})

    def _plan_stage(self, cards):
        by_num, touched = {c["number"]: c for c in cards}, set()
        for k, st in list(self._plans().items()):
            c = by_num.get(int(k))
            before = st.get("status")
            if before == "running":
                self.guard(st, c, self._plan_collect, st, c)
            elif before == "awaiting":
                self.guard(st, c, self._plan_approval, st, c)
            if st.get("status") != before:
                touched.add(int(k))  # this tick's board snapshot is stale for it
        for c in cards:
            if c.get("status") != PLANNING or c["number"] in touched:
                continue
            st = self._plans().get(str(c["number"])) or {}
            if st.get("status") == "running":
                continue
            if st.get("key") == plan_key(c):
                self.board.set_why(c["item_id"], "Planning: planned already, edit the issue to re-plan")
                continue
            self.guard({"number": c["number"]}, c, self._plan_start, c)

    def _plan_start(self, c):
        n = c["number"]
        ctx = {"owner": self.cfg["owner"], "closed_issues": set(c.get("depends_on") or [])}
        _, real = P.split_lint(P.lint(c, ctx, self.pol), c, self.pol)
        if real:  # not owner-authored, poisoned, archived, closed: never planned
            self.board.set_status(c["item_id"], "Blocked", why="Blocked: lint — " + real[0])
            self.say(n, "not planned:\n" + "\n".join("- " + e for e in real))
            self.ledger("lint_blocked", card=n, errors=real)
            return
        cap = self.pol.get("planner") or {}
        est = cap.get("est_tokens", 180000)
        spend = self.state.setdefault("plan_spend", [])
        spend[:] = [s for s in spend if s[0] >= self.now - 86400]
        if sum(t for _, t in spend) + est > cap.get("day_cap", 4 * est):
            self.board.set_why(c["item_id"], "Waiting: planner day cap")
            return
        bundle = os.path.join(self.cfg["job_dir"], "card-%d-base.bundle" % n)
        os.makedirs(self.cfg["job_dir"], exist_ok=True)
        for argv in (["fetch", "origin", self.cfg["base_branch"]],
                     ["bundle", "create", bundle, "origin/" + self.cfg["base_branch"]]):
            rc, out = self.deps.git(argv, self.cfg["source_repo"])
            if rc != 0:
                self.board.set_why(c["item_id"], "Planning: base bundle failed (git %s), retrying" % argv[0])
                self.ledger("plan_bundle_failed", card=n, out=str(out)[-200:])
                return
        profile = c.get("type") == "profile"
        old = self.state["cards"].get(str(n)) or {}
        job = {"card": n, "slug": old.get("slug") or slugify(c.get("title")), "stage": "planner",
               "agent": "researcher" if profile else "architect", "model": "opus",
               "effort": "high" if profile else "medium", "prompt": self._plan_prompt(c),
               "base_bundle": bundle, "base_ref": "refs/remotes/origin/" + self.cfg["base_branch"],
               "max_budget_usd": cap.get("max_budget_usd", self.cfg["max_budget_usd"]),
               "timeout_s": self.cfg["timeout_s"], "max_turns": self.cfg["max_turns"],
               "verify_cmd": [self.cfg["agent_python"], "-c", "pass"], "repo": self.cfg["agent_repo"],
               "attempt_id": uuid.uuid4().hex}
        # No --json-schema: worker.build_cmd does not pass it (worker.py is outside card #14's Scope). The schema
        # rides in the prompt and the plan comes back as the answer's last ```json block (PA.extract_plan).
        # State first, then the job: the key is set at start, so a crash never re-runs the planner for one edit.
        self._plans()[str(n)] = {"number": n, "status": "running", "key": plan_key(c), "attempt_id": job["attempt_id"],
                                 "item_id": c["item_id"], "started_ts": self.now}
        self._save_state()
        W.write_job(self.cfg["job_dir"], job)
        self.ledger("plan_start", card=n, model="opus", effort=job["effort"], attempt_id=job["attempt_id"])
        self.board.set_why(c["item_id"], "Planning: planner running (opus %s)" % job["effort"])

    def _plan_prompt(self, c):
        head = "Card #%d: %s\n\nGoal: %s\nScope: %s\nAcceptance: %s\nTier: %s  Type: %s  Level: %s\n" % (
            c["number"], c.get("title", ""), c.get("goal") or "(none)", ", ".join(c.get("scope") or []) or "(none)",
            c.get("acceptance") or "(none)", c.get("tier") or "-", c.get("type") or "-", c.get("level") or "-")
        if (c.get("body") or "").strip():
            head += "\nIssue body:\n%s\n" % c["body"].strip()
        return head + (
            "\nYou are the planner. Follow CLAUDE.md. Do not edit or write files. Either fill this card's fields "
            "(kind self) or split it into at most 8 child tasks, one level deep (kind children); kind failed with "
            "questions if you cannot plan it.\n"
            "1. Impact search first: list every symbol, string, status name, config key and file the work changes "
            "in changes[]; grep each in tests/, tools/, .github/ and UpgradeScout.lua; record hits in impact[] as "
            "{term, file, why}. Every hit file goes into a Scope or into excluded[] with a reason.\n"
            "2. Routing from the CLAUDE.md matrix, with a one-line routing_reason per task and for the plan: hard "
            "(CLAUDE.md Hard tier, or tools/ci/gates.py, tools/ci/cli.py, tools/agent/policy.py, merge/approval code) "
            "is opus; bug/debug use effort high; easy chore/docs use haiku; otherwise sonnet medium.\n"
            "3. Run each acceptance command at the current base and set baseline_passes; new tests must fail now "
            "unless the type is chore or docs.\n"
            "End with the plan as one ```json fenced block matching this JSON schema:\n%s\n"
            "Then one line: RESULT: DONE, or RESULT: BLOCKED <question>.\n"
            % json.dumps(PA.load_schema(), separators=(",", ":"), sort_keys=True))

    def _plan_collect(self, st, c):
        n = st["number"]
        r = W.read_result(self.cfg["job_dir"], n, "planner")
        if not r or r.get("attempt_id") != st.get("attempt_id"):
            # The worker kills a run at timeout_s; past that plus stall_s with no result, it never will write one.
            limit = self.cfg["timeout_s"] + self.cfg.get("stall_s", 600)
            if c is not None and self.now - st.get("started_ts", self.now) > limit:
                st.update(ended_ts=self.now)
                try:  # never taken by a worker: withdraw it so it can't spend Opus after the card is Blocked
                    os.remove(W._base(self.cfg["job_dir"], n, "planner") + ".job.json")
                except OSError:
                    pass
                self.ledger("plan_stale", card=n, attempt_id=st.get("attempt_id"))
                self._plan_failed(st, c, ["planner produced no result within %ds" % limit], None)
            return
        cli = r.get("cli") or {}
        tokens = int(P.set_tokens(cli.get("usage"), "opus", self.pol))
        self.state["spend"].append([self.now, tokens])
        self.state.setdefault("plan_spend", []).append([self.now, tokens])
        st.update(status="failed", tokens=tokens, ended_ts=self.now)  # nothing below may re-apply this result
        self._save_state()
        self.ledger("plan_done", card=n, tokens=tokens, classify=r.get("classify"))
        if c is None:
            st["status"] = "gone"
            return
        cls = (r.get("classify") or [None, ""])
        plan = PA.extract_plan(cli)
        if cls[0] == "blocked":
            return self._plan_failed(st, c, [cls[1] or "planner blocked"], plan)
        if cls[0] not in ("ok", None) or plan is None:
            return self._plan_failed(st, c, ["planner run failed: %s" % (cls[1] or "no plan in the output")], plan)
        root = self.cfg.get("plan_root") or self.cfg["source_repo"]
        errs = PA.check(plan, self.pol, root if os.path.isdir(root) else None)
        if errs:
            return self._plan_failed(st, c, errs, plan)
        path = os.path.join(self.cfg["job_dir"], ".agent", "card-%d-plan.json" % n)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        W._atomic_json(path, plan)
        try:
            res = PA.apply(plan, c, self.deps.gh, self.board, self.cfg)
        except Exception as e:  # part-way: name what already exists, so nothing is orphaned silently
            made = list(getattr(e, "created", []))
            errs = ["applying the plan failed: %s" % e]
            if made:
                errs.append("already created, close or adopt: " + ", ".join("#%d" % m for m in made))
            st["created"] = made
            return self._plan_failed(st, c, errs, plan, created=made)
        kids = res["children"]
        self.say(n, PA.plan_comment(plan, res["parent_status"], res["child_status"], [k["number"] for k in kids],
                                    res["warnings"]))
        names = ", ".join("#%d" % k["number"] for k in kids)
        if res["parent_status"] == "Ready":
            self.board.set_status(c["item_id"], "Ready", why="Ready: planned (easy, self)")
            st["status"] = "applied"
        elif res["child_status"] == "Ready":
            self.board.set_status(c["item_id"], "Blocked", why="Blocked: epic, children %s Ready (auto-ready)" % names)
            st["status"] = "applied"
        else:
            self.board.set_status(c["item_id"], "Blocked", why="Blocked: approve plan (comment /approve)")
            st["status"] = "awaiting"
        st.update(kind=plan["kind"], children=kids, plan_ts=iso(self.now))
        self._save_state()
        self.ledger("plan_applied", card=n, kind=plan["kind"], children=[k["number"] for k in kids],
                    parent_status=res["parent_status"], child_status=res["child_status"],
                    routing_reason=plan["routing_reason"])

    def _plan_failed(self, st, c, errs, plan, created=()):
        st["status"] = "failed"
        qs = [q for q in ((plan or {}).get("questions") or []) if isinstance(q, str)]
        self.board.set_status(c["item_id"], "Blocked", why="Blocked: planner — " + errs[0])
        body = ("planner failed part-way:\n" if created else "planner failed, nothing created:\n") + \
            "\n".join("- " + e for e in errs)
        if qs:
            body += "\n\nPlanner questions:\n" + "\n".join("- " + q for q in qs)
        self.say(st["number"], body, mention=True)
        self.ledger("plan_failed", card=st["number"], errors=errs[:20])
        self._save_state()

    def _plan_approval(self, st, c):
        n = st["number"]
        if c is None or c.get("status") != "Blocked":
            st["status"] = "dropped"  # dragged elsewhere: the human took over
            self.ledger("plan_dropped", card=n, status=(c or {}).get("status"))
            self._save_state()
            return
        ok = False
        for cm in self.comments_of(n):
            body = cm.get("body") or ""
            if ((cm.get("user") or {}).get("login") == self.cfg["owner"] and "<!-- gm-agent" not in body
                    and (cm.get("created_at") or "") > st.get("plan_ts", "")
                    and any(l.strip() == "/approve" for l in body.splitlines())):
                ok = True
                break
        if not ok:
            return
        for k in st.get("children") or []:
            self.board.set_status(k["item_id"], "Ready", why="Ready: plan approved on #%d" % n)
        if st.get("kind") == "self":
            self.board.set_status(c["item_id"], "Ready", why="Ready: plan approved")
        else:
            self.board.set_why(c["item_id"], "Blocked: epic, children approved")
        st["status"] = "approved"
        self._save_state()
        self.say(n, "plan approved: %s Ready" % (", ".join("#%d" % k["number"] for k in st.get("children") or [])
                                                  or "this card"))
        self.ledger("plan_approved", card=n, children=[k["number"] for k in st.get("children") or []])
