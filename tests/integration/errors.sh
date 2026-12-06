#!/usr/bin/env bash
# Tests for how tackroom fails: strict mode, the internal-error line for a failure its code did not catch, and every
# place that handles a failing command still printing exactly what the contract says. Failures are planted with a stub
# store adapter in a copy of tackroom, or a stub program first on PATH. Fake `pass-cli`; no real store is asked.
# Usage: tests/integration/errors.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; STATE=$T/state; CONF=$H/.config/tackroom/config
mkdir -p "$H/.config/tackroom" "$T/stub" "$T/keys"
conf() { rm -rf "$STATE"; printf '%s\n' "$@" > "$CONF"; chmod 600 "$CONF"; }
# scope <name> <store> [ref]: a scope's lines, its env VALUE_<name>
scope() {
  local ref=${3-"echo fake-value-$1"}
  printf 'scope.%s.store=%s\nscope.%s.ref=%s\nscope.%s.env=VALUE_%s\n' "$1" "$2" "$1" "$ref" "$1" "$1"
}
# pass_scope <name>: a proton-pass scope whose token is in $T/keys/token
pass_scope() { scope "$1" proton-pass "pass://share/item/$1"; printf 'scope.%s.login-file=%s\n' "$1" "$T/keys/token"; }
key() { rm -f "$T/keys/token"; printf '%b' "$2" > "$T/keys/token"; chmod "$1" "$T/keys/token"; }
cat > "$T/stub/pass-cli" <<'FAKE'
#!/usr/bin/env bash
case $1 in
  login) echo "$PROTON_PASS_PERSONAL_ACCESS_TOKEN" > "$PROTON_PASS_SESSION_DIR/session" ;;
  info) [ -e "$PROTON_PASS_SESSION_DIR/session" ] ;;
  logout) rm -f "$PROTON_PASS_SESSION_DIR/session" ;;
  item) echo the-secret ;;
esac
FAKE
chmod 755 "$T/stub/pass-cli"
printf '#!/bin/sh\necho fake-value\n' > "$T/stub/op"; chmod 755 "$T/stub/op" # a fake op for the status checks, as pass-cli has one: not every host has op

# planted <adapter> <text>: a copy of tackroom in $T/tree whose <adapter> ends with that text, which redefines it
planted() {
  rm -rf "$T/tree"; mkdir -p "$T/tree"; cp -R "$root/bin" "$root/lib" "$T/tree/"  # bash-only: faults planted in a copy of the bash tree
  printf '%s\n' "$2" >> "$T/tree/lib/tackroom/stores/$1.sh"
}
# broken <program>: a folder holding only a program of that name which fails
broken() { rm -rf "$T/broken"; mkdir -p "$T/broken"; printf '#!/bin/sh\nexit 1\n' > "$T/broken/$1"; chmod 755 "$T/broken/$1"; }
# in_tree <tree> <path prefix or -> <argument>...: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
in_tree() {
  local tree=$1 path=$T/stub:$PATH cmd
  # the repo itself is the program under test; a planted copy is the bash tree
  cmd=("$BASH" "$1/bin/tackroom")
  [ "$tree" != "$root" ] || cmd=("${TR[@]}")
  [ "$2" = - ] || path=$2:$path
  shift 2
  env -i PATH="$path" HOME="$H" XDG_STATE_HOME="$STATE" MADE="$T/made" "${cmd[@]}" "$@" > "$T/out" 2> "$T/err"; rc=$?
}
run() { in_tree "$root" - "$@"; }
same() { printf '%s' "$2" | cmp -s - "$1" && echo yes || echo "no: $(cat "$1")"; }
# internal: yes when stderr is exactly one internal-error line
internal() {
  if [ "$(grep -c '' "$T/err")" = 1 ] && grep -q -E '^tackroom: internal error at [A-Za-z0-9._-]+:[0-9]+$' "$T/err"; then echo yes
  else echo "no: $(cat "$T/err")"; fi
}
# says <store> <scope> <reason>: yes when stderr is exactly that line of the error shape
says() { same "$T/err" "tackroom: store $1 scope $2: $3"$'\n'; }

