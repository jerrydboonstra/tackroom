#!/usr/bin/env bash
# The contract a caller of `tackroom get` relies on: the value and one newline on stdout with exit 0; exit 3 with one
# line when the scope is not set up; otherwise exit 1 with one line that holds neither the value nor anything the store
# said. Callers fall back to their own setting on exit 3 only. It runs tackroom under the bash that runs this script.
# Usage: tests/integration/contract-get.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
mkdir -p "$T/home/.config/tackroom"
cat > "$T/home/.config/tackroom/config" <<'CONF'
scope.good.store=command
scope.good.ref=printf 'the value\n'
scope.broken.store=command
scope.broken.ref=echo store-said-this; echo store-warned >&2; exit 3
CONF
chmod 600 "$T/home/.config/tackroom/config"
# get <scope>: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
get() { env -i PATH="$PATH" HOME="$T/home" "${TR[@]}" get "$1" > "$T/out" 2> "$T/err"; rc=$?; }
# same <file> <text>: yes when the file holds exactly that text
same() { printf '%s' "$2" | cmp -s - "$1" && echo yes || echo "no: $(cat "$1")"; }

# the exit codes and fixed lines come from tests/contract-lines, which docs/contract.md must repeat
code() { awk -F'\t' -v n="$1" '$2 == n { print $1 }' "$root/tests/contract-lines"; }
line() { awk -F'\t' -v n="$1" '$2 == n { print $3 }' "$root/tests/contract-lines"; }
# shape <scope> <store>: the error line's pattern, made from the table's
shape() { local s; s=$(line error); s=${s/<store>/$2}; s=${s/<scope>/$1}; printf '^%s$' "${s/<reason>/[^:]+}"; }

get good
check "a value: exit 0" "$rc" "$(code value)"
check "a value: stdout is the value and one newline" "$(same "$T/out" $'the value\n')" yes
check "a value: nothing on stderr" "$(same "$T/err" "")" yes
get absent
check "not set up: exit 3" "$rc" "$(code not-set-up)"
want=$(line not-set-up); check "not set up: the one line" "$(same "$T/err" "${want/<scope>/absent}"$'\n')" yes
check "not set up: nothing on stdout" "$(same "$T/out" "")" yes
get broken
check "a failing store: exit 1, not the store's own code" "$rc" "$(code error)"
check "a failing store: one line naming the store and the scope" "$(wc -l < "$T/err" | tr -d ' ')|$(grep -c -E "$(shape broken command)" "$T/err")" "1|1"
check "a failing store: nothing the store said" "$(grep -c -E 'store-(said|warned)' "$T/err")" 0
check "a failing store: nothing on stdout" "$(same "$T/out" "")" yes
# a failure tackroom's code did not catch, planted in a copy's store adapter
mkdir -p "$T/copy"; cp -R "$root/bin" "$root/lib" "$T/copy/"; echo 'store_command() { false; }' >> "$T/copy/lib/tackroom/stores/command.sh"  # bash-only: a fault planted in a copy of the bash tree
env -i PATH="$PATH" HOME="$T/home" "$BASH" "$T/copy/bin/tackroom" get good > "$T/out" 2> "$T/err"; rc=$?
want=$(line internal); want=${want/<file>/[A-Za-z.]+}; want=${want/<line>/[0-9]+}
check "an uncaught failure: exit 1 and the one internal-error line" "$rc|$(wc -l < "$T/err" | tr -d ' ')|$(grep -c -E "^$want\$" "$T/err")|$(same "$T/out" "")" "$(code internal)|1|1|yes"
env -i PATH="$PATH" HOME="$T/home" "${TR[@]}" > "$T/out" 2> "$T/err"; rc=$?
check "a wrong command line: exit and the usage line" "$rc|$(same "$T/err" "$(line usage)"$'\n')" "$(code usage)|yes"
# status <home>: the same for `tackroom status`
# sets: rc
status() { env -i PATH="$PATH" HOME="$1" "${TR[@]}" status > "$T/out" 2> "$T/err"; rc=$?; }
# marked <home> <line>: a home whose config is the one above plus that line
marked() { mkdir -p "$1/.config/tackroom"; { cat "$T/home/.config/tackroom/config"; echo "$2"; } > "$1/.config/tackroom/config"; chmod 600 "$1/.config/tackroom/config"; }
status "$T/home"
check "status, nothing deprecated: exit 0, a line a scope" "$rc|$(same "$T/out" $'good command ok\nbroken command ok\n')|$(same "$T/err" "")" "$(code value)|yes|yes"
marked "$T/dep" 'store.command.deprecated=other'
warn=$(line deprecated); warn=${warn/<store>/command}; warn=${warn/<replacement>/other}
env -i PATH="$PATH" HOME="$T/dep" "${TR[@]}" get good > "$T/out" 2> "$T/err"; rc=$?
check "a deprecated store: get gives the value, with the warning line" "$rc|$(same "$T/out" $'the value\n')|$(same "$T/err" "${warn/<scope>/good}"$'\n')" "$(code deprecated)|yes|yes"
status "$T/dep"
check "status, a deprecated store: exit 1, listed, warned" "$rc|$(same "$T/out" $'good command deprecated\nbroken command deprecated\n')|$(same "$T/err" "${warn/<scope>/good}"$'\n'"${warn/<scope>/broken}"$'\n')" "$(code error)|yes|yes"
marked "$T/moved" 'store.old.deprecated=command'
status "$T/moved"
check "status, moved scopes: exit 1 for a failed one, nothing a store said" "$rc|$(same "$T/out" $'good command moved-ok\nbroken command moved-failed\n')|$(same "$T/err" "")" "$(code error)|yes|yes"
exit $fail
