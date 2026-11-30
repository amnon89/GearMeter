#!/usr/bin/env python3
"""Pins tools/agent/board.py against a fake transport (no network)."""
import contextlib
import io
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import board as B  # noqa: E402
import policy as P  # noqa: E402

CFG = {"owner": "amnon89", "owner_type": "user", "project_number": 3, "repo": "amnon89/GearMeter", "fields": {}}


def tv(name, text, ts=None):
    return {"__typename": "ProjectV2ItemFieldTextValue", "text": text, "updatedAt": ts, "field": {"name": name}}


def nv(name, n):
    return {"__typename": "ProjectV2ItemFieldNumberValue", "number": n, "updatedAt": None, "field": {"name": name}}


def sv(name, val, ts=None):
    return {"__typename": "ProjectV2ItemFieldSingleSelectValue", "name": val, "updatedAt": ts, "field": {"name": name}}


def issue_item(n, values, item_id=None, state="OPEN", archived=False, author="amnon89"):
    return {"id": item_id or "PVTI_%d" % n, "isArchived": archived, "updatedAt": "2026-02-02T00:00:00Z",
            "content": {"__typename": "Issue", "number": n, "title": "t%d" % n, "body": "b",
                        "state": state, "author": {"login": author}},
            "fieldValues": {"nodes": values}}


FIELDS = [
    {"__typename": "ProjectV2SingleSelectField", "id": "F_status", "name": "Status", "dataType": "SINGLE_SELECT",
     "options": [{"id": "O_ready", "name": "Ready"}, {"id": "O_prog", "name": "In progress"},
                 {"id": "O_needs", "name": "Needs you"}, {"id": "O_review", "name": "Review"}]},
    {"__typename": "ProjectV2SingleSelectField", "id": "F_tier", "name": "Tier", "dataType": "SINGLE_SELECT",
     "options": [{"id": "O_med", "name": "Medium"}, {"id": "O_hard", "name": "Hard"}]},
    {"__typename": "ProjectV2Field", "id": "F_goal", "name": "Goal", "dataType": "TEXT"},
    {"__typename": "ProjectV2Field", "id": "F_est", "name": "Est. tokens", "dataType": "NUMBER"},
]


def page(items, more=False, cursor=None):
    return {"user": {"projectV2": {"id": "PVT_1", "fields": {"nodes": FIELDS},
                                   "items": {"pageInfo": {"hasNextPage": more, "endCursor": cursor},
                                             "nodes": items}}}}


class Fake:
    def __init__(self, *responses):
        self.responses = list(responses)
        self.calls = []

    def __call__(self, query, variables):
        self.calls.append((query, variables))
        return self.responses.pop(0)


FULL = issue_item(7, [
    sv("Status", "Ready", "2026-03-03T00:00:00Z"), tv("Goal", "do it"), tv("Scope", "tools/a.py, tests/*.py\nsrc/x"),
    tv("Acceptance", "python tests/run_all.py"), sv("Tier", "Medium"), sv("Level", "Light"), sv("Model", "Sonnet"),
    sv("Effort", "Medium"), sv("Card type", "Feature"), nv("Est. tokens", 120000.0), nv("Priority", 2),
    tv("Depends on", "#12, #15"),
])


