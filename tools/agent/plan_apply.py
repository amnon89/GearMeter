#!/usr/bin/env python3
"""Planner output -> board (docs/phase-c5/launcher-design.md s4.3, card #14). 0 tokens, stdlib only.

check(plan, policy, root) validates a planner's .agent/plan.json: schema (plan.schema.json, max 8 children,
one level deep), every task through policy.lint_fields (a matrix violation is a planner failure, never a silent
fix), the planner routing rules, baseline-able acceptance, and the impact search (every file that mentions a
changed term must be in some Scope or in excluded[] with a reason).

apply(...) creates the child issues (or fills the card's own fields), sets board fields and labels, and returns
what the approval gate does next. All I/O goes through the injected gh(argv) -> (rc, out) and board objects.
"""
import json
import os
import posixpath
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import policy as P  # noqa: E402

SCHEMA_PATH = os.path.join(HERE, "plan.schema.json")
AUTO_READY = "plan:auto-ready"
SEARCH_ROOTS = ("tests", "tools", ".github", "UpgradeScout.lua")
FIELD_KEYS = ("goal", "scope", "acceptance", "tier", "level", "type", "model", "effort", "est_tokens", "depends_on")
# Issue-form labels (task.yml) <-> card keys. The board fields stay the source of truth once synced.
FORM_LABELS = (("goal", "Goal"), ("scope", "Scope"), ("anchors", "Anchors"), ("out_of_scope", "Out of scope"),
               ("acceptance", "Acceptance test"), ("tier", "Tier"), ("type", "Type"), ("level", "Level"),
               ("model", "Model"), ("effort", "Effort"), ("est_tokens", "Est. tokens"),
               ("depends_on", "Depends on"), ("batchable", "Batchable"), ("parent", "Parent"))
LIST_KEYS = ("scope", "anchors", "depends_on")


def load_schema(path=None):
    with open(path or SCHEMA_PATH, encoding="utf-8") as f:
        return json.load(f)


# ---- minimal JSON Schema (the subset plan.schema.json uses) ----
_TYPES = {"object": dict, "array": list, "string": str, "boolean": bool}


def validate(obj, schema, root=None, path="$"):
    root = root or schema
    if "$ref" in schema:
        node = root
        for part in schema["$ref"].lstrip("#/").split("/"):
            node = node[part]
        return validate(obj, node, root, path)
    errs = []
    t = schema.get("type")
    if t == "integer":
        if not isinstance(obj, int) or isinstance(obj, bool):
            return ["%s: must be an integer" % path]
    elif t and (not isinstance(obj, _TYPES[t]) or (t != "boolean" and isinstance(obj, bool))):
        return ["%s: must be %s" % (path, t)]
    if "enum" in schema and obj not in schema["enum"]:
        errs.append("%s: %r is not one of %s" % (path, obj, ", ".join(map(str, schema["enum"]))))
    if isinstance(obj, str) and len(obj.strip()) < schema.get("minLength", 0):
        errs.append("%s: must not be empty" % path)
    if isinstance(obj, int) and not isinstance(obj, bool):
        if "minimum" in schema and obj < schema["minimum"]:
            errs.append("%s: must be >= %s" % (path, schema["minimum"]))
        if "maximum" in schema and obj > schema["maximum"]:
            errs.append("%s: must be <= %s" % (path, schema["maximum"]))
    if isinstance(obj, list):
        if len(obj) < schema.get("minItems", 0):
            errs.append("%s: needs at least %d items" % (path, schema["minItems"]))
        if "maxItems" in schema and len(obj) > schema["maxItems"]:
            errs.append("%s: at most %d items (got %d)" % (path, schema["maxItems"], len(obj)))
        if "items" in schema:
            for i, v in enumerate(obj):
                errs += validate(v, schema["items"], root, "%s[%d]" % (path, i))
    if isinstance(obj, dict):
        props = schema.get("properties", {})
        for k in schema.get("required", []):
            if k not in obj:
                errs.append("%s: missing '%s'" % (path, k))
        for k, v in obj.items():
            if k in props:
                errs += validate(v, props[k], root, "%s.%s" % (path, k))
            elif schema.get("additionalProperties") is False:
                errs.append("%s: unexpected '%s'" % (path, k))
    return errs


