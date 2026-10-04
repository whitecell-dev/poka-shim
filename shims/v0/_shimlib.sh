#!/usr/bin/env bash
# _shimlib.sh (v0) — canonical copy of the shared trace helpers.
# The v0 `grep` shim is self-contained (it inlines these functions so it
# works regardless of install location); this file is the audited source
# of that logic. v0 traces exactly 4 TAB-separated columns:
#   epoch_ms  decision  cwd  argv
# decision is one of: substituted | fallback | passthrough.
# argv is shell-quoted (%q) with raw tabs/newlines/CRs escaped so the
# column count is always exactly 4. Tracing never fails the caller.

_shim_quote_argv() {
  local s="" a q
  for a in "$@"; do
    printf -v q '%q' "$a"
    q="${q//$'\t'/\\t}"
    q="${q//$'\n'/\\n}"
    q="${q//$'\r'/\\r}"
    s+="${q} "
  done
  printf '%s' "${s% }"
}

# _shim_trace <decision> [--trace PATH] [--] [argv...]
_shim_trace() {
  local decision="$1"; shift
  local trace_path="${SHIM_TRACE:-/var/log/agent/shim-trace.tsv}"
  local tdir cwd q
  tdir="$(dirname "$trace_path" 2>/dev/null)" || return 0
  [[ -d "$tdir" && -w "$tdir" ]] || return 0
  cwd="$PWD"
  cwd="${cwd//$'\t'/\\t}"; cwd="${cwd//$'\n'/\\n}"
  q="$(_shim_quote_argv "$@")"
  printf '%s\t%s\t%s\t%s\n' "$(date +%s%3N)" "$decision" "$cwd" "$q" >>"$trace_path" 2>/dev/null || true
}
