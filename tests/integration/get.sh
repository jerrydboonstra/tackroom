#!/usr/bin/env bash
# Tests for `tackroom get`: the config reader and its trust check, the command store, the error shape and exit 3. Every
# case runs with a scratch home and a bare environment, from a scratch folder, under the bash that runs this script
# (`/bin/bash tests/integration/get.sh` tests macOS's bash 3.2). Usage: tests/integration/get.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; CONF=$H/.config/tackroom/config; RAN=$T/ran
mkdir -p "$T/cwd" "$T/stub"
printf '#!/bin/sh\necho 54321\n' > "$T/stub/id"; chmod 755 "$T/stub/id"

# conf <line>...: a fresh home whose config holds these lines, mode 600
conf() { rm -rf "$H" "$RAN"; mkdir -p "$H/.config/tackroom"; printf '%s\n' "$@" > "$CONF"; chmod 600 "$CONF"; }
nohome() { rm -rf "$H" "$RAN"; mkdir -p "$H"; }
# get <scope> [VAR=value]...: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
get() {
  local s=$1; shift
  (cd "$T/cwd" && env -i PATH="$PATH" HOME="$H" "$@" "${TR[@]}" get "$s") > "$T/out" 2> "$T/err"; rc=$?
}
same() { printf '%s' "$2" | cmp -s - "$1" && echo yes || echo "no: $(cat "$1")"; }
ran() { [ -e "$RAN" ] && echo ran || echo not-run; }
# reason <name> <store> <scope> <reason>: the exact line
reason() { check "$1" "$rc|$(same "$T/err" "tackroom: store $2 scope $3: $4"$'\n')" "1|yes"; }
# value <name> <stdout without its last newline>
value() { check "$1" "$rc|$(same "$T/out" "$2"$'\n')|$(same "$T/err" "")" "0|yes|yes"; }
# errs <name> <store> <scope>: exit 1, nothing on stdout, exactly one line of the error shape
errs() {
  check "$1: exit 1 and nothing on stdout" "$rc|$(same "$T/out" "")" "1|yes"
  check "$1: one line naming the store and the scope" "$(wc -l < "$T/err" | tr -d ' ')|$(grep -c -E "^tackroom: store $2 scope $3: [^:]+\$" "$T/err")" "1|1"
}
unset_line() { check "$1: exit 3, one line, nothing on stdout" "$rc|$(same "$T/err" "tackroom: scope $2 not set up"$'\n')|$(same "$T/out" "")" "3|yes|yes"; }
run_ref="echo >> '$RAN'; echo v"
# swapbin <dir>: a find first on PATH that counts the real finds checking $TARGET itself down from the number in $SWAP,
# and after the one that reaches 0 moves $EVIL over $TARGET, once: the swap lands after the last check of the file and
# before tackroom opens it (a login-file is checked once when its scope is set up, and again just before its read)
swapbin() {
  mkdir -p "$1"
  # shellcheck disable=SC2016 # the stub's own variables, expanded when it runs
  printf '#!/bin/sh\n%s "$@"; rc=$?\nif [ -s "$SWAP" ] && [ "$1" = "$TARGET" ]; then n=$(($(cat "$SWAP") - 1)); if [ "$n" -le 0 ]; then rm -f "$SWAP"; mv -f "$EVIL" "$TARGET"; else echo "$n" > "$SWAP"; fi; fi\nexit $rc\n' "$(command -v find)" > "$1/find"
  chmod 755 "$1/find"
}

