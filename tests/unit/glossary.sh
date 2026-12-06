#!/usr/bin/env bash
# docs/glossary.md: every term below has a "## <term>" heading, one line of definition and one "Not:" line.
# Usage: tests/unit/glossary.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
for term in "secrets store" "store adapter" "store CLI" "store program" "inheritable option" "secret reference" "scope" "get" "run" "status" "error shape" "internal error" \
    "command store" "onepassword store" "masking filter" "deprecated store" "moved scope" \
    "login-env" "login variable" "login-file" "bootstrap names" "store session" "bootstrap token" "personal access token" "service account" "service account token" "vault" "stamp" "proton-pass store" "agent reason" "store login" \
    "test tier" "TACKROOM_BIN" "build" "canary" "token block" "token" "sample block" "environment input"; do
  got=$(awk -v t="## $term" '
    /^## / { on = ($0 == t); if (on) heads++; next }
    on && /^Not: ./ { nots++; next }
    on && NF { defs++ }
    END { printf "%d heading, %d definition, %d Not", heads, defs, nots }' "$root/docs/glossary.md" 2>/dev/null)
  check "$term" "$got" "1 heading, 1 definition, 1 Not"
done
check "no duplicate access token term" "$(grep -c -x '## access token' "$root/docs/glossary.md")" 0
exit $fail
