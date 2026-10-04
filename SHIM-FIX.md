# SHIM-FIX: grep-to-rg PATH shim — BRE dialect fix, differentially proven

Computed verdict (tools/verdict.py --out /out, run inside a container):

> VERDICT: PARTIAL (all 23 translatable identical/format/scope; residuals=[('002', 'material'), ('006', 'material'), ('070', 'material')]; fallback-exercised=34)

This is the expected outcome: the BRE-to-Rust translation fixes every
translatable class, while deliberately-exercised fallbacks and three named
non-BRE residuals remain.

## 1. Problem

Making `grep` resolve to `rg` at shell level silently mistranslates GNU BRE:
`\|` is alternation in BRE but a literal pipe in Rust regex (likewise
`\(\)`, `\+`, `\?`, `\{n,m\}`, `*`-position rules, `^`/`$` position rules,
bracket backslashes, `\d`, backreferences). The v0 naive shim passed the
pattern through unchanged: 23/23 `\|` positive controls classified
`material` on v0 (Step 2 gate), plus 20 further BRE divergences.

## 2. Phase 1 class table (source: out/phase1-classes.tsv)

Strategies: `translate` (proven rewrite), `escape` (BRE-literal metachar),
`reject` (fall back to native grep — correct by construction), `n-a`
(flag-level, no pattern translation).

- `\|` — BRE alternation (empty branch matches all); rg literal pipe.
  translate `\|`->`|`, reject leading/trailing-empty `\|`.
- `\(` `\)` — BRE groups; rg literal parens. translate; reject
  unmatched/unclosed.
- `\+` `\?` — BRE quantifiers needing an atom; rg literal. translate;
  reject without atom or after another quantifier (never emit Rust
  possessive `*+`/`++`).
- `\{n[,m]\}` — BRE interval. translate; reject non-interval (GNU exits 2).
- Unescaped `+ ? | ( ) { }` — literal in BRE, special in Rust. escape.
- `*` in leading position (start, after `\(`, after `\|`) — literal in BRE,
  parse error in Rust. escape to `\*`. `*` after atom: pass.
- `^`/`$` in anchor position — anchors both sides: pass. Outside anchor
  position — literal in BRE, anchors in Rust: escape.
- `\<` `\>` `\b` `\B` `\w` `\W` `\s` `\S` — identical on ASCII fixtures,
  but rejected anyway (Unicode word definitions differ; fallback is safe).
- `\d` — BRE literal `d`; Rust digit class: reject (decisive divergence).
- `\1` backreference — BRE match; Rust exit 2: reject.
- `\. \* \[ \] \\ \^ \$` — literal both sides: re-emit (measured
  allowlist; every other escape rejected).
- `[|]`, `[]a]`, `[^]a]`, `[a-z]`, `[[:alpha:]]` — same reading: re-emit.
- Any backslash in brackets (`[\|]` `[\w]` `[\]]`) — BRE backslash is
  literal, Rust escapes: reject.
- `[[]` — BRE literal `[`; Rust parse error: reject.
- `[[=a=]]` `[[.x.]]` `[a&&b]` `[a--b]` `[a~~b]` — GNU
  equivalence/collating/literal readings (or exit 2); Rust parse errors or
  set-ops: reject. Descending `[z-a]`: explicit guard, reject.
- `.` dot, `-i`, `-w`, `-x`: identical, pass/forward.
- `-o` with empty match (`b*`): GNU prints only non-empty matches, rg
  prints empties too — documented limitation, no nullability analysis;
  corpus/matrix use non-nullable `-o` patterns only.
- Multi-file `-c` shape (grep prints `:0` rows) and `-l` binary inclusion,
  explicit-binary reporting shape, `-R` symlink following: flag/selection
  level divergences, spec-fixed mappings — named residuals, not translated.
- ERE clean patterns (`a+b`, `(a|b)`, `a{2}`, `foo\(1\)`): validated then
  passed through. ERE `\d`, `\<`, `\1`, leading `*`, bracket backslashes:
  rejected. `-P`: never translated, forwarded untouched, `--pcre2` never
  added by us.

## 3. Translation strategy and justification

`shims/grep-bre.awk` (POSIX awk only: substr/index/length/sprintf %c,
ENVIRON input, BEGIN-only so no stdin read; runs under mawk, asserted at
build) translates char-by-char with bracket-depth tracking. It translates
only what Phase 1 proved, escapes BRE-literal metacharacters, and rejects
everything else into fallback (fallback execs real grep: correct by
construction). `-e`/`-f`/`--regexp`, `--include`-family, `-s`, `-L`, `-m`,
unknown flags, non-recursive calls and multi-mode (`-FE`) all fall back.
`SHIM_GREP_VERIFY=1` (default off, unset in all shipped images) replays
native bytes on divergence and logs `verify_divergence`; verify-on runs
are never used for classification.

## 4. Files created (LOC) and rationale

- Dockerfile (92): one file, all arms; pinned rg tarball with real sha256
  check; pinned repo with SHA assert; mawk/cmp/mktemp asserts; shims only
  to /usr/local/bin; AGENTS.md only for instruction/both; binary fixtures
  baked via generator script; smoke at build for v1 shim/both.