echo "== a value"
conf 'scope.a.store=command' 'scope.a.ref=echo fake-value'; get a; value "the command store's value" fake-value
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
conf '# a comment' '' 'scope.a.store=command' 'scope.a.ref=x=1; echo "$x=#kept"'; get a; value "the ref is split on the first = only" '1=#kept'
rm -rf "$H"; mkdir -p "$H/.config/tackroom"; printf 'scope.a.store=command\nscope.a.ref=echo last' > "$CONF"; chmod 600 "$CONF"
get a; value "a last line with no newline is read" last
conf 'scope.a.store=command' 'scope.a.ref=echo "  two words  "; echo line2; echo; echo'; get a; value "only trailing newlines are removed" $'  two words  \nline2'
conf 'scope.a.store=command' 'scope.a.ref=echo noise >&2; echo v'; get a; value "the template's stderr is discarded" v
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
conf 'scope.a.store=command' 'scope.a.ref=printf %s "$(cat)"; echo end'
(cd "$T/cwd" && echo from-the-caller | env -i PATH="$PATH" HOME="$H" "${TR[@]}" get a) > "$T/out" 2> "$T/err"; rc=$?
value "the template reads nothing from the caller's stdin" end
conf 'scope.a.store=command' 'scope.a.ref=pwd -P'; get a; value "the template runs in the home folder" "$(cd "$H" && pwd -P)"
conf 'scope.a.store=command' 'scope.a.ref=echo fake-secret'; get a SHELLOPTS=xtrace
check "a caller's xtrace does not print the value" "$rc|$(grep -c fake-secret "$T/err")" "0|0"

# shellcheck disable=SC2016 # the single-quoted text is meant as it is
conf 'scope.a.store=command' 'scope.a.ref=echo "${ref-gone} ${env-gone}"'; get a ref=theirs env=theirs
value "tackroom's own variables are not handed to the template" "gone gone"

conf '# scope.a.store=nosuch' 'scope.a.store=command' '#scope.a.ref=echo commented' 'scope.a.ref=echo v' '# scope.b.store=command'
get a; value "a comment line is not read" v
get b; unset_line "a scope named only in a comment" b
conf 'scope.a.store=command' 'scope.a.ref=echo v'; ln -s "$PROG" "$T/second"; ln -s second "$T/first"
env -i PATH="$PATH" HOME="$H" ${RUN[@]+"${RUN[@]}"} "$T/first" get a > "$T/out" 2> "$T/err"; rc=$?
value "a relative symlink to a symlink finds its store files" v
(cd "$T" && env -i PATH="$PATH" HOME="$H" CDPATH="$root" "${TR[@]}" get a) > "$T/out" 2> "$T/err"; rc=$?
value "a caller's CDPATH changes nothing" v
# stdout open for reading only: every write fails. A closed one is no use, since bash on Linux reopens it as /dev/null
env -i PATH="$PATH" HOME="$H" "${TR[@]}" get a 1< /dev/null 2> "$T/err"; rc=$?
check "a value that cannot be written: exit 1 and the error shape" "$rc|$(grep -c -E '^tackroom: store command scope a: ' "$T/err")" "1|1"
cp "$root/bin/tackroom" "$T/alone"  # bash-only: the script without its store files
env -i PATH="$PATH" HOME="$H" "$BASH" "$T/alone" get a > "$T/out" 2> "$T/err"; rc=$?
# the config's check is in lib too, so it stops there, before the store is known
check "without its store files: exit 1 and the error shape" "$rc|$(grep -c -F "tackroom: store - scope a: tackroom's own files are missing" "$T/err")" "1|1"

echo "== a store that gives nothing usable"
for case_ in 'exit 1' 'exit 3' 'nosuchcommand-xyz' 'echo STORE-OUT; echo STORE-ERR >&2; exit 1' 'true' 'echo' 'printf "  \t \n  \n"'; do
  conf 'scope.a.store=command' "scope.a.ref=$case_"; get a; errs "ref '$case_'" command a
  check "ref '$case_': nothing the template said" "$(grep -c -E 'STORE-(OUT|ERR)|not found' "$T/err")" 0
done

conf 'scope.a.store=command' 'scope.a.ref=exit 3'; get a; reason "the reason for a failed command" command a "the command failed"
conf 'scope.a.store=command' 'scope.a.ref=true'; get a; reason "the reason for no value" command a "the command printed no value"
conf 'scope.a.store=command' 'scope.a.ref=echo v'; ln -s "$PROG" "$T/linked-tackroom"
env -i PATH="$PATH" HOME="$H" ${RUN[@]+"${RUN[@]}"} "$T/linked-tackroom" get a > "$T/out" 2> "$T/err"; rc=$?
value "tackroom run through a symlink finds its store files" v

