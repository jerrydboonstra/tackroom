#!/usr/bin/env bash
# Guard: every file-trust decision goes through lib/tackroom/private.sh. No file under bin/ or lib/ but private.sh runs
# find with -perm or -user. Comments are ignored. The guard is seen to fail on planted copies below.
# What it cannot see: a test built from parts or held in a variable. Usage: tests/unit/private-one-check.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }

# strays <tree>: each file and line, outside private.sh, with -perm or -user before any comment
strays() {
  local f n line
  while IFS= read -r f; do
    [ "$f" != "$1/lib/tackroom/private.sh" ] || continue
    n=0
    while IFS= read -r line || [ -n "$line" ]; do
      n=$((n + 1))
      line=${line%%#*}
      case $line in *-perm*|*-user*) echo "${f#"$1/"}:$n" ;; esac
    done < "$f"
  done < <(find "$1/bin" "$1/lib" -type f | LC_ALL=C sort)
}

check "no file but private.sh tests a mode or owner with find" "$(strays "$root")" ""
mkdir -p "$T/tree/bin" "$T/tree/lib/tackroom"
cp "$root/lib/tackroom/private.sh" "$T/tree/lib/tackroom/"
# shellcheck disable=SC2016 # planted code, written as it is
printf '#!/usr/bin/env bash\n[ -n "$(find "$f" -prune -perm -o+w)" ] && exit 1\n' > "$T/tree/bin/tackroom"
# shellcheck disable=SC2016 # planted code, written as it is
printf 'x() { find "$1" -user "$(id -u)"; }\n# find -perm in a comment is fine\n' > "$T/tree/lib/tackroom/session.sh"
check "seen to fail: a -perm in bin/ and a -user in lib/" "$(strays "$T/tree" | tr '\n' ' ')" "bin/tackroom:2 lib/tackroom/session.sh:1 "
check "private.sh itself is allowed" "$(grep -c -e '-perm' "$T/tree/lib/tackroom/private.sh" | awk '{print ($1 > 0)}')" 1
exit $fail
