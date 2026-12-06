"""I/O wrapper for the workflows. Python stdlib + `gh`/`git` only.
  cli.py toc-check          validate .toc (interface, version, listed files)
  cli.py package [OUTDIR]   build GearMeter-<ver>.zip (addon files only)
  cli.py weight-check BASE  list >15% numeric moves in GearMeter.lua and Profiles/ vs BASE
  cli.py merge-gate PR [--done]  decide merge|blocked|wait for a PR (needs gh auth);
                            --done = the Done drag is the approval (poller; run from a trusted checkout)
  cli.py board-move PR|ID STATUS   move the card (needs PROJECT_PAT as GH_TOKEN)
  cli.py board-stuck        move stale In-progress cards to Blocked
  cli.py revert-plan 12,15   PRs to revert, newest-first, incl. 'Depends on #N' dependents
  cli.py notify KIND TEXT   ntfy push with quiet-hours/batching (NTFY_TOPIC secret)
Add --dry-run to anything with side effects.
"""
import datetime
import json
import os
import re
import subprocess
import sys
import urllib.request
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gates  # noqa: E402

ROOT = os.environ.get("CI_ROOT") or os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))  # CI_ROOT: run a frozen copy of this tool against the PR checkout
OWNER = os.environ.get("BOARD_OWNER", "amnon89")
PROJECT = os.environ.get("BOARD_NUMBER", "2")
STATUSES = ["Triage", "Backlog", "Planning", "Ready", "In progress", "In review", "Blocked", "Done"]
EXPECTED_INTERFACE = os.environ.get("TOC_INTERFACE", "16001")
DRY = "--dry-run" in sys.argv
ARGS = [a for a in sys.argv[1:] if a != "--dry-run"]


def sh(*cmd, check=True):
    r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8")
    if check and r.returncode:
        raise SystemExit(f"{' '.join(cmd)} failed: {r.stderr.strip()}")
    return r.stdout


def toc():
    t = open(os.path.join(ROOT, "GearMeter.toc"), encoding="utf-8").read()
    meta = dict(re.findall(r"^## (\w[\w-]*):\s*(.+)$", t, re.M))
    # the .toc writes Profiles\x.lua (client style); as repo paths they need "/" on Linux CI
    files = [l.strip().replace("\\", "/") for l in t.splitlines() if l.strip() and not l.startswith("#")]
    return meta, files


MINIMAP_ICON = "Media/GearMeter-minimap.tga"
ADDON_LUA = ("GearMeter.lua", "Profiles/")  # where the weights and the saved-variable code live
ADDON_LUA = ("GearMeter.lua", "Profiles/")  # where the weights and the saved-variable code live


def icon_file(meta):
    """Repo path of the file `## IconTexture:` names when it is ours (Interface, AddOns, GearMeter, ...)."""
    m = re.match(r"(?i)^Interface[\\/]AddOns[\\/]GearMeter[\\/](.+)$", meta.get("IconTexture", ""))
    if not m:
        return None
    rel = m.group(1).replace("\\", "/")
    return rel if os.path.splitext(rel)[1] else rel + ".tga"  # the client takes the path without extension


def toc_check():
    meta, files = toc()
    errs = []
    if meta.get("Interface") != EXPECTED_INTERFACE:
        errs.append(f"Interface {meta.get('Interface')} != {EXPECTED_INTERFACE}")
    if not re.fullmatch(r"\d+\.\d+\.\d+", meta.get("Version", "")):
        errs.append(f"bad Version {meta.get('Version')!r}")
    errs += [f"listed file missing: {f}" for f in files if not os.path.isfile(os.path.join(ROOT, f))]
    icon = icon_file(meta)
    if icon and not os.path.isfile(os.path.join(ROOT, icon)):
        errs.append(f"IconTexture file missing: {icon}")
    print("\n".join(errs) or f"toc ok ({meta['Version']}, interface {meta['Interface']})")
    return 1 if errs else 0


