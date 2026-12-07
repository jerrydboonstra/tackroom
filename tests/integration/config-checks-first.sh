#!/usr/bin/env bash
# What the config alone decides is decided before any store is read, and `status` reports it: a pass:// or op:// reference
# of the wrong shape, a proton-pass scope with no login, login-env=PROTON_PASS_AGENT_REASON, a store's program missing;
# and no login variable reaches id, find or tr (tackroom-config-checks-first). Fake op and pass-cli; fake values.
# Usage: tests/integration/config-checks-first.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; CONF=$H/.config/tackroom/config; MARK=$T/marker
mkdir -p "$H/.config/tackroom" "$T/stub" "$T/tool"
# each fake notes that it was called, in $T/stubcalls
mkstub() { printf '#!/bin/sh\necho %s >> "%s/stubcalls"\necho fake-value\n' "$1" "$T" > "$T/stub/$1"; chmod 755 "$T/stub/$1"; }
mkstub op; mkstub pass-cli
conf() { rm -rf "$MARK" "$T/state"; printf '%s\n' "$@" > "$CONF"; chmod 600 "$CONF"; }
# the scopes: a runs a command that leaves a mark; p, o, q, r are each set up wrong in a way only a store's shape knows
cfg() {
  conf 'scope.a.store=command' "scope.a.ref=echo x >> '$MARK'; echo fake-a" 'scope.a.env=VAL_A' \
    'scope.p.store=proton-pass' 'scope.p.ref=not-a-pass-ref' 'scope.p.env=VAL_P' 'scope.p.login-env=PTOK' \
    'scope.o.store=onepassword' 'scope.o.ref=notop' 'scope.o.env=VAL_O' \
    'scope.q.store=proton-pass' 'scope.q.ref=pass://s/i/f' 'scope.q.env=VAL_Q' \
    'scope.r.store=proton-pass' 'scope.r.ref=pass://s/i/f' 'scope.r.env=VAL_R' 'scope.r.login-env=PROTON_PASS_AGENT_REASON'
}
# run <variable=value>... -- <tackroom arguments>...: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
run() {
  local vars=()
  while [ "$1" != -- ]; do vars+=("$1"); shift; done
  shift
  env -i PATH="$T/stub:$PATH" HOME="$H" XDG_STATE_HOME="$T/state" ${vars[@]+"${vars[@]}"} "${TR[@]}" "$@" > "$T/out" 2> "$T/err"; rc=$?
}
marks() { if [ -e "$MARK" ]; then echo marked; else echo unmarked; fi; }
err() { cat "$T/err"; }

echo "== run: the config's errors come before exit 3 and before any store"
cfg
# want <scope>: the error line that scope's config earns
want() {
  case $1 in
    p) echo "tackroom: store proton-pass scope p: not a pass:// reference" ;;
    o) echo "tackroom: store onepassword scope o: not an op:// reference" ;;
    q) echo "tackroom: store proton-pass scope q: no login token" ;;
    r) echo "tackroom: store proton-pass scope r: bad login-env" ;;
  esac
}
for s in p o q r; do
  run -- run "$s,zz" -- true
  check "run $s,zz: its own error, exit 1, not 3" "$rc|$(err)" "1|$(want "$s")"
  run -- run "a,$s" -- true
  check "run a,$s: a's command is not run first" "$rc|$(err)|$(marks)" "1|$(want "$s")|unmarked"
done

echo "== status: a scope set up wrong is not ok"
for s in p o q r; do
  cfg
  run -- status
  check "status: $s is not listed ok" "$(grep -c "^$s " "$T/out")" 0
  check "status: $s's error line is there" "$(grep -c -F -x "$(want "$s")" "$T/err")" 1
  check "status: exit 1" "$rc" 1
done