echo "== not set up"
nohome; get a; unset_line "no config at all" a
conf 'scope.other.store=command' 'scope.other.ref=echo v'; get a; unset_line "only other scopes" a
conf 'scope.ab.store=command' 'scope.a-b.ref=echo v' 'scope.a.nonsense=1'; get a; unset_line "only look-alike and unknown keys" a

echo "== a scope set up in part, or with an unknown store"
for line in 'scope.a.store=command' "scope.a.ref=$run_ref" 'scope.a.env=TOKEN' 'scope.a.login-env=BOOT' 'scope.a.store='; do
  conf "$line"; get a; errs "only '${line%%=*}' in the file" '(command|-)' a
  check "only '${line%%=*}': no template run" "$(ran)" not-run
done
nohome; get a TACKROOM_A_ENV=TOKEN; errs "only _ENV in the environment" - a
nohome; get a TACKROOM_A_LOGIN_ENV=BOOT; errs "only _LOGIN_ENV in the environment" - a
conf 'scope.a.store=vaultish-secret-word' "scope.a.ref=$run_ref"; get a; errs "an unknown store" - a
check "an unknown store: no template run, its name not echoed" "$(ran)|$(grep -c vaultish "$T/err")" "not-run|0"

echo "== a scope name may not end in -login: scope x's LOGIN_ENV and scope x-login's ENV are one variable"
reserved="scope names may not end in -login"
conf 'scope.x-login.store=command' "scope.x-login.ref=$run_ref"; get x-login; reason "a reserved name in the config" - x-login "$reserved"
check "a reserved name: no template run" "$(ran)" not-run
nohome; get x-login TACKROOM_X_LOGIN_STORE=command "TACKROOM_X_LOGIN_REF=$run_ref"; reason "a reserved name from the environment" - x-login "$reserved"
check "a reserved name from the environment: no template run" "$(ran)" not-run
conf 'scope.login.store=command' 'scope.login.ref=echo v'; get login; value "a scope named just login is not reserved" v
conf 'scope.mylogin.store=command' 'scope.mylogin.ref=echo v'; get mylogin; value "a name ending in login with no dash is not reserved" v

echo "== the environment wins, key by key"
conf 'scope.my-key.store=nosuch' "scope.my-key.ref=$run_ref"
get my-key TACKROOM_MY_KEY_STORE=command "TACKROOM_MY_KEY_REF=echo from-env"; value "_STORE and _REF beat the file" from-env
check "the file's template did not run" "$(ran)" not-run
conf 'scope.a.store=command' "scope.a.ref=$run_ref"; get a "TACKROOM_A_REF=echo env-ref"; value "_REF alone beats the file's ref" env-ref
nohome; get a TACKROOM_A_STORE=command "TACKROOM_A_REF=echo only-env"; value "the environment alone sets a scope up" only-env
conf 'scope.a.store=command' "scope.a.ref=$run_ref"; get a TACKROOM_A_STORE=; errs "a set but empty _STORE" - a
check "a set but empty _STORE: no template run" "$(ran)" not-run

echo "== a config others can read but not write is accepted"
for mode in 600 640 644 400; do
  conf 'scope.a.store=command' 'scope.a.ref=echo v'; chmod "$mode" "$CONF"; get a; value "mode $mode is accepted" v
done

echo "== a config that cannot be trusted"
for mode in 620 602 666; do
  conf 'scope.a.store=command' "scope.a.ref=$run_ref"; chmod "$mode" "$CONF"; get a; errs "mode $mode" - a
  check "mode $mode: no template run" "$(ran)" not-run
