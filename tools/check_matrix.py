#!/usr/bin/env python3
"""Matrix checker for fixtures/regex-classes/.

Two modes (both run INSIDE a container, stdlib only):
  --selfcheck : run every matrix row with NATIVE grep and compare against
                fixtures/regex-classes/expected.json (hand-written). A
                mismatch means the FIXTURE is wrong.
  --shim PATH : run every matrix row with native grep AND with the shim at
                PATH, report any divergence (build gate for the translator:
                shim output must equal native output on the matrix).

Matrix rows are corpus-schema TSV with extra pattern/flags columns.
"""
import argparse
import csv
import json
import os
import subprocess
import sys


def native_path(env_path):
    keep = []
    for p in (env_path or "").split(":"):
        if not p:
            continue
        if p.startswith("/opt/shim/") or p == "/opt/shim":
            continue
        if p == "/usr/local/bin":
            continue
        keep.append(p)
    for p in ("/usr/bin", "/bin"):
        if p not in keep:
            keep.append(p)
    return ":".join(keep)


def run(cmd, cwd, env):
    try:
        p = subprocess.run(["timeout", "10", "bash", "-c", cmd],
                           cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           timeout=15)
        return p.returncode, p.stdout
    except subprocess.TimeoutExpired:
        return 124, b"TIMEOUT"


def load_matrix(path):
    with open(path, encoding="utf-8") as f:
        return list(csv.DictReader(f, delimiter="\t"))


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--matrix", default="/work/fixtures/regex-classes/matrix.tsv")
    ap.add_argument("--expected", default="/work/fixtures/regex-classes/expected.json")
    ap.add_argument("--workroot", default="/work")
    ap.add_argument("--selfcheck", action="store_true")
    ap.add_argument("--shim", default=None)
    args = ap.parse_args(argv)
    rows = load_matrix(args.matrix)
    if args.selfcheck:
        with open(args.expected, encoding="utf-8") as f:
            exp = json.load(f)
        env = dict(os.environ)
        env["LANG"] = "C.UTF-8"
        env["LC_ALL"] = "C.UTF-8"
        env["RIPGREP_CONFIG_PATH"] = "/dev/null"
        env["PATH"] = native_path(env.get("PATH", ""))
        fails = 0
        for r in rows:
            want = exp.get(r["id"])
            if want is None:
                print("NO_EXPECTED %s" % r["id"])
                fails += 1
                continue
            code, out = run(r["command"], os.path.join(args.workroot, r["cwd"]), env)
            want_bytes = ("".join(l + "\n" for l in want["lines"])).encode()
            if code != want["exit"] or out != want_bytes:
                fails += 1
                print("MISMATCH %s:\n  want exit=%s out=%r\n  got  exit=%s out=%r" % (
                    r["id"], want["exit"], want_bytes, code, out))
            else:
                print("OK %s (%d rows)" % (r["id"], len(want["lines"])))
        if fails:
            print("SELFCHECK_FAIL %d/%d" % (fails, len(rows)))
            return 1
        print("SELFCHECK_PASS %d rows" % len(rows))
        return 0
    if args.shim:
        env = dict(os.environ)
        env["LANG"] = "C.UTF-8"
        env["LC_ALL"] = "C.UTF-8"
        env["RIPGREP_CONFIG_PATH"] = "/dev/null"
        env.pop("SHIM_GREP_VERIFY", None)
        nenv = dict(env)
        nenv["PATH"] = native_path(env.get("PATH", ""))
        senv = dict(env)
        senv["PATH"] = os.path.dirname(args.shim) + ":" + env.get("PATH", "")
        fails = 0
        for r in rows:
            cwd = os.path.join(args.workroot, r["cwd"])
            ncode, nout = run(r["command"], cwd, nenv)
            scode, sout = run(r["command"], cwd, senv)
            if ncode != scode or nout != sout:
                fails += 1
                print("DIVERGE %s: native=(%d,%r) shim=(%d,%r)" % (
                    r["id"], ncode, nout[:200], scode, sout[:200]))
            else:
                print("OK %s" % r["id"])
        if fails:
            print("SHIMCHECK_FAIL %d/%d" % (fails, len(rows)))
            return 1
        print("SHIMCHECK_PASS %d rows" % len(rows))
        return 0
    ap.error("need --selfcheck or --shim PATH")
    return 2


if __name__ == "__main__":
    sys.exit(main())