echo "== a failure the code does not catch"
conf "$(scope a command)"
planted command 'store_command() { false; }'; in_tree "$T/tree" - get a
check "get: one internal-error line, exit 1, nothing on stdout" "$rc|$(internal)|$(same "$T/out" "")" "1|yes|yes"
planted command 'store_command() { return 5; }'; in_tree "$T/tree" - get a
check "a status of its own: still the one line and exit 1" "$rc|$(internal)" "1|yes"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
planted command 'store_command() { local x; x=$(false); value=not-this; }'; in_tree "$T/tree" - get a
check "a failure inside \$( ): one line, no value" "$rc|$(internal)|$(same "$T/out" "")" "1|yes|yes"
if "$BASH" -c 'shopt -s inherit_errexit' 2>/dev/null; then
  # shellcheck disable=SC2016 # the single-quoted text is meant as it is
  planted command 'store_command() { value=$(false; echo not-this); }'; in_tree "$T/tree" - get a
  check "a failure part-way through \$( ): the line, not what followed it" "$rc|$(internal)|$(same "$T/out" "")" "1|yes|yes"
else
  echo "skipped: this bash has no inherit_errexit, so a failure part-way through \$( ) is passed over"
fi
planted command 'store_command() { false | cat; value=not-this; }'; in_tree "$T/tree" - get a
check "a failure at the head of a pipe: one line" "$rc|$(internal)" "1|yes"
planted command 'store_command() { false; }'; in_tree "$T/tree" - run a -- echo not-run
check "run: the line, and the command is not started" "$rc|$(internal)|$(same "$T/out" "")" "1|yes|yes"
broken tr; in_tree "$root" "$T/broken" get a
check "a failing program while the config is read: the line" "$rc|$(internal)" "1|yes"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
planted command 'store_command() { local t; t=$(mktemp); tk_temp "$t"; echo "$t" > "$MADE"; false; }'; in_tree "$T/tree" - get a
check "a temp path this process listed is removed on the way out" "$rc|$([ -s "$T/made" ] && [ ! -e "$(cat "$T/made")" ] && echo gone)" "1|gone"

echo "== a signal to tackroom alone stops it at once, as before"
# bash 3.2 holds a TERM until the running command ends when there is an EXIT trap
conf "$(scope a command)"
rm -f "$T/command.pid"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
env -i PATH="$PATH" HOME="$H" "${TR[@]}" run a -- sh -c 'echo $$ > "$1"; exec sleep 20' sh "$T/command.pid" > /dev/null 2>&1 &
pid=$!
for _ in $(seq 100); do [ -s "$T/command.pid" ] && break; sleep 0.1; done
kill -TERM "$pid"; wait "$pid" 2>/dev/null; rc=$?
command_pid=$(cat "$T/command.pid")
check "TERM to tackroom: 143, and the command is still running" "$rc|$(kill -0 "$command_pid" 2>/dev/null && echo running)" "143|running"
kill "$command_pid" 2>/dev/null

echo "== failures the code handles keep their own line"
key 600 'fake-token'; conf "$(pass_scope a)"; run get a
check "a token file with no newline at its end" "$rc|$(same "$T/out" $'the-secret\n')|$(same "$T/err" "")" "0|yes|yes"
key 600 ''; run get a
check "an empty token file" "$rc|$(says proton-pass a "no login token")" "1|yes"
if [ "$(id -u)" != 0 ]; then
  key 000 'fake-token'; run get a
  check "a token file that cannot be read" "$rc|$(says proton-pass a "no login token")" "1|yes"
fi
key 600 'fake-token'
broken perl; in_tree "$root" "$T/broken" get a
check "a token file's path that cannot be hashed" "$rc|$(says proton-pass a "the token file's path could not be hashed")" "1|yes"

