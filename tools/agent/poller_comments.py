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

    def identity_ok(self, startup=False):
        """gh login must be the bot, or the owner (ledgered once per process; rollback must still work).
        Anyone else: refuse. An unreadable login fails closed at startup, is tolerated on later ticks."""
        who = (self.gh_json(["api", "user"], {}) or {}).get("login")
        if not who:
            return not startup
        if who == self.cfg["bot"]:
            return True
        if who == self.cfg["owner"]:
            if not getattr(self, "_id_warned", False):
                self._id_warned = True
                self.ledger("identity_warning", login=who, expected=self.cfg["bot"])
            return True
        self.ledger("identity_refused", login=who, expected=self.cfg["bot"])
        return False

    def annotate_bot_cards(self, cards):
        """Mark bot-authored Ready/Blocked cards with the owner-ok verdict (`_bot`, `_owner_ok`; read by policy.lint)."""
        bot = self.cfg.get("bot")
        cand = [c["number"] for c in cards if bot and bot != self.cfg["owner"] and c.get("author") == bot
                and c.get("status") in ("Ready", "Blocked")]
        ok = self.owner_ok_cards(cand) if cand else set()
        for c in cards:
            c.pop("_bot", None)
            c.pop("_owner_ok", None)
            if c["number"] in cand:
                c["_bot"], c["_owner_ok"] = bot, c["number"] in ok

    def owner_ok_cards(self, numbers):
        """Subset of `numbers` whose latest owner-ok label event was applied by the owner (issue timeline)."""
        ok = set()
        for n in numbers:
            state = False
            for ev in self.gh_pages("repos/%s/issues/%d/timeline" % (self.cfg["repo"], n)):
                if (ev.get("label") or {}).get("name") != "owner-ok":
                    continue
                if ev.get("event") == "labeled":
                    state = state or (ev.get("actor") or {}).get("login") == self.cfg["owner"]
                elif ev.get("event") == "unlabeled":
                    state = False
            if state:
                ok.add(n)
        return ok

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

    def _owner_comments(self, n, since):
        out = []
        for c in self.comments_of(n):
            body = c.get("body") or ""
            login = (c.get("user") or {}).get("login")
            if login != self.cfg["owner"] or "<!-- gm-agent" in body:
                continue
            if (c.get("created_at") or "") > (since or ""):
                out.append(body)
        return out
