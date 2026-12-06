#!/usr/bin/env bash
# Tests for moving between secrets stores: `store.<name>.deprecated=<replacement>`, the warning get and run print, and
# `tackroom status`. Same harness as get.sh. Usage: tests/integration/status.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; CONF=$H/.config/tackroom/config
mkdir -p "$H/.config/tackroom"
conf() { rm -f "$T/read".*; printf '%s\n' "$@" > "$CONF"; chmod 600 "$CONF"; }
# scope <name> <store> [ref]: a scope's lines; the default ref prints a fake value and leaves a mark that it was read
scope() {
  local ref=${3-"echo read > '$T/read.$1'; echo fake-value-$1"}
  printf 'scope.%s.store=%s\nscope.%s.ref=%s\nscope.%s.env=%s\n' "$1" "$2" "$1" "$ref" "$1" "$(printf '%s' "$1" | tr 'a-z-' 'A-Z_')"
}
# run <variable=value>... -- <tackroom arguments>...: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
run() {
  local vars=()
  while [ "$1" != -- ]; do vars+=("$1"); shift; done
  shift
  env -i PATH="$PATH" HOME="$H" ${vars[@]+"${vars[@]}"} "${TR[@]}" "$@" > "$T/out" 2> "$T/err"; rc=$?
}
same() { printf '%s' "$2" | cmp -s - "$1" && echo yes || echo "no: $(cat "$1")"; }
wasread() { [ -e "$T/read.$1" ] && echo read || echo not-read; }
warn() { printf 'tackroom: scope %s uses deprecated store %s; move it to %s' "$1" "$2" "$3"; }
leaks() { grep -c -E 'fake-value|store-said' "$T/out" "$T/err" | awk -F: '{n+=$NF} END {print n}'; }

echo "== get and run on a deprecated store"
conf "store.command.deprecated=proton" "$(scope a command)"
run -- get a
check "get: the value, exit 0" "$rc|$(same "$T/out" $'fake-value-a\n')" "0|yes"
check "get: the one warning line, with no value" "$(same "$T/err" "$(warn a command proton)"$'\n')" yes
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run -- run a -- sh -c 'echo "$A"; echo own >&2; exit 4'
check "run: the command's code, the value masked" "$rc|$(same "$T/out" $'***\n')" "4|yes"
check "run: the warning is the first stderr line" "$(same "$T/err" "$(warn a command proton)"$'\nown\n')" yes
conf "store.command.deprecated=proton" "$(scope a command 'echo store-said >&2; exit 1')"
run -- get a
check "get, a failing deprecated store: the warning first, then the error line" "$rc|$(head -1 "$T/err")|$(wc -l < "$T/err" | tr -d ' ')|$(leaks)" "1|$(warn a command proton)|2|0"
conf "store.command.deprecated=proton" "$(scope a command)" "$(scope b command)"
run -- run a,b -- true
check "run, two scopes: a warning each" "$rc|$(same "$T/err" "$(warn a command proton)"$'\n'"$(warn b command proton)"$'\n')" "0|yes"
rm -f "$T/read".*
run -- run a,absent -- true
check "run with a scope not set up: only that line, nothing read" "$rc|$(same "$T/err" $'tackroom: scope absent not set up\n')|$(wasread a)" "3|yes|not-read"
conf "store.command.deprecated=Not A Store" "$(scope a command)"
run -- get a
check "a replacement that is no store name: the error shape, nothing read" "$rc|$(grep -c '^tackroom: store command scope a: ' "$T/err")|$(wc -l < "$T/err" | tr -d ' ')|$(wasread a)" "1|1|1|not-read"
conf "store.command.deprecated=proton" "store.command.deprecated=" "$(scope a command)"
run -- get a
check "the last key counts, and an empty one marks nothing" "$rc|$(same "$T/err" "")" "0|yes"
conf "store.other.deprecated=command" "$(scope a command)"
run -- get a
check "get on a moved scope prints nothing extra" "$rc|$(same "$T/err" "")" "0|yes"

echo "== status"
conf "$(scope a command)"
run -- status
check "no deprecation: ok, exit 0, nothing read" "$rc|$(same "$T/out" $'a command ok\n')|$(same "$T/err" "")|$(wasread a)" "0|yes|yes|not-read"
conf "store.command.deprecated=proton" "$(scope a command)" "$(scope b command)"
run -- status
check "deprecated scopes, one line each, exit 1" "$rc|$(same "$T/out" $'a command deprecated\nb command deprecated\n')" "1|yes"
check "each with the line that names the replacement" "$(same "$T/err" "$(warn a command proton)"$'\n'"$(warn b command proton)"$'\n')" yes
check "a deprecated scope is never read" "$(wasread a)|$(wasread b)" "not-read|not-read"
conf "store.old.deprecated=command" "$(scope a old some-ref)" "$(scope b command)"
run -- status
check "a deprecated store tackroom does not know is listed, a moved scope read" "$rc|$(same "$T/out" $'a old deprecated\nb command moved-ok\n')|$(wasread b)|$(leaks)" "1|yes|read|0"
conf "store.old.deprecated=command" "$(scope b command)"
run -- status
check "all moved: exit 0" "$rc|$(same "$T/out" $'b command moved-ok\n')|$(same "$T/err" "")" "0|yes|yes"
for ref in 'echo store-said; echo store-said >&2; exit 1' 'echo store-said >&2' 'exit 3'; do
  conf "store.old.deprecated=command" "$(scope b command "$ref")" "$(scope c command)"
  run -- status
  check "a moved scope that fails ($ref): moved-failed, the rest still listed, no store output" \
    "$rc|$(same "$T/out" $'b command moved-failed\nc command moved-ok\n')|$(same "$T/err" "")|$(leaks)" "1|yes|yes|0"
