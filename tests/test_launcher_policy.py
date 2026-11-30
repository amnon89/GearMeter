#!/usr/bin/env python3
"""Pins the launcher policy rules (tools/agent/policy.py). Exits non-zero on
failure so run_all.py treats it like the other static checks."""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import policy as P  # noqa: E402

POL = dict(P.load_policy(), max_parallel=2, day_cap=1_800_000, week_cap=6_000_000, week_warn_frac=0.8, reserve_mult=1.2)  # tests pin the caps; live values may differ
PY = "C:/Users/gearmeter-agent/AppData/Local/Programs/Python/Python312/python.exe"


def card(**kw):
    base = dict(number=1, state="open", archived=False, author="amnon89", goal="g", scope=["tools/a.py"],
                acceptance="python tests/run_all.py", tier="medium", level="light", model="sonnet",
                effort="medium", type="feature", est_tokens=100000, priority=None, depends_on=[],
                ready_since="2026-01-01T00:00:00Z", attempts=0, escalated=False, poison=False)
    base.update(kw)
    return base


def ctx(**kw):
    base = dict(owner="amnon89", closed_issues=set(), inflight=[], open_agent_prs=set())
    base.update(kw)
    return base


def L(c=None, x=None):
    return P.lint(c or card(), x or ctx(), POL)