def package(outdir=None):
    meta, files = toc()
    outdir = outdir or os.path.join(ROOT, "dist")
    os.makedirs(outdir, exist_ok=True)
    tag = os.environ.get("PKG_VERSION") or meta["Version"]
    z = os.path.join(outdir, f"GearMeter-{tag}.zip")
    with zipfile.ZipFile(z, "w", zipfile.ZIP_DEFLATED) as zf:
        for f in ["GearMeter.toc"] + [f for f in files if f != "GearMeter.toc"]:
            zf.write(os.path.join(ROOT, f), f"GearMeter/{f}")  # addon files only: no tests, docs, tools
        icon = icon_file(meta)
        if icon:
            zf.write(os.path.join(ROOT, icon), f"GearMeter/{icon}")
        zf.write(os.path.join(ROOT, MINIMAP_ICON), f"GearMeter/{MINIMAP_ICON}")  # the minimap button's own art (#178)
    print(z)
    return 0


def weight_check(base):
    d = sh("git", "diff", "-U0", f"{base}...HEAD", "--", *ADDON_LUA)
    mv = gates.weight_moves(d)
    for n, o, v, p in mv:
        print(f"{n}: {o} -> {v} ({p}%)")
    print("no >15% moves" if not mv else "")
    return 1 if mv else 0


def gh_json(*a):
    return json.loads(sh("gh", *a))


def merge_gate(pr, done=False):
    """done=True: the Done drag is the approval (poller path). Run from a trusted checkout, so the
    PR's head is fetched and diffed explicitly instead of trusting HEAD."""
    info = gh_json("pr", "view", str(pr), "--json", "labels,files,body,reviews,statusCheckRollup,baseRefName")
    paths = [f["path"] for f in info["files"]]
    base = info["baseRefName"]
    head = "HEAD"
    if done:
        head = f"refs/gate/pr-{pr}"  # named ref: FETCH_HEAD is ambiguous after a multi-ref fetch
        sh("git", "fetch", "origin", base, f"+pull/{pr}/head:{head}")
    diff = sh("git", "diff", "-U0", f"origin/{base}...{head}", "--", *ADDON_LUA, check=done)  # done: a missing ref must fail loudly, not pass as an empty diff
    mv = gates.weight_moves(diff)
    schema = bool(re.search(r"^[+-].*(DEFAULTS|InitDB|GearMeterDB)", diff, re.M))
    verdict, cycles = gates.latest_verdict(info["reviews"])
    approved = verdict == "APPROVE"
    checks = info["statusCheckRollup"] or []
    ci = gates.ci_green(checks)
    d = gates.merge_decision({
        "human_approved": done,
        "labels": [l["name"] for l in info["labels"]], "paths": paths, "ci_green": ci, "approved": approved,
        "cycles": cycles, "weight_moves": mv,
        "weights_changed": bool(mv) or bool(re.search(r"^[+-]\s*\w+\s*=\s*-?\d", diff, re.M)),
        "cites_source": gates.cites_source(info["body"]), "schema_changed": schema,
        "has_migration": gates.schema_ok(paths, info["body"])})
    print(json.dumps({"action": d[0], "reasons": d[1], "ci": ci_state(checks)}))
    return 0


def ci_state(checks):
    """green | red (a completed check that is not passing) | pending (anything else, incl. no checks yet)."""
    if gates.ci_green(checks):
        return "green"
    bad = any(c.get("status") == "COMPLETED" and c.get("conclusion") not in gates.PASSING for c in checks or [])
    return "red" if bad else "pending"


def revert_plan(prs):
    """Print 'PR SHA' lines newest-first for the closure of the given PRs; pulled-in dependents go to stderr."""
    bad = [int(x) for x in prs.replace(",", " ").split()]
    merged = sorted(gh_json("pr", "list", "--state", "merged", "--base", "main", "--limit", "200",
                            "--json", "number,body,mergeCommit,mergedAt"), key=lambda p: p["mergedAt"])
    nums = [p["number"] for p in merged]
    dep = {p["number"]: gates.depends_on(p["body"]) for p in merged}
    order, pulled = gates.revert_order(bad, nums, dep)
    sha = {p["number"]: p["mergeCommit"]["oid"] for p in merged}
    for n in order:
        print(f"{n} {sha[n]}")
    if pulled:
        print("also reverting dependents: " + ", ".join(f"#{n}" for n in pulled), file=sys.stderr)
    return 0


