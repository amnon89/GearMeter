"""Checks tools/board/board.json for internal consistency and guards the
agent-facing docs and permission rules that step 3 of
docs/dev3-pipeline-plan.md put in place.

Run: C:\\Users\\Amnon\\AppData\\Local\\Programs\\Python\\Python312\\python.exe tools/test_board_config.py
Prints one line "<pass>/<total> board config checks passed." and exits 0 or 1.
Stdlib only. Reads files; writes nothing.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILTIN_STATUSES = {"todo", "in-progress", "user-questions", "review-by-ai",
                    "review-by-user", "review-by-colleague", "completed", "cancelled"}
ROUTES = {"claude-code", "opencode", "dev3-agent"}

results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


board = json.loads(read("tools/board/board.json"))
cols = board["columns"]

# --- columns and exits ---
check("pipeline names are all columns", all(n in cols for n in board["pipeline"]),
      [n for n in board["pipeline"] if n not in cols])
check("every exit names a column",
      all(e in cols for c in cols.values() for e in c["exits"]),
      [(n, e) for n, c in cols.items() for e in c["exits"] if e not in cols])
check("pipeline columns advance in order",
      all(board["pipeline"][i + 1] in cols[board["pipeline"][i]]["exits"]
          for i in range(len(board["pipeline"]) - 1)))
check("Done has no exits", cols["Done"]["exits"] == [])
for n in ("Work", "AI Review", "Merge", "Triage"):
    check(f"{n} can reach Has Questions", "Has Questions" in cols[n]["exits"])
check("Work can reach Blocked", "Blocked" in cols["Work"]["exits"])
check("Blocked exits only to Work", cols["Blocked"]["exits"] == ["Work"])
check("builtin columns use a known dev-3.0 status",
      all(c["status"] in BUILTIN_STATUSES for c in cols.values() if c["kind"] == "builtin"))
check("builtin statuses are unique",
      len({c["status"] for c in cols.values() if c["kind"] == "builtin"})
      == sum(1 for c in cols.values() if c["kind"] == "builtin"))
check("custom column ids are null or 8 hex chars",
      all(c["id"] is None or re.fullmatch(r"[0-9a-f]{8}", c["id"])
          for c in cols.values() if c["kind"] == "custom"))
check("Has Questions is user-questions", cols["Has Questions"]["status"] == "user-questions")
check("Blocked carries the three blocked labels",
      sorted(cols["Blocked"]["labels"]) == sorted(board["labels"]["blocked"]))
check("tier labels", board["labels"]["tier"] == ["tier:easy", "tier:medium", "tier:hard"])

# --- tier chains ---
tiers = board["tiers"]
chains = {t: tiers[t]["chain"] for t in ("hard", "medium", "easy")}
check("every chain entry has a known route",
      all(e["route"] in ROUTES for ch in chains.values() for e in ch))
check("hard chain is Claude Code Opus only",
      [(e["vendor"], e["route"], e["model"]) for e in chains["hard"]] == [("claude", "claude-code", "opus")])
check("medium starts with Claude Code Sonnet",
      (chains["medium"][0]["vendor"], chains["medium"][0]["route"], chains["medium"][0]["model"])
      == ("claude", "claude-code", "sonnet"))
check("easy starts with local Qwen", chains["easy"][0]["vendor"] == "local-qwen")
check("local Qwen is not in the medium or hard chain",
      all(e["vendor"] != "local-qwen" for t in ("medium", "hard") for e in chains[t]))
check("medium edits the addon, easy does not",
      tiers["medium"]["editsAddon"] is True and tiers["easy"]["editsAddon"] is False)
check("no chain routes Claude through OpenCode",
      all(not (e["vendor"] == "claude" and e["route"] == "opencode")
          for ch in chains.values() for e in ch))
check("Gemini goes through a dev-3.0 agent, not the OpenCode community plugin",
      all(e["route"] == "dev3-agent" for ch in chains.values() for e in ch if e["vendor"] == "gemini"))
check("every tier says what happens when exhausted",
      all(tiers[t]["onExhausted"] == "blocked:quota" for t in chains))
check("no duplicate vendor inside one chain",
      all(len({e["vendor"] for e in ch}) == len(ch) for ch in chains.values()))

# --- cache lifetimes ---
cache = board["cache"]["vendors"]
vendors = {e["vendor"] for ch in chains.values() for e in ch}
check("every vendor in the chains has a cache entry", vendors <= set(cache), vendors - set(cache))
check("cache entry route matches the chain route",
      all(cache[e["vendor"]]["route"] == e["route"] for ch in chains.values() for e in ch))
check("reuse window is below a documented lifetime",
      all(v["reuseBelowSeconds"] < v["lifetimeSeconds"]
          for v in cache.values() if v["lifetimeStatus"] == "documented"))
check("unknown vendors default to 240 s or 0 (Copilot, Qwen)",
      all(v["reuseBelowSeconds"] in (240, 0) for v in cache.values() if v["lifetimeStatus"] != "documented"))
check("Claude Code main session reuse window is 3000 s", cache["claude"]["reuseBelowSeconds"] == 3000)
check("Copilot always starts fresh", cache["copilot-free"]["reuseBelowSeconds"] == 0)

# --- AGENTS.md ---
agents = read("AGENTS.md")
for needle, label in [
    ("Checkpoint protocol", "AGENTS.md has the checkpoint protocol"),
    (".task/checkpoint.md", "AGENTS.md names the checkpoint file"),
    ("WIP commit", "AGENTS.md allows WIP commits on task branches"),
    ("-Task", "AGENTS.md keeps the Validation path"),
    ("user-questions", "AGENTS.md says to move to user-questions"),
    ("dev3 attention", "AGENTS.md mentions dev3 attention"),
]:
    check(label, needle in agents)
check("AGENTS.md: user-questions comes before dev3 attention",
      "user-questions" in agents and "dev3 attention" in agents
      and agents.index("user-questions") < agents.index("dev3 attention", agents.index("user-questions")))
check("AGENTS.md never tells anyone to use --auto except to forbid it",
      all(("never" in l.lower() or "not" in l.lower() or "don't" in l.lower())
          for l in agents.splitlines() if "--auto" in l))
check("AGENTS.md never commits or pushes main without approval",
      "main" in agents and "explicit approval" in agents)

# --- lead.md and deploy.md ---
lead = read(".opencode/prompts/lead.md").replace("*", "")
check("lead.md Auto-deploy has the task-branch rule", "-Task" in lead and "-PostMerge" in lead)
check("lead.md names exit code 2", re.search(r"exit(?: code)? 2", lead, re.I) is not None)
check("lead.md forbids the plain form on a task branch",
      re.search(r"never the plain form|not the plain form|never .*plain", lead, re.I) is not None)
deploy = read(".opencode/commands/deploy.md").replace("*", "")
check("deploy.md checks the branch before deploying", "main" in deploy and "-Task" in deploy)
check("deploy.md reports exit 2 and stops", re.search(r"exit(?: code)? 2", deploy, re.I) is not None)

# --- opencode.json ---
oc = json.loads(read("opencode.json"))
perms = oc["permissions"]
allow_shell = [p["resource"] for p in perms if p["action"] == "shell" and p["effect"] == "allow"]
for res in ("dev3 *", "~/.dev3.0/bin/dev3 *", "C:\\Users\\Amnon\\.dev3.0\\bin\\dev3.exe *",
            "C:/Users/Amnon/dev-3.0/Resources/app/cli/dev3.exe *"):
    check(f"opencode.json allows {res}", res in allow_shell)
check("opencode.json still asks for git commit and git push",
      all(any(p["resource"] == r and p["effect"] == "ask" for p in perms) for r in ("git commit*", "git push*")))
check("opencode.json has no blanket shell allow",
      not any(r.strip() in ("*", "**") for r in allow_shell))
check("opencode.json allows this test", any("tools/test_board_config.py" in r for r in allow_shell))
check("opencode.json does not mention --auto", "--auto" not in read("opencode.json"))

# --- report ---
failed = [r for r in results if not r[1]]
for name, ok, detail in failed:
    print(f"FAIL: {name} {detail if detail else ''}")
print(f"{len(results) - len(failed)}/{len(results)} board config checks passed.")
sys.exit(1 if failed else 0)