class Lint(unittest.TestCase):
    def test_lint_clean(self):
        self.assertEqual(L(), [])

    def test_lint_closed_or_archived_never_claimed(self):
        self.assertTrue(L(card(state="closed")))
        self.assertTrue(L(card(archived=True)))

    def test_lint_owner_only(self):
        self.assertTrue(L(card(author="stranger")))

    def test_lint_bot_author_needs_owner_ok(self):
        b = dict(author="gearmeterbot", _bot="gearmeterbot")
        self.assertTrue(L(card(**b)))
        self.assertTrue(L(card(_owner_ok=False, **b)))
        self.assertEqual(L(card(_owner_ok=True, **b)), [])
        self.assertTrue(L(card(author="stranger", _bot="gearmeterbot", _owner_ok=True)))
        self.assertTrue(L(card(author="gearmeterbot")))  # no poller annotation: not the bot path

    def test_lint_poison(self):
        self.assertTrue(L(card(poison=True)))

    def test_lint_open_agent_pr(self):
        self.assertTrue(L(x=ctx(open_agent_prs={1})))

    def test_lint_missing_fields(self):
        for f in ("goal", "scope", "acceptance", "tier", "level", "model", "effort"):
            self.assertTrue(L(card(**{f: None if f != "scope" else []})), f)
        self.assertTrue(L(card(est_tokens=0)))
        self.assertTrue(L(card(est_tokens=None)))

    def test_lint_hard_needs_opus(self):
        self.assertTrue(L(card(tier="hard", est_tokens=1000)))
        self.assertTrue(L(card(level="hard")))
        self.assertEqual(L(card(tier="hard", level="hard", model="opus", est_tokens=1000)), [])

    def test_lint_haiku_easy_chore_only(self):
        self.assertEqual(L(card(model="haiku", tier="easy", type="chore", est_tokens=1000)), [])
        self.assertTrue(L(card(model="haiku", tier="easy", type="feature", est_tokens=1000)))
        self.assertTrue(L(card(model="haiku", tier="medium", type="chore", est_tokens=1000)))

    def test_lint_effort_high(self):
        self.assertTrue(L(card(effort="high")))
        self.assertEqual(L(card(effort="high", type="debug")), [])
        self.assertEqual(L(card(effort="high", type="profile")), [])

    def test_lint_haiku_easy_docs(self):
        self.assertEqual(L(card(model="haiku", tier="easy", type="docs", est_tokens=1000)), [])
        self.assertTrue(L(card(model="haiku", tier="medium", type="docs", est_tokens=1000)))

    def test_lint_effort_high_bug(self):
        self.assertEqual(L(card(effort="high", type="bug")), [])
        self.assertTrue(L(card(effort="high", type="chore")))

    def test_lint_gate_merge_policy_scope_needs_hard(self):
        for s in ("tools/ci/gates.py", "tools/ci/cli.py", "tools/agent/policy.py", "tools/agent/poller_lifecycle.py"):
            errs = L(card(scope=["README.md", s]))
            self.assertTrue(errs, s)
            self.assertIn("tier hard", " ".join(errs), s)
            self.assertEqual(L(card(scope=["README.md", s], tier="hard", model="opus", est_tokens=1000)), [], s)
            self.assertTrue(L(card(scope=[s], tier="hard", model="sonnet", est_tokens=1000)), s)

    def test_lint_hard_scope_alone_fails_on_that_rule(self):
        errs = L(card(scope=["tools/ci/gates.py"]))
        self.assertEqual(len(errs), 1, errs)
        self.assertIn("tier hard", errs[0])

    def test_lint_hard_scope_not_dodged_by_unnormalised_path(self):
        for s in ("./tools/ci/gates.py", "tools/ci//gates.py", "tools/./agent/policy.py"):
            errs = L(card(scope=[s]))
            self.assertTrue(any("tier hard" in e for e in errs), (s, errs))
            self.assertEqual(L(card(scope=[s], tier="hard", model="opus", est_tokens=1000)), [], s)

    def test_lint_acceptance_regex_accepts(self):
        self.assertEqual(L(card(acceptance=PY + " tests/run_all.py")), [])
        self.assertEqual(L(card(acceptance="python3 tests/test_x.py -k=a.b")), [])

    def test_lint_acceptance_regex_rejects_shell(self):
        for a in ("python tests/a.py; rm -rf /", "python tests/a.py && ls", "python tests/a.py | cat",
                  "bash tests/a.sh", "python tests/a.py $(x)", "python tests/a.py > out", "python ../x.py"):
            self.assertTrue(L(card(acceptance=a)), a)

    def test_lint_ceiling(self):
        self.assertTrue(L(card(tier="medium", est_tokens=300001)))
        self.assertEqual(L(card(tier="medium", est_tokens=300000)), [])

    def test_lint_scope_file_exact_overlap(self):
        other = card(number=2, scope=["tests/run1.lua"])
        self.assertTrue(L(card(scope=["tests/run1.lua"]), ctx(inflight=[other])))
        self.assertTrue(L(card(scope=["a.py"]), ctx(inflight=[card(number=2, scope=["a.py"])])))
        self.assertEqual(L(card(scope=["docs/x.md"]), ctx(inflight=[other])), [])
        self.assertEqual(L(card(scope=["tools/agent/poller.py", ".claude/settings.json", "README.md"])), [])

    def test_lint_scope_rejects_bad_entries(self):
        for s in ("GearMeter.lua:Nope", "GearMeter.lua:", "GearMeter.lua:cal",
                  "tests/*.lua", "tests/*", "tools/a?.py", "/etc/passwd", "C:/x/y.py", "tools\\a.py",
                  "../x.py", "tools/../x.py", "tests/run55-45", ""):
            self.assertTrue(L(card(scope=["tools/a.py", s])), s)

    def test_lint_scope_toc_allowed(self):
        # a card may edit non-version .toc lines (IconTexture, Notes); the poller still owns the Version bump
        self.assertEqual(L(card(scope=["GearMeter.toc", "Media/GearMeter-icon.tga"])), [])

    def test_lint_scope_distinct_lua_units_parallel(self):
        def run(a, b):
            return L(card(scope=a), ctx(inflight=[card(number=2, scope=b)]))
        self.assertEqual(run(["GearMeter.lua:Cal"], ["GearMeter.lua:Sets"]), [])
        self.assertEqual(run(["GearMeter.lua:Cal"], ["GearMeter.lua:Cal.Combat"]), [])
        self.assertEqual(run(["GearMeter.lua:Parse", "README.md"], ["GearMeter.lua:UI", "tools/a.py"]), [])
        self.assertTrue(run(["GearMeter.lua:Cal"], ["GearMeter.lua:Cal"]))
        for u in POL["lock_units"]:
            self.assertEqual(L(card(scope=["GearMeter.lua:" + u])), [], u)

    def test_lint_scope_whole_lua_overlaps_every_unit(self):
        def run(a, b):
            return L(card(scope=a), ctx(inflight=[card(number=2, scope=b)]))
        for u in POL["lock_units"]:
            self.assertTrue(run(["GearMeter.lua"], ["GearMeter.lua:" + u]), u)
            self.assertTrue(run(["GearMeter.lua:" + u], ["GearMeter.lua"]), u)
        self.assertTrue(run(["GearMeter.lua"], ["GearMeter.lua"]))
        self.assertEqual(run(["GearMeter.lua"], ["README.md"]), [])

    def test_lint_scope_test_ranges(self):
        def run(a, b):
            return L(card(scope=a), ctx(inflight=[card(number=2, scope=b)]))
        self.assertTrue(run(["tests/run50.lua"], ["tests/run45-55"]))
        self.assertTrue(run(["tests/run45-55"], ["tests/run50.lua"]))
        self.assertTrue(run(["tests/run1-10"], ["tests/run10-20"]))
        self.assertEqual(run(["tests/run1-9"], ["tests/run10-20"]), [])
        self.assertEqual(run(["tests/run56.lua"], ["tests/run45-55"]), [])
        self.assertEqual(run(["tests/run50.lua"], ["tests/test_x.py"]), [])
        self.assertTrue(run(["tests/test_x.py"], ["tests/test_x.py"]))

    def _run(self, a, b):
        return L(card(scope=a), ctx(inflight=[card(number=2, scope=b)]))

    def test_dir_scope_overlaps_children(self):
        # card #78: 'tests/' used to compare as an exact string and miss 'tests/run76.lua'
        self.assertTrue(self._run(["tests/"], ["tests/run76.lua"]))
        self.assertTrue(self._run(["tests/run76.lua"], ["tests/"]))
        self.assertTrue(self._run(["tests/"], ["tests/test_x.py"]))
        self.assertTrue(self._run(["tools/"], ["tools/agent/board.py"]))
        self.assertTrue(self._run(["tools/"], ["tools/agent/"]))
        self.assertTrue(self._run(["tests/"], ["tests/"]))
        self.assertEqual(L(card(scope=["tests/"])), [])

    def test_dir_scope_no_overlap_sibling(self):
        self.assertEqual(self._run(["tests/"], ["tools/x.py"]), [])
        self.assertEqual(self._run(["tools/x.py"], ["tests/"]), [])
        self.assertEqual(self._run(["tools/agent/"], ["tools/ci/"]), [])
        self.assertEqual(self._run(["tests/"], ["testsx/a.py"]), [])
        self.assertEqual(self._run(["tests/"], ["GearMeter.lua"]), [])
        self.assertEqual(self._run(["tests/"], ["GearMeter.lua:Cal"]), [])

    def test_dir_scope_overlaps_range(self):
        self.assertTrue(self._run(["tests/"], ["tests/run45-55"]))
        self.assertTrue(self._run(["tests/run45-55"], ["tests/"]))
        self.assertEqual(self._run(["tools/"], ["tests/run45-55"]), [])

    def test_lint_depends_open(self):
        self.assertTrue(L(card(depends_on=[5]), ctx(closed_issues={4})))
        self.assertEqual(L(card(depends_on=[5]), ctx(closed_issues={5})), [])