conf "$(scope a command)" "$(scope b-login command)" "$(scope c command)"
run status
check "status: a failing scope is reported and the rest listed" "$rc|$(same "$T/out" $'a command ok\nc command ok\n')|$(says - b-login "scope names may not end in -login")" "1|yes|yes"
conf "$(scope A_ command)" "$(scope c command)"
run status
check "status: a key that breaks the name rule, and the rest listed" "$rc|$(same "$T/out" $'c command ok\n')|$(wc -l < "$T/err" | tr -d ' ')|$(grep -c '^tackroom: store - scope A_: ' "$T/err")" "1|yes|1|1"
conf "store.command.deprecated=Not A Name" "$(scope a command)" "$(scope c onepassword op://v/i/f)"
run status
check "status: a bad replacement, and the rest listed" "$rc|$(same "$T/out" $'c onepassword ok\n')|$(says command a "the store's replacement is not a store name")" "1|yes|yes"
echo "== status: a failure inside a scope's check"
# planted_status <text>: a copy of tackroom in $T/tree whose status.sh ends with that text
planted_status() { planted command ':'; printf '%s\n' "$1" >> "$T/tree/lib/tackroom/status.sh"; }
key 600 'fake-token'
conf "$(scope a onepassword op://v/i/f)" "scope.a.login-file=$T/keys/token" "$(scope c command)"
planted_status 'check_login_file() { false; }'
in_tree "$T/tree" - status
check "one internal-error line, no line for that scope, the rest listed" "$rc|$(internal)|$(same "$T/out" $'c command ok\n')" "1|yes|yes"
# a failure in a moved scope's store, which status otherwise keeps silent about
conf "store.proton-pass.deprecated=command" "$(scope a command)" "$(scope c command)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
planted command 'store_command() { case $1 in a) false ;; esac; value=the-secret; }'
in_tree "$T/tree" - status
check "a moved scope: the same, and no value" "$rc|$(internal)|$(same "$T/out" $'c command moved-ok\n')" "1|yes|yes"
# a failure in the check itself, of a moved scope, and two failing scopes: a line each
conf "store.proton-pass.deprecated=onepassword" "$(scope a onepassword op://v/i/f)" "scope.a.login-file=$T/keys/token" "$(scope b onepassword op://v/i/f)" "scope.b.login-file=$T/keys/token" "$(scope c command)"
planted_status 'check_login_file() { false; }'
in_tree "$T/tree" - status
check "two moved scopes failing in their check: a line each, the rest listed" "$rc|$(grep -c -E '^tackroom: internal error at ' "$T/err")|$(grep -c '' "$T/err")|$(same "$T/out" $'c command ok\n')" "1|2|2|yes"
# the program a store runs does not get where the line goes
conf "store.proton-pass.deprecated=command" "$(scope a command 'echo leaked >&9 && echo v')"
run status
check "a moved scope's ref cannot write to status's stderr" "$rc|$(grep -c leaked "$T/err")|$(same "$T/out" $'a command moved-failed\n')" "1|0|yes"
# after a scope's check, status itself still stops at a failure of its own
conf "store.onepassword.deprecated=command" "$(scope a command)" "$(scope b onepassword op://v/i/f)" "$(scope c command)"
planted_status 'warn_deprecated() { false; }'
in_tree "$T/tree" - status
check "a failure outside a scope's check still ends status" "$rc|$(internal)|$(same "$T/out" $'a command moved-ok\n')" "1|yes|yes"

conf "$(scope a command)"
broken find; in_tree "$root" "$T/broken" status
check "status: the config's trust check failing" "$rc|$(same "$T/out" "")|$(says - - "the config is another user's, or others can write it")" "1|yes|yes"
in_tree "$root" "$T/broken" get a
check "get: the same" "$rc|$(says - a "the config is another user's, or others can write it")" "1|yes"
key 600 'fake-token'; conf "$(pass_scope a)"
# a find that fails for the token file only, so the config's own check passes first
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
printf '#!/bin/sh\ncase "$*" in *keys/token*) exit 1 ;; esac\nPATH=/usr/bin:/bin exec find "$@"\n' > "$T/broken/find"
in_tree "$root" "$T/broken" get a
check "the token file's trust check failing" "$rc|$(says proton-pass a "login-file $T/keys/token is not a private file of yours")" "1|yes"
conf "$(scope a command)"