# ---- impact search ----
def impact_search(terms, root):
    """Literal, case-sensitive grep of tests/, tools/, .github/ and UpgradeScout.lua for each changed term.
    Returns [{term, file, why}] with repo-relative posix paths."""
    files = []
    for top in SEARCH_ROOTS:
        p = os.path.join(root, top)
        if os.path.isfile(p):
            files.append(top)
        for d, dirs, names in os.walk(p):
            dirs[:] = [x for x in dirs if x != "__pycache__" and not x.startswith(".agent")]
            for nm in names:
                files.append(posixpath.relpath(os.path.join(d, nm).replace("\\", "/"), root.replace("\\", "/")))
    hits = []
    for rel in sorted(set(files)):
        try:
            with open(os.path.join(root, rel), encoding="utf-8") as f:
                text = f.read()
        except (OSError, UnicodeDecodeError):
            continue
        for t in terms:
            if t and t in text:
                hits.append({"term": t, "file": rel, "why": "contains '%s'" % t})
    return hits


def _tasks(plan):
    if plan.get("kind") == "self":
        return [plan["fields"]] if isinstance(plan.get("fields"), dict) else []
    return [t for t in plan.get("children") or [] if isinstance(t, dict)]


def task_card(task, owner="planner"):
    """A task as the card dict policy.lint_fields reads."""
    c = {k: task.get(k) for k in FIELD_KEYS}
    c.update(state="open", author=owner, depends_on=list(task.get("depends_on") or []))
    return c


def routing_errors(task):
    """Planner routing rules (addendum s8) that lint does not enforce for human-filled cards."""
    errs, ty, tier, model, eff = [], task.get("type"), task.get("tier"), task.get("model"), task.get("effort")
    hard_hit = [e for e in task.get("scope") or [] if posixpath.normpath(str(e).strip()) in P.HARD_SCOPE]
    if hard_hit and model != "opus":
        errs.append("scope touches %s: hard tier, model must be opus" % ", ".join(hard_hit))
    if ty in ("bug", "debug") and eff != "high":
        errs.append("type %s uses effort high" % ty)
    if tier == "easy" and ty in ("chore", "docs") and model != "haiku":
        errs.append("easy %s cards use haiku" % ty)
    if not str(task.get("routing_reason") or "").strip():
        errs.append("routing_reason is required")
    if task.get("baseline_passes") and ty not in ("chore", "docs"):
        errs.append("acceptance already passes before any change: write a failing acceptance test")
    return errs


def check(plan, policy, root=None, schema=None):
    """All reasons the plan is rejected ([] = apply it)."""
    errs = validate(plan, schema or load_schema())
    if errs:
        return errs
    kind = plan["kind"]
    if kind == "failed":
        return ["planner could not plan: " + ("; ".join(plan["questions"]) or "no questions given")]
    if kind == "self" and ("fields" not in plan or "children" in plan):
        return ["kind self needs 'fields' and no 'children'"]
    if kind == "children" and ("children" not in plan or "fields" in plan):
        return ["kind children needs 'children' and no 'fields'"]
    tasks = _tasks(plan)
    limit = (policy.get("planner") or {}).get("max_children", 8)
    if len(tasks) > limit:
        errs.append("at most %d children (got %d)" % (limit, len(tasks)))
    for i, t in enumerate(tasks):
        tag = "fields" if kind == "self" else "child %d (%s)" % (i + 1, t["title"])
        for e in P.lint_fields(task_card(t), policy) + routing_errors(t):
            errs.append("%s: %s" % (tag, e))
        for a in t.get("after") or []:
            if kind != "children" or a >= len(tasks) or a == i:
                errs.append("%s: 'after' %d is not another child of this plan" % (tag, a))
    scope = [e for t in tasks for e in t["scope"]]
    excluded = [x["file"] for x in plan["excluded"]]
    impact = list(plan["impact"])
    if root:  # the planner's own search is not trusted alone: redo it (0 tokens)
        impact += impact_search(plan["changes"], root)
    units, seen = policy["lock_units"], set()
    for hit in impact:
        f = hit["file"]
        if f in seen:
            continue
        seen.add(f)
        if f in excluded or P._scopes_overlap([f], scope, units):
            continue
        errs.append("impact: %s (%s) is in neither Scope nor excluded[]" % (f, hit.get("term")))
    return errs


