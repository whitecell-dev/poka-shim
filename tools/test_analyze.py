#!/usr/bin/env python3
"""Field-compatibility tests for tools/analyze.py (stdlib unittest).

Covers: 4-column v0 lines, 5-column v1 lines, an argv containing an
escaped tab (must not split the row), and a malformed short line
(reported, not crashed). Run inside a container:
  python3 /work/tools/test_analyze.py
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from analyze import analyze


class AnalyzeCompatTest(unittest.TestCase):
    def _write(self, lines):
        fd, path = tempfile.mkstemp(prefix="trace-", suffix=".tsv")
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            for ln in lines:
                f.write(ln + "\n")
        self.addCleanup(os.remove, path)
        return path

    def test_v0_four_columns(self):
        p = self._write([
            "1700000000000\tsubstituted\t/work/tree\tgrep\\ -rn\\ hello",
            "1700000000001\tfallback\t/work/tree\tgrep\\ -e\\ hi",
        ])
        s = analyze(p)
        self.assertEqual(s["total"], 2)
        self.assertEqual(s["malformed"], 0)
        self.assertEqual(s["decisions"], {"substituted": 1, "fallback": 1})
        self.assertEqual(s["top_reasons"], [])

    def test_v1_five_columns(self):
        p = self._write([
            "1700000000000\tsubstituted\t/work/tree\tgrep\\ -rn\\ a\t",
            "1700000000001\tfallback\t/work/tree\tgrep\\ -rn\\ x\tbre-reject: reject: foo",
            "1700000000002\tpassthrough\t/work\tgrep\\ hi\t",
        ])
        s = analyze(p)
        self.assertEqual(s["total"], 3)
        self.assertEqual(s["malformed"], 0)
        self.assertEqual(s["decisions"]["fallback"], 1)
        self.assertEqual(s["decisions"]["passthrough"], 1)
        self.assertIn(("bre-reject: reject: foo", 1), s["top_reasons"])

    def test_escaped_tab_in_argv(self):
        # argv holds backslash-t (2 chars), not a raw TAB: one row, 4 cols.
        p = self._write([
            "1700000000000\tsubstituted\t/work/tree\tgrep\\ a\\\\tb",
        ])
        s = analyze(p)
        self.assertEqual(s["total"], 1)
        self.assertEqual(s["malformed"], 0)
        self.assertEqual(s["decisions"].get("substituted"), 1)

    def test_malformed_short_line(self):
        p = self._write([
            "1700000000000\tsubstituted\t/work/tree\tok",
            "only-two-columns\there",
            "1700000000001\tfallback\t/w\tq\treason\textra-col",
        ])
        s = analyze(p)
        self.assertEqual(s["total"], 3)
        self.assertEqual(s["malformed"], 1)
        self.assertEqual(s["decisions"].get("substituted"), 1)
        self.assertEqual(s["decisions"].get("fallback"), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