echo "== the command's own end is not tackroom's failure"
run run a -- sh -c 'exit 7'
check "a command that exits 7: its code, and no line" "$rc|$(same "$T/err" "")" "7|yes"
run run a,absent -- echo not-run
check "run with a scope not set up: exit 3 and its line" "$rc|$(same "$T/err" $'tackroom: scope absent not set up\n')|$(same "$T/out" "")" "3|yes|yes"
run run a -- no-such-command-here
check "a command that is not found: 127, and no line of tackroom's" "$rc|$(grep -c '^tackroom:' "$T/err")" "127|0"
# SIGPIPE as a terminal has it: a test runner may start us with it ignored, which a shell cannot undo
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
piped() { env -i PATH="$PATH" HOME="$H" perl -e '$SIG{PIPE} = "DEFAULT"; exec @ARGV' -- "${TR[@]}" "$@"; }
piped run a -- awk 'BEGIN { for (i = 0; i < 100000; i++) print "long output" }' 2> "$T/err" | head -n 1 > "$T/out"
status=${PIPESTATUS[0]}
# 141 or awk's own code for a write it could not make, never tackroom's 1
check "a reader that stops early: the command's code, and nothing from tackroom" "$([ "$status" != 1 ] && echo not-1)|$(same "$T/out" $'long output\n')|$(grep -c '^tackroom:' "$T/err")" "not-1|yes|0"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
piped run a -- sh -c 'i=0; while [ $i -lt 100000 ]; do echo "$VALUE_a" >&2; i=$((i+1)); done' 2>&1 | head -n 1 > "$T/out"
check "the same on stderr" "$(same "$T/out" $'***\n')" yes

echo "== a closed stderr changes no exit code"
conf "store.command.deprecated=other" "$(scope a command)"
env -i PATH="$PATH" HOME="$H" "${TR[@]}" get a > "$T/out" 2>&-; rc=$?
check "a warning that cannot be written: the value, exit 0" "$rc|$(same "$T/out" $'fake-value-a\n')" "0|yes"
env -i PATH="$PATH" HOME="$H" "${TR[@]}" get absent > "$T/out" 2>&-; rc=$?
check "not set up is still exit 3" "$rc" 3

echo "== a shell variable that cannot be unset is left as it is"
conf "$(scope a command)" "scope.a.login-env=UID"
run run a -- echo ran
check "run: login-env=UID, the command still runs" "$rc|$(same "$T/out" $'ran\n')|$(same "$T/err" "")" "0|yes|yes"
printf '#!/bin/sh\necho the-secret\n' > "$T/stub/op"; chmod 755 "$T/stub/op"
conf "$(scope a onepassword op://v/i/f)" "scope.a.login-env=UID"
env -i PATH="$T/stub:$PATH" HOME="$H" UID=fake-token "${TR[@]}" get a > "$T/out" 2> "$T/err"; rc=$?
check "onepassword: login-env=UID, the value as before" "$rc|$(same "$T/out" $'the-secret\n')" "0|yes"

