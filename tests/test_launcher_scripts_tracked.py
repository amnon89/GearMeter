"""run-poller.ps1 and verify.ps1 are tracked in tools/agent and deployed by
install_launcher.ps1; stop-poller.ps1 is gone and referenced nowhere."""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AGENT = os.path.join(ROOT, "tools", "agent")
SKIP_DIRS = {".git", "node_modules", "__pycache__"}
failures = []


def check(ok, msg):
    print(("PASS  " if ok else "FAIL  ") + msg)
    if not ok:
        failures.append(msg)


with open(os.path.join(AGENT, "install_launcher.ps1"), encoding="utf-8") as fh:
    installer = fh.read()
for name in ("run-poller.ps1", "verify.ps1"):
    p = os.path.join(AGENT, name)
    check(os.path.isfile(p) and os.path.getsize(p) > 0, name + " exists in tools/agent")
    check(name in installer, name + " listed by install_launcher.ps1")

check("SHA256" in installer, "install_launcher.ps1 verifies by SHA-256")
check(not os.path.exists(os.path.join(AGENT, "stop-poller.ps1")), "stop-poller.ps1 removed")

this = os.path.abspath(__file__)
hits = []
for d, dirs, files in os.walk(ROOT):
    dirs[:] = [x for x in dirs if x not in SKIP_DIRS]
    for f in files:
        p = os.path.join(d, f)
        if os.path.abspath(p) == this:
            continue
        try:
            with open(p, encoding="utf-8") as fh:
                if "stop-poller" in fh.read():
                    hits.append(os.path.relpath(p, ROOT))
        except (UnicodeDecodeError, OSError):
            pass
check(not hits, "stop-poller referenced nowhere" + (": " + ", ".join(hits) if hits else ""))

sys.exit(1 if failures else 0)
