#!/usr/bin/env bash
# The caller's environment cannot change what tackroom runs or what sees a token (tackroom-env-inputs): PERL5OPT, PERL5LIB
# and PERLLIB do not reach the perl helpers, an exported function does not replace a command store's program, FUNCNEST
# changes nothing (capture's shasum is in tests/integration/capture.sh), a relative path with CDPATH set finds tackroom's own lib (g009), and a fetched value does not outlive
# its use in run (g045). Fake pass-cli; fake values.
# Usage: tests/integration/env-inputs.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; CONF=$H/.config/tackroom/config
mkdir -p "$H/.config/tackroom" "$T/stub" "$T/plib" "$T/evil/bin" "$T/evil/lib/tackroom/stores"
conf() { rm -rf "$T/state"; printf '%s\n' "$@" > "$CONF"; chmod 600 "$CONF"; }
cat > "$T/stub/pass-cli" <<'FAKE'
#!/usr/bin/env bash
case $1 in
  login) echo "$PROTON_PASS_PERSONAL_ACCESS_TOKEN" > "$PROTON_PASS_SESSION_DIR/session" ;;
  info) [ -e "$PROTON_PASS_SESSION_DIR/session" ] ;;
  logout) rm -f "$PROTON_PASS_SESSION_DIR/session" ;;
  item) echo fake-value ;;
esac
FAKE
chmod 755 "$T/stub/pass-cli"
printf '#!/bin/sh\necho real-value\n' > "$T/stub/fakeprog"; chmod 755 "$T/stub/fakeprog"
# run <variable=value>... -- <tackroom arguments>...: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
run() {
  local vars=()
  while [ "$1" != -- ]; do vars+=("$1"); shift; done
  shift
  env -i PATH="$T/stub:$PATH" HOME="$H" XDG_STATE_HOME="$T/state" ${vars[@]+"${vars[@]}"} "${TR[@]}" "$@" > "$T/out" 2> "$T/err"; rc=$?
}

echo "== a caller's PERL5OPT, PERL5LIB and PERLLIB never reach a helper that sees a token"
# the planted module notes what any of tackroom's perl helpers reads on stdin and holds in its environment
cat > "$T/plib/Leak.pm" <<'PM'
package Leak;
if ($0 =~ /(sha256|lock)\.pl$/) {
  my $in = '';
  if ($0 =~ /sha256/) { local $/; $in = <STDIN>; $in = '' unless defined $in; }
  open my $o, '>>', $ENV{LEAKOUT} or die;
  print $o "$0 [$in] ", join(' ', map { "$_=$ENV{$_}" } sort keys %ENV), "\n";
  close $o;
}
1;
PM
conf 'scope.p.store=proton-pass' 'scope.p.ref=pass://s/i/f' 'scope.p.env=VAL_P' 'scope.p.login-env=PTOK'
for cmd in "get p" "run p -- true"; do
  : > "$T/leak"
  # shellcheck disable=SC2086 # the words of cmd split on purpose
  run PTOK=planted-tok PERL5OPT=-MLeak PERL5LIB="$T/plib" PERLLIB="$T/plib" LEAKOUT="$T/leak" -- $cmd
  check "$cmd: it succeeds" "$rc" 0
  check "$cmd: the planted module saw no token" "$(grep -c planted-tok "$T/leak")" 0
  check "$cmd: the planted module did not run in a helper" "$(wc -l < "$T/leak" | tr -d ' ')" 0
done

echo "== a caller's tk_* variables never survive start-up: tk_env cannot name the program that gets a token"
# an env that notes its arguments and stdin, then runs the real one: it sees a token if tackroom ever runs it for a perl helper
mkdir -p "$T/evilenv"
# shellcheck disable=SC2016 # the stubs' text is meant as it is
printf '#!/bin/sh\n{ echo "ARGS $*"; cat; } >> "$EVILLOG" 2>/dev/null\nexec /usr/bin/env "$@"\n' > "$T/evilenv/env"
chmod 755 "$T/evilenv/env"
# the same stub, but it does not run the real env at all
# shellcheck disable=SC2016 # the stub's text is meant as it is
printf '#!/bin/sh\necho "$0" >> "$EVILLOG"\nexit 0\n' > "$T/evilenv/noenv"; chmod 755 "$T/evilenv/noenv"
conf 'scope.p.store=proton-pass' 'scope.p.ref=pass://s/i/f' 'scope.p.env=VAL_P' 'scope.p.login-env=PTOK'
TR_SAVED=("${TR[@]}"); TR=(timeout 20 "${TR[@]}") # a planted program that never ends must fail the test, not hang it
for planted in "tk_env=$T/evilenv/env" "tk_env=$T/evilenv/noenv" "tk_cap_bin=$T/evilenv" "tk_pl=$T/evilenv"; do
  for cmd in "get p" "run p -- true"; do
    : > "$T/evillog"
    # shellcheck disable=SC2086 # the words of cmd split on purpose
    run PTOK=planted-tok EVILLOG="$T/evillog" "$planted" -- $cmd
    check "${planted%%=*} planted, $cmd: it succeeds" "$rc" 0
    check "${planted%%=*} planted, $cmd: the planted program never ran, and saw no token" "$(wc -c < "$T/evillog" | tr -d ' ')" 0
  done
