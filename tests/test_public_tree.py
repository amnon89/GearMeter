"""The public repo must not track internal process docs; they live in the private
GearMeter-internal repo (see its CLAUDE.md). Fails if one is tracked again or if
.gitignore stops ignoring them, so a stray `git add -A` can't re-publish them."""
import os
import subprocess
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
PUBLIC_DOCS = {"docs/engineering.md", "docs/curseforge-description.md"}
INTERNAL = ("CLAUDE.md", "SDLC-PLAN.md", "AGENTS.md", "opencode.json",
            ".claude/", ".opencode/", "tools/agent/", "tools/board/")


def git(*args):
    return subprocess.run(["git", "-C", ROOT, *args], capture_output=True, text=True)


def is_internal(path):
    if path.startswith("docs/"):
        return path not in PUBLIC_DOCS
    return any(path == p or (p.endswith("/") and path.startswith(p)) for p in INTERNAL)


fails = []
tracked = git("ls-files").stdout.splitlines()
fails += [f"tracked internal file: {p}" for p in tracked if is_internal(p)]
for probe in ["CLAUDE.md", "SDLC-PLAN.md", "AGENTS.md", "docs/profile-drafts/x.md",
              "docs/profile-coverage.json", "docs/phase-a/decisions.md"]:
    if git("check-ignore", "-q", "--no-index", probe).returncode != 0:
        fails.append(f".gitignore does not ignore {probe}")
for probe in sorted(PUBLIC_DOCS):
    if git("check-ignore", "-q", "--no-index", probe).returncode == 0:
        fails.append(f".gitignore wrongly ignores {probe}")

if fails:
    print("\n".join(fails))
    sys.exit(1)
