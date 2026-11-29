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

    def _owner_comments(self, n, since):
        out = []
        for c in self.comments_of(n):
            body = c.get("body") or ""
            if (c.get("user") or {}).get("login") != self.cfg["owner"] or "<!-- gm-agent" in body:
                continue
            if (c.get("created_at") or "") > (since or ""):
                out.append(body)
        return out
