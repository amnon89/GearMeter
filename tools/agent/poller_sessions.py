"""Poller handler group: card sessions as unattended Claude Desktop sessions (session_mode "desktop").

spawn: git worktree, `claude --bg`, stop, `claude --bg --resume <id> "/desktop"`, registry check, Session field.
events: one peer send by registry name; resume first when the session isn't live; board comment and a
claude://code/new deep link when that fails. Never `claude --resume -p`, never the messaging pipe."""
import getpass
import os
import sys
import time
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import peer_send as PS  # noqa: E402


class SessionsMixin:
    def _desktop(self):
        return self.cfg.get("session_mode") == "desktop"

    def _check_desktop_user(self):
        """desktop mode runs as the interactive user (the GearMeterPoller task), never as the agent account."""
        who = getattr(self.deps, "user", getpass.getuser)()
        if who.lower() != str(self.cfg.get("desktop_user", "amnon")).lower():
            raise RuntimeError("session_mode desktop must run as %s in the interactive logon, not as %s"
                               % (self.cfg.get("desktop_user", "amnon"), who))

    def _claude(self, argv, cwd):
        run = getattr(self.deps, "claude", None) or PS.real_run
        return run(argv, cwd, PS.clean_env())

    def _sdir(self):
        return self.cfg.get("sessions_dir") or PS.default_sessions_dir()

    def _wait_registry(self, sid):
        return PS.wait_for(sid, self._sdir(), self.cfg.get("desktop_wait_tries", 30),
                           self.cfg.get("desktop_wait_s", 1.0), getattr(self.deps, "sleep", time.sleep))

    @staticmethod
    def _slash(p):
        return p.replace("\\", "/")

    def _desktop_prompt(self, cs, card):
        return ("You are the session for card #%d: %s\nGoal: %s\nScope: %s\nAcceptance: %s\n"
                "Run the whole pipeline yourself: qa, builder, reviewer (up to 5 rounds), runner proof, then the PR. "
                "Ask questions as comments on the card instead of stopping.\n%s"
                % (cs["number"], card.get("title") or "", cs["goal"], ", ".join(cs["scope"]), cs["acceptance"],
                   cs.get("body") or ""))

    def _start_desktop(self, cs, card):
        n, repo = cs["number"], self.cfg["agent_repo"]
        rel = ".claude/worktrees/%d-%s" % (n, cs["slug"])
        wt = self._slash(os.path.join(repo, rel))
        exists = self.deps.git(["show-ref", "--verify", "--quiet", "refs/heads/" + cs["branch"]], repo)[0] == 0
        add = ["worktree", "add", rel, cs["branch"]] if exists else ["worktree", "add", "-b", cs["branch"], rel]
        rc, out = self.deps.git(add, repo)
        if rc != 0:
            raise RuntimeError("git worktree add failed: %s" % str(out)[-200:])
        sid = None
        try:
            rc, out = self._claude(["claude", "--bg", "--model", cs["model"], self._desktop_prompt(cs, card)], wt)
            m = PS.UUID_RE.search(out or "")
            if rc != 0 or not m:
                raise RuntimeError("claude --bg failed: %s" % str(out)[-200:])
            sid = m.group(0)
            self._claude(["claude", "stop", sid], wt)
            rc, out = self._claude(["claude", "--bg", "--resume", sid, "/desktop"], wt)
            if rc != 0 or not self._wait_registry(sid):
                raise RuntimeError("session %s did not appear in the registry" % sid)
        except Exception as e:
            self._spawn_failed(cs, card, repo, rel, wt, sid, e, drop_branch=not exists)
            return
        cs.update(desktop=True, desktop_session_id=sid, worktree=wt, last_event_iso=self._iso_now())
        self._set_session(card, sid, wt)  # only after the registry shows it
        self.ledger("desktop_spawn", card=n, session=sid, worktree=wt)
        self._save_state()

    def _spawn_failed(self, cs, card, repo, rel, wt, sid, err, drop_branch=True):
        """Undo a half-made spawn: stop the session, drop the worktree, Blocked + comment. The branch is
        deleted only if this spawn created it: a rework's existing branch holds earlier rounds' work."""
        n = cs["number"]
        cs["active"] = False
        for step in ((["claude", "stop", sid], True) if sid else None,
                     (["worktree", "remove", "--force", rel], False),
                     (["branch", "-D", cs["branch"]], False) if drop_branch else None):
            if not step:
                continue
            try:
                if step[1]:
                    self._claude(step[0], wt)
                else:
                    self.deps.git(step[0], repo)
            except Exception:
                pass
        self.ledger("error", card=n, error=repr(err)[:300])
        self.board.set_status(card["item_id"], "Blocked")
        self.say(n, "blocked: could not start the desktop session (worktree and branch removed): %s" % (err,),
                 mention=True)
        self._save_state()

    def _iso_now(self):
        from poller_comments import iso
        return iso(self.now)

    def _deliver(self, n, text):
        """Peer-send one board event to card n's session; resume it first if it isn't live. True on success."""
        cs = self.state["cards"].get(str(n)) or {}
        sid, wt = cs.get("desktop_session_id"), cs.get("worktree")
        if not sid:
            return False
        sd = self._sdir()
        ent = PS.entry_for(sid, sd)
        if not ent:
            try:
                self._claude(["claude", "--bg", "--resume", sid, "/desktop"], wt)
            except Exception:
                pass
            ent = self._wait_registry(sid)
        if not ent:
            return self._deliver_failed(n, cs, "session is not live and resume failed", text)
        st, detail = PS.send_by_name(ent.get("name"), text, getattr(self.deps, "claude", None), sd)
        if st == PS.OK:
            cs.pop("delivery_failed_for", None)
            self.ledger("peer_send", card=n, session=sid)
            return True
        if st == PS.DUPLICATE:
            return self._deliver_failed(n, cs, detail + "; rename one of them", text, link=False)
        return self._deliver_failed(n, cs, "peer send %s: %s" % (st, detail), text)

    def _deliver_failed(self, n, cs, why, text="", link=True):
        """Comment once per failing event (keyed by its text); later ticks retry silently."""
        if cs.get("delivery_failed_for") == text:
            return False
        cs["delivery_failed_for"] = text
        self._save_state()
        msg = "could not deliver an event to the card session (%s)." % why
        if link:
            msg += " Open it with [this link](%s) (prefill only; press Enter)." % self._deep_link_for(n, cs)
        self.say(n, msg, mention=True)
        self.ledger("peer_send_failed", card=n, why=why[:200])
        return False

    def _deep_link_for(self, n, cs):
        prompt = "Continue card #%d; check the card for new comments." % n
        return "claude://code/new?folder=%s&q=%s" % (urllib.parse.quote(cs.get("worktree") or "", safe=""),
                                                     urllib.parse.quote(prompt, safe=""))

    def _desktop_events(self):
        """New owner comments on a desktop card go to its session."""
        for n, cs in self.active(True).items():
            if not cs.get("desktop"):
                continue
            since = cs.get("last_event_iso") or ""
            new = sorted(((c.get("created_at") or "", c.get("body") or "") for c in self.comments_of(n)
                          if (c.get("user") or {}).get("login") == self.cfg["owner"]
                          and "<!-- gm-agent" not in (c.get("body") or "")
                          and (c.get("created_at") or "") > since), key=lambda t: t[0])
            for ts, body in new:
                if not self._deliver(n, "New comment on card #%d from the owner:\n%s" % (n, body)):
                    break  # keep this and later comments; retried next tick
                cs["last_event_iso"] = ts
                self._save_state()