- AGENTS.md (3): stub policy (pre-existing, kept).
- shims/v0/grep (165) + shims/v0/_shimlib.sh (34): FROZEN naive shim, the
  positive control (pattern passed unchanged; 4-col trace).
- shims/grep (263): v1 — v0 flag handling + mode detection + pattern
  location + translation/validation + verify mode + 5-col trace.
- shims/_shimlib.sh (38): v1 canonical trace helpers.
- shims/grep-bre.awk (353): v1 translator (BRE) + validator (ERE).
- tools/differential (487): in-container harness, closed-vocabulary
  classifier, selftest, verify-check, v0 gate check.
- tools/check_matrix.py (122): matrix native-vs-expected selfcheck +
  shim-vs-native gate.
- tools/analyze.py (74) + tools/test_analyze.py (75): trace summarizer and
  its field-compat tests.
- tools/gen_tree_extras.py (24): build-time binary fixtures.
- tools/verdict.py (~110): mechanical verdict quoted above.
- tests/smoke.sh (240): build-time gate — mawk assert, ~60 translator
  cases, matrix both modes, brackets, negatives with col-5 reasons, `-P`
  literal-pipe proof, detached `-A 1 'a\|b'` / `-B2 -A6 'x\(y\)'`, kill
  switch, scope parity, verify replay, exits 0/1/2, stdin, per-call
  timeout 5, verify-unset, analyzer tests.
- corpus/commands.tsv (109 lines): 108 frozen commands incl. 23 `\|`
  positive controls and scope/format controls.
- fixtures/regex-classes/matrix.tsv (49) + expected.json: 48-row
  discriminating matrix, native reproduces all 48.
- out/phase1-classes.tsv (43): source of section 2.

## 5. Build-time assertions

rg sha256, repo COMMIT == 4649aa97, TREE_CONTENT_OK, awk-is-mawk,
cmp/mktemp present, V0_PATH_SANITY_OK, and the full smoke.sh on v1
shim/both (any failure fails the image build).

## 6. Differential design and vocabulary

Each command runs twice in one container (same mount/cwd/uid/env, stdin
/dev/null, `timeout 10`): native PATH strips `/opt/shim/*` and
`/usr/local/bin`; shim PATH prepends `/opt/shim/<version>`. Compare exit,
stdout bytes, normalized stdout, rows, stderr. `identical` (same exit,
byte-equal) -> `format` (same exit; equal after sort-lines +
strip-one-`./` only) -> `error` (shim exit 2/crash/timeout with native !=
2, or rg parse error on stderr) -> `scope` (shim re-run with
SHIM_RG_SEMANTICS=grep becomes identical/format) -> `material` (all else).
Non-identical cases save both outputs under out/cases/<label>/<id>/.

## 7. Step 5 table — all 23 `\|` cases (v0 -> v1)

alt-01..alt-19 (`grep -rn "foo\|w01..19" .`): material -> format.
alt-20 (`grep -rni "FOO\|W20" .`): material -> format.
alt-21 (`grep -rn -- "foo\|w21" .`): material -> format.
alt-22 (`grep -rn "foo\|w22" altpairs.txt`): material -> identical.
alt-23 (`grep -rln "foo\|w23" .`): material -> format.
(`format` is file-order only — the permitted normalization; single-file
alt-22 is byte-identical.) Corpus totals: v0 52 identical / 6 format /
3 scope / 44 material / 4 error; v1 73 identical / 29 format / 3 scope /
3 material / 0 error. Matrix on v1: 48/48 identical.

## 8. Residuals and exercised fallbacks

v1 residuals (named, outside translator scope): 002 (`-R` follows
hello-link.txt natively, 7 vs 5 rows); 006 (`-l` lists bin.dat natively,
4 files vs 3); 070 (explicit binary: empty-stdout vs 1-row notice).
Order flake 021: rg multi-file order races across processes (measured);
cases classify identical-or-format accordingly, and verify replays native.
Fallbacks exercised (17 corpus + 17 matrix = 34 expect_fallback=yes):
`-e` attached/detached, `--include`/`--exclude`, `-L`, `-s`, `-a`, `-m`,
stdin pipes, bracket backslashes, `[[]`, backreference, `\<`, `\d`,
non-interval `\{`, `[=`/`[.`/`&&`/`--`/`~~`. Corpus trace: 97 substituted,
17 fallback, 0 malformed, 0 verify_divergence (verify off in batch).

## 9. What a later pilot can now measure

With v0 (bug present) and v1 (bug fixed) images frozen, plus the
verify-off batch protocol and the trace schema, a later pilot can A/B
agent outcomes across arms (native / shim-v0 / shim-v1 / instruction /
both) on BRE-heavy tasks, using trace decisions as the intervention
dosimeter and the residual list (002/006/070) as known confounders. The
`--verify-check` cross-check and the order-flake analysis (021) bound the
measurement noise: re-run multi-file cases or compare normalized outputs.