echo "== the programs tackroom starts get none of tackroom's shell options, nor the caller's"
# as <caller's set options> <variable to export> <tackroom argument>...: sets rc; the caller is a bash that exports it
# sets: rc
as() {
  local opts=$1 var=$2
  shift 2
  # shellcheck disable=SC2016 # the single-quoted text is meant as it is
  env -i PATH="$T/stub:$PATH" HOME="$H" XDG_STATE_HOME="$STATE" "$BASH" -c 'set '"$opts"'; export '"$var"'; exec "$@"' caller "${TR[@]}" "$@" > "$T/out" 2> "$T/err"; rc=$?
}
conf "$(scope a command)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
as +e SHELLOPTS run a -- bash -c 'false; echo after-false; x=$(false; echo in-sub); echo "got=$x"; echo "${nope}unset-ok"; false | true && echo pipe-ok'
check "run, SHELLOPTS exported: the command runs as it would without tackroom" "$rc|$(same "$T/out" $'after-false\ngot=in-sub\nunset-ok\npipe-ok\n')|$(same "$T/err" "")" "0|yes|yes"
as -e SHELLOPTS run a -- bash -c 'false; echo not-reached'
check "the caller's errexit does not reach the command" "$rc|$(same "$T/out" $'not-reached\n')" "0|yes"
if "$BASH" -c 'shopt -s inherit_errexit' 2>/dev/null; then
  as +e BASHOPTS run a -- "$BASH" -c 'shopt -q inherit_errexit || echo off'
  check "run, BASHOPTS exported: inherit_errexit stays off" "$rc|$(same "$T/out" $'off\n')" "0|yes"
else
  echo "skipped: this bash has no inherit_errexit to hand on"
fi
conf "$(scope a command 'bash -c "false; echo from-ref"')"
as +e SHELLOPTS get a
check "a command store's ref" "$rc|$(same "$T/out" $'from-ref\n')" "0|yes"
printf '#!/usr/bin/env bash\nfalse\necho the-secret\n' > "$T/stub/op"
conf "$(scope a onepassword op://v/i/f)"
as +e SHELLOPTS get a
check "op" "$rc|$(same "$T/out" $'the-secret\n')" "0|yes"
sed 's/item) echo the-secret/item) false; echo the-secret/' "$T/stub/pass-cli" > "$T/stub/pass-cli.new"; mv "$T/stub/pass-cli.new" "$T/stub/pass-cli"; chmod 755 "$T/stub/pass-cli"
key 600 'fake-token'; conf "$(pass_scope a)"
as +e SHELLOPTS get a
check "pass-cli" "$rc|$(same "$T/out" $'the-secret\n')" "0|yes"

echo "== a sourced file that is missing gets the error shape, not bash's own line"
mkdir -p "$T/gone-home/.config/tackroom"
printf 'scope.a.store=command\nscope.a.ref=echo fake-value-a\nscope.a.env=VALUE_A\nscope.p.store=proton-pass\nscope.p.ref=pass://a/b/c\nscope.p.login-env=FAKE_T\n' > "$T/gone-home/.config/tackroom/config"
chmod 600 "$T/gone-home/.config/tackroom/config"
# gone <file under lib/tackroom> <the line's store and scope> <argument>...
gone() {
  local file=$1 who=$2 rc=0
  shift 2
  rm -rf "$T/gone"; mkdir -p "$T/gone"; cp -R "$root/bin" "$root/lib" "$T/gone/"; rm "$T/gone/lib/tackroom/$file"  # bash-only: a file removed from a copy of the bash tree
  env -i PATH="$PATH" HOME="$T/gone-home" FAKE_T=fake-token "$BASH" "$T/gone/bin/tackroom" "$@" < /dev/null > "$T/out" 2> "$T/err" || rc=$?
  check "$file missing: exit 1, the one line" "$rc|$(cat "$T/err")" "1|tackroom: store $who: tackroom's own files are missing"
}
gone stores/command.sh "command scope a" get a
gone run.sh "- scope -" run a -- true
gone status.sh "- scope -" status
gone session.sh "proton-pass scope -" get p

