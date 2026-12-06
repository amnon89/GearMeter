#!/usr/bin/env python3
"""The in-game check issue: one open GitHub issue (label `in-game`) listing what changed since
the last stable release and the in-game checks, as tick boxes, collected from the merged PRs.

    release_check.py collect <candidate_tag>   (nightly, after the pre-release) open or update it
    release_check.py ready                     (issue event) print "yes <sha> <version>" or "no"
    release_check.py notes <range> <cf> <gh>   write the CurseForge (players only) and GitHub release notes
    release_check.py cf-tag <version>          tag for the CurseForge upload (beta unless CF_RELEASE_TYPE=release)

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
    """Text under a heading in a PR body. The heading may be '**X**', a markdown heading ('## X')
    or a plain line 'X' / 'X:', any case, with an optional '(hint)' and ':' after it. The section
    ends at the next heading of any of those forms, or at a blank line followed by non-list text."""
    h = re.escape(heading)
    start = re.compile(r"^\s*(?:\*\*" + h + r":?\*\*|#{1,6}[ \t]*\*{0,2}" + h + r"\*{0,2}(?=[ \t(:]|$)|" + h +
                       r"(?=[ \t]*[(:]|[ \t]*$))[ \t]*(?:\([^)\n]*\))?[ \t]*:?(.*)$", re.I)
    out, found, gap = [], False, False
    for line in (body or "").splitlines():
        if not found:
            m = start.match(line)
            if m:
                found = True
                out.append(m.group(1))
            continue
        t = line.strip()
        if t.startswith("**") or re.match(r"#{1,6}\s", t):
            break
        if not t:
            gap = True
        elif gap and not re.match(r"([-*+]|\d+[.)])\s", t):
            break
        else:
            gap = False
        out.append(line)
    return "\n".join(out).strip()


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


def pr_numbers(log):
    """PR numbers (oldest first) from `git log --format=%s` lines. Only merge-commit subjects count:
    a bare "#7" elsewhere is an issue or a reference, not a PR (#116)."""
    return list(reversed(re.findall(r"^Merge pull request #(\d+)(?!\d)", log, re.M)))


def gh_view(n):
    return json.loads(sh("gh", "pr", "view", n, "--json", "number,title,body"))


def fetch_prs(nums, view=gh_view):
    """PR dicts for nums; a number that is not a PR is skipped, never fatal."""
    prs = []
    for n in nums:
        try:
            prs.append(view(n))
        except subprocess.CalledProcessError:
            print(f"#{n}: not a PR, skipped", file=sys.stderr)
    return prs


def merged_prs(rng):
    return fetch_prs(pr_numbers(sh("git", "log", "--first-parent", "--merges", "--format=%s", rng)))


def merged_prs_since_stable():
    return merged_prs(log_range(sh("git", "tag", "--list", "v*", "--sort=-creatordate").split()))


REF = re.compile(r"\s*\(#\d+\)|\s*#\d+")
NEUTRAL ="- Maintenance and internal improvements."
SMOKE = ("In-game smoke (5 min): log in with no Lua errors; hover an item on each spec; "
         "open Settings and Combat tabs; /reload keeps saved settings.")


def cf_notes(prs):
    """CurseForge changelog: players only. One line per PR with a player-visible change; no
    testing items, smoke checklist or links."""
    lines = []
    for pr in prs:
        what, _ = pr_entry(pr)
        if what and not re.match(r"none(?![a-z])", what, re.I):
            what = REF.sub("", what).strip()   # no issue/PR refs for players
            lines.append(f"- {what}")
    return "\n".join(lines or [NEUTRAL]) + "\n"


def gh_notes(prs, issue_url=""):
    """GitHub pre-release notes: what changed, the in-game check items as tick boxes, the smoke line."""
    lines = ["## What changed", ""]
    checks = []
    for pr in prs:
        what, items = pr_entry(pr)
        lines.append(f"- #{pr['number']} {what}")
        checks += [f"#{pr['number']}: {c}" for c in items]
    lines += ["", "## Check in game", ""]
    lines += [f"- [ ] {c}" for c in checks] or ["(nothing to check in game)"]
    lines += ["", SMOKE]
    if issue_url:
        lines += ["", f"Tick these off in the in-game check issue: {issue_url}"]
    return "\n".join(lines) + "\n"


def write_notes(rng, cf_path, gh_path, issue_url=""):
    prs = merged_prs(rng)
    open(cf_path, "w", encoding="utf-8").write(cf_notes(prs))
    open(gh_path, "w", encoding="utf-8").write(gh_notes(prs, issue_url))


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


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "collect":
        collect()
    elif cmd == "notes":   # notes <git range> <cf file> <github file> [issue url]
        write_notes(*sys.argv[2:6])
    elif cmd == "cf-tag":
        print(cf_tag(sys.argv[2], os.environ.get("CF_RELEASE_TYPE")))
    elif cmd == "ready":
        r = ready(os.environ.get("ISSUE_BODY", ""), os.environ.get("STATE_REASON"))
        print(f"yes {r[0]} {r[1]}" if r else "no")
    else:
        sys.exit(__doc__)
