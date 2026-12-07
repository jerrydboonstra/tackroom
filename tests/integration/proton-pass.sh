#!/usr/bin/env bash
# Tests for the proton-pass store, with a fake `pass-cli` first on PATH that keeps its session in
# PROTON_PASS_SESSION_DIR, counts logins, logs what it sees of the environment and writes the token and other text to
# stderr. No real Proton Pass is asked. The last part holds a sample of a real pass-cli's help (tests/samples/, from
# pass-cli 2.6.0, captured in an empty home) to what the adapter relies on: after a pass-cli update, capture the same files
# into a folder and run with TACKROOM_PROTON_SAMPLES=<folder>. Usage: tests/integration/proton-pass.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; STATE=$T/state; CONF=$H/.config/tackroom/config; CALLS=$T/calls
mkdir -p "$H/.config/tackroom" "$T/bin"
cat > "$T/bin/pass-cli" <<'FAKE'
#!/usr/bin/env bash
verb=$1; [ "$1" != item ] || verb="$1 $2"
token=${PROTON_PASS_PERSONAL_ACCESS_TOKEN-unset} dir=${PROTON_PASS_SESSION_DIR-unset}
echo "$verb|token=$token|TOK=${TOK-unset}|keys=${PROTON_PASS_KEY_PROVIDER-unset}|log=${PASS_LOG_LEVEL-unset}|dir=$dir|args=$*" >> "$CALLS"
echo "pass-noise $token for $*" >&2
echo "$verb|${PROTON_PASS_AGENT_REASON-unset}" >> "$CALLS.reasons"
# as pass-cli 2.6.0 with an agent token: no reason, no call but login
if [ -n "${FAKE_AGENT_TOKEN-}" ] && [ "$verb" != login ] && [ -z "${PROTON_PASS_AGENT_REASON-}" ]; then exit 1; fi
case $verb in
  login) [ -z "${FAKE_LOGIN_FAILS-}" ] && [ "$token" != unset ] || exit 1; echo pass-login-noise; : > "$dir/session" ;;
  info) echo pass-info-noise; [ -e "$dir/session" ] ;;
  logout) rm -f "$dir/session" ;;
  'item view')
    [ -e "$dir/session" ] || exit 1
    if [ -n "${FAKE_READ_FAILS_ONCE-}" ] && [ ! -e "$FAKE_READ_FAILS_ONCE" ]; then : > "$FAKE_READ_FAILS_ONCE"; exit 1; fi
    if [ -n "${FAKE_READ_ENDS_SESSION-}" ] && [ ! -e "$FAKE_READ_ENDS_SESSION" ]; then : > "$FAKE_READ_ENDS_SESSION"; rm -f "$dir/session"; exit 1; fi
    printf '%b' "${FAKE_VALUE-the-secret\n}"; exit "${FAKE_READ_RC:-0}" ;;
  *) exit 64 ;;
esac
FAKE
chmod +x "$T/bin/pass-cli"

conf() { rm -rf "$STATE" "$CALLS" "$CALLS.reasons"; printf '%s\n' "$@" > "$CONF"; chmod 600 "$CONF"; }
# scope <name> [login-env] [ref]: a proton-pass scope whose env is VALUE_<name>
scope() {
  printf 'scope.%s.store=proton-pass\nscope.%s.ref=%s\nscope.%s.env=VALUE_%s\n' "$1" "$1" "${3-pass://share/item/$1}" "$1" "$1"
  [ -z "${2-TOK}" ] || printf 'scope.%s.login-env=%s\n' "$1" "${2-TOK}"
}
# run <variable=value>... -- <tackroom arguments>...: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
run() {
  local vars=()
  while [ "$1" != -- ]; do vars+=("$1"); shift; done
  shift
  : > "$CALLS"; : > "$CALLS.reasons"
  (cd "$T" && env -i PATH="$T/bin:$PATH" HOME="$H" XDG_STATE_HOME="$STATE" CALLS="$CALLS" TOK=fake-token ${vars[@]+"${vars[@]}"} "${TR[@]}" "$@") > "$T/out" 2> "$T/err"; rc=$?
}
same() { printf '%s' "$2" | cmp -s - "$1" && echo yes || echo "no: $(cat "$1")"; }
count() { grep -c "^$1|" "$CALLS"; }
line() { echo "tackroom: store proton-pass scope a: $1"; }
leaks() { grep -c -E 'fake-token|the-secret|pass-noise|pass-login-noise|pass-info-noise' "$@" | awk -F: '{n+=$NF} END {print n}'; }

