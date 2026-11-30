#!/usr/bin/env python3
"""age_label / parse_iso boundaries."""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "agent"))
from age import age_label, parse_iso  # noqa: E402

D = 86400


class T(unittest.TestCase):
    def test_boundaries(self):
        cases = [(0, "0s"), (59, "59s"), (60, "1m"), (3599, "59m"), (3600, "1h"), (D - 1, "23h"),
                 (D, "1d"), (6 * D, "6d"), (7 * D, "1w"), (29 * D, "4w"), (30 * D, "1M"),
                 (364 * D, "12M"), (365 * D, "1Y"), (6 * 365 * D, "6Y"), (-5, "0s"), (24.9, "24s")]
        for s, want in cases:
            self.assertEqual(age_label(s), want, s)

    def test_parse_iso(self):
        self.assertEqual(parse_iso("1970-01-01T00:01:00Z"), 60)
        self.assertEqual(parse_iso("2026-11-29T21:49:09Z"), 1795988949)
        for bad in (None, "", "garbage", "2026-11-29", 5):
            self.assertIsNone(parse_iso(bad))


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
