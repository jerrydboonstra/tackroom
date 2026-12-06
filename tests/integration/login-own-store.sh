#!/usr/bin/env bash
# A login variable reaches only the store program of its own scope: never one of tackroom's own variables sent as a
# token, never another scope's login variable as op's token or pass-cli's agent reason, never a caller's tk_ names, and
# never through a login-env that is not a name. Fake op and pass-cli note what each call got; fake values.
# Usage: tests/integration/login-own-store.sh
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

# each fake notes one line a call: who, the token it got, pass-cli's agent reason, and every tk_ or TK_ name it has
cat > "$T/stub/note" <<'NOTE'
#!/bin/sh
echo "$1|tok=${2-}|reason=${PROTON_PASS_AGENT_REASON-unset}|tk=$(env | sed -n 's/^\([tT][kK]_[A-Za-z0-9_]*\)=.*/\1/p' | LC_ALL=C sort | tr '\n' ' ')" >> "$SEEN"
NOTE
cat > "$T/stub/op" <<'FAKE'
#!/bin/sh
note op "${OP_SERVICE_ACCOUNT_TOKEN-unset}"
echo the-op-value
FAKE
cat > "$T/stub/pass-cli" <<'FAKE'
#!/bin/sh
note "pass-cli-$1" "${PROTON_PASS_PERSONAL_ACCESS_TOKEN-unset}"
case $1 in
  login) : > "$PROTON_PASS_SESSION_DIR/session" ;;
  info) [ -e "$PROTON_PASS_SESSION_DIR/session" ] ;;
  logout) rm -f "$PROTON_PASS_SESSION_DIR/session" ;;
  item) echo the-pass-value ;;
esac
FAKE
chmod 755 "$T/stub/note" "$T/stub/op" "$T/stub/pass-cli"

