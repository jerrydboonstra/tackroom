#!/usr/bin/env bash
# Tests that a caller's shell options change nothing: an exported SHELLOPTS or BASHOPTS, and POSIXLY_CORRECT. tackroom is
# run as the installed command is, through its own first line, with the bash that runs this script first on PATH. Fake
# values only. Usage: tests/integration/options.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; mkdir -p "$H/.config/tackroom"
printf 'scope.a.store=command\nscope.a.ref=echo fake-value-a\nscope.a.env=VALUE_A\n' > "$H/.config/tackroom/config"
chmod 600 "$H/.config/tackroom/config"
path=${BASH%/*}:$PATH
# with <VAR=value> <argument>...: tackroom with that in its environment; prints exit code|stdout|stderr
with() {
  local set=$1 rc=0
  shift
  env -i PATH="$path" HOME="$H" "$set" "$PROG" "$@" > "$T/out" 2> "$T/err" || rc=$?
  printf '%s|%s|%s' "$rc" "$(cat "$T/out")" "$(cat "$T/err")"
}
# shellcheck disable=SC2016 # expanded by the bash that is asked
check "the bash on that PATH is this one" "$(env -i PATH="$path" HOME="$H" bash -c 'echo "$BASH_VERSION"')" "$BASH_VERSION"

# shellcheck disable=SC2016 # expanded by the command run starts
show='printf "%s|%s|" "$VALUE_A" "$(printf "%s\n" "$-" | tr -d c)"; env | grep -c -E "^(SHELLOPTS|BASHOPTS)="; true'
get_plain=$(with X=1 get a)
run_plain=$(with X=1 run a -- bash -c "$show")
check "get with nothing set" "$get_plain" "0|fake-value-a|"
# exit 0, the value masked, the command's own flags, no line naming either variable, nothing on stderr
check "run with nothing set: masked, and the command gets neither variable" "$([[ $run_plain == '0|***|'*'|0|' ]] && echo yes || echo "$run_plain")" yes

echo "== onecmd: never exit 0 with no value"
check "get" "$(with SHELLOPTS=onecmd get a)" "$get_plain"

if env -i HOME="$H" "$BASH" -c 'shopt -s inherit_errexit' 2> /dev/null; then
  echo "== nocasematch: a name that differs in case is refused as without it"
  refused=$(with X=1 get A)
  check "without it: exit 1, no value" "${refused%%|*}|$(printf '%s' "$refused" | grep -c fake-value)" "1|0"
  check "get" "$(with BASHOPTS=nocasematch get A)" "$refused"
else
  echo "skipped: this bash has no nocasematch to inherit"
fi

echo "== BASH_ENV, an exported function, and what a store program is given"
echo 'echo from-bash-env' > "$T/bashenv"
check "a caller's BASH_ENV does not run" "$(with BASH_ENV="$T/bashenv" get a)" "$get_plain"
# tackroom checks its config with find
check "a caller's exported function is not taken" "$(with 'BASH_FUNC_find%%=() { echo not-find; return 1; }' get a)" "$get_plain"
printf 'scope.e.store=command\nscope.e.ref=env | grep -c -E "^(SHELLOPTS|BASHOPTS)="; true\n' >> "$H/.config/tackroom/config"
check "get's store program gets neither variable" "$(with SHELLOPTS=braceexpand get e)" "0|0|"

# with the options tackroom itself turns on: its program starts with bash's defaults, not with the caller's or tackroom's
cat >> "$H/.config/tackroom/config" <<'CONF'
scope.o.store=command
scope.o.ref=bash -c 'case $- in *[eu]*) echo "set: $-" ;; *) echo neither ;; esac'
CONF
check "a caller's errexit and nounset: a store program has neither" "$(with SHELLOPTS=errexit:nounset get o)" "0|neither|"

echo "== every option, one at a time"
# every <VAR> <name>...: get and run under each, against get and run with none
every() {
  local var=$1 name bad=
  shift
  for name; do
    [ "$(with "$var=$name" get a)" = "$get_plain" ] || bad="$bad get:$name"
    [ "$(with "$var=$name" run a -- bash -c "$show")" = "$run_plain" ] || bad="$bad run:$name"
  done
  check "$var, $# options: each as with none" "$bad" ""
}
# the lists are the running bash's own
# shellcheck disable=SC2046 # one option a word
every SHELLOPTS $("$BASH" -c 'set -o' | awk '{ print $1 }')
# bash 3.2 has no BASHOPTS
# shellcheck disable=SC2016 # expanded by the bash that is asked
if "$BASH" -c '[ -n "${BASHOPTS-}" ]'; then
  # shellcheck disable=SC2046 # one option a word
  every BASHOPTS $("$BASH" -c 'shopt' | awk '{ print $1 }')
else
  echo "skipped: this bash has no BASHOPTS"
fi
# in posix mode a sourced file that is missing ends bash, before the line tackroom prints for it
mkdir -p "$T/broken"; cp -R "$root/bin" "$root/lib" "$T/broken/"; rm "$T/broken/lib/tackroom/stores/command.sh"  # bash-only: a file removed from a copy of the bash tree
rc=0; env -i PATH="$path" HOME="$H" POSIXLY_CORRECT=1 "$T/broken/bin/tackroom" get a > "$T/out" 2> "$T/err" || rc=$?
check "POSIXLY_CORRECT: a missing file still gets the error shape" "$rc|$(grep -c "^tackroom: store command scope a: tackroom's own files are missing\$" "$T/err")" "1|1"
check "POSIXLY_CORRECT: get" "$(with POSIXLY_CORRECT=1 get a)" "$get_plain"
check "POSIXLY_CORRECT: run" "$(with POSIXLY_CORRECT=1 run a -- bash -c "$show")" "$run_plain"
exit $fail