done
conf "store.old.deprecated=command" "scope.b.store=command"
run -- status
check "a moved scope set up wrong: moved-failed, only the line" "$rc|$(same "$T/out" $'b command moved-failed\n')|$(same "$T/err" "")" "1|yes|yes"
conf "store.old.deprecated=command" "store.command.deprecated=next" "$(scope b command)"
run -- status
check "a replacement that is itself deprecated: deprecated, with its own replacement, not read" \
  "$rc|$(same "$T/out" $'b command deprecated\n')|$(same "$T/err" "$(warn b command next)"$'\n')|$(wasread b)" "1|yes|yes|not-read"
conf "store.old.deprecated=command" "store.old.deprecated=elsewhere" "$(scope b command)"
run -- status
check "moved follows the last key" "$rc|$(same "$T/out" $'b command ok\n')|$(wasread b)" "0|yes|not-read"

echo "== which scopes status lists"
conf "$(scope b command)" "# scope.commented.store=command" "scope.b.ref=true" "scope.z.colour=x"
run TACKROOM_FROM_ENV_STORE=command TACKROOM_FROM_ENV_REF=true TACKROOM_B_STORE=command TACKROOM_lower_STORE=command -- status
check "the config's and the environment's, each once" "$rc|$(same "$T/out" $'b command ok\nfrom-env command ok\n')|$(same "$T/err" "")" "0|yes|yes"
conf "scope.Bad.store=command" "scope.Bad.ref=true" "scope.a.b.store=command" "scope..ref=true" "$(scope d command)"
run -- status
check "a scope key that breaks the name rule: the others still listed, exit 1" "$rc|$(same "$T/out" $'d command ok\n')" "1|yes"
check "one error line for each bad name, naming the key and the rule" \
  "$(wc -l < "$T/err" | tr -d ' ')|$(grep -c '^tackroom: store - scope Bad: the config key scope.Bad.store breaks the scope name rule' "$T/err")|$(grep -c 'the config key scope.a.b.store breaks' "$T/err")|$(grep -c 'the config key scope..ref breaks' "$T/err")" "3|1|1|1"
conf "$(scope b command)"
run TACKROOM_B_STORE=old -- status
check "the environment's store wins, and one tackroom does not know: the error line, no status line" \
  "$rc|$(same "$T/out" "")|$(grep -c '^tackroom: store - scope b: unknown store' "$T/err")" "1|yes|1"
conf "scope.c.ref=true" "$(scope d command)"
run -- status
check "a scope with no store: the error line, the others still listed" "$rc|$(same "$T/out" $'d command ok\n')|$(grep -c '^tackroom: store - scope c: no store is set' "$T/err")" "1|yes|1"
conf "scope.c.store=command" "$(scope d command)"
run -- status
check "a scope with no ref: the error line, no status line for it" \
  "$rc|$(same "$T/out" $'d command ok\n')|$(grep -c '^tackroom: store command scope c: no ref is set' "$T/err")" "1|yes|1"
conf "store.command.deprecated=Not A Store" "$(scope c command)" "$(scope d other-store)"
run -- status
check "status, a replacement that is no store name: the error line, no status line, nothing read" \
  "$rc|$(same "$T/out" "")|$(grep -c "^tackroom: store command scope c: the store's replacement" "$T/err")|$(wasread c)" "1|yes|1|not-read"
rm -f "$CONF"
run -- status
check "nothing set up: nothing, exit 0" "$rc|$(same "$T/out" "")|$(same "$T/err" "")" "0|yes|yes"
conf "$(scope a command)"; chmod 620 "$CONF"
run -- status
check "a config others can write: the error shape, nothing listed" "$rc|$(same "$T/out" "")|$(wc -l < "$T/err" | tr -d ' ')" "1|yes|1"
chmod 600 "$CONF"
run -- status extra
check "status takes no argument" "$rc|$(grep -c '^tackroom: usage: ' "$T/err")" "1|1"
echo "== a name ending in -login"
reserved='tackroom: store - scope x-login: scope names may not end in -login'
conf "$(scope a command)" "$(scope x-login command)"
run -- status
check "a reserved name in the config: no status line, the others listed, exit 1" "$rc|$(same "$T/out" $'a command ok\n')|$(same "$T/err" "$reserved"$'\n')" "1|yes|yes"
conf "$(scope a command)"
run TACKROOM_X_LOGIN_STORE=command TACKROOM_X_LOGIN_REF=true -- status
check "a reserved name from the environment: the same" "$rc|$(same "$T/out" $'a command ok\n')|$(same "$T/err" "$reserved"$'\n')" "1|yes|yes"

exit $fail