conf() { rm -rf "$SEEN" "$T/state"; printf '%s\n' "$@" > "$CONF"; chmod 600 "$CONF"; }
# scope <name> <store> [login-env]: a command store's ref prints a planted secret
scope() {
  local ref="echo SECRETAAA"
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
# saw <who> <field>: that field of each call of <who>, one line a call
saw() { grep "^$1|" "$SEEN" 2>/dev/null | tr '|' '\n' | sed -n "s/^$2=//p"; }
# calls <who>: how often <who> ran
calls() { local n; n=$(grep -c "^$1|" "$SEEN" 2>/dev/null); echo "${n:-0}"; } # 0 too when nothing ran at all
# planted: whether a planted secret shows anywhere a fake or tackroom wrote
planted() { cat "$SEEN" "$T/out" "$T/err" 2>/dev/null | grep -c -E 'SECRETAAA|planted' ; }
err() { cat "$T/err"; }

echo "== a login-env naming one of tackroom's own variables is no token (secrets-login-env-value-cross-store, trust-proton-login-env-internal-value)"
conf "$(scope a command)" "$(scope b proton-pass value)"
run -- run a,b -- true
check "run a,b: the earlier scope's value is not sent as b's token" "$rc|$(calls pass-cli-login)|$(planted)" "1|0|0"
check "run a,b: b's error is no login token" "$(err)" "tackroom: store proton-pass scope b: no login token"
check "no session folder named after the variable" "$(find "$T/state" -name '*.value*' 2>/dev/null | wc -l | tr -d ' ')" 0
conf "$(scope a command)" "$(scope b proton-pass)"
run TACKROOM_B_LOGIN_ENV=value -- run a,b -- true
check "the same, named in the environment" "$rc|$(calls pass-cli-login)|$(planted)" "1|0|0"
for own in ref lib config store lower digits; do
  conf "$(scope b proton-pass "$own")"
  run -- get b
  check "get, login-env=$own: no login token, pass-cli not asked to log in" "$rc|$(calls pass-cli-login)|$(err)" "1|0|tackroom: store proton-pass scope b: no login token"
done
# a caller who exports the name too: it is tackroom's own value (never the caller's), and no token either
for own in lower upper digits; do
  conf "$(scope b proton-pass "$own")"
  run "$own=SECRETAAA" -- get b
  check "get, login-env=$own exported by the caller: no login token, pass-cli not asked to log in" "$rc|$(calls pass-cli-login)|$(planted)|$(err)" "1|0|0|tackroom: store proton-pass scope b: no login token"
done
conf "$(scope b proton-pass PPTOK)"
run PPTOK=pptok-1 -- get b
check "control: a variable from the environment still logs in" "$rc|$(saw pass-cli-login tok)" "0|pptok-1"

echo "== another scope's login variable is never pass-cli's agent reason (secrets-agent-reason-carries-other-login-token)"
conf "$(scope o onepassword PROTON_PASS_AGENT_REASON)" "$(scope p proton-pass PPTOK)"
run PROTON_PASS_AGENT_REASON=OPSVCTOKEN_planted PPTOK=pptok-1 -- get p
check "get p: every pass-cli call has the default reason" "$rc|$(saw pass-cli-login reason)|$(saw pass-cli-item reason)|$(planted)" "0|tackroom: scope p|tackroom: scope p|0"
conf "$(scope o onepassword PROTON_PASS_AGENT_REASON)" "$(scope p proton-pass PPTOK)"
run PROTON_PASS_AGENT_REASON=OPSVCTOKEN_planted PPTOK=pptok-1 -- run o,p -- true
check "run o,p: op gets it as its token, pass-cli never as its reason" "$rc|$(saw op tok)|$(saw pass-cli-item reason)" "0|OPSVCTOKEN_planted|tackroom: scope p"
conf "$(scope p proton-pass PPTOK)"
run PROTON_PASS_AGENT_REASON=my-reason PPTOK=pptok-1 -- get p
check "control: no scope names it, so your own reason passes" "$rc|$(saw pass-cli-item reason)" "0|my-reason"

echo "== another scope's login variable is never op's token (secrets-proton-login-var-to-op)"
conf "$(scope o onepassword)" "$(scope p proton-pass OP_SERVICE_ACCOUNT_TOKEN)"
run OP_SERVICE_ACCOUNT_TOKEN=pst_planted -- get o
check "get o: op is not given p's token" "$rc|$(saw op tok)|$(planted)" "0|unset|0"
conf "$(scope o onepassword)"
run OP_SERVICE_ACCOUNT_TOKEN=svc-1 -- get o
check "control: no scope names it, so op gets your own unchanged" "$rc|$(saw op tok)" "0|svc-1"

echo "== a login-env that is not a name stops every command before any store (secrets-invalid-login-env-not-held)"
conf "$(scope a command)" "$(scope p proton-pass)"
printf 'scope.p.login-env=PPTOK\r\n' >> "$CONF" # a config saved with CRLF
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run PPTOK=pptok_planted -- run a -- sh -c 'echo "got=${PPTOK-gone}"'
check "run a: CRLF on another scope's login-env: the error shape, the command not started" "$rc|$(cat "$T/out")|$(planted)" "1||0"
check "run a: the error names the scope" "$(err)" "tackroom: store - scope p: bad login-env"
run PPTOK=pptok_planted -- get a
check "get a: the same, the ref not run" "$rc|$(cat "$T/out")|$(err)" "1||tackroom: store - scope p: bad login-env"
conf "$(scope a command)"
run "TACKROOM_ZED_LOGIN_ENV=PPTOK"$'\r' PPTOK=pptok_planted -- get a
check "a bad one from the environment: the same" "$rc|$(cat "$T/out")|$(err)" "1||tackroom: store - scope zed: bad login-env"

echo "== a caller's tk_ names reach no store (secrets-exported-local-names-reach-store)"
conf "$(scope p proton-pass PPTOK)"
run tk_s_hash=x tk_s_env=y tk_s_source=z tk_token=t tk_source=s PPTOK=pptok-1 -- get p
check "get p: no pass-cli call has a tk_ name" "$rc|$(saw pass-cli-login tk)|$(saw pass-cli-item tk)" "0||"
conf "$(scope o onepassword OTOK)"
run tk_token=x tk_held=y OTOK=svc-1 -- get o
check "get o: op has none either" "$rc|$(saw op tk)" "0|"
conf "$(scope a command)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run tk_x=caller -- run a -- sh -c 'echo "${tk_x-gone}"'
check "nor run's command" "$rc|$(cat "$T/out")" "0|gone"

echo "== a login-file that is not an absolute path is not echoed (secrets-login-file-error-echoes-token)"
conf "$(scope p proton-pass)"
run TACKROOM_P_LOGIN_FILE='pst_planted0123456789::abcdefSECRET' -- get p
check "get p: the error shape, no part of the value" "$rc|$(err)" "1|tackroom: store proton-pass scope p: login-file is not an absolute path"
printf 'pptok-file\n' > "$T/token"; chmod 600 "$T/token"
run TACKROOM_P_LOGIN_FILE="$T/token" -- get p
check "control: an absolute login-file still logs in" "$rc|$(saw pass-cli-login tok)" "0|pptok-file"

echo "== run's command gets no store token variable a scope names as its login-env (g050)"
# each scope that names the token is not asked, so nothing takes the token, and run.sh's unset loop alone keeps it out
conf "$(scope a command)" "$(scope o onepassword PROTON_PASS_PERSONAL_ACCESS_TOKEN)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run PROTON_PASS_PERSONAL_ACCESS_TOKEN=SEKRIT_planted -- run a -- sh -c 'echo "${PROTON_PASS_PERSONAL_ACCESS_TOKEN-gone}"'
check "a onepassword scope, not asked, names PROTON_PASS_PERSONAL_ACCESS_TOKEN: run a's command does not get it" "$rc|$(cat "$T/out")" "0|gone"
conf "$(scope a command)" "$(scope p proton-pass OP_SERVICE_ACCOUNT_TOKEN)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run OP_SERVICE_ACCOUNT_TOKEN=SEKRIT_planted -- run a -- sh -c 'echo "${OP_SERVICE_ACCOUNT_TOKEN-gone}"'
check "a proton-pass scope, not asked, names OP_SERVICE_ACCOUNT_TOKEN: run a's command does not get it" "$rc|$(cat "$T/out")" "0|gone"

echo "== a scope whose login-env names a TACKROOM_ setting hides nothing (Codex's review)"
conf "$(scope a command)" "$(scope o onepassword TACKROOM_P_LOGIN_ENV)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run TACKROOM_P_LOGIN_ENV=PPTOK PPTOK=pptok_planted -- run a -- sh -c 'echo "got=${PPTOK-gone}"'
check "the override's variable never reaches run's command" "$(planted)" 0
check "the error shape names the scope" "$rc|$(err)" "1|tackroom: store - scope o: bad login-env"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run "TACKROOM_P_LOGIN_ENV=PPTOK"$'\r' PPTOK=pptok_planted -- run a -- sh -c 'echo "got=${PPTOK-gone}"'
check "and with a CR in the override: refused, nothing leaks" "$rc|$(cat "$T/out")|$(planted)" "1||0"
exit $fail
