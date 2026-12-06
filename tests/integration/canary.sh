#!/usr/bin/env bash
# Canaries: a planted fake value that `get`, `run` and `status` read from a command store never reaches their output
# (but `get`'s own stdout), the files they leave, a command line (`ps`), or the environment of a program that is not
# meant to have it. `run`'s masking filters are given the values in their environment by design, and are not checked.
# Fake values only. Usage: tests/integration/canary.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "${T:?}"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; STATE=$T/state; TMP=$T/tmp; SEEN=$T/seen
mkdir -p "$H/.config/tackroom" "$STATE" "$TMP" "$SEEN"
# made at run time, so no file of this repo and no other process holds them
a=CANARY-fake-a-$$-$RANDOM$RANDOM; b=CANARY-fake-b-$$-$RANDOM$RANDOM
printf '%s\n' "$a" > "$T/secret.a"; printf '%s\n' "$b" > "$T/secret.b"
# the ref of b notes what it can see when it is read, which in `run` is after a's value is in tackroom's hands
cat > "$H/.config/tackroom/config" <<CONF
scope.a.store=command
scope.a.ref=cat '$T/secret.a'
scope.a.env=VALUE_A
scope.b.store=command
scope.b.ref=env > '$SEEN/ref.env'; ps -A -ww -o args= > '$SEEN/ref.args'; cat '$T/secret.b'
scope.b.env=VALUE_B
scope.loud.store=command
scope.loud.ref=cat '$T/secret.a'; cat '$T/secret.a' >&2; exit 1
scope.loud.env=VALUE_LOUD
scope.big.store=command
scope.big.ref=cat '$T/secret.big'; : > '$SEEN/big.read'
scope.big.env=VALUE_BIG
CONF
chmod 600 "$H/.config/tackroom/config"
# more than a pipe holds, so `get` is still writing it while the process list is read
{ printf '%s' "$a"; head -c 100000 /dev/zero | tr '\0' x; echo; } > "$T/secret.big"
# run <argument>...: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
run() { env -i PATH="$PATH" HOME="$H" XDG_STATE_HOME="$STATE" TMPDIR="$TMP" "${TR[@]}" "$@" > "$T/out" 2> "$T/err"; rc=$?; }
# holds <file or folder>...: how many lines hold either canary
holds() { cat /dev/null "$@" | grep -c -F -e "$a" -e "$b"; }
# left: how many lines of the files tackroom could have left hold one
left() { find "$H" "$STATE" "$TMP" -type f -exec cat /dev/null {} + | grep -c -F -e "$a" -e "$b"; }

echo "== get"
run get a
check "get: the value, on stdout alone" "$rc|$(cat "$T/out")|$(holds "$T/err")|$(left)" "0|$a|0|0"
env -i PATH="$PATH" HOME="$H" XDG_STATE_HOME="$STATE" TMPDIR="$TMP" "${TR[@]}" get big 2> "$T/err" | {
  for ((i = 0; i < 300; i++)); do [ -e "$SEEN/big.read" ] && break; sleep 0.1; done
  sleep 1
  ps -A -ww -o args= > "$SEEN/get.args"
  cat > "$T/out"
}
check "get: tackroom was still running when the process list was read" "$(grep -q 'tackroom get big' "$SEEN/get.args" && echo yes)|$(holds "$T/out")" "yes|1"
check "get: while it writes the value, no command line holds it" "$(holds "$SEEN/get.args")" 0
run get loud
check "get, a store that prints the value and fails: none of it shown or kept" "$rc|$(holds "$T/out" "$T/err")|$(left)" "1|0|0"

echo "== run"
rm -f "${SEEN:?}"/*
# shellcheck disable=SC2016 # expanded by the command run starts
run run a,b -- sh -c 'env > "$1/cmd.env"; ps -A -ww -o args= > "$1/cmd.args"; echo "$VALUE_A $VALUE_B"; echo "$VALUE_A" >&2' sh "$SEEN"
check "run: the command has both values, and its output is masked" "$rc|$(cat "$T/out")|$(cat "$T/err")" "0|*** ***|***"
check "run: nothing it leaves holds a value" "$(left)" 0
check "run: a later store program has no earlier value in its environment" "$(holds "$SEEN/ref.env")" 0
check "run: nor on any command line" "$(holds "$SEEN/ref.args")" 0
check "run: while the command runs, no command line holds a value" "$(holds "$SEEN/cmd.args")" 0
check "run: the command's environment holds each value in its own variable only" \
  "$(grep -F -e "$a" -e "$b" "$SEEN/cmd.env" | LC_ALL=C sort | tr '\n' ' ')" "VALUE_A=$a VALUE_B=$b "
# a caller that exported names tackroom assigns: the start-up unset keeps a value from riding them into a later program
rm -f "${SEEN:?}"/*
env -i PATH="$PATH" HOME="$H" XDG_STATE_HOME="$STATE" TMPDIR="$TMP" value=callers list=callers config=callers replacement=callers \
  "${TR[@]}" run a,b -- true > "$T/out" 2> "$T/err"; rc=$?
check "run, the caller exported value, list, config and replacement: a later store program has no earlier value" \
  "$rc|$(holds "$SEEN/ref.env")|$(grep -c -E '^(value|list|config|replacement)=' "$SEEN/ref.env")" "0|0|0"
run run a,loud -- true
check "run, a store that prints the value and fails: none of it shown or kept" "$rc|$(holds "$T/out" "$T/err")|$(left)" "1|0|0"

echo "== status"
run status
check "status of plain scopes: no value shown or kept" "$rc|$(holds "$T/out" "$T/err")|$(left)" "0|0|0"
printf 'store.old.deprecated=command\n' >> "$H/.config/tackroom/config"
rm -f "${SEEN:?}"/*
run status
check "status reads a moved scope's value" "$([ -s "$SEEN/ref.args" ] && echo read)|$(grep -c ' moved-ok$' "$T/out")|$(grep -c ' moved-failed$' "$T/out")" "read|3|1"
check "status of moved scopes: no value shown or kept, nor on a command line" "$(holds "$T/out" "$T/err" "$SEEN/ref.args")|$(left)" "0|0"
exit $fail
