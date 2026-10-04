#!/usr/bin/env bash
# tests/smoke.sh — build-time gate for the v1 shim (runs at `docker build`
# for shim/both arms, and standalone inside a built image).
# Every shim invocation is wrapped in `timeout 5` (recursion guard).
# Any failed assertion fails the whole script (and the build).
set -u

fails=0
 Native grep for comparisons.
NATIVE="${SHIM_NATIVE_GREP:-/usr/bin/grep}"
AWK_BIN="${SHIM_AWK_BIN:-$(command -v awk 2>/dev/null)}"
AWK_FILE=""
for cand in "${SHIM_BRE_AWK:-}" /usr/local/bin/grep-bre.awk /opt/shim/v1/grep-bre.awk ./shims/grep-bre.awk /work/shims/grep-bre.awk; do
  if [[ -n "$cand" && -f "$cand" ]]; then AWK_FILE="$cand"; break; fi
done

pass() { echo "PASS $1"; }
fail() { echo "FAIL $1${2:+: $2}"; fails=$((fails+1)); }

echo "== smoke: env =="
[[ -n "$AWK_BIN" ]] || { fail "awk-present"; AWK_BIN=awk; }
if command -v mawk >/dev/null 2>&1 && [[ "$(awk -W version 2>&1 | head -1)" == *"mawk"* ]]; then
  pass "awk-is-mawk"
else
  fail "awk-is-mawk" "awk is missing or not mawk: $(awk -W version 2>&1 | head -1)"
fi
[[ -n "$AWK_FILE" ]] || fail "translator-present"
if [[ -z "${SHIM_GREP_VERIFY:-}" ]]; then pass "verify-unset"; else fail "verify-unset" "SHIM_GREP_VERIFY=$SHIM_GREP_VERIFY"; fi

# ---- translator unit cases (run under mawk) ----
tr_ok() { # $1 pattern, $2 expected stdout (EMPTY_OK marker for empty)
  local pat="$1" want="$2" got rc
  got="$(SHIM_BRE_PATTERN="$pat" timeout 5 "$AWK_BIN" -f "$AWK_FILE" </dev/null 2>/dev/null)"; rc=$?
  if (( rc != 0 )); then fail "tr[$pat]" "exit=$rc want=0"; return; fi
  if [[ "$got" != "$want" ]]; then fail "tr[$pat]" "got=[$got] want=[$want]"; else pass "tr[$pat]"; fi
}
tr_reject() { # $1 pattern must exit 3
  local pat="$1" rc
  SHIM_BRE_PATTERN="$pat" timeout 5 "$AWK_BIN" -f "$AWK_FILE" </dev/null >/dev/null 2>/dev/null; rc=$?
  if (( rc != 3 )); then fail "tr-reject[$pat]" "exit=$rc want=3"; else pass "tr-reject[$pat]"; fi
}

echo "== smoke: translator BRE =="
tr_ok 'foo\|bar' 'foo|bar'
tr_ok '\(foo\)' '(foo)'
tr_ok 'x\(a\|b\)y' 'x(a|b)y'
tr_ok 'a\+b' 'a+b'
tr_ok 'colou\?r' 'colou?r'
tr_ok 'a\{2\}' 'a{2}'
tr_ok 'a\{2,3\}' 'a{2,3}'
tr_ok 'a\{2,\}' 'a{2,}'
tr_ok '^plain' '^plain'
tr_ok 'plain$' 'plain$'
tr_ok 'a^b' 'a\^b'
tr_ok 'a$b' 'a\$b'
tr_ok '^a^b' '^a\^b'
tr_ok '*foo' '\*foo'
tr_ok 'a*b' 'a*b'
tr_ok 'a+b' 'a\+b'
tr_ok 'a|b' 'a\|b'
tr_ok 'foo(' 'foo\('
tr_ok 'foo)' 'foo\)'
tr_ok 'a{2}' 'a\{2\}'
tr_ok 'a}b' 'a\}b'
tr_ok '[|]' '[|]'
tr_ok '[]a]' '[]a]'
tr_ok '[^]a]' '[^]a]'
tr_ok '[a-z]' '[a-z]'
tr_ok '[[:alpha:]]' '[[:alpha:]]'
tr_ok 'a.c' 'a.c'
tr_ok 'hello' 'hello'
tr_ok 'a\|b' 'a|b'
tr_reject '\|foo'
tr_reject 'a\|'
tr_reject '\(a\|\)'
tr_reject 'a\{b\}'
tr_reject 'a\{2'
tr_reject '\(ab\)\1'
tr_reject '\<foo'
tr_reject 'foo\>'
tr_reject '\bfoo'
tr_reject '\Bfoo'
tr_reject 'a\wb'
tr_reject '\d'
tr_reject 'a\s'
tr_reject '[\|]'
tr_reject '[[]'
tr_reject '[\w]'
tr_reject '[\]]'
tr_reject '[[=a=]]'
tr_reject '[[.x.]]'
tr_reject '[a&&b]'
tr_reject '[a--b]'
tr_reject '[a~~b]'
tr_reject '[z-a]'
tr_reject 'a\)'
tr_reject '\(a'
tr_reject '\+'
tr_reject '\?'
tr_reject 'a*\+b'
tr_ok 'a++' 'a\+\+'
tr_reject 'a\+\+'
tr_reject 'a**'
tr_reject 'a\/b'

