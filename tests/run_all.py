#!/usr/bin/env python3
"""Rebuilds the test harness from the live addon source and runs every
regression test plus the static checks. Run from anywhere; always
resolves paths relative to this script, so `python3 tests/run_all.py`
from the repo root works the same as `./run_all.py` from inside tests/.

Needs: python3, the `lupa` package (a real Lua 5.x runtime, not a
reimplementation -- a past regression was invisible under lupa.lua51
because it silently tolerated a chunk over Lua's 200-local ceiling that
the real interpreter rejects).

Output is quiet by default: a test's or check's own output is shown only
when it fails, so a green run is a few lines (cheap for agents to read).
`-v` shows everything.
"""
import glob
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON_LUA = os.path.join(HERE, "..", "GearMeter.lua")


def addon_lua_files():
    """GearMeter.lua and Profiles/*.lua, in the order GearMeter.toc loads them."""
    toc = open(os.path.join(HERE, "..", "GearMeter.toc"), encoding="utf-8").read().splitlines()
    return [os.path.join(HERE, "..", *l.strip().split("\\")) for l in toc
            if l.strip().endswith(".lua") and not l.startswith("#")]


VERBOSE = "-v" in sys.argv[1:]


def run_lua(path, out):
    """Runs one test; its print() output goes to `out` (a list) unless VERBOSE."""
    import lupa
    L = lupa.LuaRuntime()
    if not VERBOSE:
        fmt = lambda x: "nil" if x is None else (("true" if x else "false") if isinstance(x, bool) else str(x))
        L.globals().print = lambda *a: out.append("\t".join(fmt(x) for x in a))
        L.globals().io.write = lambda *a: out.append("".join(fmt(x) for x in a))
    old_cwd = os.getcwd()
    os.chdir(HERE)  # run*.lua dofile("./harness.lua") relative to tests/
    try:
        L.execute(open(path).read())
    finally:
        os.chdir(old_cwd)


def main():
    if VERBOSE:
        print("Rebuilding test harness from GearMeter.lua ...")
    subprocess.run([sys.executable, os.path.join(HERE, "build.py")], check=True,
                   stdout=None if VERBOSE else subprocess.DEVNULL)

    failures = []
    run_files = sorted(
        glob.glob(os.path.join(HERE, "run*.lua")),
        key=lambda p: int("".join(c for c in os.path.basename(p) if c.isdigit()) or 0),
    )
    for path in run_files:
        name = os.path.basename(path)
        out = []
        try:
            run_lua(path, out)
        except Exception as e:
            failures.append((name, str(e)))
            tail = "\n".join(out[-40:])  # the test's own output leading up to the failure
            print(f"=== FAIL: {name} ===\n{tail}\n{e}\n")

    print(f"{len(run_files) - len(failures)}/{len(run_files)} regression tests passed.")

    checks_failed = False
    for check in ["check_locals.py", "check_client_globals.py","check_crit.py", "check_pipes.py", "test_ci_gates.py", "test_rename.py", "test_map.py", "test_release_check.py", "test_automerge.py", "test_discord_bugs.py", "test_public_tree.py"]:
        r = subprocess.run([sys.executable, os.path.join(HERE, check), *addon_lua_files()],
                           capture_output=not VERBOSE, text=True)
        if r.returncode != 0:
            checks_failed = True
            if not VERBOSE:
                print(f"=== FAIL: {check} ===\n{r.stdout[-3000:]}{r.stderr[-3000:]}")

    if failures or checks_failed:
        print("\nFAILED -- see above.")
        sys.exit(1)
    print("\nAll clear.")


if __name__ == "__main__":
    main()
