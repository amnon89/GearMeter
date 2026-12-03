#!/usr/bin/env python3
"""automerge.yml must merge with PROJECT_PAT and close the PR's linked issues (#141)."""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
s = open(os.path.join(HERE, "..", ".github", "workflows", "automerge.yml")).read()
errs = []
if "secrets.PROJECT_PAT" not in s:
    errs.append("merge does not use secrets.PROJECT_PAT")
if "closingIssuesReferences" not in s or "gh issue close" not in s:
    errs.append("no step closes the PR's closingIssuesReferences after merge")
if s.find("gh pr merge") > s.find("gh issue close") >= 0:
    errs.append("issues closed before merge")
for gate in ["*,reviewed,*", "*,needs-human,*", '"$ci" != "success"', "--match-head-commit"]:
    if gate not in s:
        errs.append("gate lost: " + gate)
if errs:
    print("\n".join(errs)); sys.exit(1)