class T(unittest.TestCase):
    def read_one(self, item=FULL):
        f = Fake(page([item]))
        b = B.Board(f, CFG)
        return b, f, b.read()

    def test_one_call_per_read(self):
        _, f, cards = self.read_one()
        self.assertEqual(len(f.calls), 1)
        self.assertEqual(f.calls[0][1], {"owner": "amnon89", "number": 3, "cursor": None})
        self.assertIn("user(login: $owner)", f.calls[0][0])
        self.assertEqual(len(cards), 1)

    def test_session_field(self):
        _, _, (c,) = self.read_one()
        self.assertEqual(c["session"], "")
        _, _, (c,) = self.read_one(issue_item(8, [tv("Session", "  sid-1 C:/wt/card-8 ")]))
        self.assertEqual(c["session"], "sid-1 C:/wt/card-8")
        _, _, (c,) = self.read_one(issue_item(8, [nv("Session", 5)]))
        self.assertEqual(c["session"], "")  # a non-text field value is ignored

    def test_org_owner_query(self):
        f = Fake({"organization": page([])["user"]})
        B.Board(f, dict(CFG, owner_type="org")).read()
        self.assertIn("organization(login: $owner)", f.calls[0][0])

    def test_card_fields(self):
        _, _, (c,) = self.read_one()
        self.assertEqual((c["number"], c["title"], c["body"], c["state"], c["archived"], c["author"]),
                         (7, "t7", "b", "open", False, "amnon89"))
        self.assertEqual((c["status"], c["item_id"], c["goal"]), ("Ready", "PVTI_7", "do it"))
        self.assertEqual((c["tier"], c["level"], c["model"], c["effort"], c["type"]),
                         ("medium", "light", "sonnet", "medium", "feature"))
        self.assertEqual(c["acceptance"], "python tests/run_all.py")

    def test_scope_split(self):
        _, _, (c,) = self.read_one()
        self.assertEqual(c["scope"], ["tools/a.py", "tests/*.py", "src/x"])

    def test_depends_on(self):
        _, _, (c,) = self.read_one()
        self.assertEqual(c["depends_on"], [12, 15])

    def test_est_tokens_and_priority(self):
        _, _, (c,) = self.read_one()
        self.assertEqual((c["est_tokens"], c["priority"]), (120000, 2))

    def test_est_tokens_invalid(self):
        for bad in (0, -5, 1.5, None):
            item = issue_item(1, [nv("Est. tokens", bad)] if bad is not None else [])
            _, _, (c,) = self.read_one(item)
            self.assertIsNone(c["est_tokens"], bad)

    def test_est_tokens_from_text(self):
        _, _, (c,) = self.read_one(issue_item(1, [tv("Est. tokens", "5000")]))
        self.assertEqual(c["est_tokens"], 5000)

    def test_missing_fields_empty(self):
        _, _, (c,) = self.read_one(issue_item(1, []))
        self.assertEqual((c["scope"], c["depends_on"], c["goal"], c["priority"], c["status"]), ([], [], "", None, None))

    def test_closed_and_archived(self):
        _, _, (c,) = self.read_one(issue_item(1, [], state="CLOSED", archived=True))
        self.assertEqual((c["state"], c["archived"]), ("closed", True))

    def test_non_issue_items_skipped(self):
        draft = {"id": "D", "isArchived": False, "updatedAt": "x", "content": {"__typename": "DraftIssue"},
                 "fieldValues": {"nodes": []}}
        _, _, cards = self.read_one(draft)
        self.assertEqual(cards, [])

    def test_ready_since_status_stamp_else_item(self):
        _, _, (c,) = self.read_one()
        self.assertEqual(c["ready_since"], "2026-03-03T00:00:00Z")
        _, _, (c2,) = self.read_one(issue_item(1, [sv("Status", "Ready")]))
        self.assertEqual(c2["ready_since"], "2026-02-02T00:00:00Z")

    def test_pagination(self):
        f = Fake(page([issue_item(1, [])], True, "CUR1"), page([issue_item(2, [])]))
        cards = B.Board(f, CFG).read()
        self.assertEqual([c["number"] for c in cards], [1, 2])
        self.assertEqual(len(f.calls), 2)
        self.assertEqual(f.calls[1][1]["cursor"], "CUR1")

    def test_set_status_mutation(self):
        b, f, _ = self.read_one()
        f.responses.append({})
        b.set_status("PVTI_7", "In progress")
        q, v = f.calls[-1]
        self.assertIn("updateProjectV2ItemFieldValue", q)
        self.assertEqual(v, {"project": "PVT_1", "item": "PVTI_7", "field": "F_status",
                             "value": {"singleSelectOptionId": "O_prog"}})
        self.assertEqual(len(f.calls), 2)

    def why_board(self, current=None):
        fields = FIELDS + [{"__typename": "ProjectV2Field", "id": "F_why", "name": "Why", "dataType": "TEXT"}]
        vals = [tv("Why", current)] if current is not None else []
        p = page([issue_item(7, vals)])
        p["user"]["projectV2"]["fields"]["nodes"] = fields
        f = Fake(p)
        b = B.Board(f, CFG)
        cards = b.read()
        return b, f, cards

    def test_set_status_with_why_writes_both_and_skips_unchanged(self):
        b, f, cards = self.why_board()
        self.assertEqual(cards[0]["why"], "")
        f.responses.extend([{}, {}, {}, {}])
        b.set_status("PVTI_7", "Ready", why="Waiting: max_parallel 3 reached")
        self.assertEqual([c[1]["field"] for c in f.calls[1:]], ["F_status", "F_why"])
        self.assertEqual(f.calls[-1][1]["value"], {"text": "Waiting: max_parallel 3 reached"})
        b.set_why("PVTI_7", "Waiting: max_parallel 3 reached")  # unchanged: no API call
        self.assertEqual(len(f.calls), 3)
        b.set_why("PVTI_7", "Ready: next tick")
        self.assertEqual(len(f.calls), 4)

    def test_set_why_skips_value_already_on_board_and_truncates(self):
        b, f, cards = self.why_board(current="Ready: next tick")
        self.assertEqual(cards[0]["why"], "Ready: next tick")
        b.set_why("PVTI_7", "Ready: next tick")
        self.assertEqual(len(f.calls), 1)
        f.responses.append({})
        b.set_why("PVTI_7", "x" * 300)
        self.assertEqual(len(f.calls[-1][1]["value"]["text"]), B.WHY_MAX)

    def test_why_write_failure_is_swallowed_and_retried(self):
        b, f, _ = self.why_board()
        b.set_why("PVTI_7", "Ready: next tick")  # no queued response: the Fake raises IndexError
        self.assertEqual(len(f.calls), 2)
        f.responses.append({})
        b.set_why("PVTI_7", "Ready: next tick")  # not recorded as seen: tried again
        self.assertEqual(len(f.calls), 3)

    def test_set_status_case_insensitive(self):
        b, f, _ = self.read_one()
        f.responses.append({})
        b.set_status("PVTI_7", "ready")
        self.assertEqual(f.calls[-1][1]["value"], {"singleSelectOptionId": "O_ready"})

    def test_set_field_text_number_select(self):
        b, f, _ = self.read_one()
        f.responses.extend([{}, {}, {}])
        b.set_field("I", "goal", "hello")
        b.set_field("I", "est_tokens", 5000)
        b.set_field("I", "tier", "hard")
        self.assertEqual(f.calls[-3][1]["value"], {"text": "hello"})
        self.assertEqual(f.calls[-2][1]["value"], {"number": 5000.0})
        self.assertEqual((f.calls[-1][1]["field"], f.calls[-1][1]["value"]), ("F_tier", {"singleSelectOptionId": "O_hard"}))

    def test_set_field_by_board_name(self):
        b, f, _ = self.read_one()
        f.responses.append({})
        b.set_field("I", "Est. tokens", 9)
        self.assertEqual(f.calls[-1][1]["field"], "F_est")

    def test_unknown_column_lists_valid(self):
        b, f, _ = self.read_one()
        with self.assertRaises(ValueError) as cm:
            b.set_status("I", "Nowhere")
        self.assertIn("Ready", str(cm.exception))
        self.assertIn("In progress", str(cm.exception))
        self.assertEqual(len(f.calls), 1)

    def test_unknown_field(self):
        b, _, _ = self.read_one()
        with self.assertRaises(ValueError) as cm:
            b.set_field("I", "bogus", 1)
        self.assertIn("Goal", str(cm.exception))

    def test_write_before_read(self):
        with self.assertRaises(ValueError):
            B.Board(Fake(), CFG).set_status("I", "Ready")

    def test_comment_rest(self):
        calls = []
        b = B.Board(Fake(), CFG, rest=lambda path, body: calls.append((path, body)) or {})
        b.comment(7, "hi")
        self.assertEqual(calls, [("repos/amnon89/GearMeter/issues/7/comments", {"body": "hi"})])

    def test_labels_read_from_card_query(self):
        item = issue_item(9, [])
        item["content"]["labels"] = {"nodes": [{"name": "plan-approval"}, {"name": "approved"}]}
        _, f, (c,) = self.read_one(item)
        self.assertIn("labels(first: 50) { nodes { name } }", f.calls[0][0])
        self.assertEqual(c["labels"], ["plan-approval", "approved"])
        _, _, (c,) = self.read_one(issue_item(9, []))
        self.assertEqual(c["labels"], [])

    def test_label_events_and_remove_label(self):
        calls = []
        evs = [{"event": "labeled", "label": {"name": "approved"}, "actor": {"login": "amnon89"},
                "created_at": "2026-01-01T00:00:00Z"}, {"event": "renamed"},
               {"event": "unlabeled", "label": {"name": "approved"}, "actor": {"login": "x"}}]
        b = B.Board(Fake(), CFG, api=lambda m, p: calls.append((m, p)) or (evs if m == "GET" else {}))
        self.assertEqual([e["event"] for e in b.label_events(7)], ["labeled", "unlabeled"])
        b.remove_label(7, "approved")
        self.assertEqual(calls, [("GET", "repos/amnon89/GearMeter/issues/7/events"),
                                 ("DELETE", "repos/amnon89/GearMeter/issues/7/labels/approved")])
        with self.assertRaises(ValueError):
            B.Board(Fake(), CFG).label_events(7)

    def test_add_label_posts_to_issue_labels(self):
        calls = []
        b = B.Board(Fake(), CFG, api=lambda m, p, body=None: calls.append((m, p, body)) or [])
        b.add_label(7, "blocked:dep")
        self.assertEqual(calls, [("POST", "repos/amnon89/GearMeter/issues/7/labels", {"labels": ["blocked:dep"]})])

    def test_json_seq_flattens_pages(self):
        self.assertEqual(B._json_seq('[1,2]\n[3]'), [1, 2, 3])
        self.assertEqual(B._json_seq(''), [])

    def test_unset_project_number(self):
        with self.assertRaises(ValueError):
            B.Board(Fake(), dict(CFG, project_number=None))

    def test_shipped_config_defaults(self):
        cfg = B.load_config()
        self.assertEqual((cfg["owner"], cfg["owner_type"]), ("amnon89", "user"))
        self.assertEqual(cfg["project_number"], 2)  # "Addon Implementation", checked live 2026-11-28
        self.assertEqual(cfg["fields"]["est_tokens"], "Est. tokens")  # real board spelling
        self.assertEqual(len(cfg["fields"]), 15)  # + Session (poller-written map), + Why, + In column

    def test_card_feeds_policy_lint(self):
        _, _, (c,) = self.read_one()
        c.update(attempts=0, escalated=False, poison=False)
        errs = P.lint(c, dict(owner="amnon89", closed_issues={12, 15}, inflight=[], open_agent_prs=set()),
                      P.load_policy())
        self.assertEqual([e for e in errs if "missing field" in e or "est_tokens" in e or "issue is not" in e], [])