def _project():
    p = gh_json("project", "view", PROJECT, "--owner", OWNER, "--format", "json")
    fields = gh_json("project", "field-list", PROJECT, "--owner", OWNER, "--format", "json")["fields"]
    st = next(f for f in fields if f["name"] == "Status")
    return p["id"], st["id"], {o["name"]: o["id"] for o in st["options"]}


def _items():
    return gh_json("project", "item-list", PROJECT, "--owner", OWNER, "--format", "json", "--limit", "500")["items"]


def board_move(target, status):
    if status not in STATUSES:
        raise SystemExit(f"status must be one of {STATUSES}")
    key = str(target)
    hit = next((i for i in _items() if str(i.get("content", {}).get("number")) == key or i["id"] == key), None)
    if not hit:
        print(f"no card for {key}")
        return 1
    if DRY:
        print(f"[dry-run] {key}: {hit.get('status')} -> {status}")
        return 0
    pid, fid, opts = _project()
    sh("gh", "project", "item-edit", "--id", hit["id"], "--project-id", pid, "--field-id", fid,
       "--single-select-option-id", opts[status])
    print(f"{key} -> {status}")
    return 0


def board_stuck():
    now = datetime.datetime.now(datetime.timezone.utc).isoformat()
    for i in _items():
        if i.get("status") != "In progress":
            continue
        num = i.get("content", {}).get("number")
        last = None
        if num:
            r = sh("gh", "pr", "list", "--search", f"{num} in:body", "--json", "commits", "--limit", "1", check=False)
            try:
                last = json.loads(r)[0]["commits"][-1]["committedDate"]
            except Exception:
                pass
        last = last or i.get("content", {}).get("updatedAt")
        if gates.is_stuck("In progress", last, now):
            board_move(i["id"], "Blocked")
    return 0


def notify(kind, text):
    state = json.loads(os.environ.get("NOTIFY_STATE") or "{}")
    if kind == "flush":  # release held pushes as one digest once quiet time is over
        if not state.get("held"):
            print("nothing held\nSTATE=" + json.dumps(state))
            return 0
        kind, text = "blocked", f"digest: {len(state['held'])} held"
    now = datetime.datetime.now(datetime.timezone.utc)
    act, why = gates.notify_decision(kind, now, state, os.environ.get("QUIET_UNTIL") or None,
                                     urgent=os.environ.get("NOTIFY_URGENT") == "1")
    print(f"{act}: {why}")
    if act == "hold":
        state.setdefault("held", []).append(text)
    elif act == "send":
        body = "\n".join(state.get("held", []) + [text])
        topic = os.environ.get("NTFY_TOPIC")
        if DRY:
            print(f"[dry-run] would push: {body}")
        elif not topic:  # default surface: a GitHub issue that @-mentions the owner (notify.sh files it)
            print("GHALERT=" + json.dumps({"title": f"GearMeter: {kind}", "body": body}))
        else:
            req = urllib.request.Request(f"https://ntfy.sh/{topic}", data=body.encode("utf-8"),
                                         headers={"Title": f"GearMeter: {kind}"})
            urllib.request.urlopen(req, timeout=15)
        state = {"last_sent": now.isoformat(), "held": []}
    print("STATE=" + json.dumps(state))
    return 0


def main():
    c = ARGS[0] if ARGS else ""
    a = ARGS[1:]
    fn = {"toc-check": lambda: toc_check(), "package": lambda: package(*a[:1]), "weight-check": lambda: weight_check(a[0]),
          "merge-gate": lambda: merge_gate(a[0], "--done" in a[1:]), "board-move": lambda: board_move(a[0], a[1]),
          "board-stuck": lambda: board_stuck(), "revert-plan": lambda: revert_plan(" ".join(a)), "notify": lambda: notify(a[0], " ".join(a[1:]))}.get(c)
    if not fn:
        print(__doc__)
        return 2
    return fn() or 0


if __name__ == "__main__":
    sys.exit(main())