class Order(unittest.TestCase):
    def test_order_hint_priority_age(self):
        a = card(number=1, priority=None, ready_since="2026-01-01")
        b = card(number=2, priority=2, ready_since="2026-03-01")
        c = card(number=3, priority=2, ready_since="2026-02-01")
        d = card(number=4, priority=1, ready_since="2026-04-01")
        e = card(number=5, priority=None, ready_since="2025-01-01")

        def nums(h):
            return [x["number"] for x in P.order([a, b, c, d, e], h)]
        self.assertEqual(nums(None), [4, 3, 2, 5, 1])
        self.assertEqual(nums(1), [1, 4, 3, 2, 5])


class Tokens(unittest.TestCase):
    def test_set_tokens_excludes_cache_read(self):
        u = dict(input_tokens=100, cache_creation_input_tokens=50, output_tokens=50, cache_read_input_tokens=9999)
        self.assertEqual(P.set_tokens(u, "sonnet", POL), 200.0)
        self.assertEqual(P.set_tokens(u, "opus", POL), 400.0)
        self.assertAlmostEqual(P.set_tokens(u, "haiku", POL), 66.0)

    def test_set_tokens_missing_keys(self):
        self.assertEqual(P.set_tokens({}, "opus", POL), 0.0)
        self.assertEqual(P.set_tokens({"output_tokens": 10}, "sonnet", POL), 10.0)

    def test_attempt_budget(self):
        self.assertEqual(P.attempt_budget(card(est_tokens=100000), POL), 200000)
        self.assertEqual(P.attempt_budget(card(est_tokens=200000), POL), 300000)


