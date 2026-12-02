#!/usr/bin/env python3
"""The in-game check issue: one open GitHub issue (label `in-game`) listing what changed since
the last stable release and the in-game checks, as tick boxes, collected from the merged PRs.

    release_check.py collect <candidate_tag>   (nightly, after the pre-release) open or update it
    release_check.py ready                     (issue event) print "yes <sha> <version>" or "no"
    release_check.py cf-tag <version>          tag for the CurseForge upload (beta unless CF_RELEASE_TYPE=release)
    release_check.py alpha-tag <nightly_tag>   tag for the nightly's CurseForge upload (Alpha)

When Amnon ticks every box (or closes the issue as completed), ingame-check.yml tags the stable
release from the candidate commit recorded in the issue.
Needs `gh` (GH_TOKEN, GH_REPO) and git with tags. Pure helpers are unit-tested in tests/test_release_check.py.
"""
import json
import os
import re
import subprocess
import sys

LABEL = "in-game"
MARK = re.compile(r"<!-- candidate: (\w+) (\S+) -->")
BOX = re.compile(r"^- \[( |x|X)\] (.+)$", re.M)
# The cleanslate merge (#108): PRs before it predate this process, so until the first stable
# release a candidate lists PRs from here, not from the start of history.
BASELINE = "b8231341f0020b10d6ae643f4bc0632f9e46dcd6"


def sh(*cmd):
    return subprocess.run(cmd, check=True, capture_output=True, text=True).stdout.strip()


def next_version(v):
    """0.29.0 -> 0.30.0: every stable release is a minor bump."""
    major, minor = v.split(".")[:2]
    return f"{major}.{int(minor) + 1}.0"


def section(body, heading):
    """Text after a '**Heading**' marker up to the next '**' heading line."""
    # skips the template's hint, e.g. **What** (player-visible effect, ...):
    m = re.search(r"\*\*" + re.escape(heading) + r"\*\*[ \t]*(?:\([^)\n]*\))?[ \t]*:?(.*?)(?=\n\*\*|\Z)",
                  body or "", re.S)
    return m.group(1).strip() if m else ""


def pr_entry(pr):
    """(what, [check items]) from a PR body following .github/pull_request_template.md."""
    body = pr.get("body") or ""
    what = section(body, "What").split("\n")[0].lstrip(": ").strip() or pr["title"]
    checks = [t.strip() for _, t in BOX.findall(section(body, "Check in game")) if t.strip()]
    return what, checks


def build_body(prs, sha, version, old_body=""):
    ticked = {t.strip() for s, t in BOX.findall(old_body or "") if s in "xX"}
    lines = [f"Candidate for **v{version}**, installed on the PC by the nightly pre-release.",
             "Tick every box once it works in game; the last tick tags the stable release.",
             "Something wrong: leave it unticked and comment `bug: ...` naming the PR"
             " (e.g. \"bug: #87 still too wide\"); it is filed as a bug. Other comments are just comments.", "",
             "## What changed", ""]
    checks = []
    for pr in prs:
        what, items = pr_entry(pr)
        lines.append(f"- #{pr['number']} {what}")
        checks += [f"#{pr['number']}: {c}" for c in items]
    lines += ["", "## Check in game", ""]
    lines += [f"- [{'x' if c in ticked else ' '}] {c}" for c in checks] or ["(nothing to check in game: close the issue to release)"]
    lines += ["", f"<!-- candidate: {sha} {version} -->"]
    return "\n".join(lines)


def ready(body, state_reason=None):
    """(sha, version) when the release should be tagged, else None."""
    m = MARK.search(body or "")
    if not m:
        return None
    boxes = [s for s, _ in BOX.findall(body)]
    done = state_reason == "completed" or (boxes and all(s in "xX" for s in boxes))
    return (m.group(1), m.group(2)) if done else None


def log_range(tags):
    """git range holding this candidate's PRs; tags newest first."""
    stable = next((t for t in tags if "-" not in t), None)
    return f"{stable}..HEAD" if stable else f"{BASELINE}..HEAD"


def merged_prs_since_stable():
    rng = log_range(sh("git", "tag", "--list", "v*", "--sort=-creatordate").split())
    nums = re.findall(r"Merge pull request #(\d+)", sh("git", "log", "--first-parent", "--merges", "--format=%s", rng))
    prs = [json.loads(sh("gh", "pr", "view", n, "--json", "number,title,body")) for n in reversed(nums)]
    return prs


def open_issue():
    found = json.loads(sh("gh", "issue", "list", "--label", LABEL, "--state", "open", "--json", "number,body", "--limit", "1"))
    return found[0] if found else None


def collect():
    toc = open("GearMeter.toc", encoding="utf-8").read()
    version = next_version(re.search(r"^## Version:\s*(\S+)", toc, re.M).group(1))
    prs = merged_prs_since_stable()
    if not prs:
        print("nothing merged since the last stable release")
        return
    sha = sh("git", "rev-parse", "HEAD")
    issue = open_issue()
    body = build_body(prs, sha, version, issue["body"] if issue else "")
    owner = os.environ["GH_REPO"].split("/")[0]
    if issue:
        sh("gh", "issue", "edit", str(issue["number"]), "--body", body)
        print(f"updated #{issue['number']}")
    else:
        print(sh("gh", "issue", "create", "--title", f"In-game check v{version}", "--label", LABEL,
                 "--assignee", owner, "--body", body))


def cf_tag(version, release_type=None):
    """Tag the CurseForge packager sees: its name alone sets the file type there. Beta until the
    repo variable CF_RELEASE_TYPE is 'release' (Amnon's call that the addon is stable)."""
    return f"v{version}" if (release_type or "").strip().lower() == "release" else f"v{version}-beta"


def alpha_tag(nightly_tag):
    """Local tag the packager sees for a nightly: v0.31.0-beta.20261203 -> v0.31.0-alpha.20261203,
    so CurseForge files it as Alpha (the GitHub pre-release keeps its -beta tag)."""
    return nightly_tag.replace("-beta", "-alpha", 1)


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "collect":
        collect()
    elif cmd == "cf-tag":
        print(cf_tag(sys.argv[2], os.environ.get("CF_RELEASE_TYPE")))
    elif cmd == "alpha-tag":
        print(alpha_tag(sys.argv[2]))
    elif cmd == "ready":
        r = ready(os.environ.get("ISSUE_BODY", ""), os.environ.get("STATE_REASON"))
        print(f"yes {r[0]} {r[1]}" if r else "no")
    else:
        sys.exit(__doc__)
