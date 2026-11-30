#!/usr/bin/env python3
"""Rebuilds the test harness from the live addon source and runs every
regression test plus the static checks. Run from anywhere; always
resolves paths relative to this script, so `python3 tests/run_all.py`
from the repo root works the same as `./run_all.py` from inside tests/.

Needs: python3, the `lupa` package (a real Lua 5.x runtime, not a
reimplementation -- a past regression was invisible under lupa.lua51
because it silently tolerated a chunk over Lua's 200-local ceiling that
the real interpreter rejects).
"""
import glob
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON_LUA = os.path.join(HERE, "..", "GearMeter.lua")


def run_lua(path):
    import lupa
    L = lupa.LuaRuntime()
    old_cwd = os.getcwd()
    os.chdir(HERE)  # run*.lua dofile("./harness.lua") relative to tests/
    try:
        L.execute(open(path).read())
    finally:
        os.chdir(old_cwd)


def main():
    print("Rebuilding test harness from GearMeter.lua ...")
    subprocess.run([sys.executable, os.path.join(HERE, "build.py")], check=True)

    failures = []
    run_files = sorted(
        glob.glob(os.path.join(HERE, "run*.lua")),
        key=lambda p: int("".join(c for c in os.path.basename(p) if c.isdigit()) or 0),
    )
    for path in run_files:
        name = os.path.basename(path)
        try:
            run_lua(path)
        except Exception as e:
            failures.append((name, str(e)))
            print(f"=== FAIL: {name} ===\n{e}\n")

    print(f"\n{len(run_files) - len(failures)}/{len(run_files)} regression tests passed.")

    print("\n-- static checks --")
    checks_failed = False
    for check in ["check_locals.py", "check_crit.py", "check_pipes.py", "test_ci_gates.py", "test_rename.py", "test_launcher_policy.py", "test_launcher_board.py", "test_launcher_worker.py", "test_launcher_progress.py", "test_launcher_poller.py", "test_launcher_poller_claim.py", "test_launcher_poller_stages.py", "test_launcher_poller_lifecycle.py", "test_launcher_poller_progress.py", "test_launcher_poller_comments.py", "test_launcher_poller_resume.py", "test_launcher_poller_testing.py", "test_launcher_control_setup.py", "test_launcher_age.py", "test_launcher_poller_age.py", "test_launcher_scripts_tracked.py", "test_launcher_plan.py"]:
        r = subprocess.run([sys.executable, os.path.join(HERE, check), ADDON_LUA])
        if r.returncode != 0:
            checks_failed = True

    if failures or checks_failed:
        print("\nFAILED -- see above.")
        sys.exit(1)
    print("\nAll clear.")


if __name__ == "__main__":
    main()
