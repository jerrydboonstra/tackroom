#!/usr/bin/env bash
# Guard for the test tiers. Every test script sits in a tier folder (tests/cli.sh, which the CLI tiers source, is not a
# test). In the integration, functional and live tiers no line reaches the repo's program or lib/ by path: they run
# TACKROOM_BIN, through tests/cli.sh, so another build can be judged by the same tests. A line that only the bash build
# can have ends `# bash-only: <why>`. What it cannot see: a path built from parts, or held in another variable.
# Usage: tests/unit/tackroom-bin.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }

# the repo's root in a variable, or `..`, followed by bin or lib
path='(\$\{?(root|ROOT|here)\}?"?(/\.\.)*|\.\.)/"?(bin|lib)(/|"|'\''|[[:space:]]|\)|$)'
# by_path <tree>: each line of its CLI tiers that reaches the program by path, as file:number
by_path() {
  local f
  (cd "$1" && for f in tests/integration/*.sh tests/functional/*.sh tests/live/*.sh; do
    [ -f "$f" ] || continue
    grep -n -E "$path" "$f" | grep -v -E '^[0-9]+:[[:space:]]*#|# bash-only: [^[:space:]]' | sed "s|^\([0-9]*\):.*|$f:\1|"
  done)
}
# outside <tree>: each test script that is in no tier folder
outside() { (cd "$1" && find tests -name '*.sh' ! -path 'tests/unit/*' ! -path 'tests/integration/*' ! -path 'tests/functional/*' ! -path 'tests/live/*' ! -path tests/cli.sh | sort); }

check "no CLI-tier line reaches the program by path" "$(by_path "$root")" ""
check "every test script is in a tier folder" "$(outside "$root")" ""

# seen to fail: planted lines
plant() { rm -rf "$T/t"; mkdir -p "$T/t/tests/unit" "$T/t/tests/integration" "$T/t/tests/functional" "$T/t/tests/live"; printf '%s\n' "$2" > "$T/t/$1"; }
# shellcheck disable=SC2016 # the planted lines are meant as they are
for planted in '"$BASH" "$root/bin/tackroom" get a' '"$root"/bin/tackroom status' '. "${ROOT}/lib/tackroom/session.sh"' \
  'cp -R "$root/lib" "$T/"' '"$(dirname "$0")/../../bin/tackroom" get a' 'x=$root/bin' '"$here/../../bin/tackroom"'; do
  for tier in integration functional live; do
    plant "tests/$tier/a.sh" "$planted"
    check "planted in $tier: $planted" "$(by_path "$T/t")" "tests/$tier/a.sh:1"
  done
done
# shellcheck disable=SC2016 # the planted lines are meant as they are
for fine in '"${TR[@]}" get a' 'real=$H/.local/share/tackroom/bin/tackroom' 'cp -R "$root/bin" "$T/"  # bash-only: a copy' \
  '# runs $root/bin/tackroom' 'cat "$root/docs/contract.md"' 'mkdir -p "$T/r/bin"'; do
  plant tests/integration/a.sh "$fine"
  check "not a call: $fine" "$(by_path "$T/t")" ""
done
# shellcheck disable=SC2016 # the planted line is meant as it is
plant tests/integration/a.sh 'cp "$root/bin/tackroom" x  # bash-only: '
check "a marker with no reason does not count" "$(by_path "$T/t")" "tests/integration/a.sh:1"
plant tests/unit-a.sh 'true'
check "a test outside the tiers is seen" "$(outside "$T/t")" "tests/unit-a.sh"
exit $fail