done
conf 'scope.a.store=command' "scope.a.ref=$run_ref"; get a PATH="$T/stub:$PATH"; errs "another user's file" - a
check "another user's file: no template run" "$(ran)" not-run
conf 'scope.a.store=command' 'scope.a.ref=echo v'; chmod 620 "$CONF"
get a TACKROOM_A_STORE=command "TACKROOM_A_REF=$run_ref"; errs "an unsafe file with a complete environment" - a
check "an unsafe file with a complete environment: no template run" "$(ran)" not-run
get absent; errs "an unsafe file and a scope it does not name" - absent
conf 'scope.a.store=command' 'scope.a.ref=echo linked'; mv "$CONF" "$T/real"; ln -s "$T/real" "$CONF"; get a
value "a symlink to the user's own mode 600 file is accepted" linked
chmod 620 "$T/real"; get a; errs "a symlink to a group-writable file" - a
rm "$T/real"; get a; errs "a broken symlink" - a
nohome; mkdir -p "$H/.config/tackroom/config"; get a; errs "a folder where the config should be" - a
conf 'scope.a.store=command' "scope.a.ref=$run_ref"; chmod 000 "$CONF"
if [ -r "$CONF" ]; then echo "ok   an unreadable file: skipped, this user reads any file"; else get a; errs "an unreadable file" - a; fi
conf 'scope.a.store=command' "scope.a.ref=$run_ref"; chmod 000 "$H/.config/tackroom"
if [ -x "$H/.config/tackroom" ]; then echo "ok   a closed folder: skipped, this user enters any folder"; else get a; errs "a config folder that cannot be entered" - a; fi
chmod 700 "$H/.config/tackroom"
conf 'scope.a.store=command' "scope.a.ref=$run_ref"; chmod 000 "$H/.config"
if [ -x "$H/.config" ]; then echo "ok   a closed .config: skipped, this user enters any folder"; else get a; errs "a .config folder that cannot be entered" - a; fi
chmod 700 "$H/.config"

echo "== a config in a folder another user can change, or with a second name, is refused"
for f in "$H/.config/tackroom" "$H/.config" "$H"; do
  for mode in 777 770 757; do # 770: the group only; 757: others only
    conf 'scope.a.store=command' "scope.a.ref=$run_ref"; chmod "$mode" "$f"; get a; errs "${f#"$T/"} mode $mode" - a
    check "${f#"$T/"} mode $mode: no template run" "$(ran)" not-run
  done
done
conf 'scope.a.store=command' "scope.a.ref=$run_ref"; ln "$CONF" "$T/config-second"
check "the config has two hard links" "$(find "$CONF" -links 2 | grep -c .)" 1
get a; errs "a config with a second hard link" - a
check "a second hard link: no template run" "$(ran)" not-run
rm -f "$T/config-second"
mkdir -p "$T/shared"; chmod 777 "$T/shared"
conf 'scope.a.store=command' "scope.a.ref=$run_ref"; mv "$CONF" "$T/shared/real"; ln -s "$T/shared/real" "$CONF"; get a
errs "a link to a config in a folder others can write" - a
check "a link into an open folder: no template run" "$(ran)" not-run
chmod 1777 "$T/shared"; get a; value "the same folder with its sticky bit: accepted (others cannot rename what is yours)" v
rm -rf "$T/shared"
conf 'scope.a.store=command' "scope.a.ref=$run_ref"
if chmod +a 'group:everyone allow write,append,writeextattr' "$CONF" 2>/dev/null; then
  get a; errs "macOS: a config with an ACL entry" - a
  check "macOS: an ACL entry: no template run" "$(ran)" not-run
else
  echo "ok   a config with an ACL entry: skipped, chmod +a is macOS only"
fi

echo "== a config swapped between its check and its read is refused"
swapbin "$T/swapbin"
conf 'scope.a.store=command' 'scope.a.ref=echo checked'
printf 'scope.a.store=command\nscope.a.ref=%s\n' "$run_ref" > "$T/evil"; chmod 600 "$T/evil"; echo 1 > "$T/swap"  # the config is checked once
get a PATH="$T/swapbin:$PATH" SWAP="$T/swap" EVIL="$T/evil" TARGET="$CONF"
check "the swap happened" "$([ -e "$T/swap" ] && echo not-swapped || echo swapped)" swapped
errs "a config swapped after its check" - a
check "a swapped config: no template run" "$(ran)" not-run

