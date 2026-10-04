#!/usr/bin/env python3
"""Summarize a shim trace TSV.

Reads columns 1-4 by splitting on TAB and tolerates a 5th (v1 reason)
or any extra columns; lines with fewer than 4 columns are counted as
malformed and reported, never fatal. An argv column containing an
escaped tab (backslash-t, 2 chars) needs no special handling since the
split is on raw TABs only.

Usage: analyze.py [--trace PATH] [--json]
"""
import argparse
import json
import sys
from collections import Counter


def analyze(path):
    decisions = Counter()
    reasons = Counter()
    verify_divergences = 0
    malformed = 0
    total = 0
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line:
                continue
            total += 1
            cols = line.split("\t")
            if len(cols) < 4:
                malformed += 1
                continue
            _epoch, decision, _cwd, _argv = cols[0], cols[1], cols[2], cols[3]
            reason = cols[4] if len(cols) >= 5 else ""
            decisions[decision] += 1
            if reason:
                reasons[reason] += 1
            if reason == "verify_divergence" or "verify_divergence" in reason:
                verify_divergences += 1
    return {
        "total": total,
        "malformed": malformed,
        "decisions": dict(decisions),
        "top_reasons": reasons.most_common(10),
        "verify_divergences": verify_divergences,
    }


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--trace", default="/var/log/agent/shim-trace.tsv")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args(argv)
    try:
        summary = analyze(args.trace)
    except OSError as e:
        print("analyze: cannot read %s: %s" % (args.trace, e))
        return 1
    if args.json:
        print(json.dumps(summary, indent=2))
    else:
        print("trace=%s total=%d malformed=%d" % (
            args.trace, summary["total"], summary["malformed"]))
        for d, n in sorted(summary["decisions"].items()):
            print("  decision %-12s %d" % (d, n))
        for r, n in summary["top_reasons"]:
            print("  reason %-40.40s %d" % (r, n))
        print("  verify_divergences %d" % summary["verify_divergences"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
