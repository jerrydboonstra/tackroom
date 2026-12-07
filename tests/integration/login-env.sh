#!/usr/bin/env bash
# Tests for each scope's login-env, the name of the variable holding a store's login token: its name rule, that each store
# call gets its own scope's, and that `run` keeps it from the command. Store names other than `command` run in a copy of
# bin/ and lib/ under the temp folder with test-only stores; the real tree is never changed. Usage: tests/integration/login-env.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; CONF=$H/.config/tackroom/config; CALLS=$T/calls; STARTED=$T/started
mkdir -p "$H/.config/tackroom" "$T/copy"
cp -R "$root/bin" "$root/lib" "$T/copy/"  # bash-only: test stores planted in a copy of the bash tree
# the closed list, widened by one line in the copy
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
sed 's/case \$store in command | onepassword | proton-pass)/case $store in command | onepassword | proton-pass | plain | test-store)/' "$root/bin/tackroom" > "$T/copy/bin/tackroom"  # bash-only: test stores planted in a copy of the bash tree
check "the copy knows the test stores" "$(grep -c 'command | onepassword | proton-pass | plain | test-store)' "$T/copy/bin/tackroom")" 1
# each test store notes the scope and the third argument it got; it defines only its function, - written as _
for s in plain:store_plain test-store:store_test_store; do
  # shellcheck disable=SC2016 # the single-quoted text is meant as it is
  printf 'check_%s() { :; }\n%s() { printf "%%s %%s\\n" "$1" "${3-none}" >> "$CALLS"; value=fake-$1; }\n' "${s#*:store_}" "${s#*:}" > "$T/copy/lib/tackroom/stores/${s%%:*}.sh"
done

