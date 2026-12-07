#!/usr/bin/env bash
# Tests for lib/tackroom/session.sh, the store session kept on disk for a store that logs in: one login for callers at
# once, when it logs in again, a failed login, what the store's calls are handed, the path checks and the lock. The store
# is fake functions in this file's caller script; no store is known to tackroom for it. Usage: tests/integration/session.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d)
trap 'while read -r p; do kill "$p" 2>/dev/null; done < <(cat "$T/kill" "$T/kill.slow" 2>/dev/null); rm -rf "$T"' EXIT
: > "$T/kill"
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; STATE=$T/state; CALLS=$T/calls
BASE=$STATE/tackroom; SESS=$BASE/sessions; DIR=$SESS/fake.TOK; LOCK=$DIR.lock; STAMP=$DIR.stamp
mkdir -p "$T/stub" "$T/bare"
printf '#!/bin/sh\necho 54321\n' > "$T/stub/id"; chmod 755 "$T/stub/id"

# what a caller of tk_session looks like: tackroom's die, letters and held names, a fake store's functions, then one call
cat > "$T/caller.sh" <<'EOF'
set -u
die() { echo "tackroom: store $1 scope $2: $3" >&2; exit 1; }
lower=abcdefghijklmnopqrstuvwxyz upper=ABCDEFGHIJKLMNOPQRSTUVWXYZ digits=0123456789
# note <call>: the call, whether the token variable is in a child's environment, and whether fd 5 is open
note() {
  local seen=clean open=closed
  [ -z "$(env | grep '^TOK=')" ] || seen=token-in-env
  if (: >&5) 2>/dev/null || (: >&8) 2>/dev/null; then open=fd-open; fi
  echo "$1 $seen $open" >> "$CALLS"
}
fake_alive() { note alive; echo "store-said $TOK_SEEN"; echo "store-said $TOK_SEEN" >&2; [ -e "$TK_SESSION_DIR/ok" ]; }
fake_login() {
  note login
  echo "store-said $TK_BOOTSTRAP"; echo "store-said $TK_BOOTSTRAP" >&2
  [ -z "$(env | grep '^TK_BOOTSTRAP=\|^TK_SESSION_DIR=')" ] || echo exported >> "$CALLS"
  if [ -n "${CHILD-}" ]; then
    sleep 60 >/dev/null 2>&1 & echo $! >> "$KILL"
    ( sleep 60; : ) >/dev/null 2>&1 & echo $! >> "$KILL"
  fi
  [ -z "${DIE_LOGIN-}" ] || die fake a "store-said $TK_BOOTSTRAP"
  if [ -n "${SLOW-}" ]; then sleep "$SLOW" & echo $! >> "$KILL.slow"; wait $!; fi
  [ -z "${FAIL_LOGIN-}" ] || return 1
  : > "$TK_SESSION_DIR/ok"
}
[ -n "${NO_LOGOUT-}" ] || fake_logout() { note logout; echo "store-said logout"; }
TOK_SEEN=fake-token
tk_held=${HELD-' TOK '} # as bin/tackroom's hold leaves it: TOK came from the environment
. "$ROOT/lib/tackroom/session.sh" || exit 9  # bash-only: sources the bash build's session code
exec 5> /dev/null # the caller's own fd 5, which the session must leave open for the caller
for ((n = 0; n < ${TIMES:-1}; n++)); do tk_session fake a env:TOK "${LIFE-7200}"; done
echo "dir=$TK_SESSION_DIR"
echo "bootstrap=${TK_BOOTSTRAP-unset}"
(: >&5) 2>/dev/null && echo fd5=open || echo fd5=closed
(: >&8) 2>/dev/null && echo fd8=open || echo fd8=closed
echo "token-in-child=$(env | grep -c '^TOK=')"
echo "token-in-shell=${TOK-unset}"
echo "exported=$(env | grep -c '^TK_')"
EOF