echo "== get"
conf "$(scope a)"; run -- get a
check "the value and nothing else" "$rc|$(same "$T/out" $'the-secret\n')|$(same "$T/err" "")" "0|yes|yes"
check "one login, then the one reference" "$(count login)|$(grep '^item view|' "$CALLS" | grep -c 'args=item view -- pass://share/item/a$')" "1|1"
check "the token reaches only the login call, in pass-cli's variable" \
  "$(grep -c '^login|token=fake-token|' "$CALLS")|$(grep -v '^login|' "$CALLS" | grep -c fake-token)" "1|0"
check "no call sees the login variable" "$(grep -v -c '|TOK=unset|' "$CALLS")" 0
check "every call: tackroom's session folder, keys in it, logging off" \
  "$(grep -v -c "|keys=fs|log=off|dir=$STATE/tackroom/sessions/proton-pass.TOK|" "$CALLS")" 0
run -- get a
check "a second get keeps the session" "$rc|$(count login)|$(count info)" "0|0|1"
conf "$(scope a)"; run PROTON_PASS_PERSONAL_ACCESS_TOKEN=callers-token -- get a
check "a caller's own pass-cli token reaches no call" "$rc|$(grep -c callers-token "$CALLS")" "0|0"

echo "== run"
conf "$(scope a)" "$(scope b)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run -- run a,b -- sh -c 'echo "${TOK-gone} ${PROTON_PASS_PERSONAL_ACCESS_TOKEN-gone}"; [ "$VALUE_a$VALUE_b" = the-secretthe-secret ] && echo both'
check "two scopes: one login" "$rc|$(count login)|$(count 'item view')" "0|1|2"
check "the command has neither token variable" "$(same "$T/out" $'gone gone\nboth\n')" yes
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run PROTON_PASS_PERSONAL_ACCESS_TOKEN=callers-token -- run a -- sh -c 'echo "${PROTON_PASS_PERSONAL_ACCESS_TOKEN-gone}"'
check "nor one the caller exported" "$rc|$(same "$T/out" $'gone\n')" "0|yes"

echo "== no login token"
conf "$(scope a '')"; run -- get a
check "no login-env" "$rc|$(same "$T/err" "$(line 'no login token')"$'\n')|$(wc -l < "$CALLS" | tr -d ' ')" "1|yes|0"
conf "$(scope a)"; run TOK= -- get a
check "an empty variable" "$rc|$(same "$T/err" "$(line 'no login token')"$'\n')|$(wc -l < "$CALLS" | tr -d ' ')" "1|yes|0"

echo "== the reference"
for ref in --help -x 'op://v/i/f' 'pass://' 'pass://share' 'pass://share/item' 'pass://share/item/' 'pass://share/item/f/more' 'pass://share/item/f/' 'pass://share//f'; do
  conf "$(scope a TOK "$ref")"; run -- get a
  check "$ref: refused, pass-cli never run" "$rc|$(same "$T/err" "$(line 'not a pass:// reference')"$'\n')|$(wc -l < "$CALLS" | tr -d ' ')" "1|yes|0"
done

echo "== failures"
for case_ in 'FAKE_READ_RC=1' 'FAKE_VALUE=' 'FAKE_VALUE=  \n\t\n'; do
  conf "$(scope a)"; run "$case_" -- get a
  check "$case_: the error shape" "$rc|$(wc -l < "$T/err" | tr -d ' ')|$(grep -c '^tackroom: store proton-pass scope a: ' "$T/err")|$(same "$T/out" "")" "1|1|1|yes"
  check "$case_: nothing of pass-cli's or the token's" "$(leaks "$T/out" "$T/err")" 0
done
conf "$(scope a)"; run FAKE_LOGIN_FAILS=1 -- get a
check "a login that fails: the error shape, one logout between two tries" \
  "$rc|$(same "$T/err" "$(line 'login failed')"$'\n')|$(count login)|$(count logout)|$(grep -c -- 'args=logout --force$' "$CALLS")" "1|yes|2|1|1"
sess=$STATE/tackroom/sessions
# stamp_state: the kept session's stamp and whether its folder still holds a session, to see that a read left them alone
stamp_state() { echo "$(cat "$sess/proton-pass.TOK.stamp" 2>/dev/null || echo none)/$([ -e "$sess/proton-pass.TOK/session" ] && echo session || echo none)"; }
conf "$(scope a)"; run -- get a; before=$(stamp_state); run FAKE_READ_FAILS_ONCE="$T/once" -- get a
check "a read that fails once, on a session that works: the value, two reads, no login" \
  "$rc|$(count login)|$(count logout)|$(count 'item view')|$(same "$T/out" $'the-secret\n')|$([ "$(stamp_state)" = "$before" ] && echo kept || echo changed)" "0|0|0|2|yes|kept"
