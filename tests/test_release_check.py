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

# #145: PR authors used other heading styles than **Check in game**; every real body must yield its boxes.
REAL = {
    136: "**Player-visible:** holding Shift, the breakdown panel is exactly as wide as the item tooltip above it; long rows wrap instead of widening it. It follows the tooltip if it resizes.\n\n**How:** after Show, set panel width to the owner's width, wrap left strings to the width left of the right column, set height from wrapped lines; the Shift watcher re-syncs when owner width changes. New test `run88`, fails without the change.\n\nCloses #87. Level: Full. Count: 72/72, All clear.\n\nCheck in game:\n- [ ] Shift over an item: panel is the same width as the tooltip, left edges aligned\n- [ ] A long row (other-profile line, set note) wraps inside the panel, nothing cut off\n- [ ] Ring with comparison tooltips: panel still sits below them and keeps the tooltip's width\n\n🤖 Generated with [Claude Code](https://claude.com/claude-code)\n",
    137: '**For the player:** after you change a piece of gear, a small panel at the top centre of the screen shows "new replaces old", the score change for the active profile ("+2.1% upgrade" green, loss red, grey under 0.1%), the top 5 stat changes and one line per other profile. Works in combat (plain Frame, no secure template), fades after `equipDiffDur` (8s), a new swap replaces it. `/gm toast on|off|lock|unlock|reset`; unlocked it can be dragged, position saved and clamped. Setting `equipDiff` defaults on.\n\n**How:** hangs off the existing `Equip` table (equip-diff engine from #54, already coalescing events within 0.3s) via `Equip.onDiff = Equip.ShowToast`. No new top-level local: `local Equip` moves above `HandleSlash` so `/gm toast` can reach it (count 157 → 157). Takes over the code from #105 (which conflicted with main), adds the "upgrade" wording; test is `tests/run88-equip-toast.lua`.\n\n**Why:** Closes #56. Supersedes #105.\n\n**Level:** Full. `72/72 regression tests passed.` / `All clear.`\n\n**Check in game**\n- [x] Swap a ring or trinket: toast appears at top centre with "X replaces Y", a coloured "+N% upgrade" or "-N%", and stat lines; it fades after ~8s\n- [x] Swap two pieces quickly (e.g. an equipment set): one toast, not two stacked\n- [x] `/gm toast unlock`, drag it somewhere, `/gm toast lock`, `/reload`: next swap shows it in the new spot\n- [x] `/gm toast off`, swap gear: no toast\n\n🤖 Generated with [Claude Code](https://claude.com/claude-code)\n\n',
    139: '**For the player:** when you loot an item, or equip one for the first time, that beats what you wear in that slot by at least 1% (the tooltip\'s number for your profile), GearMeter sends a public emote, e.g. *just looted [Item] — GearMeter says it\'s a +3.2% upgrade!* On by default, at most one per 10 minutes, never in combat, never for a non-upgrade. `/gm emote on|off|<pct>|test`, plus a Settings checkbox and threshold box.\n\n**How:** one new `do ... end` block hung off `Equip` (no new top-level local).\n- Loot: `CHAT_MSG_LOOT`, matched against patterns built from the client\'s localized `LOOT_ITEM_SELF_MULTIPLE` / `LOOT_ITEM_SELF` (not hardcoded English; other players\' loot never matches). The pct is `CompareItem(link).pct`, the tooltip\'s; an item not loaded yet gets one retry after 1 s.\n- First equip: `Equip.Flush` hands each equip diff to `Equip.EmoteEquip`; the best never-seen upgrade entry emotes with its entry pct (what the tooltip quoted before the swap). Seen item IDs are saved per character in `GearMeterDB.emoteSeen`; gear worn at login and items that already had a loot emote count as seen.\n- Send: `C_ChatInfo.SendChatMessage(text, "EMOTE")`, falling back to the global, in `pcall`. EMOTE is not hardware-event protected (only SAY/YELL/CHANNEL are, outdoors), so an event may send it. Skipped while `InCombatLockdown()`; a skipped emote doesn\'t start the throttle. Throttle uses `time()` saved in the DB, so `/reload` doesn\'t reset it.\n- Six templates, random among those that fit (loot-only "just looted", equip-only "equips ... for <Spec>"); always "+N% upgrade", one decimal under 10, whole number from 10. Template 5 reads "a +N% upgrade by GearMeter\'s math" so it carries the "upgrade" word.\n- `/gm emote test` sends one with a random equipped item and a sample +4.2%, ignoring the off switch, threshold, throttle and combat: it\'s an explicit typed command.\n\n**Why:** Closes #135\n\n**Level:** Full (hard tier)\n\n**Tests:** `tests/run89-upgrade-emote.lua` (defaults, pct formatting, templates and their loot/equip split, localized loot pattern incl. frFR, threshold, throttle, off switch, downgrade, other player\'s loot, combat, first/repeat equip, per-character seen list, slash command, settings controls). 74/74 regression tests passed. All clear.\n\n### Check in game\n- [x] `/gm emote test`: a public emote with one of your equipped items, the word GearMeter and "+4.2% upgrade" (a second player or the chat log sees it as `/e`).\n- [ ] Loot an item the tooltip shows as +1% or more: one emote naming it, matching the tooltip\'s %.\n- [ ] Loot a second upgrade within 10 minutes: no emote.\n- [ ] Equip an upgrade you\'ve never worn (out of combat, 10 min after the last emote): an emote with "equips [Item]" or one of the shared templates.\n- [ ] Settings tab: "Emote upgrades (public /e)" checkbox and the "Emote upgrades of at least" box; untick it and loot an upgrade: no emote.\n\n🤖 Generated with [Claude Code](https://claude.com/claude-code)\n\n',
}
for _n, _want in ((136, 3), (137, 4), (139, 5)):
    _what, _checks = rc.pr_entry({"number": _n, "title": "t", "body": REAL[_n]})
    ok(len(_checks) == _want, f"#{_n}: expected {_want} checks, got {len(_checks)}: {_checks}")
ok(rc.section("**What**: a\n\n**How**: b", "What") == "a", "bold section bounds")
ok(rc.section("### Check IN game (hint)\n- [ ] x\n\nnote\n- [ ] y", "Check in game") == "- [ ] x", "heading style / blank-then-text end")
ok(rc.section("Check in game\n- [ ] x\n## Next\n- [ ] y", "Check in game") == "- [ ] x", "plain heading, ends at # heading")
ok(rc.section("What a mess\nCheck in game:\n- [ ] x", "What") == "", "plain 'What a mess' is not a heading")

ok(rc.section("**Check in game:**\n- [ ] x", "Check in game") == "- [ ] x", "bold heading with colon inside")
if fails:
    print("\n".join(fails))
    sys.exit(1)
