#!/usr/bin/env bash
# Prints how many lines each file of the shipped shell code has (bin/, lib/ and install.sh) and warns about each file past
# 300: the per-file mark. A warning only, never a failure. Usage: tests/unit/lines.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
count() {
  local f n
  while IFS= read -r f; do
    n=$(wc -l < "$1/$f" | tr -d ' ')
    echo "$f: $n lines"
    [ "$n" -le 300 ] || echo "WARNING: $f is past 300 lines"
  done < <(cd "$1" && find bin lib install.sh -type f | sort)
}
count "$root"
tree() { rm -rf "$T/t"; mkdir -p "$T/t/bin" "$T/t/lib/deep/er"; seq 300 > "$T/t/bin/a"; seq "$1" > "$T/t/lib/deep/er/b"; seq "$2" > "$T/t/install.sh"; }
tree 300 300; out=$(count "$T/t"); rc=$?
check "300 lines in a file, 900 in all: no warning" "$rc|$(echo "$out" | grep -c ': 300 lines')|$(echo "$out" | grep -c WARNING)" "0|3|0"
tree 301 300; out=$(count "$T/t"); rc=$?
check "301 lines under lib/: a warning naming it, no failure" "$rc|$(echo "$out" | grep WARNING)" "0|WARNING: lib/deep/er/b is past 300 lines"
tree 300 301; out=$(count "$T/t"); rc=$?
check "301 lines in install.sh: a warning naming it" "$rc|$(echo "$out" | grep WARNING)" "0|WARNING: install.sh is past 300 lines"
exit $fail