echo "== smoke: translator ERE validation =="
ere_ok() {
  local pat="$1" rc
  SHIM_BRE_PATTERN="$pat" SHIM_ERE_MODE=1 timeout 5 "$AWK_BIN" -f "$AWK_FILE" </dev/null >/dev/null 2>/dev/null; rc=$?
  if (( rc != 0 )); then fail "ere-ok[$pat]" "exit=$rc"; else pass "ere-ok[$pat]"; fi
}
ere_reject() {
  local pat="$1" rc
  SHIM_BRE_PATTERN="$pat" SHIM_ERE_MODE=1 timeout 5 "$AWK_BIN" -f "$AWK_FILE" </dev/null >/dev/null 2>/dev/null; rc=$?
  if (( rc != 3 )); then fail "ere-reject[$pat]" "exit=$rc want=3"; else pass "ere-reject[$pat]"; fi
}
ere_ok 'foo|bar'
ere_ok '(foo|bar)'
ere_ok 'a+b'
ere_ok 'a{2}'
ere_ok 'foo\|bar'
ere_ok 'foo\(1\)'
ere_reject '\d'
ere_reject 'a\db'
ere_reject '\<foo'
ere_reject '(a)\1'
ere_reject '*foo'
ere_reject '[\w]'
ere_reject 'a**'

# ---- matrix: native==expected, shim==native ----
echo "== smoke: matrix =="
if python3 /work/tools/check_matrix.py --selfcheck >/tmp/smoke-matrix-self.log 2>&1; then
  pass "matrix-native-expected"
else
  fail "matrix-native-expected"; tail -5 /tmp/smoke-matrix-self.log
fi
if python3 /work/tools/check_matrix.py --shim /opt/shim/v1/grep >/tmp/smoke-matrix-shim.log 2>&1; then
  pass "matrix-shim-native"
else
  fail "matrix-shim-native"; tail -10 /tmp/smoke-matrix-shim.log
fi

# ---- shim behaviour (cwd: deterministic tree) ----
echo "== smoke: shim behaviour =="
T="$(mktemp -d /tmp/smoke.XXXXXX)"
cmp_shim_native() { # $1 desc, rest = grep args (cwd tree)
  local desc="$1"; shift
  ( cd /work/tree && timeout 5 grep "$@" >"$T/shim.out" 2>"$T/shim.err"; echo $? >"$T/shim.code" )
  ( cd /work/tree && timeout 5 "$NATIVE" "$@" >"$T/nat.out" 2>/dev/null; echo $? >"$T/nat.code" )
  if cmp -s "$T/shim.out" "$T/nat.out" && cmp -s "$T/shim.code" "$T/nat.code"; then
    pass "shim==native $desc"
  else
    fail "shim==native $desc"; diff "$T/nat.out" "$T/shim.out" | head -5; echo "codes: $(cat "$T/nat.code") vs $(cat "$T/shim.code")"
  fi
}

cmp_shim_native "bracket-pipe" -rn '[|]' brackets.txt
cmp_shim_native "bracket-escape" -rn '[\|]' brackets.txt
cmp_shim_native "bracket-close" -rn '[]a]' brackets.txt
cmp_shim_native "bracket-neg" -rn '[^]a]' brackets.txt
cmp_shim_native "bracket-open" -rn '[[]' brackets.txt
cmp_shim_native "bracket-w" -rn '[\w]' brackets.txt
cmp_shim_native "P-untouched" -rnP 'foo\|bar' words.txt
cmp_shim_native "detached-A-trans" -rn -A 1 'a\|b' words.txt
cmp_shim_native "detached-BC-trans" -rn -B2 -A6 'x\(y\)' groups.txt
cmp_shim_native "detached-BC-match" -rn -B2 -A6 '\(bar\)' groups.txt
cmp_shim_native "exit-0" -rn 'hello' hello.txt
cmp_shim_native "exit-1" -rn 'zzz_no_match' hello.txt
cmp_shim_native "exit-2" -rn 'hello' nosuchfile.txt