class R(unittest.TestCase):
    def test_pr_and_null_content_skipped(self):
        pr = {"id": "P", "isArchived": False, "updatedAt": "x", "content": {"__typename": "PullRequest"},
              "fieldValues": {"nodes": []}}
        nul = {"id": "N", "isArchived": False, "updatedAt": "x", "content": None, "fieldValues": {"nodes": []}}
        cards = B.Board(Fake(page([pr, nul, issue_item(4, [])])), CFG).read()
        self.assertEqual([c["number"] for c in cards], [4])

    def test_bad_value_non_select(self):
        f = Fake(page([FULL]))
        b = B.Board(f, CFG)
        b.read()
        with self.assertRaises(ValueError):
            b.set_field("I", "est_tokens", "abc")
        self.assertEqual(len(f.calls), 1)

    def _deps(self, text):
        return B.Board(Fake(page([issue_item(1, [tv("Depends on", text)])])), CFG).read()[0]["depends_on"]

    def test_depends_on_mixed(self):
        self.assertEqual(self._deps("12, #15, org/repo#3"), [12, 15, "org/repo#3"])
        self.assertEqual(self._deps("foo"), ["foo"])

    def test_depends_on_garbage_fails_lint(self):
        c = B.Board(Fake(page([FULL])), CFG).read()[0]
        c.update(depends_on=[12, "org/repo#3"], attempts=0, escalated=False, poison=False)
        errs = P.lint(c, dict(owner="amnon89", closed_issues={12}, inflight=[], open_agent_prs=set()), P.load_policy())
        self.assertTrue(any("org/repo#3" in e for e in errs))

    def test_priority_forms(self):
        def pr(v):
            vals = [nv("Priority", v)] if isinstance(v, (int, float)) else [tv("Priority", v)]
            return B.Board(Fake(page([issue_item(1, vals)])), CFG).read()[0]["priority"]
        self.assertEqual((pr("P2"), pr("p3"), pr(0), pr("high"), pr(-1)), (2, 3, 0, None, None))

    def test_duplicate_option_names(self):
        dup = [{"__typename": "ProjectV2SingleSelectField", "id": "F", "name": "Tier", "dataType": "SINGLE_SELECT",
                "options": [{"id": "a", "name": "Hard"}, {"id": "b", "name": "hard"}]}]
        p = page([])
        p["user"]["projectV2"]["fields"]["nodes"] = dup
        with self.assertRaises(ValueError):
            B.Board(Fake(p), CFG).read()

    def test_gh_argv_no_shell_encoding_timeout(self):
        from unittest import mock
        seen = []

        def fake_run(argv, **kw):
            seen.append((argv, kw))
            return mock.Mock(returncode=0, stdout='{"data": {"x": 1}}', stderr="")
        with mock.patch.object(B.subprocess, "run", fake_run):
            self.assertEqual(B.gh_transport()("q", {"a": 1}), {"x": 1})
            B.gh_rest()("repos/o/r/issues/1/comments", {"body": "b"})
        for argv, kw in seen:
            self.assertIsInstance(argv, list)
            self.assertEqual(argv[0], "gh")
            self.assertFalse(kw.get("shell", False))
            self.assertEqual((kw["encoding"], kw["timeout"]), ("utf-8", 60))
        self.assertEqual(seen[0][0], ["gh", "api", "graphql", "--input", "-"])

    def test_gh_failures_raise_runtime_error(self):
        from unittest import mock
        import subprocess as sp
        cases = [mock.Mock(returncode=1, stdout="", stderr="boom"),
                 mock.Mock(returncode=0, stdout="not json", stderr="warn")]
        for res in cases:
            with mock.patch.object(B.subprocess, "run", lambda *a, **k: res):
                with self.assertRaises(RuntimeError):
                    B.gh_transport()("q", {})

        def timeout(*a, **k):
            raise sp.TimeoutExpired("gh", 60)
        with mock.patch.object(B.subprocess, "run", timeout):
            with self.assertRaises(RuntimeError):
                B.gh_rest()("p", {})
        with mock.patch.object(B.subprocess, "run", lambda *a, **k: cases[0]):
            with self.assertRaises(RuntimeError) as cm:
                B.gh_rest()("p", {})
            self.assertIn("boom", str(cm.exception))


