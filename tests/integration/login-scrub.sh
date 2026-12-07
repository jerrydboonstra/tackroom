#!/usr/bin/env bash
# A token reaches only the store program that uses it: not a command store's ref, not another store's program, not
# `run`'s command. Fake op and pass-cli note the token variables each call got; fake values. Usage: tests/integration/login-scrub.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; CONF=$H/.config/tackroom/config; SEEN=$T/seen
mkdir -p "$H/.config/tackroom" "$T/stub"

# note <who>: one line, `<who>:` and the token variables it has, names and values
cat > "$T/stub/note" <<'NOTE'
#!/bin/sh
echo "$1:$(env | grep -E '^(TOK|OP_SERVICE_ACCOUNT_TOKEN|PROTON_PASS_PERSONAL_ACCESS_TOKEN|TK_PROTON_TOKEN|TK_BOOTSTRAP)=' | LC_ALL=C sort | tr '\n' ' ')" >> "$SEEN"
NOTE
cat > "$T/stub/op" <<'FAKE'
#!/bin/sh
note op
echo the-op-value
FAKE
cat > "$T/stub/pass-cli" <<'FAKE'
#!/bin/sh
note "pass-cli-$1"
case $1 in
  login) : > "$PROTON_PASS_SESSION_DIR/session" ;;
  info) [ -e "$PROTON_PASS_SESSION_DIR/session" ] ;;
  logout) rm -f "$PROTON_PASS_SESSION_DIR/session" ;;
  item) echo the-pass-value ;;
esac
FAKE
chmod 755 "$T/stub/note" "$T/stub/op" "$T/stub/pass-cli"

conf() { rm -rf "$SEEN" "$T/state"; printf '%s\n' "$@" > "$CONF"; chmod 600 "$CONF"; }
# scope <name> <store> [login-env]: a command store's ref notes what it got; the others have a ref of their kind
scope() {
  local ref="note ref; echo the-ref-value"
  [ "$2" != onepassword ] || ref=op://vault/item/field
  [ "$2" != proton-pass ] || ref=pass://share/item/field
  printf 'scope.%s.store=%s\nscope.%s.ref=%s\nscope.%s.env=VALUE_%s\n' "$1" "$2" "$1" "$ref" "$1" "$1"
  [ -z "${3-}" ] || printf 'scope.%s.login-env=%s\n' "$1" "$3"
}
# run <variable=value>... -- <tackroom arguments>...: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
run() {
  local vars=()
  while [ "$1" != -- ]; do vars+=("$1"); shift; done
  shift
  env -i PATH="$T/stub:$PATH" HOME="$H" XDG_STATE_HOME="$T/state" SEEN="$SEEN" ${vars[@]+"${vars[@]}"} "${TR[@]}" "$@" > "$T/out" 2> "$T/err"; rc=$?
}
# saw <who>: the token variables each call of <who> got, one line a call
saw() { sed -n "s/^$1://p" "$SEEN" 2>/dev/null; }
# calls <who>: how often <who> ran, so a check that it saw nothing is not passed by its never running
calls() { grep -c "^$1:" "$SEEN" 2>/dev/null; }

echo "== a login variable reaches no command store's ref and not run's command"
for store in onepassword proton-pass; do
  conf "$(scope a command)" "$(scope b "$store" TOK)"
  run TOK=tok-1 -- run a,b -- note cmd
  check "$store after a command store: both ran" "$rc|$(saw ref | wc -l | tr -d ' ')" "0|1"
  check "$store: the earlier ref does not see the variable" "$(saw ref)" ""
  check "$store: the command sees no login variable" "$(saw cmd)" ""
done
check "pass-cli's login got the token as its own variable, and no other call did" \
  "$(saw pass-cli-login)|$(saw pass-cli-info)$(saw pass-cli-item)" "PROTON_PASS_PERSONAL_ACCESS_TOKEN=tok-1 |"
conf "$(scope a command)" "$(scope b onepassword TOK)"
run TOK=tok-1 -- run a,b -- true
check "op got it as its own variable alone" "$rc|$(saw op)" "0|OP_SERVICE_ACCOUNT_TOKEN=tok-1 "
conf "$(scope b onepassword TOK)" "$(scope c onepassword)"
run TOK=tok-1 -- run b,c -- true
check "an op call without a login-env does not see another's variable" "$rc|$(calls op)|$(saw op)" "0|2|OP_SERVICE_ACCOUNT_TOKEN=tok-1 "
# a is on a replacement store, so status runs its ref before it comes to b
conf "store.proton-pass.deprecated=command" "$(scope a command)" "$(scope b onepassword TOK)"
run TOK=tok-1 -- status
check "status: a moved scope's ref does not see a later scope's variable" "$rc|$(calls ref)|$(saw ref)" "0|1|"
conf "$(scope a command)" "$(scope b onepassword)"
run TACKROOM_B_LOGIN_ENV=TOK TOK=tok-1 -- run a,b -- true
check "a login-env the environment names: the same" "$rc|$(saw ref)|$(saw op)" "0||OP_SERVICE_ACCOUNT_TOKEN=tok-1 "