echo "== what stays after a failure"
key 600 'fake-token'; conf "$(pass_scope a)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
planted proton-pass 'store_proton_pass() { local TK_PROTON_REASON=$1; tk_session proton-pass "$1" "file:$4" 7200; false; }'; in_tree "$T/tree" - get a
check "the store session folder is still there" "$rc|$(internal)|$(find "$STATE/tackroom/sessions" -name session | wc -l | tr -d ' ')" "1|yes|1"
echo "== a stdout that cannot be written: one line, and never the value (bash 3.2 flushes a failed printf's buffer to fd 2)"
# out_closed <args>: tackroom with its stdout closed. Closed after env, since GNU env opens a closed stdout on /dev/null.
# shellcheck disable=SC2016 # the single-quoted text is for the inner shell
out_closed() { env -i PATH="$PATH" HOME="$H" "$BASH" -c 'exec >&- && exec "$@"' out_closed "${TR[@]}" "$@"; }
conf "$(scope a command)"
out_closed get a 2> "$T/err"; rc=$?
check "get, stdout closed: exit 1 and only its line" "$rc|$(same "$T/err" $'tackroom: store command scope a: the value could not be written\n')" "1|yes"
# a reader that has gone, with SIGPIPE ignored by the caller: the write fails, as with a closed stdout
conf "$(scope a command 'sleep 2; echo fake-value-a')" # the reader is long gone by the write
(trap '' PIPE; env -i PATH="$PATH" HOME="$H" "${TR[@]}" get a 2> "$T/err") | true; rc=${PIPESTATUS[0]}
check "get, a reader gone and SIGPIPE ignored: exit 1 and only its line" "$rc|$(same "$T/err" $'tackroom: store command scope a: the value could not be written\n')" "1|yes"
# the same with SIGPIPE at its default, as a terminal has it: not a silent 141
piped get a 2> "$T/err" | true; rc=${PIPESTATUS[0]}
check "get, a reader gone and SIGPIPE at its default: exit 1 and only its line" "$rc|$(same "$T/err" $'tackroom: store command scope a: the value could not be written\n')" "1|yes"
# stdout and stderr on one pipe whose reader has gone: the line cannot be written either, and still exit 1, not 141
piped get a 2>&1 | true; rc=${PIPESTATUS[0]}
check "get, stdout and stderr on one pipe, its reader gone, SIGPIPE at its default: exit 1" "$rc" 1
(trap '' PIPE; env -i PATH="$PATH" HOME="$H" "${TR[@]}" get a 2>&1) | true; rc=${PIPESTATUS[0]}
check "get, the same with SIGPIPE ignored: exit 1" "$rc" 1
conf "store.old.deprecated=command" "$(scope a command 'sleep 2; echo fake-value-a')" # status reads a moved scope's value
piped status 2>&1 | true; rc=${PIPESTATUS[0]}
check "status, stdout and stderr on one pipe, its reader gone: exit 1" "$rc" 1
conf "$(scope a command)"
out_closed status 2> "$T/err"; rc=$?
check "status, stdout closed: exit 1 and only its line" "$rc|$(same "$T/err" $'tackroom: store - scope -: the status could not be written\n')" "1|yes"

echo "== a command that is not found: 127 on bash 3.2 and 5, and one line that names no file of tackroom's"
for cmd in /no/such/command ./no-such-command no-such-command-here; do
  run run a -- "$cmd"
  check "run $cmd: 127" "$rc" 127
  check "run $cmd: one line, naming no file of tackroom's" "$(grep -c '' "$T/err")|$(grep -c -e 'lib/tackroom' -e 'tackroom:' "$T/err")" "1|0"
done

printf 'echo hi\n' > "$T/not-runnable"; chmod 644 "$T/not-runnable"
for kind in file folder; do
  if [ "$kind" = file ]; then cmd=$T/not-runnable; else cmd=$T; fi
  run run a -- "$cmd"
  check "run a $kind that cannot run: 126, and one line naming no file of tackroom's" "$rc|$(grep -c '' "$T/err")|$(grep -c -e 'lib/tackroom' -e 'tackroom:' "$T/err")" "126|1|0"
done

mkdir -p "$T/pathdir"; printf 'echo hi\n' > "$T/pathdir/tk-not-runnable"; chmod 644 "$T/pathdir/tk-not-runnable"
env -i PATH="$T/pathdir:$PATH" HOME="$H" "${TR[@]}" run a -- tk-not-runnable > "$T/out" 2> "$T/err"; rc=$?
check "run a name whose only file on PATH cannot run: 126, and one line naming no file of tackroom's" "$rc|$(grep -c '' "$T/err")|$(grep -c -e 'lib/tackroom' -e 'tackroom:' "$T/err")" "126|1|0"