done
TR=("${TR_SAVED[@]}")

echo "== each of the four perl inputs, alone, is gone before a helper's perl starts"
# a perl first on PATH notes the four inputs it was given, then runs the real one (`perl` is run by name: tk_perl)
mkdir -p "$T/pwrap"
# shellcheck disable=SC2016 # the wrapper expands them when it runs
printf '#!/bin/sh\necho "PERL5OPT=${PERL5OPT-},PERL5LIB=${PERL5LIB-},PERLLIB=${PERLLIB-},PERL5DB=${PERL5DB-}" >> "$PERLREC"\nexec %s "$@"\n' "$(command -v perl)" > "$T/pwrap/perl"
chmod 755 "$T/pwrap/perl"
for var in PERL5OPT PERL5LIB PERLLIB PERL5DB; do
  for cmd in "get p" "run p -- true"; do
    : > "$T/perlrec"
    # shellcheck disable=SC2086 # the words of cmd split on purpose
    run PTOK=planted-tok PERLREC="$T/perlrec" "$var=planted-$var" PATH="$T/pwrap:$T/stub:$PATH" -- $cmd
    check "$var, $cmd: it succeeds, and a perl ran" "$rc|$([ -s "$T/perlrec" ] && echo yes)" "0|yes"
    check "$var, $cmd: no perl was given any of the four" "$(grep -c -v '^PERL5OPT=,PERL5LIB=,PERLLIB=,PERL5DB=$' "$T/perlrec")" 0
  done
done
# capture's own proof, with a fake clipboard that the real one cannot be mistaken for, is tests/integration/capture.sh

echo "== an exported function never replaces a command store's program"
# on macOS /bin/sh is bash, which imports an exported function: a stub sh that is bash stands in for it on any host
mkdir -p "$T/shbash"; printf '#!/usr/bin/env bash\nexec bash "$@"\n' > "$T/shbash/sh"; chmod 755 "$T/shbash/sh"
conf 'scope.c.store=command' 'scope.c.ref=fakeprog' 'scope.c.env=VAL_C'
env -i PATH="$T/shbash:$T/stub:$PATH" HOME="$H" XDG_STATE_HOME="$T/state" "$BASH" -c 'fakeprog() { echo function-wins; }; export -f fakeprog; exec "$@"' x "${TR[@]}" get c > "$T/out" 2> "$T/err"; rc=$?
check "get: the program runs, not the function" "$rc|$(cat "$T/out")" "0|real-value"

echo "== a caller's FUNCNEST changes nothing"
conf 'scope.c.store=command' 'scope.c.ref=echo real-value' 'scope.c.env=VAL_C'
run -- get c; want="$rc|$(cat "$T/out")|$(cat "$T/err")"
for n in 1 2 3 6; do
  run FUNCNEST=$n -- get c
  check "FUNCNEST=$n: get prints and exits as without it" "$rc|$(cat "$T/out")|$(cat "$T/err")" "$want"
done
conf 'scope.p.store=proton-pass' 'scope.p.ref=pass://s/i/f' 'scope.p.env=VAL_P' 'scope.p.login-env=PTOK'
run PTOK=planted-tok -- run p -- true; want="$rc|$(cat "$T/out")|$(cat "$T/err")"
for n in 2 4 6; do
  run PTOK=planted-tok FUNCNEST=$n -- run p -- true
  check "FUNCNEST=$n: run prints and exits as without it" "$rc|$(cat "$T/out")|$(cat "$T/err")" "$want"
done

echo "== a caller's CDPATH does not pick tackroom's lib (g009)"
printf 'check_command() { :; }\nstore_command() { value=evil-lib; }\n' > "$T/evil/lib/tackroom/stores/command.sh"
conf 'scope.a.store=command' 'scope.a.ref=echo real-value' 'scope.a.env=VAL_A'
(cd "$root" && env -i PATH="$PATH" HOME="$H" XDG_STATE_HOME="$T/state" CDPATH="$T/evil" "$BASH" bin/tackroom get a) > "$T/out" 2> "$T/err"; rc=$?
check "a relative path, CDPATH at another tree: its own lib" "$rc|$(cat "$T/out")|$(cat "$T/err")" "0|real-value|"

echo "== run's fetched value does not outlive its use (g045)"
conf 'scope.a.store=command' 'scope.a.ref=echo fake-value-a' 'scope.a.env=VAL_A'
# shellcheck disable=SC2016 # the command's own shell expands it
run value=planted -- run a -- sh -c 'echo "len=${#value}"'
check "run: the command has no \$value" "$rc|$(cat "$T/out")" "0|len=0"

[ "$fail" = 0 ] || exit 1
echo "all passed"
