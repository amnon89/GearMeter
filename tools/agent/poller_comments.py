"""Poller handler group: GitHub comment/gh helpers. Also the shared base constants every other
poller_* module imports (this module imports no other poller module, so nothing is circular)."""
import json
import time

MARKER = "<!-- gm-agent:poller -->"
GIT_NOHOOKS = ["-c", "core.hooksPath=NUL"]


def iso(ts):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(ts))


class CommentsMixin:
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

    def forward_comments(self, cards):
        """Forward the board owner's new comments on running cards to the card's live session (peer send).

        cards: board cards (need "number" and "session"). The Session field is "<id> <worktree>"; only the
        id is used. Per-card watermark cs["comment_wm"] = [created_at, comment id]; edits never move it.
        Not live / failed: nothing advances, so the comment is retried on the next tick. Desktop-mode cards
        are handled by _desktop_events and skipped here."""
        import peer_send as PS
        sd = self.cfg.get("sessions_dir") or PS.default_sessions_dir()
        for card in cards:
            n = card["number"]
            cs = self.state["cards"].get(str(n))
            sid = (card.get("session") or "").split(" ")[0]
            if not cs or not cs.get("active") or cs.get("desktop") or not sid:
                continue
            if "comment_wm" not in cs:  # first sight: only comments from now on
                cs["comment_wm"] = [iso(self.now), 1 << 62]
                self._save_state()
                continue
            wm = tuple(cs["comment_wm"])
            new = sorted(((c.get("created_at") or "", c.get("id") or 0, c) for c in self.comments_of(n)
                          if (c.get("created_at") or "", c.get("id") or 0) > wm), key=lambda t: t[:2])
            for ts, cid, c in new:
                body, author = c.get("body") or "", (c.get("user") or {}).get("login") or ""
                if "<!-- gm-agent" in body:
                    pass  # poller / gm-agent marker comment: never forwarded, no noise
                elif author != self.cfg["owner"]:
                    self.ledger("comment_not_forwarded", card=n, comment=cid, author=author)
                    self.say(n, "comment %s by @%s was not forwarded to the card session (only %s is)."
                             % (cid, author, self.cfg["owner"]))
                else:
                    st, detail = PS.send_to_session(sid, PS.comment_message(n, body),
                                                    getattr(self.deps, "claude", None), sd)
                    if st == PS.OK:
                        self.ledger("comment_forwarded", card=n, comment=cid, session=sid, cost=0.005)
                    elif st == PS.NOT_LIVE:
                        break  # queued: the watermark stays, so it goes out on the first tick it is live
                    else:
                        if cs.get("fwd_failed_for") != cid:
                            cs["fwd_failed_for"] = cid
                            self.say(n, "could not forward comment %s to the card session (%s): %s"
                                     % (cid, st, detail), mention=True)
                            self.ledger("comment_forward_failed", card=n, comment=cid, why=st)
                        self._save_state()
                        break
                cs["comment_wm"] = [ts, cid]
                self._save_state()

    def _owner_comments(self, n, since):
        out = []
        for c in self.comments_of(n):
            body = c.get("body") or ""
            if (c.get("user") or {}).get("login") != self.cfg["owner"] or "<!-- gm-agent" in body:
                continue
            if (c.get("created_at") or "") > (since or ""):
                out.append(body)
        return out