fresh() { rm -rf "$H" "$STATE" "$CALLS"; mkdir -p "$H" "$STATE"; : > "$CALLS"; }
# call [VAR=value]...: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
call() {
  env -i PATH="$PATH" HOME="$H" XDG_STATE_HOME="$STATE" TOK=fake-token CALLS="$CALLS" ROOT="$root" KILL="$T/kill" "$@" \
    "$BASH" "$T/caller.sh" > "$T/out" 2> "$T/err"; rc=$?
}
count() { grep -c "^$1 " "$CALLS" 2>/dev/null; }
said() { sed -n "s/^$1=//p" "$T/out"; }
errline() { if [ "$(wc -l < "$T/err" | tr -d ' ')" = 1 ] && grep -q -F "tackroom: store fake scope a: $1" "$T/err"; then echo yes; else echo "no: $(cat "$T/err")"; fi; }
# refused <name> <reason>: the error shape, and no login ran
refused() { check "$1: refused with no login" "$rc|$(errline "$2")|$(count login)" "1|yes|0"; }
# stamped <age in seconds>: rewrite the stamp's time, keeping its hash
stamped() { local at hash; read -r at hash < "$STAMP"; echo "$(($(date +%s) - $1)) $hash" > "$STAMP"; : > "$CALLS"; }

echo "== a first call logs in; the next one keeps the session"
fresh; call
check "exit 0, the session folder" "$rc|$(said dir)" "0|$DIR"
check "one login, nothing printed by the store's calls" "$(count login)|$(grep -c store-said "$T/out" "$T/err" | awk -F: '{n+=$NF} END {print n}')" "1|0"
check "the folders are private" "$(find "$BASE" "$SESS" "$DIR" -prune -perm 700 | wc -l | tr -d ' ')" 3
check "the lock and the stamp are private" "$(find "$LOCK" "$STAMP" -prune -perm 600 | wc -l | tr -d ' ')" 2
check "the stamp holds a time and the token's SHA-256, never the token" "$(grep -c -E '^[0-9]+ [0-9a-f]{64}$' "$STAMP")|$(grep -c fake-token "$STAMP")" "1|0"
: > "$CALLS"; call
check "a second call: alive, no login" "$rc|$(count alive)|$(count login)" "0|1|0"

echo "== what is left when it returns, and what the store's calls see"
fresh; call TIMES=2
check "TK_BOOTSTRAP unset, the caller's fd 5 still open, the lock fd 8 closed" "$(said bootstrap)|$(said fd5)|$(said fd8)" "unset|open|closed"
check "the token variable is in no later child's environment" "$(said token-in-child)" 0
check "the shell still holds it for a later call" "$(said token-in-shell)|$(count alive)|$(count login)" "fake-token|1|1"
check "every store call: no token variable, fds 5 and 8 closed" "$(awk '$2 != "clean" || $3 != "closed"' "$CALLS")" ""
check "nothing of tackroom's is exported" "$(said exported)|$(grep -c exported "$CALLS")" "0|0"
fresh; call TK_BOOTSTRAP=theirs TK_SESSION_DIR=theirs
check "a caller's exported bootstrap names are not passed on" "$rc|$(grep -c exported "$CALLS")|$(said exported)" "0|0|0"
fresh; call SHELLOPTS=allexport
check "a caller's allexport exports nothing of tackroom's" "$rc|$(grep -c exported "$CALLS")" "0|0"
fresh; call SHELLOPTS=xtrace
check "a caller's xtrace does not print the token" "$rc|$(grep -c 'TK_BOOTSTRAP=fake-token' "$T/err")" "0|0"

echo "== two callers at once"
fresh
env -i PATH="$PATH" HOME="$H" XDG_STATE_HOME="$STATE" TOK=fake-token CALLS="$CALLS" ROOT="$root" KILL="$T/kill" SLOW=2 "$BASH" "$T/caller.sh" > "$T/out1" 2> "$T/err1" &
first=$!
env -i PATH="$PATH" HOME="$H" XDG_STATE_HOME="$STATE" TOK=fake-token CALLS="$CALLS" ROOT="$root" KILL="$T/kill" SLOW=2 "$BASH" "$T/caller.sh" > "$T/out2" 2> "$T/err2" &
second=$!
wait "$first"; rc1=$?; wait "$second"; rc2=$?
check "both succeed with one login" "$rc1|$rc2|$(count login)" "0|0|1"
check "both name the same session" "$(grep '^dir=' "$T/out1")|$(grep '^dir=' "$T/out2")" "dir=$DIR|dir=$DIR"

