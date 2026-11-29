"""Idempotent setup of the launcher control issue (launcher-v2.md control labels).

Creates the `pause` and `stop-all` labels and one control issue, and records the
issue number in poller.json ("control_issue"). Safe to re-run: labels use
`gh label create --force`; the issue is reused if poller.json already points at an
open issue, else found by exact title, else created. poller.json is rewritten
only when the number changes.

Stdlib only. gh is injected: gh(argv: list[str]) -> stdout str (raises on failure).
"""
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TITLE = "Launcher control"
LABELS = (("pause", "fbca04", "Launcher: stop claiming new cards"),
          ("stop-all", "b60205", "Launcher: stop claiming and stop running cards"))
BODY = ("Control issue for the agent launcher. Add the `pause` label to stop claiming "
        "new cards; add `stop-all` to also stop running cards. Remove the label to resume. "
        "Do not close.")


def real_gh(argv):
    r = subprocess.run(["gh"] + argv, capture_output=True, encoding="utf-8", timeout=60)
    if r.returncode != 0:
        raise RuntimeError("gh %s failed (exit %s): %s" % (" ".join(argv[:2]), r.returncode,
                                                           (r.stderr or r.stdout or "").strip()[-500:]))
    return r.stdout


def _is_open(gh, repo, number):
    try:
        data = json.loads(gh(["issue", "view", str(number), "--repo", repo, "--json", "state,title"]) or "{}")
    except RuntimeError:
        return False
    return (data.get("state") or "").upper() == "OPEN"


def setup(cfg_path, gh=real_gh):
    with open(cfg_path, encoding="utf-8") as f:
        cfg = json.load(f)
    repo = cfg["repo"]
    for name, color, desc in LABELS:
        gh(["label", "create", name, "--repo", repo, "--color", color, "--description", desc, "--force"])
    number = cfg.get("control_issue")
    if not (isinstance(number, int) and not isinstance(number, bool) and _is_open(gh, repo, number)):
        found = json.loads(gh(["issue", "list", "--repo", repo, "--state", "open", "--search",
                               '"%s" in:title' % TITLE, "--json", "number,title"]) or "[]")
        hits = sorted(i["number"] for i in found if i.get("title") == TITLE)
        if hits:
            number = hits[0]
        else:
            url = gh(["issue", "create", "--repo", repo, "--title", TITLE, "--body", BODY]).strip()
            number = int(url.rstrip("/").rsplit("/", 1)[-1])
    if cfg.get("control_issue") != number:
        cfg["control_issue"] = number
        with open(cfg_path, "w", encoding="utf-8") as f:
            json.dump(cfg, f, indent=2)
            f.write("\n")
    return number


if __name__ == "__main__":
    path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "poller.json")
    print("control issue #%d" % setup(path))