conf() { rm -f "$CALLS" "$STARTED"; printf '%s\n' "$@" > "$CONF"; chmod 600 "$CONF"; }
# scope <name> <store> <env> [login-env]
scope() {
  printf 'scope.%s.store=%s\nscope.%s.ref=r\nscope.%s.env=%s\n' "$1" "$2" "$1" "$1" "$3"
  [ $# -lt 4 ] || printf 'scope.%s.login-env=%s\n' "$1" "$4"
}
# run <variable=value>... -- <tackroom arguments>...: the copy's tackroom; sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
run() {
  local vars=()
  while [ "$1" != -- ]; do vars+=("$1"); shift; done
  shift
  (cd "$T" && env -i PATH="$PATH" HOME="$H" CALLS="$CALLS" STARTED="$STARTED" ${vars[@]+"${vars[@]}"} "$BASH" "$T/copy/bin/tackroom" "$@") > "$T/out" 2> "$T/err"; rc=$?
}
same() { printf '%s' "$2" | cmp -s - "$1" && echo yes || echo "no: $(cat "$1")"; }
calls() { cat "$CALLS" 2>/dev/null; }

echo "== each store call gets its own scope's login-env"
conf "$(scope a plain A TOK_A)" "$(scope b plain B TOK_B)" "$(scope c plain C)"
run -- run a,b,c -- true
check "run, three scopes: each its own name, none for the last" "$rc|$(calls)" $'0|a TOK_A\nb TOK_B\nc '
run -- get a
check "get passes it" "$rc|$(calls | tail -1)" "0|a TOK_A"
run TACKROOM_A_LOGIN_ENV=_other9 -- get a
check "the environment's name wins" "$rc|$(calls | tail -1)" "0|a _other9"
conf "store.old.deprecated=plain" "$(scope a plain A TOK_A)"
run -- status
check "status passes it for a moved scope" "$rc|$(calls)" "0|a TOK_A"

echo "== a store name with -"
conf "$(scope a test-store A TOK_A)"
run -- get a
check "calls the function with _" "$rc|$(same "$T/out" $'fake-a\n')|$(calls)" "0|yes|a TOK_A"

echo "== login-env is a variable name"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
for bad in '../x' 'a[$(touch f)]' '9x' 'A B' 'A=B' TK_BOOTSTRAP TK_SESSION_DIR tk_x Tk_x tK_x PATH HOME TACKROOM_A_LOGIN_ENV TACKROOM_X; do
  conf "$(scope a plain A "$bad")"
  run -- get a
  check "$bad: the error shape, the store not asked" "$rc|$(same "$T/err" $'tackroom: store plain scope a: bad login-env\n')|$(calls)" "1|yes|"
done
conf "$(scope a plain A TOK_A)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run 'TACKROOM_A_LOGIN_ENV=a[$(touch f)]' -- get a
check "a bad name from the environment: the error shape, the store not asked" "$rc|$(same "$T/err" $'tackroom: store plain scope a: bad login-env\n')|$(calls)" "1|yes|"
conf "store.old.deprecated=plain" "$(scope a plain A '9x')"
run -- status
check "status, a moved scope with a bad one: moved-failed, the store not asked" "$rc|$(cat "$T/out")|$(calls)" "1|a plain moved-failed|"
conf "store.old.deprecated=plain" "$(scope a plain A TOK_A)" "$(scope b plain B '9x')"
run -- status
check "status, another scope's bad one: no moved scope's store is asked" "$rc|$(cat "$T/out")|$(calls)" $'1|a plain moved-failed\nb plain moved-failed|'
check "nothing in a name ran" "$(find "$T" "$H" -name f | head -1)" ""
conf "$(scope a plain A '')"
run -- get a
check "an empty login-env names nothing" "$rc" 0
conf "$(scope a plain A '9x')" "$(scope b plain B TOK_B)"
run -- run b,a -- true
check "run: a bad one stops before any store is asked" "$rc|$(calls)" "1|"

echo "== env may not start with tk_ in any case"
for bad in TK_BOOTSTRAP TK_SESSION_DIR Tk_x tK_x; do
  conf "$(scope a plain "$bad")"
  # shellcheck disable=SC2016 # the single-quoted text is meant as it is
  run -- run a -- sh -c 'echo > "$STARTED"'
  check "env $bad is refused" "$rc|$(same "$T/err" $'tackroom: store plain scope a: env is not a variable name run can set\n')|$([ -e "$STARTED" ] && echo started || echo not-started)" "1|yes|not-started"
done

echo "== run keeps login variables from the command"
conf "$(scope a plain A TOK_A)" "$(scope b plain B TOK_B)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run TOK_A=token-a TOK_B=token-b KEEP=kept -- run a,b -- sh -c 'echo "${TOK_A-gone} ${TOK_B-gone} $KEEP"'
check "each login variable is gone, the rest stay" "$rc|$(same "$T/out" $'gone gone kept\n')" "0|yes"
conf "$(scope a plain A B_VALUE)" "$(scope b plain B_VALUE)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run B_VALUE=token -- run a,b -- sh -c 'echo "$B_VALUE" | sed s/./x/g; [ "$B_VALUE" = fake-b ] && echo its-value'
check "a login-env that is a scope's env holds that scope's value" "$rc|$(tail -1 "$T/out")" "0|its-value"
conf "$(scope b plain TOK_A)" "$(scope a plain A TOK_A)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run TOK_A=token -- run b,a -- sh -c '[ "$TOK_A" = fake-b ] && echo its-value'
check "the same, with the scope that has the env first" "$rc|$(cat "$T/out")" "0|its-value"

conf "$(scope a plain A A)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run A=token -- run a -- sh -c 'echo "$A" | grep -c fake'
check "a login-env that is its own scope's env holds the value" "$rc|$(cat "$T/out")" "0|1"
conf "$(scope a plain A UID)"
run -- run a -- sh -c 'echo ran'
check "a name the shell cannot unset: nothing said, the command runs" "$rc|$(same "$T/out" $'ran\n')|$(same "$T/err" "")" "0|yes|yes"
conf "$(printf 'scope.a.store=command\nscope.a.ref=echo v\nscope.a.login-env=TOK_A')"
run -- get a
check "a command store takes no token and works with one named" "$rc|$(same "$T/out" $'v\n')" "0|yes"

echo "== tackroom's bootstrap names are not taken from the caller"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
conf 'scope.a.store=command' 'scope.a.ref=echo "${TK_BOOTSTRAP-gone} ${TK_SESSION_DIR-gone}"'
run TK_BOOTSTRAP=theirs TK_SESSION_DIR=theirs -- get a
check "the ref sees neither" "$rc|$(same "$T/out" $'gone gone\n')" "0|yes"
conf 'scope.a.store=command' 'scope.a.ref=echo v' 'scope.a.env=A'
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run TK_BOOTSTRAP=theirs TK_SESSION_DIR=theirs -- run a -- sh -c 'echo "${TK_BOOTSTRAP-gone} ${TK_SESSION_DIR-gone}"'
check "nor does run's command" "$rc|$(same "$T/out" $'gone gone\n')" "0|yes"
exit $fail