# ---- approval gate ----
def gate(plan, labels):
    """(parent_status, child_status). A single self-planned easy card goes straight back to Ready; otherwise the
    parent waits on Blocked ("approve plan") and children land in Backlog, unless the parent has plan:auto-ready."""
    if plan["kind"] == "self":
        return ("Ready" if plan["fields"]["tier"] == "easy" else "Blocked"), None
    return "Blocked", ("Ready" if AUTO_READY in (labels or []) else "Backlog")


# ---- issue forms ----
def render_form(values):
    """Body as GitHub renders an issue form: '### Label' then the value; empty -> _No response_."""
    out = []
    for key, label in FORM_LABELS:
        v = values.get(key)
        if key == "batchable":
            v = "- [%s] Batchable" % ("X" if v else " ")
        elif key == "depends_on":
            v = "\n".join("#%s" % d for d in v or [])
        elif key == "parent":
            v = "#%s" % v if v else ""
        elif isinstance(v, list):
            v = "\n".join(v)
        out.append("### %s\n\n%s\n" % (label, v if v not in (None, "") else "_No response_"))
    return "\n".join(out)


def parse_form(body):
    """Inverse of render_form, for the issues:opened field sync."""
    secs, cur = {}, None
    for line in (body or "").replace("\r\n", "\n").split("\n"):
        m = re.match(r"^### (.+?)\s*$", line)
        if m:
            cur = m.group(1)
            secs[cur] = []
        elif cur is not None:
            secs[cur].append(line)
    by_label = {label: key for key, label in FORM_LABELS}
    out = {}
    for label, lines in secs.items():
        key = by_label.get(label)
        if key is None:
            continue
        text = "\n".join(lines).strip()
        if text == "_No response_":
            text = ""
        if key == "batchable":
            out[key] = bool(re.search(r"- \[[xX]\]", text))
        elif key == "depends_on":
            out[key] = [int(x) for x in re.findall(r"#?(\d+)", text)]
        elif key == "parent":
            m = re.search(r"#?(\d+)", text)
            out[key] = int(m.group(1)) if m else None
        elif key in LIST_KEYS:
            out[key] = [l.strip() for l in text.split("\n") if l.strip()]
        elif key == "est_tokens":
            out[key] = int(text) if text.isdigit() else None
        else:
            out[key] = text.lower() if key in ("tier", "type", "level", "model", "effort") else text
    return out


def form_labels(path):
    """'label:' values of an issue-form yml (no yaml dependency)."""
    with open(path, encoding="utf-8") as f:
        return [m.group(1).strip().strip("\"'") for m in re.finditer(r"^\s+label:\s*(.+)$", f.read(), re.M)]


# ---- apply ----
def plan_comment(plan, parent_status, child_status, numbers, warnings=()):
    lines = ["**Plan** (%s)" % plan["kind"], "", "Routing: " + plan["routing_reason"], ""]
    if plan["kind"] == "children":
        for t, n in zip(plan["children"], numbers):
            lines.append("- #%s %s: %s/%s %s %s, ~%dk tokens, baseline %s. %s"
                         % (n, t["title"], t["tier"], t["type"], t["model"], t["effort"], t["est_tokens"] // 1000,
                            "passes" if t["baseline_passes"] else "fails", t["routing_reason"]))
    else:
        f = plan["fields"]
        lines.append("- fields: %s/%s %s %s, scope %s, baseline %s. %s"
                     % (f["tier"], f["type"], f["model"], f["effort"], ", ".join(f["scope"]),
                        "passes" if f["baseline_passes"] else "fails", f["routing_reason"]))
    if plan["impact"] or plan["excluded"]:
        lines += ["", "Impact: " + (", ".join(sorted({i["file"] for i in plan["impact"]})) or "none")]
        for x in plan["excluded"]:
            lines.append("- excluded %s: %s" % (x["file"], x["reason"]))
    lines.append("")
    if parent_status == "Blocked":
        lines.append("Comment `/approve` to move %s to Ready." % ("the children" if numbers else "this card"))
    if child_status == "Ready":
        lines.append("`%s`: children moved to Ready." % AUTO_READY)
    for w in warnings:
        lines.append("- warning: " + w)
    return "\n".join(lines)


