"""tools/release_check.py: the in-game check issue body and when it releases."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import release_check as rc  # noqa: E402

fails = []
def ok(c, msg):
    if not c:
        fails.append(msg)

FULL = {"number": 7, "title": "Tooltip narrower", "body":
        "**What** (player-visible effect, or \"none: dark slice\"): tooltip panel is narrower\n\n"
        "**How** (approach): width cap\n\n**Why**: Closes #87\n\n**Level**: Full\n"
        "**Check in game** (Full only):\n- [ ] hover a ring: panel fits\n- [ ] /reload keeps width\n"}
LIGHT = {"number": 8, "title": "Map tool", "body": "**What**: none: dark slice\n\n**Level**: Light\n"}

ok(rc.next_version("0.29.0") == "0.30.0", "next_version")

body = rc.build_body([FULL, LIGHT], "abc123", "0.30.0")
ok("- #7 tooltip panel is narrower" in body, "Full PR's what line missing:\n" + body)
ok("- #8 none: dark slice" in body, "Light PR's what line missing")
ok("- [ ] #7: hover a ring: panel fits" in body and "- [ ] #7: /reload keeps width" in body, "check items missing")
ok(rc.ready(body) is None, "released with unticked boxes")

ticked = body.replace("- [ ] #7: hover a ring", "- [x] #7: hover a ring")
again = rc.build_body([FULL, LIGHT], "def456", "0.30.0", ticked)
ok("- [x] #7: hover a ring: panel fits" in again, "a tick was lost when the candidate was updated")
ok("<!-- candidate: def456 0.30.0 -->" in again, "candidate marker not updated")

all_ticked = again.replace("- [ ]", "- [x]")
ok(rc.ready(all_ticked) == ("def456", "0.30.0"), "all ticked did not release")
ok(rc.ready(again, "completed") == ("def456", "0.30.0"), "closed as completed did not release")
ok(rc.ready(again, "not_planned") is None, "closed as not planned released")

light_only = rc.build_body([LIGHT], "aaa", "0.30.0")
ok(rc.ready(light_only) is None, "a Light-only batch released without the issue being closed")
ok(rc.ready(light_only, "completed") == ("aaa", "0.30.0"), "closing a Light-only batch did not release")
ok(rc.ready("no marker", "completed") is None, "released without a candidate marker")

# no stable tag yet: PRs from the cleanslate merge (#108), not all of history (#7 onward)
ok(rc.log_range(["v0.30.0-beta.20261201"]) == rc.BASELINE + "..HEAD", "listed PRs before the cleanslate baseline")
ok(rc.log_range([]) == rc.BASELINE + "..HEAD", "no tags: not from the baseline")
ok(rc.log_range(["v0.31.0-beta.1", "v0.30.0", "v0.30.0-beta.1"]) == "v0.30.0..HEAD", "stable tag not used")

# CurseForge file type: beta until Amnon sets CF_RELEASE_TYPE=release
ok(rc.cf_tag("0.31.0") == "v0.31.0-beta", "unset CF_RELEASE_TYPE did not upload as beta")
ok(rc.cf_tag("0.31.0", "beta") == "v0.31.0-beta", "CF_RELEASE_TYPE=beta did not upload as beta")
ok(rc.cf_tag("0.31.0", "Release ") == "v0.31.0", "CF_RELEASE_TYPE=release did not upload as release")

# builds reach the PC through the CurseForge app: no workflow waits on a self-hosted runner
# (deploy-local.yml queued forever on amnon-pc, which never had one)
wf = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".github", "workflows")
for name in os.listdir(wf):
    ok("self-hosted" not in open(os.path.join(wf, name), encoding="utf-8").read(),
       f"{name} needs a self-hosted runner")

# nightly = CurseForge alpha: minute-granular alpha tag, upload step, force input, no stale comments
rel = open(os.path.join(wf, "release.yml"), encoding="utf-8").read()
ok("-alpha.$(date -u +%Y%m%d%H%M)" in rel, "release tag is not v<ver>-alpha.<YYYYMMDDHHMM>")
ok("-beta" not in rel, "release.yml still mentions -beta")
ok("uses: BigWigsMods/packager" in rel and "CF_API_KEY" in rel and "CF_PROJECT_ID" in rel, "CurseForge upload step missing")
ok("force:" in rel and "type: boolean" in rel and "inputs.force" in rel,
   "workflow_dispatch force input missing or unused")

# #116: a non-PR "#n" in the log (an issue, a "(#7)" in a subject) must not reach `gh pr view`
LOG = ("Merge pull request #138 from amnon89/issue/117-cf-alpha\n"
       "Fix tooltip, see #7\n"
       "Merge branch 'main' of x into y (#9)\n"
       "Merge pull request #136 from amnon89/issue/87\n")
ok(rc.pr_numbers(LOG) == ["136", "138"], "pr_numbers took a non-merge #n or wrong order: %r" % rc.pr_numbers(LOG))

import subprocess  # noqa: E402
def view(n):
    if n == "7":
        raise subprocess.CalledProcessError(1, "gh")
    return {"number": int(n), "title": "t" + n, "body": ""}
ok([p["number"] for p in rc.fetch_prs(["7", "8"], view)] == [8], "fetch_prs did not skip a number that is not a PR")

# release notes: CurseForge = players only, GitHub = + testing material
DARK = {"number": 9, "title": "CI tweak", "body": "**What**: none: dark slice\n\n**Check in game**:\n- [ ] nothing\n"}
NOCHK = {"number": 10, "title": "Fix crash", "body": "**What**: no more crash on login\n\n**Level**: Light\n"}
cf = rc.cf_notes([FULL, LIGHT, DARK, NOCHK])
ok("- tooltip panel is narrower" in cf and "- no more crash on login" in cf, "cf notes miss player lines:\n" + cf)
ok("dark slice" not in cf and "CI tweak" not in cf and "Map tool" not in cf, "cf notes list a no-player-change PR:\n" + cf)
for bad in ("Check in game", "smoke", "hover a ring", "/reload", "#7", "#10", "http", "[ ]"):
    ok(bad.lower() not in cf.lower(), f"cf notes contain testing/link text {bad!r}:\n" + cf)
REFD = {"number": 11, "title": "t", "body": "**What**: toast on gear swap (#56)\n"}
ok(rc.cf_notes([REFD]) == "- toast on gear swap\n", "cf notes kept an issue/PR ref: %r" % rc.cf_notes([REFD]))
ok(rc.cf_notes([LIGHT, DARK]).strip() == rc.NEUTRAL, "all-dark batch: not the single neutral line")
ok(rc.cf_notes([]).strip() == rc.NEUTRAL, "empty batch: not the neutral line")

gh = rc.gh_notes([FULL, LIGHT], "https://x/issues/5")
ok("- [ ] #7: hover a ring: panel fits" in gh and "smoke" in gh.lower() and "https://x/issues/5" in gh, "gh notes miss testing material:\n" + gh)
ok("- #7 tooltip panel is narrower" in gh, "gh notes miss the what line")

# workflow wires the player-facing file to CurseForge and keeps testing text out of it
ok("manual-changelog" in rel and "CF-CHANGELOG.md" in rel, "release.yml does not feed the CF changelog file to the packager")
ok("git log --first-parent --pretty" not in rel, "release.yml still builds notes from raw git log")

if fails:
    print("\n".join(fails))
    sys.exit(1)