class Caps(unittest.TestCase):
    def test_caps_parallel(self):
        infl = [card(number=2, est_tokens=1), card(number=3, est_tokens=1)]
        ok, why, _ = P.caps_ok(card(est_tokens=1000), 0, 0, infl, POL)
        self.assertFalse(ok)
        self.assertIn("parallel", why)

    def test_caps_day_reservations(self):
        c = card(est_tokens=100000)
        infl = [card(number=2, est_tokens=100000)]
        # reservations = 1.2 * 200000 = 240000
        self.assertTrue(P.caps_ok(c, 1560000, 0, infl, POL)[0])
        ok, why, _ = P.caps_ok(c, 1560001, 0, infl, POL)
        self.assertFalse(ok)
        self.assertIn("day", why)

    def test_caps_week_and_warn(self):
        c = card(est_tokens=100000)
        ok, why, warn = P.caps_ok(c, 0, 5880001, [], POL)
        self.assertFalse(ok)
        self.assertIn("week", why)
        self.assertTrue(warn)
        ok, _, warn = P.caps_ok(c, 0, 1000, [], POL)
        self.assertTrue(ok)
        self.assertFalse(warn)

    def test_caps_week_warn(self):
        self.assertTrue(P.caps_ok(card(est_tokens=1000), 0, 4800000, [], POL)[2])
        self.assertFalse(P.caps_ok(card(est_tokens=1000), 0, 4799999, [], POL)[2])


class Classify(unittest.TestCase):
    def test_classify_quota_not_counted(self):
        self.assertEqual(P.classify({"api_error_status": 429}, None, False)[0], "quota")
        self.assertEqual(P.classify({"is_error": True, "result": "5-hour usage limit reached"}, None, False)[0], "quota")
        r = P.next_attempt(card(attempts=1), "quota", POL)
        self.assertEqual((r["action"], r["attempts"], r["pause_min"]), ("requeue", 1, 60))

    def test_classify_auth_pauses_all(self):
        self.assertEqual(P.classify({"api_error_status": 401}, None, False)[0], "auth")
        self.assertEqual(P.classify({"is_error": True, "result": "OAuth token has expired"}, None, False)[0], "auth")
        self.assertEqual(P.next_attempt(card(), "auth", POL)["action"], "pause_all")

    def test_classify_transient(self):
        self.assertEqual(P.classify({"api_error_status": 529}, None, False)[0], "transient")
        self.assertEqual(P.classify({"api_error_status": 503}, None, False)[0], "transient")
        self.assertEqual(P.next_attempt(card(), "transient", POL)["pause_min"], 15)

    def test_classify_budget_exhausted_is_fail(self):
        cli = {"subtype": "error_max_budget_usd", "is_error": True, "terminal_reason": "budget_exhausted"}
        self.assertEqual(P.classify(cli, "RESULT: DONE", True)[0], "fail")
        self.assertEqual(P.classify({"subtype": "error_max_turns"}, None, False)[0], "fail")
        self.assertEqual(P.classify(None, "RESULT: DONE", True)[0], "fail")

    def test_classify_blocked_question(self):
        self.assertEqual(P.classify({"is_error": False}, "RESULT: BLOCKED which file?", True),
                         ("blocked", "which file?"))
        self.assertEqual(P.next_attempt(card(), "blocked", POL)["action"], "block")

    def test_classify_success_mentioning_quota_is_ok(self):
        cli = {"is_error": False, "result": "added rate limit and quota handling"}
        self.assertEqual(P.classify(cli, "RESULT: DONE", True)[0], "ok")
        cli = {"is_error": True, "result": "usage limit reached"}
        self.assertEqual(P.classify(cli, None, False)[0], "quota")

    def test_classify_success_mentioning_auth_is_ok(self):
        cli = {"is_error": False, "result": "handles expired auth token and invalid OAuth"}
        self.assertEqual(P.classify(cli, "RESULT: DONE", True)[0], "ok")
        cli = {"is_error": True, "result": "invalid OAuth token"}
        self.assertEqual(P.classify(cli, None, False)[0], "auth")

    def test_classify_ok_and_fail(self):
        self.assertEqual(P.classify({"is_error": False}, "RESULT: DONE", True)[0], "ok")
        self.assertEqual(P.classify({"is_error": False}, "RESULT: DONE", False)[0], "fail")
        self.assertEqual(P.classify({"is_error": False}, "RESULT: FAILED x", True)[0], "fail")
        self.assertEqual(P.classify({"is_error": False}, None, True)[0], "fail")
        self.assertEqual(P.next_attempt(card(), "ok", POL)["action"], "advance")

    def test_classify_done_verify_fail_detail(self):
        tail = "Ran 19 tests\nFAIL: test_x\n18/19 regression tests passed.\nFAILED: test_launcher_policy.py"
        self.assertEqual(P.classify({"is_error": False}, "RESULT: DONE", False, 1, tail),
                         ("fail", "verify failed (exit 1): FAILED: test_launcher_policy.py"))

    def test_classify_verify_spawn_error_transient(self):
        # Replay of #54: proof's verify never started.
        tail = "verify crash after 900s\nspawn failed: [WinError 5] Access is denied"
        cls, detail = P.classify({"is_error": False}, "RESULT: DONE", False, -1, tail)
        self.assertEqual(cls, "transient")
        self.assertTrue(detail.startswith(P.VERIFY_INFRA), detail)
        self.assertIn("[WinError 5] Access is denied", detail)
        self.assertIn("exit -1", detail)
        self.assertEqual(P.classify({"is_error": False}, "RESULT: DONE", False, -1, "verify timeout after 900s\n")[0],
                         "transient")
        r = P.next_attempt(card(attempts=1), cls, POL)
        self.assertEqual((r["action"], r["attempts"]), ("requeue", 1))  # no attempt counted

    def test_classify_last_result_token_wins(self):
        # Replay of #14: verify passed, the runner put prose before the token on one line.
        line = "RESULT: Ran 19 tests, OK ... RESULT: DONE."
        self.assertEqual(P.classify({"is_error": False}, line, True, 0, "Ran 19 tests\nOK"), ("ok", ""))
        self.assertEqual(P.classify({"is_error": False}, "RESULT: DONE then RESULT: BLOCKED which file?", True),
                         ("blocked", "which file?"))
        self.assertEqual(P.classify({"is_error": False}, "RESULT: BLOCKED maybe RESULT: DONE", True)[0], "ok")

    def test_lint_rejects_amnon_profile_acceptance(self):
        acc = "C:/Users/Amnon/AppData/Local/Programs/Python/Python312/python.exe tests/run_all.py"
        self.assertTrue([e for e in L(card(acceptance=acc)) if "C:/Users/Amnon" in e])
        self.assertEqual(L(card(acceptance=PY + " tests/run_all.py")), [])