echo "== when it logs in again"
fresh; call; stamped 5900; call
check "younger than lifetime minus margin: no login" "$rc|$(count login)" "0|0"
stamped 6100; before=$(cat "$STAMP"); call
check "older: a login" "$rc|$(count login)" "0|1"
check "and the stamp is rewritten" "$([ "$(cat "$STAMP")" != "$before" ] && echo yes)" yes
: > "$CALLS"; call TOK=other-token
check "another token: a login" "$rc|$(count login)" "0|1"
stamped -100; call TOK=other-token
check "a stamp from the future: a login" "$rc|$(count login)" "0|1"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
echo 'x[$(touch '"$T"'/ran)] y' > "$STAMP"; : > "$CALLS"; call
check "a garbled stamp: a login, nothing in it run" "$rc|$(count login)|$([ -e "$T/ran" ] && echo ran)" "0|1|"
# the right hash, so the time itself is what tk_fresh reads: it must be digits only, and at most 12 of them
fresh; call; read -r at hash < "$STAMP"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
# 11 characters, under the 12-digit cap, so only the digits check stands between it and tk_fresh's arithmetic; run
# from $T, where its relative r would land
printf '%s %s\n' '9+a[$(:>r)]' "$hash" > "$STAMP"; : > "$CALLS"; rm -f "$T/r"; (cd "$T" && call)
check "a stamp time that is not digits, with the right hash: a login, nothing in it run" "$(count login)|$([ -e "$T/r" ] && echo ran)" "1|"
# 2^64 plus ten seconds ago: 20 digits that bash's arithmetic would wrap to a fresh time
fresh; call; read -r at hash < "$STAMP"
printf '1844674407%s %s\n' "$((3709551616 + $(date +%s) - 10))" "$hash" > "$STAMP"; : > "$CALLS"; call
check "a 20-digit stamp time that wraps to ten seconds ago: not fresh, a login" "$rc|$(count login)" "0|1"
rm -f "$DIR/ok"; : > "$CALLS"; call
check "a session the store calls dead: a login" "$rc|$(count alive)|$(count login)" "0|1|1"
fresh; call; : > "$DIR/leftover"; stamped 8000; call
check "the old folder is remade" "$([ -e "$DIR/leftover" ] && echo kept || echo gone)" gone

echo "== the margin"
fresh; call LIFE=600; stamped 490; call LIFE=600
check "lifetime 600, aged 490: kept" "$rc|$(count login)" "0|0"
stamped 505; call LIFE=600
check "aged 505: a login" "$rc|$(count login)" "0|1"
for life in 30 59 x ''; do
  fresh; call "LIFE=$life"; refused "lifetime '$life'" "the store's session lifetime is not at least 60 seconds"
done
fresh; call LIFE=36000; stamped 34700; call LIFE=36000
check "a long lifetime: the margin stops at 1200, so aged 34700 is kept" "$rc|$(count login)" "0|0"
stamped 34900; call LIFE=36000
check "and aged 34900 logs in" "$rc|$(count login)" "0|1"
fresh; before=$(date +%s); call SLOW=3; read -r at hash < "$STAMP"
check "the stamp's time is from before the login, not after it" "$((at - before < 3))" 1
fresh; call LIFE=60
check "lifetime 60 is accepted" "$rc" 0

echo "== a login that fails"
fresh; call FAIL_LOGIN=1
check "the error shape" "$rc|$(errline 'login failed')" "1|yes"
check "tried twice, with one logout between" "$(count login)|$(count logout)" "2|1"
check "neither the token nor the store's output" "$(grep -c -E 'fake-token|store-said' "$T/err" "$T/out" | awk -F: '{n+=$NF} END {print n}')" 0
check "no stamp is left" "$([ -e "$STAMP" ] && echo left || echo none)" none
fresh; call FAIL_LOGIN=1 NO_LOGOUT=1
check "with no logout function: two tries, the error shape" "$rc|$(count login)|$(errline 'login failed')" "1|2|yes"

fresh; call DIE_LOGIN=1
check "a store function that ends with die: a failed call, tackroom's one line, not the store's" \
  "$rc|$(errline 'login failed')|$(count login)|$(grep -c -E 'fake-token|store-said' "$T/err")" "1|yes|2|0"

echo "== no token"
fresh; call TOK=; refused "an empty token variable" "no login token"
check "no store call at all" "$(wc -l < "$CALLS" | tr -d ' ')" 0
fresh; env -i PATH="$PATH" HOME="$H" XDG_STATE_HOME="$STATE" CALLS="$CALLS" ROOT="$root" "$BASH" "$T/caller.sh" > "$T/out" 2> "$T/err"; rc=$?
refused "an unset token variable" "no login token"
sed 's/tk_session fake a env:TOK /tk_session fake a "" /' "$T/caller.sh" > "$T/noenv.sh"
fresh; env -i PATH="$PATH" HOME="$H" XDG_STATE_HOME="$STATE" CALLS="$CALLS" ROOT="$root" "$BASH" "$T/noenv.sh" > "$T/out" 2> "$T/err"; rc=$?
refused "no login-env" "no login token"
fresh; call HELD=' '; refused "a token variable set, but not one hold took from the environment" "no login token"

