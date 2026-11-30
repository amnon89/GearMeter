"""Poller handler group: the progress channel (stage field + progress comment)."""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import worker as W  # noqa: E402

PROGRESS_MAX = 59000  # GitHub rejects comment bodies of 65536+ chars; stay well below


class ProgressMixin:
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
        for n, cs in self.active(True).items():  # desktop sessions report for themselves; the link is ours
            if cs.get("desktop") and by_num.get(n):
                try:
                    self._write_progress(pr, n, cs, pr.MARKER + "\nRunning as a desktop session; it reports on the card itself.")
                except Exception as e:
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

    def _progress_body(self, pr, n, head, history, hb, stalled, claimed_ts=None):
        body = pr.render_progress(head, history, hb, self.now, stalled=stalled, claimed_ts=claimed_ts)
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

    def _session_header(self, cs):
        sid = cs.get("desktop_session_id")
        if not sid:
            return ""
        return "[Open the session](claude://code/continue?session=%s)\nWorktree: `%s`\n\n" % (sid, cs.get("worktree") or "")

    def _write_progress(self, pr, n, cs, body):
        body = self._session_header(cs) + body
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
        text = pr.stage_line(cs["history"], hb, self.now, stalled=stalled, active_ts=cs["last_change_ts"],
                             claimed_ts=cs.get("claimed_ts"))
        if text != cs.get("last_stage_text"):
            self.board.set_field(card["item_id"], self.cfg["stage_field"], text)
            cs["last_stage_text"] = text
        body = self._progress_body(pr, n, {"number": n, "title": card.get("title"), "level": card.get("level")},
                                   cs["history"], hb, stalled, cs.get("claimed_ts"))
        self._write_progress(pr, n, cs, body)
        if stalled:
            if not cs.get("stall_notified"):
                cs["stall_notified"] = True
                self.say(n, "stage %s looks stalled: no heartbeat change for %d min" % (stage, self.cfg["stall_s"] // 60),
                         mention=True)
        else:
            cs["stall_notified"] = False
