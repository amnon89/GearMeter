#!/usr/bin/env python3
"""In-column age label: status_ts from the board read, and the poller writing it only on change."""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
import poller_age as M  # noqa: E402
import poller as PO  # noqa: E402
import test_launcher_board as TB  # noqa: E402
import test_launcher_poller as TP  # noqa: E402


class TestStatusTs(unittest.TestCase):
    def test_status_ts_from_status_value_only(self):
        item = TB.issue_item(1, [TB.tv("Goal", "g", "2030-01-01T00:00:00Z"),
                                 TB.sv("Status", "Ready", "2026-03-03T00:00:00Z")])
        (c,) = TB.B.Board(TB.Fake(TB.page([item])), TB.CFG).read()
        self.assertEqual(c["status_ts"], 1772496000)

    def test_status_ts_none_without_stamp(self):
        item = TB.issue_item(1, [TB.sv("Status", "Ready")])
        (c,) = TB.B.Board(TB.Fake(TB.page([item])), TB.CFG).read()
        self.assertIsNone(c["status_ts"])

    def test_default_field(self):
        self.assertEqual(TB.B.DEFAULT_FIELDS["in_column"], "In column")


class TestColumnAges(TP.Base):
    def writes(self):
        return [c for c in self.board.calls if c[0] == "field" and c[2] == "in_column"]

    def card(self, ts):
        return TP.mkcard(1, status="Backlog", status_ts=ts)

    def test_mixin_wired(self):
        self.assertIn(M.AgeMixin, PO.Poller.__mro__)

    def test_written_once_then_on_change(self):
        t0 = self.deps.t
        self.board.cards.append(self.card(t0 - 120))
        self.tick(0)
        self.assertEqual([w[3] for w in self.writes()], ["2m"])
        self.tick(10)
        self.tick(10)
        self.assertEqual(len(self.writes()), 1)
        self.tick(3600)
        self.assertEqual([w[3] for w in self.writes()], ["2m", "1h"])

    def test_no_status_ts_no_write(self):
        self.board.cards.append(TP.mkcard(1, status="Backlog"))
        self.tick(0)
        self.assertEqual(self.writes(), [])

    def test_missing_field_does_not_break_tick(self):
        def boom(item_id, field, value):
            raise ValueError("unknown field 'in_column'")
        self.board.set_field = boom
        self.board.cards.extend([self.card(self.deps.t - 5)])
        self.tick(0)
        self.tick(60)
        errs = [e for e in self.ledger() if e["event"] == "age_error"]
        self.assertEqual(len(errs), 1)

    def test_other_failure_logged_per_card_and_continues(self):
        seen = []

        def flaky(item_id, field, value):
            seen.append(item_id)
            if item_id == "I1":
                raise RuntimeError("net")
        self.board.set_field = flaky
        t = self.deps.t
        self.board.cards.extend([self.card(t - 5), TP.mkcard(2, status="Backlog", status_ts=t - 5)])
        self.tick(0)
        self.assertIn("I2", seen)
        self.assertTrue([e for e in self.ledger() if e["event"] == "age_error"])


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