def _field_value(key, v):
    if key == "scope":
        return "\n".join(v)
    if key == "depends_on":
        return ", ".join("#%s" % d for d in v)
    return v


class ApplyError(RuntimeError):
    """A gh step failed part-way. `created` lists every issue number already made (with or without a board
    item), so the caller can tell the owner which orphans to close or adopt."""

    def __init__(self, msg, created):
        RuntimeError.__init__(self, msg)
        self.created = list(created)


def apply(plan, parent, gh, board, cfg):
    """Create children (or fill the parent's fields). Returns {parent_status, child_status, children, warnings}.
    children = [{number, item_id}]. A failed gh step raises ApplyError: the caller blocks the parent."""
    pstat, cstat = gate(plan, parent.get("labels"))
    warnings, created = [], []

    def put(item_id, key, value):
        try:
            board.set_field(item_id, key, _field_value(key, value))
        except Exception as e:  # unknown option etc.: the plan stands, the owner fixes one field
            warnings.append("could not set %s on %s: %s" % (key, item_id, e))

    if plan["kind"] == "self":
        for k in FIELD_KEYS:
            if k != "depends_on" or plan["fields"].get(k):
                put(parent["item_id"], k, plan["fields"][k])
        return {"parent_status": pstat, "child_status": None, "children": [], "warnings": warnings}
    for t in plan["children"]:
        deps = list(t["depends_on"]) + [created[a]["number"] for a in t.get("after") or [] if a < len(created)]
        vals = dict(t, depends_on=deps, parent=parent["number"])
        rc, out = gh(["issue", "create", "--repo", cfg["repo"], "--title", t["title"], "--body", render_form(vals)])
        m = re.search(r"/issues/(\d+)", out or "")
        if rc != 0 or not m:
            raise ApplyError("gh issue create failed: %s" % (out or "")[-200:], [k["number"] for k in created])
        num, url = int(m.group(1)), m.group(0)
        rc, out = gh(["project", "item-add", str(cfg["project"]), "--owner", cfg["owner"],
                      "--url", "https://github.com/%s%s" % (cfg["repo"], url), "--format", "json"])
        try:
            item_id = json.loads(out)["id"] if rc == 0 else None
        except (ValueError, KeyError, TypeError):
            item_id = None
        if not item_id:
            raise ApplyError("gh project item-add failed for #%d: %s" % (num, (out or "")[-200:]),
                             [k["number"] for k in created] + [num])
        created.append({"number": num, "item_id": item_id})
        for k in FIELD_KEYS:
            put(item_id, k, deps if k == "depends_on" else t[k])
        put(item_id, "status", cstat)
        rc, out = gh(["issue", "edit", str(num), "--repo", cfg["repo"],
                      "--add-label", "tier:%s,type:%s" % (t["tier"], t["type"])])
        if rc != 0:
            warnings.append("labels not added to #%d: %s" % (num, (out or "").strip()[-120:]))
    return {"parent_status": pstat, "child_status": cstat, "children": created, "warnings": warnings}


def extract_plan(cli):
    """--json-schema output (structured_output), else the last ```json block of the answer."""
    cli = cli or {}
    so = cli.get("structured_output")
    if isinstance(so, dict):
        return so
    blocks = re.findall(r"```json\s*\n(.*?)\n```", str(cli.get("result") or ""), re.S)
    for b in reversed(blocks):
        try:
            v = json.loads(b)
        except ValueError:
            continue
        if isinstance(v, dict):
            return v
    return None


def main(argv=None):
    import argparse
    ap = argparse.ArgumentParser(description="validate a planner plan.json")
    ap.add_argument("plan")
    ap.add_argument("--root", default=os.path.abspath(os.path.join(HERE, "..", "..")))
    a = ap.parse_args(argv)
    with open(a.plan, encoding="utf-8") as f:
        plan = json.load(f)
    errs = check(plan, P.load_policy(), a.root)
    for e in errs:
        print(e)
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
