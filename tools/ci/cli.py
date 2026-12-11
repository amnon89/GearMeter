"""I/O wrapper for the workflows. Python stdlib + `gh`/`git` only.
  cli.py toc-check          validate .toc (interface, version, listed files)
  cli.py package [OUTDIR]   build GearMeter-<ver>.zip (addon files only)
  cli.py weight-check BASE  list >15% numeric moves in GearMeter.lua and Profiles/ vs BASE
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
          "revert-plan": lambda: revert_plan(" ".join(a)), "notify": lambda: notify(a[0], " ".join(a[1:]))}.get(c)
    if not fn:
        print(__doc__)
        return 2
    return fn() or 0


if __name__ == "__main__":
    sys.exit(main())
