#!/usr/bin/env bash
# The contract a caller of `tackroom run` relies on: the command sees each value in its variable and its output shows ***
# for it; the command's own exit code passes through, 3 included, with no line of tackroom's; exit 3 with the "not set up"
# line only before the command starts; otherwise exit 1 with the one error line. Codes and lines: tests/contract-lines.
# Usage: tests/integration/contract-run.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
code() { awk -F'\t' -v n="$1" '$2 == n { print $1 }' "$root/tests/contract-lines"; }
line() { awk -F'\t' -v n="$1" '$2 == n { print $3 }' "$root/tests/contract-lines"; }
mkdir -p "$T/home/.config/tackroom"
cat > "$T/home/.config/tackroom/config" <<'CONF'
scope.good.store=command
scope.good.ref=printf 'the value\n'
scope.good.env=GOOD
scope.broken.store=command
scope.broken.ref=echo store-said-this; exit 3
scope.broken.env=BROKEN
CONF
chmod 600 "$T/home/.config/tackroom/config"
# sets: rc
run() { rm -f "$T/started"; env -i PATH="$PATH" HOME="$T/home" STARTED="$T/started" "${TR[@]}" run "$@" > "$T/out" 2> "$T/err"; rc=$?; }
same() { printf '%s' "$2" | cmp -s - "$1" && echo yes || echo "no: $(cat "$1")"; }
started() { [ -e "$T/started" ] && echo started || echo not-started; }

# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run good -- sh -c 'echo > "$STARTED"; test "$GOOD" = "the value" && printf "it is %s\n" "$GOOD"'
check "the command sees the value, and its output is masked" "$rc|$(same "$T/out" $'it is ***\n')|$(same "$T/err" "")" "$(code value)|yes|yes"
for own in 3 5; do
  run good -- sh -c "exit $own"
  check "the command's own exit $own passes through, with no line" "$rc|$(same "$T/err" "")" "$own|yes"
done
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run good,absent -- sh -c 'echo > "$STARTED"'
want=$(line not-set-up)
check "not set up: exit 3, the line, nothing started" "$rc|$(same "$T/err" "${want/<scope>/absent}"$'\n')|$(started)" "$(code not-set-up)|yes|not-started"
run broken,absent -- true
check "a failing store beside a scope not set up is not asked: exit 3" "$rc" "$(code not-set-up)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run broken -- sh -c 'echo > "$STARTED"'
s=$(line error); s=${s/<store>/command}; s=${s/<scope>/broken}; s=${s/<reason>/[^:]+}
check "a failing store: exit 1, the one line, nothing started" "$rc|$(wc -l < "$T/err" | tr -d ' ')|$(grep -c -E "^$s\$" "$T/err")|$(started)" "$(code error)|1|1|not-started"
run good
check "a wrong command line: exit and the usage line" "$rc|$(same "$T/err" "$(line usage)"$'\n')" "$(code usage)|yes"
# the command's code lost: the process that runs the command and reports its code on fd 7 is killed. The command records
# its own pid (the inner subshell, which exec'd it); its parent is that process. run must fail closed: exit 1, its line.
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
( env -i PATH="$PATH" HOME="$T/home" "${TR[@]}" run good -- sh -c 'echo $$ > "$1"; sleep 2' lost "$T/pid" > "$T/out" 2> "$T/err"; echo $? > "$T/rc" ) &
lost=$!
for _ in $(seq 100); do [ -s "$T/pid" ] && break; sleep 0.1; done
reporter=$(ps -o ppid= -p "$(cat "$T/pid" 2>/dev/null)" 2>/dev/null | tr -d ' ')
[ -z "$reporter" ] || kill -KILL "$reporter" 2>/dev/null
wait "$lost"
check "the command's code is lost: exit 1 and the code-lost line" "$(cat "$T/rc")|$(same "$T/err" "$(line code-lost)"$'\n')" "$(code code-lost)|yes"
exit $fail