echo "== a missing pass-cli says so and leaves nothing behind"
conf 'scope.p.store=proton-pass' 'scope.p.ref=pass://s/i/f' 'scope.p.env=VAL_P' 'scope.p.login-env=PTOK'
rm -f "$T/stub/pass-cli"
run PATH=/usr/bin:/bin PTOK=planted-tok -- get p
check "get: pass-cli is not on your PATH" "$rc|$(err)" "1|tackroom: store proton-pass scope p: pass-cli is not on your PATH"
check "get: no session folder or lock" "$(find "$T/state" 2>/dev/null | wc -l | tr -d ' ')" 0
run PATH=/usr/bin:/bin PTOK=planted-tok -- status
check "status: the same line, exit 1" "$rc|$(err)" "1|tackroom: store proton-pass scope p: pass-cli is not on your PATH"
mkstub pass-cli

echo "== no login variable reaches id, find or tr"
# each notes the login variables it was given, then runs the real program
real_path=$PATH
for p in id find tr; do
  cat > "$T/tool/$p" <<NOTE
#!/bin/sh
echo $p >> "$T/called.$p"
env | grep -E '^(PTOK|OTOK)=' >> "$T/seen.$p"
PATH='$real_path'
exec $p "\$@"
NOTE
  chmod 755 "$T/tool/$p"
done
# seen: how many login variables the helpers were given
seen() { cat "$T/seen.id" "$T/seen.find" "$T/seen.tr" 2>/dev/null | wc -l | tr -d ' '; }
# helpers_ran: yes when id and find each ran (so a zero in seen is a real zero)
helpers_ran() { [ -s "$T/called.id" ] && [ -s "$T/called.find" ] && echo yes || echo no; }
# sets: rc
run2() { rm -f "$T"/seen.* "$T"/called.*; local vars=(); while [ "$1" != -- ]; do vars+=("$1"); shift; done; shift
  env -i PATH="$T/tool:$T/stub:$PATH" HOME="$H" XDG_STATE_HOME="$T/state" "${vars[@]}" "${TR[@]}" "$@" > "$T/out" 2> "$T/err"; rc=$?; }
conf 'scope.a.store=command' 'scope.a.ref=echo fake-a' 'scope.a.env=VAL_A' \
  'scope.p.store=proton-pass' 'scope.p.ref=pass://s/i/f' 'scope.p.env=VAL_P' 'scope.p.login-env=PTOK'
run2 PTOK=planted-tok TACKROOM_A_LOGIN_ENV=OTOK OTOK=planted-o -- get a
check "get: no login variable seen, the helpers ran" "$rc|$(seen)|$(helpers_ran)" "0|0|yes"
run2 PTOK=planted-tok TACKROOM_A_LOGIN_ENV=OTOK OTOK=planted-o -- run a,p -- true
check "run: no login variable seen, the helpers ran, it succeeded" "$rc|$(seen)|$(helpers_ran)" "0|0|yes"
run2 PTOK=planted-tok TACKROOM_A_LOGIN_ENV=OTOK OTOK=planted-o -- status
check "status: no login variable seen, the helpers ran, it succeeded" "$rc|$(seen)|$(helpers_ran)" "0|0|yes"

echo "== a newline in a reference is refused before pass-cli is called (g065)"
conf 'scope.a.store=proton-pass' 'scope.a.ref=pass://s/i/f' 'scope.a.env=VAL_A' 'scope.a.login-env=PTOK'
rm -f "$T/stubcalls"; : > "$T/stubcalls"
want="tackroom: store proton-pass scope a: not a pass:// reference"
for cmd in "get a" "run a -- true"; do
  # shellcheck disable=SC2086 # the words of cmd split on purpose
  run PTOK=planted-tok TACKROOM_A_REF=$'pass://s/i/f\nx' -- $cmd
  check "$cmd: the exact error, exit 1" "$rc|$(err)" "1|$want"
  check "$cmd: pass-cli was not called" "$(wc -l < "$T/stubcalls" | tr -d ' ')" 0
done

[ "$fail" = 0 ] || exit 1
echo "all passed"