conf "$(scope a)"; run -- get a; before=$(stamp_state); run FAKE_READ_RC=1 -- get a
check "a read that keeps failing, on a session that works: two reads, no login, the same stamp and session" \
  "$rc|$(count login)|$(count logout)|$(count 'item view')|$(same "$T/err" "$(line 'the read failed')"$'\n')|$([ "$(stamp_state)" = "$before" ] && echo kept || echo changed)" "1|0|0|2|yes|kept"
conf "$(scope a)"; run -- get a; run FAKE_READ_ENDS_SESSION="$T/ends" -- get a
check "the session ends between the check and the read: one login, then the value" "$rc|$(count login)|$(count 'item view')|$(same "$T/out" $'the-secret\n')" "0|1|2|yes"

echo "== agent reason"
# other_reasons <reason>: how many calls of the last run saw some other reason
other_reasons() { grep -v -c "|$1\$" "$CALLS.reasons"; }
verbs() { cut -d'|' -f1 "$CALLS.reasons" | sort -u | tr '\n' ,; }
conf "$(scope a)"; run FAKE_AGENT_TOKEN=1 -- get a
check "an agent token: the value, exit 0" "$rc|$(same "$T/out" $'the-secret\n')|$(same "$T/err" "")" "0|yes|yes"
check "unset: every call sees the scope's reason" "$(other_reasons 'tackroom: scope a')|$(verbs)" "0|item view,login,"
run FAKE_AGENT_TOKEN=1 -- get a
check "a kept session: info and the read see it" "$rc|$(other_reasons 'tackroom: scope a')|$(verbs)" "0|0|info,item view,"
conf "$(scope a)"; run FAKE_LOGIN_FAILS=1 -- get a
check "login and logout see it" "$(other_reasons 'tackroom: scope a')|$(verbs)" "0|login,logout,"
conf "$(scope a)"; run FAKE_AGENT_TOKEN=1 PROTON_PASS_AGENT_REASON= -- get a
check "empty: the scope's reason" "$rc|$(other_reasons 'tackroom: scope a')" "0|0"
conf "$(scope a)"; run FAKE_AGENT_TOKEN=1 PROTON_PASS_AGENT_REASON=x -- get a
check "the caller's own reason, on every call" "$rc|$(other_reasons x)|$(verbs)" "0|0|item view,login,"
conf "$(scope a)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run TK_PROTON_REASON=callers -- run a -- sh -c 'echo "${TK_PROTON_REASON-gone} ${PROTON_PASS_AGENT_REASON-gone}"'
check "the scope's reason does not reach the command, and a caller's variable of that name is as it was" "$rc|$(same "$T/out" $'callers gone\n')" "0|yes"
conf "$(scope a)" "$(scope b)"; run FAKE_AGENT_TOKEN=1 -- run a,b -- true
check "two scopes: each read names its own" "$rc|$(grep '^item view|' "$CALLS.reasons" | tr '\n' ' ')" "0|item view|tackroom: scope a item view|tackroom: scope b "

conf "$(scope a PROTON_PASS_AGENT_REASON)"; run PROTON_PASS_AGENT_REASON=fake-token -- get a
check "the token's variable may not be the reason's: pass-cli never run" \
  "$rc|$(same "$T/err" "$(line 'bad login-env')"$'\n')|$(wc -l < "$CALLS" | tr -d ' ')" "1|yes|0"

echo "== status reads a moved scope through the same path"
conf "store.command.deprecated=proton-pass" "$(scope a)"; run -- status
check "moved-ok" "$rc|$(same "$T/out" $'a proton-pass moved-ok\n')|$(leaks "$T/out" "$T/err")" "0|yes|0"

echo "== pass-cli's command line, as the adapter relies on it"
S=${TACKROOM_PROTON_SAMPLES:-$root/tests/samples}
has() { check "$1: $3" "$(grep -c -F -e "$3" "$S/$2" 2>/dev/null)" 1; }
has login proton-pass-login-help.txt 'Usage: pass-cli login [OPTIONS]'
has login proton-pass-login-help.txt '--pat <PAT>'
has info proton-pass-info-help.txt 'Usage: pass-cli info [OPTIONS]'
has logout proton-pass-logout-help.txt 'Usage: pass-cli logout [OPTIONS]'
has logout proton-pass-logout-help.txt '--force'
has read proton-pass-item-view-help.txt 'Usage: pass-cli item view [OPTIONS] [URI]'
has read proton-pass-item-view-help.txt 'pass://SHARE_ID/ITEM_ID[/FIELD]'
exit $fail
