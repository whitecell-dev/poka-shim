#!/usr/bin/env python3
"""Mechanical verdict from the JSON differential outputs (stdlib only).

Reads out/diff-v0.json, out/diff-v1.json, out/diff-v1m.json plus the
smoke logs and matrix selfcheck log, then computes exactly one of:

  INVALID : Step 2 gate or selftest failed (v0 positive controls not all
            material/error, expect_class controls mismatch), the fixture
            disagrees with native (matrix selfcheck not PASS), or inputs
            are missing.
  BROKEN  : any `\\|` positive control still material/error on v1, or any
            smoke log missing / reporting failures.
  FIXED   : only if zero fallback classes are exercised by the corpora AND
            zero residual divergences exist. Refused whenever any
            expect_fallback=yes row was evaluated (the corpora deliberately
            exercise fallbacks), or any v1/v1m case is material/error.
  PARTIAL : all translatable (positive-control) classes are
            identical/format/scope, with fallbacks or named residuals left.

Usage: verdict.py [--out DIR]
SHIM-FIX.md must quote the VERDICT line this script prints.
"""
import argparse
import json
import os
import sys


def load(out, name):
    path = os.path.join(out, name)
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def smoke_ok(out):
    logs = [n for n in sorted(os.listdir(out))
            if n.startswith("smoke-") and n.endswith(".log")]
    if not logs:
        return False, "no smoke-*.log in %s" % out
    for n in logs:
        with open(os.path.join(out, n), encoding="utf-8") as f:
            content = f.read()
        if "0 failures" not in content:
            return False, "%s reports failures" % n
    return True, "smoke logs ok: %s" % ", ".join(logs)


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="/out")
    args = ap.parse_args(argv)
    out = args.out
    reasons = []

    try:
        v0 = load(out, "diff-v0.json")
        v1 = load(out, "diff-v1.json")
        v1m = load(out, "diff-v1m.json")
    except OSError as e:
        print("VERDICT: INVALID (missing input: %s)" % e)
        return 0

    # ---- INVALID checks: Step 2 gate + controls ----
    pcs0 = [c for c in v0["cases"] if c.get("positive_control") == "1"]
    if len(pcs0) != 23:
        reasons.append("v0 positive controls != 23 (%d)" % len(pcs0))
    bad0 = [c["id"] for c in pcs0
            if c["classification"] not in ("material", "error")]
    if bad0:
        reasons.append("v0 positive controls not material/error: %s" % bad0)
    for doc, tag in ((v0, "v0"), (v1, "v1"), (v1m, "v1m")):
        for c in doc["cases"]:
            if (c.get("expect_class") or "").strip() and \
                    c["classification"] != c["expect_class"]:
                reasons.append("%s control %s: want %s got %s" % (
                    tag, c["id"], c["expect_class"], c["classification"]))
    # fixture-vs-native: matrix selfcheck log must exist and PASS
    mpath = os.path.join(out, "matrix-selfcheck.log")
    try:
        with open(mpath, encoding="utf-8") as f:
            mcontent = f.read()
        if "SELFCHECK_PASS" not in mcontent:
            reasons.append("matrix selfcheck not PASS")
    except OSError:
        reasons.append("matrix-selfcheck.log missing")
    if reasons:
        print("VERDICT: INVALID (%s)" % "; ".join(reasons))
        return 0

    # ---- BROKEN checks: v1 positive controls + smoke ----
    pcs1 = [c for c in v1["cases"] if c.get("positive_control") == "1"]
    bad1 = [c["id"] for c in pcs1
            if c["classification"] not in ("identical", "format", "scope")]
    if len(pcs1) != 23:
        print("VERDICT: BROKEN (v1 positive controls != 23)")
        return 0
    if bad1:
        print("VERDICT: BROKEN (v1 positive controls still divergent: %s)" % bad1)
        return 0
    ok, msg = smoke_ok(out)
    if not ok:
        print("VERDICT: BROKEN (%s)" % msg)
        return 0

    # ---- FIXED vs PARTIAL ----
    residuals = [(c["id"], c["classification"])
                 for doc in (v1, v1m) for c in doc["cases"]
                 if c["classification"] in ("material", "error")]
    fallbacks = [(c["id"], c.get("expect_fallback", ""))
                 for doc in (v1, v1m) for c in doc["cases"]
                 if (c.get("expect_fallback", "") or "").strip() == "yes"]
    if not residuals and not fallbacks:
        print("VERDICT: FIXED (zero residuals, zero fallback classes exercised)")
        return 0
    detail = []
    if residuals:
        detail.append("residuals=%s" % residuals)
    if fallbacks:
        detail.append("fallback-exercised=%d (%s...)" % (
            len(fallbacks), [i for i, _ in fallbacks[:5]]))
    print("VERDICT: PARTIAL (all 23 translatable identical/format/scope; %s)" % (
        "; ".join(detail)))
    print("TABLE23 " + json.dumps([
        {"id": c["id"], "command": c["command"],
         "v0": next((x["classification"] for x in v0["cases"] if x["id"] == c["id"]), "?"),
         "v1": c["classification"]}
        for c in pcs1]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