def _titled(item, title):
    item["content"]["title"] = title
    return item


def _with(item, **repl):
    """Copy of an issue item with field text values replaced (name -> text)."""
    vals = [v for v in item["fieldValues"]["nodes"] if v["field"]["name"] not in repl]
    vals += [tv(k, t) for k, t in repl.items()]
    return dict(item, fieldValues={"nodes": vals})


class TestCardAuthoring(unittest.TestCase):
    def read(self, *items):
        return B.Board(Fake(page(list(items))), CFG).read()

    def test_split_ignores_commas_in_parens(self):
        self.assertEqual(B._split_list("UpgradeScout.lua (new Equip do-block, ev OnEvent branch), tests/run76.lua"),
                         ["UpgradeScout.lua (new Equip do-block, ev OnEvent branch)", "tests/run76.lua"])
        self.assertEqual(B._split_list("a, b\nc [x, y]"), ["a", "b", "c [x, y]"])

    def test_scope_parenthetical_stripped(self):
        item = _with(FULL, Scope="UpgradeScout.lua (new Equip do-block, ev OnEvent branch), tests/run76.lua")
        (c,) = self.read(item)
        self.assertEqual(c["scope"], ["UpgradeScout.lua", "tests/run76.lua"])

    def test_deps_by_title_resolved(self):
        a = _titled(_with(FULL, **{"Depends on": ""}), "Equip diff 1/6: snapshot + diff engine (no UI)")
        b = _titled(issue_item(8, [tv("Depends on", " equip DIFF 1/6: snapshot + diff engine (no UI) ; #3")]), "other")
        cards = {c["number"]: c for c in self.read(a, b)}
        self.assertEqual(cards[8]["depends_on"], [7, 3])

    def test_unresolved_title_stays_string(self):
        (c,) = self.read(_with(FULL, **{"Depends on": "No such card, #4"}))
        self.assertEqual(c["depends_on"], ["No such card", 4])

    def test_semicolon_deps(self):
        self.assertEqual(B._deps("#1; 2;#3, #4"), [1, 2, 3, 4])

    def _check(self, *items, closed=()):
        items = [_with(i, Scope="tools/a.py, src/x") if i is FULL else i for i in items]
        gh = lambda argv, default: ([{"number": n} for n in closed] if argv[0] == "issue" else default)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            rc = B.main(["check-cards"], transport=Fake(page(list(items))), gh_json=gh, cfg=CFG)
        return rc, out.getvalue()

    def test_check_cards_flags_missing_est_tokens(self):
        bad = _with(FULL, Scope="tools/a.py")
        bad["fieldValues"]["nodes"] = [v for v in bad["fieldValues"]["nodes"] if v["field"]["name"] != "Est. tokens"]
        rc, out = self._check(bad, closed=(12, 15))
        self.assertEqual(rc, 1)
        self.assertIn("#7 t7: est_tokens must be a positive int", out)

    def test_check_cards_all_ok(self):
        rc, out = self._check(FULL, closed=(12, 15))
        self.assertEqual((rc, out.strip()), (0, "all cards ok"))

    def test_check_cards_waiting_on_open_card_ok_unknown_dep_not(self):
        rc, out = self._check(FULL, issue_item(12, [sv("Status", "In progress")]), closed=(15,))
        self.assertNotIn("dependency #12", out)
        rc, out = self._check(FULL, closed=(15,))
        self.assertEqual(rc, 1)
        self.assertIn("dependency #12 is not closed", out)