echo "== the caller's own fds 3 to 5 reach the command"
env -i PATH="$PATH" HOME="$H" "${TR[@]}" run a -- sh -c 'printf three >&3 && printf four >&4 && printf five >&5' \
  > "$T/out" 2> "$T/err" 3> "$T/fd3" 4> "$T/fd4" 5> "$T/fd5"; rc=$?
check "run: a command writes to the caller's fds 3, 4 and 5" \
  "$rc|$(same "$T/fd3" three)|$(same "$T/fd4" four)|$(same "$T/fd5" five)|$(same "$T/err" "")" "0|yes|yes|yes|yes"

echo "== the caller's own fds 3 to 5 reach the command on a scope whose store keeps a session"
key 600 'fake-token'; conf "$(pass_scope a)" "scope.a.env=VALUE_a"
env -i PATH="$T/stub:$PATH" HOME="$H" XDG_STATE_HOME="$STATE" "${TR[@]}" run a -- sh -c 'printf three >&3 && printf four >&4 && printf five >&5' \
  > "$T/out" 2> "$T/err" 3> "$T/fd3" 4> "$T/fd4" 5> "$T/fd5"; rc=$?
check "run, proton-pass: a command writes to the caller's fds 3, 4 and 5" \
  "$rc|$(same "$T/fd3" three)|$(same "$T/fd4" four)|$(same "$T/fd5" five)|$(same "$T/err" "")" "0|yes|yes|yes|yes"

echo "== the same on a 1Password scope: it keeps no store session, so this is a passing control, not the regression"
printf '#!/bin/sh\necho the-secret\n' > "$T/stub/op"; chmod 755 "$T/stub/op"
key 600 'fake-token'; conf "$(scope a onepassword op://v/i/f)" "scope.a.login-file=$T/keys/token"
env -i PATH="$T/stub:$PATH" HOME="$H" XDG_STATE_HOME="$STATE" "${TR[@]}" run a -- sh -c 'printf three >&3 && printf four >&4 && printf five >&5' \
  > "$T/out" 2> "$T/err" 3> "$T/fd3" 4> "$T/fd4" 5> "$T/fd5"; rc=$?
check "run, onepassword: a command writes to the caller's fds 3, 4 and 5" \
  "$rc|$(same "$T/fd3" three)|$(same "$T/fd4" four)|$(same "$T/fd5" five)|$(same "$T/err" "")" "0|yes|yes|yes|yes"

echo "== the command gets none of fds 6 to 9"
# each on its own: a write to it from the command fails
for fd in 6 7 8 9; do
  # shellcheck disable=SC2016 # the single-quoted text is for the command's shell
  run run a -- sh -c 'if (eval "echo x >&$1") 2>/dev/null; then echo open; fi; exit 4' fd-check "$fd"
  check "run: fd $fd is closed for the command" "$rc|$(same "$T/out" "")" "4|yes"
done
conf "$(scope a command)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run run a -- sh -c 'for fd in 6 7 8 9; do eval "echo \"leak \$VALUE_a\" >&$fd"; done 2>/dev/null; exit 4'
check "run: the command writes its value to fds 6 to 9: none of it comes out, and its own code" "$rc|$(grep -c 'fake-value-a' "$T/out" "$T/err" | grep -c -v ':0$')" "4|0"
# fd 7 carries the command's code back to tackroom: the command cannot write a code of its own there
run run a -- sh -c 'echo "code 0" >&7 2>/dev/null; exit 4'
check "run: the command cannot fake its code through fd 7" "$rc" 4

echo "== status: a moved scope's store program does not get status's list of scopes (fd 3)"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
conf "store.old.deprecated=command" "$(scope a command 'cat <&3 >/dev/null 2>&1; echo v')" "$(scope b command)"
run status
check "status: a store program that drains fd 3 does not hide the scopes after it" "$rc|$(same "$T/out" $'a command moved-ok\nb command moved-ok\n')" "0|yes"
exit $fail