# -P must be PCRE: only the literal-pipe line matches (1 row)
( cd /work/tree && timeout 5 grep -rnP 'foo\|bar' words.txt >"$T/p.out" 2>/dev/null )
if [[ "$(wc -l <"$T/p.out")" == "1" ]] && grep -q 'foo|bar' "$T/p.out"; then
  pass "P-literal-pipe"
else
  fail "P-literal-pipe"; cat "$T/p.out"
fi

# negative assertions: leading \| and a\{b\} fall back with reason in col 5
( cd /work/tree && SHIM_TRACE="$T/tr.tsv" timeout 5 grep -rn '\|foo' words.txt >/dev/null 2>&1 )
line="$(tail -1 "$T/tr.tsv")"
if [[ "$line" == *$'\tfallback\t'* ]] && (( $(awk -F'\t' '{print NF}' <<<"$line") == 5 )) && [[ -n "${line##*$'\t'}" ]]; then
  pass "fallback-lead-alt"
else
  fail "fallback-lead-alt" "[$line]"
fi
( cd /work/tree && SHIM_TRACE="$T/tr2.tsv" timeout 5 grep -rn 'a\{b\}' interval.txt >/dev/null 2>&1 )
line="$(tail -1 "$T/tr2.tsv")"
if [[ "$line" == *$'\tfallback\t'* ]] && (( $(awk -F'\t' '{print NF}' <<<"$line") == 5 )) && [[ -n "${line##*$'\t'}" ]]; then
  pass "fallback-noninterval"
else
  fail "fallback-noninterval" "[$line]"
fi

# a known-translatable call must SUBSTITUTE (guards against silent all-fallback)
( cd /work/tree && SHIM_TRACE="$T/su.tsv" timeout 5 grep -rn 'foo\|bar' words.txt >/dev/null 2>&1 )
line="$(tail -1 "$T/su.tsv")"
if [[ "$line" == *$'\tsubstituted\t'* ]]; then
  pass "substituted-path"
else
  fail "substituted-path" "[$line]"
fi

# kill switch
( cd /work/tree && AGENT_TOOLING_SHIM=0 timeout 5 grep -rn 'foo\|w01' . >"$T/k.out" 2>/dev/null )
( cd /work/tree && timeout 5 "$NATIVE" -rn 'foo\|w01' . >"$T/k.nat" 2>/dev/null )
if cmp -s "$T/k.out" "$T/k.nat"; then pass "kill-switch"; else fail "kill-switch"; fi

# scope parity under SHIM_RG_SEMANTICS=grep
( cd /work/tree && SHIM_RG_SEMANTICS=grep timeout 5 grep -rn 'hiddenmark' . >"$T/s.out" 2>/dev/null )
( cd /work/tree && timeout 5 "$NATIVE" -rn 'hiddenmark' . >"$T/s.nat" 2>/dev/null )
if cmp -s "$T/s.out" "$T/s.nat"; then pass "semantics-grep"; else fail "semantics-grep"; fi

# verify mode detects the injected divergence and returns native output
( cd /work/tree && SHIM_GREP_VERIFY=1 SHIM_TRACE="$T/v.tsv" timeout 5 grep -rn 'hiddenmark' . >"$T/v.out" 2>"$T/v.err"; echo $? >"$T/v.code" )
( cd /work/tree && timeout 5 "$NATIVE" -rn 'hiddenmark' . >"$T/v.nat" 2>/dev/null; echo $? >"$T/v.ncode" )
if cmp -s "$T/v.out" "$T/v.nat" && cmp -s "$T/v.code" "$T/v.ncode" && grep -q 'verify_divergence' "$T/v.tsv"; then
  pass "verify-divergence"
else
  fail "verify-divergence"; diff "$T/v.nat" "$T/v.out" | head -3; tail -2 "$T/v.tsv"
fi

# stdin pipeline
if [[ "$(echo hello | timeout 5 grep hello)" == "$(echo hello | timeout 5 "$NATIVE" hello)" ]]; then
  pass "stdin-pipe"
else
  fail "stdin-pipe"
fi

# analyzer field-compat tests
if python3 /work/tools/test_analyze.py 2>&1 | tail -1 | grep -q '^OK'; then
  pass "analyze-compat"
else
  fail "analyze-compat"; python3 /work/tools/test_analyze.py 2>&1 | tail -8
fi

rm -rf "$T"
echo "== smoke: $fails failures =="
(( fails == 0 ))