echo "== a PATH without /usr/sbin, as cron's and env -i's are: macOS's lsof is still found"
conf 'scope.a.store=command' 'scope.a.ref=echo plain'
(cd "$T/cwd" && env -i PATH=/usr/bin:/bin HOME="$H" "${TR[@]}" get a) > "$T/out" 2> "$T/err"; rc=$?
value "get with PATH=/usr/bin:/bin" plain

echo "== a config link whose target ends in a newline: that file is the one checked"
conf 'scope.a.store=command' "scope.a.ref=$run_ref"
nl=$'\n'; mv "$CONF" "$T/real"; cp "$T/real" "$T/real$nl"; chmod 622 "$T/real$nl"
ln -s "$T/real$nl" "$CONF"; get a; errs "an absolute target ending in a newline, that file writable by others" - a
check "the newline target: no template run" "$(ran)" not-run
rm -f "$CONF"; mkdir -p "$H/.config/tackroom/d"; chmod 700 "$H/.config/tackroom/d"
mv "$T/real$nl" "$H/.config/tackroom/d/real$nl"; cp "$T/real" "$H/.config/tackroom/d/real"; chmod 600 "$H/.config/tackroom/d/real"
ln -s "d/real$nl" "$CONF"; get a; errs "a relative target ending in a newline, the same" - a
rm -rf "$T/real" "$T/real$nl"

echo "== no sh on PATH: macOS's descriptor check still finds its own shell"
mkdir -p "$T/nosh"
IFS=: read -r -a dirs <<< "$PATH"
for d in "${dirs[@]}"; do
  for f in "$d"/*; do
    case ${f##*/} in sh | dash | ash) continue ;; esac
    [ -x "$f" ] && [ ! -e "$T/nosh/${f##*/}" ] && ln -s "$f" "$T/nosh/${f##*/}"
  done
done 2>/dev/null
conf 'scope.a.store=command' 'scope.a.ref=echo v'
(cd "$T/cwd" && env -i PATH="$T/nosh" HOME="$H" "${TR[@]}" get absent) > "$T/out" 2> "$T/err"; rc=$?
check "get with no sh on PATH reaches the scope: exit 3, not 1" "$rc|$(cat "$T/err")" "3|tackroom: scope absent not set up"

echo "== names"
conf "scope.A.store=command" "scope.A.ref=$run_ref" "scope.a_b.store=command" "scope.a_b.ref=$run_ref"
for name in A a_b 1a -a 'a b' ../a 'a.b' ''; do # an empty name shows as ?
  get "$name"; errs "name '$name'" - '[?A-Za-z0-9_.-]+'
  check "name '$name': no template run" "$(ran)" not-run
done
get $'a\nb'; errs "a name with a newline" - 'a\?b'
long=A$(printf '%0100d' 0); get "$long"; errs "a long bad name is cut at 64" - "${long:0:64}"

echo "== where config is read from"
nohome
printf 'scope.a.store=command\nscope.a.ref=%s\n' "$run_ref" > "$T/cwd/config"; cp "$T/cwd/config" "$T/cwd/.tackroom"
mkdir -p "$T/cwd/.config/tackroom"; cp "$T/cwd/config" "$T/cwd/.config/tackroom/config"
get a; unset_line "a config or .tackroom in the current folder" a
get a XDG_CONFIG_HOME="$T/cwd/.config"; unset_line "XDG_CONFIG_HOME is ignored" a
get a HOME=; errs "an empty HOME" - a
get a HOME=.; errs "a relative HOME" - a
check "none of them ran a template" "$(ran)" not-run

echo "== usage"
conf 'scope.a.store=command' "scope.a.ref=$run_ref"
for args in '' 'get' 'get a b' 'show a'; do
  # shellcheck disable=SC2086 # the words are the arguments
  env -i PATH="$PATH" HOME="$H" "${TR[@]}" $args > "$T/out" 2> "$T/err"; rc=$?
  check "tackroom $args: exit 1, one line, nothing run" "$rc|$(wc -l < "$T/err" | tr -d ' ')|$(same "$T/out" "")|$(ran)" "1|1|yes|not-run"
done
exit $fail
