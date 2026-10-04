#!/usr/bin/env bash
set -euo pipefail
NATIVE=${SHIM_NATIVE_GREP:-/usr/bin/grep}
TRACE=${SHIM_TRACE:-/var/log/agent/shim-trace.tsv}
if [[ "${AGENT_TOOLING_SHIM:-1}" == "0" ]]; then exec "$NATIVE" "$@"; fi

args=("$@"); has_r=0; has_unsupported=0
for a in "$@"; do
  [[ "$a" == "-r" || "$a" == "-R" || "$a" == "--recursive" ]] && has_r=1
  [[ "$a" == "-s" || "$a" == "--include" || "$a" == "--exclude" || "$a" == "--exclude-dir" || "$a" == "-e" || "$a" == "-f" || "$a" == "--regexp" ]] && has_unsupported=1
done
if ! printf "%s\n" "$@" | grep -qE '(^| )-r'; then
  # crude recursive check including clusters
  has_r=0; for a in "$@"; do [[ "$a" == -*r* && "$a" != "--"* ]] && has_r=1; done
fi

decision="fallback"
if [[ $has_r -eq 1 && $has_unsupported -eq 0 ]]; then
  # build rg args: drop -r/-R, -E, -h->-I
  rgargs=()
  for a in "$@"; do
    if [[ "$a" == "-r" || "$a" == "-R" || "$a" == "--recursive" || "$a" == "-E" ]]; then continue; fi
    if [[ "$a" == "-h" ]]; then rgargs+=("-I"); continue; fi
    if [[ "$a" == -* && "$a" == *s* && "$a" != "--"* ]]; then has_unsupported=1; break; fi
    rgargs+=("$a")
  done
  if [[ $has_unsupported -eq 0 ]]; then
    decision="substituted"
    # log
    if [[ -w "$(dirname "$TRACE")" ]]; then printf "%s\t%s\t%s\t%s\n" "$(date +%s%3N)" "$decision" "$(pwd)" "$(printf "%q " "$@")" >> "$TRACE" 2>/dev/null || true; fi
    if [[ "${SHIM_RG_SEMANTICS:-}" == "grep" ]]; then exec rg --no-ignore --hidden "${rgargs[@]}"
    else exec rg "${rgargs[@]}"; fi
  fi
fi
if [[ -w "$(dirname "$TRACE")" ]]; then printf "%s\t%s\t%s\t%s\n" "$(date +%s%3N)" "$decision" "$(pwd)" "$(printf "%q " "$@")" >> "$TRACE" 2>/dev/null || true; fi
exec "$NATIVE" "$@"