echo "== a scope you did not ask for"
conf "$(scope a command)" "$(scope b proton-pass TOK)"
run TOK=tok-1 -- get a
check "get: the ref does not see another scope's login variable" "$rc|$(calls ref)|$(saw ref)" "0|1|"
rm -f "$SEEN"
run TOK=tok-1 -- run a -- note cmd
check "run: nor do the ref and the command" "$rc|$(calls ref)$(calls cmd)|$(saw ref)$(saw cmd)" "0|11|"
conf "$(scope a command)" "$(scope b proton-pass)"
run TACKROOM_B_LOGIN_ENV=TOK TOK=tok-1 -- run a -- note cmd
check "a login-env the environment names for it: the same" "$rc|$(calls ref)$(calls cmd)|$(saw ref)$(saw cmd)" "0|11|"
conf "$(scope a command)"
run TACKROOM_B_STORE=proton-pass TACKROOM_B_LOGIN_ENV=TOK TOK=tok-1 -- run a -- note cmd
check "a scope only the environment sets up: the same" "$rc|$(calls ref)$(calls cmd)|$(saw ref)$(saw cmd)" "0|11|"
run TACKROOM_B_LOGIN_ENV=TOK TOK=tok-1 -- run a -- note cmd
check "a login-env the environment names for a scope with no store: the same" "$rc|$(saw ref | tail -1)$(saw cmd | tail -1)" "0|"
for name in OP_SERVICE_ACCOUNT_TOKEN PROTON_PASS_PERSONAL_ACCESS_TOKEN; do
  conf "$(scope a command)" "$(scope b onepassword "$name")"
  run "$name=tok-1" -- run a -- note cmd
  check "$name named by another scope: run's command does not get it back" "$rc|$(calls cmd)|$(saw cmd)" "0|1|"
done
conf "$(scope a command)" "$(scope b proton-pass VALUE_a)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run VALUE_a=tok-1 -- run a -- sh -c 'echo "$VALUE_a" > "$SEEN.value"'
check "one that is also an asked scope's env holds that scope's value" "$rc|$(cat "$SEEN.value")" "0|the-ref-value"

echo "== the store tokens a caller set"
conf "$(scope c command)" "$(scope a onepassword)"
run OP_SERVICE_ACCOUNT_TOKEN=own-op PROTON_PASS_PERSONAL_ACCESS_TOKEN=own-pp -- run c,a -- true
check "no ref gets either" "$rc|$(calls ref)|$(saw ref)" "0|1|"
check "op gets its own, unchanged, and not pass-cli's" "$(saw op)" "OP_SERVICE_ACCOUNT_TOKEN=own-op "
conf "$(scope c command)"
run OP_SERVICE_ACCOUNT_TOKEN=own-op PROTON_PASS_PERSONAL_ACCESS_TOKEN=own-pp -- run c -- note cmd
check "run's command keeps both when no scope used those stores" "$rc|$(saw cmd)" "0|OP_SERVICE_ACCOUNT_TOKEN=own-op PROTON_PASS_PERSONAL_ACCESS_TOKEN=own-pp "
conf "$(scope b proton-pass TOK)"
run TOK=tok-1 OP_SERVICE_ACCOUNT_TOKEN=own-op -- get b
check "pass-cli never gets op's" "$rc|$(saw pass-cli-item)$(saw pass-cli-info)|$(saw pass-cli-login)" "0||PROTON_PASS_PERSONAL_ACCESS_TOKEN=tok-1 "

echo "== tackroom's own token names, set by the caller"
conf "$(scope c command)" "$(scope b proton-pass TOK)"
run TOK=tok-1 TK_PROTON_TOKEN=callers TK_BOOTSTRAP=callers -- run c,b -- note cmd
check "no ref, no command and no call but the login sees them" \
  "$rc|$(calls ref)$(calls cmd)$(calls pass-cli-item)|$(saw ref)$(saw cmd)$(saw pass-cli-item)$(saw pass-cli-info)" "0|111|"

echo "== a login-file's token never enters the environment"
printf 'file-token' > "$T/token"; chmod 600 "$T/token"
conf "$(scope c command)" "$(scope b onepassword)" "scope.b.login-file=$T/token"
run -- run c,b -- note cmd
check "op gets it, and neither the ref nor the command does" "$rc|$(calls ref)$(calls cmd)|$(saw ref)$(saw cmd)|$(saw op)" "0|11||OP_SERVICE_ACCOUNT_TOKEN=file-token "

echo "== as before"
conf "$(scope b proton-pass TOK)" "$(scope a onepassword TOK)"
run TOK=tok-1 -- run b,a -- true
check "a onepassword scope after a session store used the same variable: the error shape" \
  "$rc|$(cat "$T/err")" "1|tackroom: store onepassword scope a: no login token"

exit $fail