class Attempts(unittest.TestCase):
    def test_attempt_cap_and_poison(self):
        r = P.next_attempt(card(attempts=0), "fail", POL)
        self.assertEqual((r["action"], r["attempts"], r["model"]), ("retry", 1, "sonnet"))
        r = P.next_attempt(card(attempts=1), "fail", POL)
        self.assertEqual((r["action"], r["model"], r["attempts"], r["escalated"]), ("escalate", "opus", 0, True))
        self.assertEqual(P.next_attempt(card(attempts=1, escalated=True, model="opus"), "fail", POL)["action"],
                         "poison")
        self.assertEqual(P.next_attempt(card(attempts=1, model="opus"), "fail", POL)["action"], "poison")

    def test_escalate_haiku_to_sonnet(self):
        r = P.next_attempt(card(model="haiku", attempts=1, type="chore"), "fail", POL)
        self.assertEqual((r["model"], r["effort"]), ("sonnet", "medium"))

    def test_escalate_debug_goes_high(self):
        r = P.next_attempt(card(type="debug", attempts=1), "fail", POL)
        self.assertEqual((r["action"], r["effort"]), ("escalate", "high"))

    def test_no_escalation_on_quota(self):
        for cls in ("quota", "transient", "auth"):
            r = P.next_attempt(card(attempts=1), cls, POL)
            self.assertEqual((r["model"], r["attempts"], r["escalated"]), ("sonnet", 1, False))


class Tdd(unittest.TestCase):
    def test_tdd_ok(self):
        self.assertTrue(P.tdd_check(1, 0, ["tests/a.py"], ["tools/b.py"])[0])

    def test_tdd_red_required(self):
        self.assertFalse(P.tdd_check(0, 0, ["tests/a.py"], ["tools/b.py"])[0])

    def test_tdd_green_required(self):
        self.assertFalse(P.tdd_check(1, 1, ["tests/a.py"], ["tools/b.py"])[0])

    def test_tdd_builder_touches_qa_files(self):
        ok, why = P.tdd_check(1, 0, ["tests/a.py"], ["tests/a.py", "tools/b.py"])
        self.assertFalse(ok)
        self.assertIn("tests/a.py", why)


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])  # run_all.py passes the addon path as argv[1]