echo "== where it is kept"
fresh; call XDG_STATE_HOME=relative/state
check "a relative XDG_STATE_HOME is ignored" "$rc|$(said dir)" "0|$H/.local/state/tackroom/sessions/fake.TOK"

echo "== a path that is not private is refused"
for p in "$BASE" "$SESS" "$DIR" "$LOCK" "$STAMP"; do
  name=${p#"$STATE/"}
  for mode in g+r g+w g+x o+r o+w o+x; do
    fresh; call; : > "$CALLS"; rm -f "$DIR/ok"; chmod "$mode" "$p"; call
    refused "$name with $mode" "the session's files are not private"
  done
  # made under umask 077: on macOS a link then has private bits of its own, so only the link check refuses it
  fresh; call; : > "$CALLS"; rm -f "$DIR/ok"; mv "$p" "$T/moved"; (umask 077 && ln -s "$T/moved" "$p"); call
  refused "$name as a symbolic link" "the session's files are not private"
  rm -rf "$T/moved"
done
fresh; mkdir -p "$BASE"; chmod 700 "$BASE"; ln -s "$T/nowhere" "$SESS"; call
refused "a dangling link" "the session's files are not private"
check "and nothing is made through it" "$([ -e "$T/nowhere" ] && echo made || echo none)" none
fresh; call; : > "$CALLS"; call PATH="$T/stub:$PATH"
refused "another user's" "the session's files are not private"
fresh; chmod 777 "$STATE"; call
refused "a folder above the base that others can write" "the session's files are not private"
chmod 700 "$STATE"
fresh; call; : > "$CALLS"; rm -f "$DIR/ok"; ln "$STAMP" "$T/second"
check "the stamp has two hard links" "$(find "$STAMP" -links 2 | grep -c .)" 1
call
refused "a stamp with a second hard link" "the session's files are not private"
rm -f "$T/second"
fresh; call; : > "$CALLS"; rm -f "$DIR/ok"
if chmod +a 'group:everyone allow read' "$STAMP" 2>/dev/null; then
  call; refused "macOS: a stamp with an ACL entry" "the session's files are not private"
else
  echo "ok   a stamp with an ACL entry: skipped, chmod +a is macOS only"
fi

echo "== the lock"
fresh
env -i PATH="$PATH" HOME="$H" XDG_STATE_HOME="$STATE" TOK=fake-token CALLS="$CALLS" ROOT="$root" KILL="$T/kill" SLOW=8 "$BASH" "$T/caller.sh" > "$T/out1" 2> "$T/err1" &
holder=$!
for ((i = 0; i < 300; i++)); do grep -q '^login ' "$CALLS" 2>/dev/null && break; sleep 0.1; done
call TACKROOM_LOCK_WAIT_S=1
check "a held lock: the waiter gives up with the error shape" "$rc|$(errline 'the session lock was not free in time')|$(count login)" "1|yes|1"
kill -9 "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
fresh
env -i PATH="$PATH" HOME="$H" XDG_STATE_HOME="$STATE" TOK=fake-token CALLS="$CALLS" ROOT="$root" KILL="$T/kill" CHILD=1 SLOW=8 "$BASH" "$T/caller.sh" > "$T/out1" 2> "$T/err1" &
holder=$!
for ((i = 0; i < 300; i++)); do [ "$(wc -l < "$T/kill" | tr -d ' ')" -ge 2 ] && break; sleep 0.1; done
kill -9 "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
check "the killed login left both children running" "$(while read -r p; do kill -0 "$p" 2>/dev/null && echo running; done < "$T/kill" | grep -c running)" 2
call TACKROOM_LOCK_WAIT_S=2
check "a killed holder: the next caller gets the lock within two seconds" "$rc|$(said dir)" "0|$DIR"

echo "== no perl"
for c in bash env grep date mkdir rm find id cat sed; do ln -s "$(command -v $c)" "$T/bare/$c"; done
fresh; call PATH="$T/bare"; refused "no perl" "perl, which a store session needs, is missing"
exit $fail