class TestParseSession(unittest.TestCase):
    def test_both_forms_read_back_to_same_path(self):
        for stored in ("s1 C:/agent/GearMeter/wt/card-19", "s1 C:\\agent\\GearMeter\\wt\\card-19",
                       "s1 C:\\\\agent\\\\GearMeter\\\\wt\\\\card-19"):
            self.assertEqual(B.parse_session(stored), ("s1", "C:/agent/GearMeter/wt/card-19"))

    def test_empty_or_bare_id(self):
        self.assertIsNone(B.parse_session(""))
        self.assertIsNone(B.parse_session("s1"))


class S(unittest.TestCase):
    """board.py session-sync (card #18)."""

    def setUp(self):
        import tempfile
        self.root = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.root, ".claude"))
        self.addCleanup(__import__("shutil").rmtree, self.root, True)

    def sync(self, cards, event, arg=None, transcript=None, comments=None, cache_path=None, cwd=None):
        import io
        f = Fake(page(cards), {})
        api_calls = []

        def api(method, path, body=None):
            api_calls.append((method, path, body))
            return comments if method == "GET" and comments is not None else []
        err = io.StringIO()
        B.session_sync("sid-1", event, arg, transcript, transport=f, api=api, cfg=CFG, root=self.root, err=err, now=0,
                       cache_path=cache_path or os.path.join(self.root, "none.txt"), cwd=cwd)
        return f, api_calls, err.getvalue()

    def _state_dir(self, stage, rnd):
        import tempfile
        d = tempfile.mkdtemp()
        self.addCleanup(__import__("shutil").rmtree, d, True)
        os.makedirs(os.path.join(d, ".claude"))
        with open(os.path.join(d, ".claude", "card-state.json"), "w") as fh:
            fh.write('{"stage": "%s", "round": %d}' % (stage, rnd))
        return d

    def _stop_body(self, cards, **kw):
        _, api, _ = self.sync(cards, "stop", **kw)
        (_, _, body), = [c for c in api if c[0] == "POST"]
        return body["body"]

    def test_stop_reads_state_from_card_worktree(self):
        wt, hook = self._state_dir("qa", 3), self._state_dir("hookstage", 9)
        with open(os.path.join(self.root, ".claude", "card-state.json"), "w") as fh:
            fh.write('{"stage": "rootstage", "round": 8}')
        body = self._stop_body([self.card(sid="sid-1 " + wt)], cwd=hook)
        self.assertIn("qa r3", body)
        self.assertNotIn("hookstage", body)
        self.assertNotIn("rootstage", body)

    def test_stop_falls_back_to_hook_cwd(self):
        hook = self._state_dir("reviewer", 4)
        body = self._stop_body([self.card(sid="sid-1 C:/no/such/wt")], cwd=hook)
        self.assertIn("reviewer r4", body)

    def test_stop_falls_back_to_root(self):
        with open(os.path.join(self.root, ".claude", "card-state.json"), "w") as fh:
            fh.write('{"stage": "runner", "round": 5}')
        body = self._stop_body([self.card(sid="sid-1 C:/no/such/wt")], cwd="C:/no/such/cwd")
        self.assertIn("runner r5", body)

    def card(self, n=7, sid="sid-1 C:/wt/card-7"):
        return issue_item(n, [tv("Session", sid)])

    def test_no_match_no_write(self):
        f, api, err = self.sync([self.card(sid="other C:/x")], "start")
        self.assertEqual((len(f.calls), api, err), (1, [], ""))  # one read, nothing written

    def test_cache_miss_makes_no_call(self):
        cp = os.path.join(self.root, ".claude", "card-sessions.txt")
        with open(cp, "w") as fh:
            fh.write("other C:/x\n")
        f, api, err = self.sync([self.card()], "start", cache_path=cp)
        self.assertEqual((f.calls, api, err), ([], [], ""))

    def test_cache_path_follows_poller_config(self):
        self.assertEqual(B._cache_path(self.root, {"card_sessions_path": "X:/c/s.txt"}), "X:/c/s.txt")
        # without config it resolves under a .claude dir, named exactly as the poller writes it
        p = B._cache_path(self.root, {})
        self.assertEqual(os.path.basename(p), "card-sessions.txt")
        self.assertEqual(os.path.basename(os.path.dirname(p)), ".claude")

    def test_start_sets_in_progress(self):
        f, api, _ = self.sync([self.card()], "start")
        self.assertEqual(f.calls[-1][1]["value"], {"singleSelectOptionId": "O_prog"})
        self.assertEqual(f.calls[-1][1]["item"], "PVTI_7")
        self.assertEqual(api, [])

    def test_status_needs_you(self):
        f, _, _ = self.sync([self.card()], "status", "Needs you")
        self.assertEqual(f.calls[-1][1]["value"], {"singleSelectOptionId": "O_needs"})

    def test_bad_status_rejected(self):
        for bad in ("Done", "Ready", None):
            with self.assertRaises(ValueError):
                self.sync([self.card()], "status", bad)
        self.assertEqual(B.main(["board.py", "session-sync", "sid-1", "status", "Done"]), 2)

    def test_dup_match_writes_nothing(self):
        f, api, err = self.sync([self.card(7), self.card(8)], "start")
        self.assertEqual((len(f.calls), api), (1, []))
        self.assertEqual(len(err.strip().splitlines()), 1)

    def test_stop_comment_carries_count_line(self):
        tp = os.path.join(self.root, "t.jsonl")
        with open(tp, "w") as fh:
            fh.write('{"a": "59/60 regression tests passed."}\n{"a": "60/60 regression tests passed.\\nAll clear."}\n')
        with open(os.path.join(self.root, ".claude", "card-state.json"), "w") as fh:
            fh.write('{"stage": "builder", "round": 2}')
        _, api, _ = self.sync([self.card()], "stop", transcript=tp)
        (method, path, body), = [c for c in api if c[0] != "GET"]
        self.assertEqual((method, path), ("POST", "repos/amnon89/GearMeter/issues/7/comments"))
        self.assertIn("60/60 regression tests passed.", body["body"])
        self.assertNotIn("59/60", body["body"])
        self.assertIn("builder r2", body["body"])
        self.assertIn("<!-- gm-agent progress -->", body["body"])

    def test_stop_updates_existing_comment_stage_unknown(self):
        _, api, _ = self.sync([self.card()], "stop", comments=[{"id": 99, "body": "<!-- gm-agent progress -->x"}])
        self.assertEqual(api[-1][:2], ("PATCH", "repos/amnon89/GearMeter/issues/comments/99"))
        self.assertIn("unknown", api[-1][2]["body"])

    def test_main_dash_reads_hook_stdin(self):
        import io
        seen = []
        real, real_in = B.session_sync, sys.stdin
        B.session_sync = lambda *a, **k: seen.append(a)
        try:
            for ev in ("start", "stop"):
                sys.stdin = io.StringIO('{"session_id": "sid-9", "transcript_path": "/t.jsonl"}')
                self.assertEqual(B.main(["board.py", "session-sync", "-", ev]), 0)
            sys.stdin = io.StringIO("not json")  # garbage stdin must still exit 0
            self.assertEqual(B.main(["board.py", "session-sync", "-", "start"]), 0)
        finally:
            B.session_sync, sys.stdin = real, real_in
        self.assertEqual(seen, [("sid-9", "start", None, "/t.jsonl"), ("sid-9", "stop", None, "/t.jsonl")])

    def test_main_stop_literal_sid_does_not_block_on_tty(self):
        class Tty:
            def isatty(self):
                return True

            def read(self):
                raise AssertionError("read a TTY stdin")
        seen = []
        real, real_in = B.session_sync, sys.stdin
        B.session_sync = lambda *a, **k: seen.append(a)
        try:
            sys.stdin = Tty()
            self.assertEqual(B.main(["board.py", "session-sync", "sid-1", "stop"]), 0)
        finally:
            B.session_sync, sys.stdin = real, real_in
        self.assertEqual(seen, [("sid-1", "stop", None, None)])


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])  # run_all.py passes the addon path as argv[1]
