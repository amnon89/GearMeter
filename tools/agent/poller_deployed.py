"""DeployedMixin: a `deployed` label on a Testing card exactly while its build is installed and verified.

Read-only on the validation lock and the install. All file I/O goes through deps (read_text, file_sha256),
git through deps.git. Off (no-op) unless every path key is configured."""
import json
import os

KEYS = ("validation_lock", "deploy_history_dir", "install_dir", "deploy_hash_file")


class DeployedMixin:
    def _deployed_check(self, card, lock, rec):
        """-> (True, info) | (False, reason) | (None, why) when unknown (git error)."""
        f = self.cfg["deploy_hash_file"]
        want = ((lock or {}).get("files") or {}).get(f)
        if not lock or not want:
            return False, "validation lock missing or unreadable"
        if str(lock.get("task")) != str(card["number"]):
            return False, "another task holds the validation lock (task %s)" % lock.get("task")
        if not rec or rec.get("via") != "validation" or (rec.get("files") or {}).get(f) != want:
            return False, "no matching validation deploy record"
        if self.deps.file_sha256(os.path.join(self.cfg["install_dir"], f)) != want:
            return False, "installed file differs from the deployed build"
        if not rec.get("commit") or rec.get("shippedFilesDirty"):
            return False, "deployed build has uncommitted changes, not on any branch"
        branch = lock.get("branch") or ""
        repo = self.cfg.get("agent_repo") or self.cfg.get("source_repo")
        rc, _ = self.deps.git(["fetch", "origin", branch], repo)
        if rc != 0:
            return None, "git fetch failed for %s" % branch
        rc, _ = self.deps.git(["cat-file", "-e", "origin/%s:%s" % (branch, f)], repo)
        if rc != 0:  # `git diff -- F` is quiet for a path missing on both sides: never read that as "unchanged"
            return False, "origin/%s has no %s" % (branch, f)
        rc, _ = self.deps.git(["diff", "--quiet", rec["commit"], "origin/%s" % branch, "--", f], repo)
        if rc == 1:
            return False, "branch moved since deploy (%s changed on origin/%s)" % (f, branch)
        if rc != 0:
            return None, "git diff failed for %s (rc %s)" % (branch, rc)
        return True, {"branch": branch, "version": rec.get("version"), "sha": want}

    def _sync_deployed(self, cards):
        try:
            if any(not self.cfg.get(k) for k in KEYS):
                return
            label = self.cfg.get("deployed_label") or "deployed"
            f = self.cfg["deploy_hash_file"]
            testing = [c for c in cards if c.get("status") == "Testing"]
            have = {c["number"] for c in cards if label in (c.get("labels") or [])}
            if not testing and not have:
                return
            try:
                lock = json.loads(self.deps.read_text(self.cfg["validation_lock"]) or "")
                lock = lock if isinstance(lock, dict) else None
            except ValueError:
                lock = None
            try:
                rec = json.loads(self.deps.read_text(
                    os.path.join(self.cfg["deploy_history_dir"], "installed.json")) or "")
                rec = rec if isinstance(rec, dict) else None
            except ValueError:
                rec = None
            seen = self.state.setdefault("deployed", {})
            tnums = {c["number"] for c in testing}
            for c in cards:
                n, has = c["number"], c["number"] in have
                try:
                    if n not in tnums:
                        if has:
                            self.board.remove_label(n, label)
                            seen.pop(str(n), None)
                            self.ledger("deployed_off", card=n, reason="left Testing")
                        continue
                    ok, info = self._deployed_check(c, lock, rec)
                    if ok is None:
                        if not getattr(self, "_deployed_git_warned", False):
                            self._deployed_git_warned = True
                            self.ledger("deployed_check_failed", card=n, error=info)
                        continue
                    if ok and not has:
                        self.board.add_label(n, label)
                        if not seen.get(str(n)):
                            seen[str(n)] = True
                            self.ledger("deployed_on", card=n, branch=info["branch"], version=info["version"])
                            self.say(n, "Deployed for testing: `%s` installed as `%s`, %s sha256 %s verified. "
                                     "Reload the product and run the test plan on the PR."
                                     % (info["branch"], info["version"], f, info["sha"][:12]))
                    elif ok:
                        seen[str(n)] = True
                    elif has:
                        self.board.remove_label(n, label)
                        seen.pop(str(n), None)
                        self.ledger("deployed_off", card=n, reason=info)
                        self.say(n, "No longer deployed for testing: %s." % info)
                except Exception as e:  # never block a tick over a label
                    if not getattr(self, "_deployed_warned", False):
                        self._deployed_warned = True
                        self.ledger("deployed_label_failed", card=n, error=str(e)[:200])
        except Exception as e:
            try:
                self.ledger("deployed_label_failed", error=repr(e)[:200])
            except Exception:
                pass
