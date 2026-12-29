#!/usr/bin/env bash
# Tests for `tackroom run`: scopes resolved before anything starts, each value in its variable, the masking filter on
# stdout and stderr, and the command's exit code. Same harness as get.sh. Usage: tests/integration/run.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; CONF=$H/.config/tackroom/config; STARTED=$T/started
mkdir -p "$T/tmp" "$H/.config/tackroom"
conf() { rm -f "$STARTED"; printf '%s\n' "$@" > "$CONF"; chmod 600 "$CONF"; }
# scope <name> <env> <value file>: the three config lines of a command scope whose value is the file's text
scope() { printf 'scope.%s.store=command\nscope.%s.ref=cat "%s"\nscope.%s.env=%s\n' "$1" "$1" "$3" "$1" "$2"; }
# run <tackroom arguments>...: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
run() { env -i PATH="$PATH" HOME="$H" TMPDIR="$T/tmp" STARTED="$STARTED" "${TR[@]}" "$@" > "$T/out" 2> "$T/err"; rc=$?; }
same() { printf '%s' "$2" | cmp -s - "$1" && echo yes || echo "no: $(cat "$1")"; }
started() { [ -e "$STARTED" ] && echo started || echo not-started; }
# errs <name> <store> <scope>: exit 1, one line of the error shape, nothing on stdout, command not started
errs() {
  check "$1: exit 1, nothing on stdout, command not started" "$rc|$(same "$T/out" "")|$(started)" "1|yes|not-started"
  check "$1: one line naming the store and the scope" "$(wc -l < "$T/err" | tr -d ' ')|$(grep -c -E "^tackroom: store $2 scope $3: [^:]+\$" "$T/err")" "1|1"
}
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
mark='echo > "$STARTED"'

# fake values; the second holds what regex, awk, sed, shell and printf each treat as special
printf 'fake-alpha-value\n' > "$T/a"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
special='p.*[x]^$(y)|?+{2}\n\1&%s "q" '\''r'\'' \\ /'
printf '%s\n' "$special" > "$T/b"
printf 'abcdXY\n' > "$T/c"; printf 'XYefgh\n' > "$T/d"
printf 'two\nlines\n' > "$T/n"

echo "== the command sees each value"
conf "$(scope one ONE "$T/a")" "$(scope two TWO_B "$T/b")"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run run one,two -- sh -c 'printf %s "$ONE" > "$STARTED"; printf %s "$TWO_B" > "$STARTED.2"'
check "exit 0" "$rc" 0
check "the first value, in its variable" "$(same "$STARTED" fake-alpha-value)" yes
check "the second value, exact" "$(same "$STARTED.2" "$special")" yes
# run from a folder named like tackroom: its path is then in PWD's value, which is no variable of tackroom's
mkdir -p "$T/tackroom-x"; cd "$T/tackroom-x" || exit 1
# names only, never values: a name of tackroom's own starts with tk_ or holds mask or tackroom, in any case. ONE, the
# scope's variable, is the one name wanted back, so a list that never came is not a pass
run run one -- sh -c 'awk "BEGIN { for (n in ENVIRON) print n }" | grep -i -E "^ONE\$|^tk_|mask|tackroom" ; true'
cd "$root" || exit 1
check "the command gets no variable of tackroom's own" "$(same "$T/out" $'ONE\n')" yes
conf "$(scope one value "$T/a")" "$(scope two ref "$T/b")"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run run one,two -- sh -c 'test "$value" = fake-alpha-value && test "$ref" != "" && echo both'
check "variables named like tackroom's own still arrive" "$rc|$(same "$T/out" $'both\n')" "0|yes"

echo "== a caller's allexport: nothing of tackroom's reaches a program it starts"
# bash turns allexport on from an exported SHELLOPTS. Each ref writes down the environment it was given; fake values.
# aexp <tackroom arguments>...: as run, with that on
# sets: rc
aexp() { env -i PATH="$PATH" HOME="$H" TMPDIR="$T/tmp" SHELLOPTS=allexport "${TR[@]}" "$@" > "$T/out" 2> "$T/err"; rc=$?; }
# given <file of env output>: the names of tackroom's own in it
given() { sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*/\1/p' "$1" | grep -E '^(tk_.*|TK_.*|value|config|store|ref|env|login_env|has_store|has_ref|any|lib|list|replacement|lower|upper|digits)$' | sort | tr '\n' ' '; }
# without this, a bash that ignored SHELLOPTS would pass every check below
check "this bash takes allexport from SHELLOPTS" "$(env -i SHELLOPTS=allexport "$BASH" -c 'case $- in *a*) echo yes ;; esac')" yes
conf "$(scope one ONE "$T/a")" 'scope.two.store=command' 'scope.two.ref=env > second.env; echo fake-beta' 'scope.two.env=TWO'
rm -f "$H/second.env"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
aexp run one,two -- sh -c 'env > "$1"' sh "$T/command.env"
check "run: exit 0" "$rc" 0
check "the second store program has its environment written" "$(grep -c '^PATH=' "$H/second.env")" 1
check "it holds no name of tackroom's" "$(given "$H/second.env")" ""
check "it holds the first scope's value under no name" "$(grep -c -F fake-alpha-value "$H/second.env")" 0
check "the command given to run holds no name of tackroom's" "$(given "$T/command.env")" ""
conf 'scope.two.store=command' 'scope.two.ref=env > got.env; echo fake-beta'
rm -f "$H/got.env"; aexp get two
check "get: exit 0, the value" "$rc|$(same "$T/out" $'fake-beta\n')" "0|yes"
check "get: the store program has its environment written" "$(grep -c '^PATH=' "$H/got.env")" 1
check "get: it holds no name of tackroom's" "$(given "$H/got.env")" ""

echo "== no value in the passed-through output"
conf "$(scope one ONE "$T/a")" "$(scope two TWO_B "$T/b")"
# printf, never echo, for a value: some sh's echo rewrites the backslashes in it, and then it is another string
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run run one,two -- sh -c 'printf "a=%s;b=%s.\n" "$ONE" "$TWO_B"; printf "%s%s%s\n" "$ONE" "$ONE" "$TWO_B"; printf "e %s %s\n" "$ONE" "$TWO_B" >&2'
check "stdout masked" "$(same "$T/out" $'a=***;b=***.\n***\n')" yes
check "stderr masked" "$(same "$T/err" $'e *** ***\n')" yes
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run run one -- sh -c 'printf "no newline %s" "$ONE"; printf "err %s" "$ONE" >&2'
check "a last line with no newline stays so, masked" "$(same "$T/out" 'no newline ***')|$(same "$T/err" 'err ***')" "yes|yes"
run run one -- sh -c 'printf "x\n\n  y  \n"'
check "other output is passed as it is" "$(same "$T/out" $'x\n\n  y  \n')" yes
run run one -- true
check "no output stays no output" "$(same "$T/out" "")|$(same "$T/err" "")" "yes|yes"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run run one -- sh -c 'printf "\377\376 %s\n" "$ONE"'
check "bytes that are not text in any locale pass, masked" "$(same "$T/out" $'\377\376 ***\n')" yes
conf "$(scope c C "$T/c")" "$(scope d D "$T/d")"
run run c,d -- sh -c 'echo "<abcdXYefgh>"'
check "two values that overlap are both gone" "$(same "$T/out" $'<***>\n')" yes
printf 'abc\n' > "$T/short"; printf 'abcabcdef\n' > "$T/long"
conf "$(scope s S "$T/short")" "$(scope l L "$T/long")"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run run s,l -- sh -c 'echo "$L $S abcab"'
check "a value inside another value" "$(same "$T/out" $'*** *** ***ab\n')" yes
# a value that overlaps itself: each match starts one character after the last began, so none is skipped
printf 'abab\n' > "$T/ab"; conf "$(scope ab AB "$T/ab")"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run run ab -- sh -c 'echo "${AB}ab"'
check "a value that overlaps itself (abab in ababab)" "$(same "$T/out" $'***\n')" yes
# a match that starts on the very next character: abab only overlaps two apart, so from = s + 2 passes it but not this
printf 'aaa\n' > "$T/aaa"; conf "$(scope aaa AAA "$T/aaa")"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run run aaa -- sh -c 'echo "${AAA}a"'
check "a value that overlaps itself one character on (aaa in aaaa)" "$(same "$T/out" $'***\n')" yes
# one long line that holds a value, as minified JSON can be: masked a stretch at a time, it takes about as long as one
# without a value. Rebuilt a character at a time it took over 30 s on a Mac at this length; the limit leaves slow
# runners room
conf "$(scope one ONE "$T/a")"
long_at=$(date +%s)
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run run one -- awk 'BEGIN { s = "x"; while (length(s) < 640000) s = s s; printf "%s%s\n", substr(s, 1, 640000), ENVIRON["ONE"] }'
long_took=$(($(date +%s) - long_at))
check "a 640 KB line that holds a value: masked" "$rc|$(wc -c < "$T/out" | tr -d ' ')|$(tail -c 4 "$T/out" | tr -d '\n')|$(grep -c x "$T/out")" "0|640004|***|1"
check "and in under 15 seconds" "$([ "$long_took" -lt 15 ] && echo yes || echo "${long_took}s")" yes

echo "== stdin and arguments go to the command"
conf "$(scope one ONE "$T/a")"
printf 'from the caller\n' | env -i PATH="$PATH" HOME="$H" TMPDIR="$T/tmp" "${TR[@]}" run one -- cat > "$T/out" 2> "$T/err"; rc=$?
check "stdin reaches the command" "$rc|$(same "$T/out" $'from the caller\n')" "0|yes"
run run one -- printf '[%s]' 'a b' '' '*' --
check "arguments pass as given" "$(same "$T/out" '[a b][][*][--]')" yes

echo "== the command's exit code"
for code in 0 7 3 1; do
  run run one -- sh -c "exit $code"
  check "exit $code passes through, with no line of tackroom's" "$rc|$(same "$T/err" "")" "$code|yes"
done
run run one -- sh -c 'kill -TERM $$'
check "a command killed by a signal: 128 and the signal, with no job line from bash" "$rc|$(same "$T/err" "")" "143|yes"
run run one -- no-such-command-xyz
check "a command that is not there: 127" "$rc" 127
check "tackroom writes nothing in the temporary folder" "$(ls -A "$T/tmp")" ""

echo "== a scope that is not set up: exit 3, nothing starts"
for list in absent one,absent absent,one absent,absent; do
  conf "$(scope one ONE "$T/a")"
  run run "$list" -- sh -c "$mark"
  check "$list: exit 3, the one line, not started" "$rc|$(same "$T/err" $'tackroom: scope absent not set up\n')|$(same "$T/out" "")|$(started)" "3|yes|yes|not-started"
done

conf "$(scope one ONE "$T/a")"
run run absent,one,gone -- sh -c "$mark"
check "two scopes not set up: one line, naming the first" "$rc|$(same "$T/err" $'tackroom: scope absent not set up\n')|$(started)" "3|yes|not-started"

echo "== a scope not set up: no store is read"
conf "scope.s.store=command" "scope.s.ref=echo > '$STARTED'; echo v" "scope.s.env=S"
for list in s,absent absent,s; do
  rm -f "$STARTED"; run run "$list" -- true
  check "$list: exit 3, and the set-up scope's store did not run" "$rc|$(started)" "3|not-started"
done

echo "== a name ending in -login is refused"
conf "$(scope one ONE "$T/a")" "$(scope x-login X "$T/a")"
run run one,x-login -- sh -c "$mark"; errs "a reserved name beside a good one" - x-login
conf "$(scope one ONE "$T/a")"
env -i PATH="$PATH" HOME="$H" STARTED="$STARTED" TACKROOM_X_LOGIN_STORE=command TACKROOM_X_LOGIN_REF=true "${TR[@]}" run x-login,one -- sh -c "$mark" > "$T/out" 2> "$T/err"; rc=$?
errs "a reserved name from the environment, listed first" - x-login

echo "== a scope that fails: the error shape"
conf "$(scope one ONE "$T/a")" 'scope.bad.store=command' 'scope.bad.ref=echo fake-alpha-value; exit 3' 'scope.bad.env=BAD'
run run one,bad -- sh -c "$mark"; errs "a failing store" command bad
run run absent,bad -- sh -c "$mark"
check "a failing store beside a scope not set up: exit 3, the line, nothing started" "$rc|$(same "$T/err" $'tackroom: scope absent not set up\n')|$(started)" "3|yes|not-started"
conf 'scope.half.store=command'; run run absent,half -- sh -c "$mark"; errs "a scope set up in part" command half
conf 'scope.noenv.store=command' 'scope.noenv.ref=echo v'; run run noenv -- sh -c "$mark"; errs "a scope with no env key" command noenv
for bad in '' 'A B' 1X 'A=B' 'A;true' tk_x RANDOM UID; do
  conf 'scope.e.store=command' 'scope.e.ref=echo v' "scope.e.env=$bad"
  run run e -- sh -c "$mark"; errs "env name '$bad'" command e
done
conf "$(scope one SAME "$T/a")" "$(scope two SAME "$T/b")"
run run one,two -- sh -c "$mark"; errs "two scopes naming one variable" command two
check "two scopes naming one variable: the words" "$(same "$T/err" $'tackroom: store command scope two: another scope names the same variable\n')" yes
# twice <name> <list>: the refusal of a scope named twice, in its words
twice() {
  run run "$2" -- sh -c "$mark"; errs "$1" command one
  check "$1: the words say so" "$(same "$T/err" $'tackroom: store command scope one: the scope is named twice\n')" yes
}
twice "one scope twice" one,one
conf "$(scope one ONE "$T/a")" "$(scope two TWO "$T/b")"
twice "one scope twice with another between" one,two,one
conf "$(scope one ONE "$T/a")" "$(scope multi MULTI "$T/n")"
run run one,multi -- sh -c "$mark"; errs "a value that holds a newline" command multi
check "a value with a newline: not shown" "$(grep -c lines "$T/err")" 0
run get multi
check "get still gives a value with a newline" "$rc|$(same "$T/out" $'two\nlines\n')" "0|yes"
run run 'one,' -- sh -c "$mark"; errs "an empty name in the list" - '\?'
run run ',one' -- sh -c "$mark"; errs "a leading comma" - '\?'
run run 'one,BAD' -- sh -c "$mark"; errs "a bad name in the list" - BAD

echo "== a reader that stops early"
conf "$(scope one ONE "$T/a")"
# a test runner may start us with SIGPIPE ignored, which a shell cannot undo: perl sets it back, so this case always runs
piped() { perl -e '$SIG{PIPE} = "DEFAULT"; exec @ARGV' env -i PATH="$PATH" HOME="$H" TMPDIR="$T/tmp" "${TR[@]}" "$@"; }
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
piped run one -- sh -c 'exec yes "$ONE"' 2> "$T/err" | head -n 2 > "$T/out"
rc=${PIPESTATUS[0]}
check "head on the output: the command's code (SIGPIPE), masked lines, nothing on stderr" "$rc|$(same "$T/out" $'***\n***\n')|$(same "$T/err" "")" "141|yes|yes"
( trap '' PIPE
  # shellcheck disable=SC2016 # the single-quoted text is meant as it is
  env -i PATH="$PATH" HOME="$H" TMPDIR="$T/tmp" "${TR[@]}" run one -- \
    sh -c 'i=0; while [ $i -lt 2000 ]; do echo "$ONE" 2>/dev/null || exit 9; i=$((i+1)); done' 2> "$T/err" | head -n 1 > "$T/out" )
check "SIGPIPE ignored by the caller: no line but tackroom's one, if any" \
  "$(grep -v -c '^tackroom: ' "$T/err")|$([ "$(grep -c '^tackroom: ' "$T/err")" -le 1 ] && echo at-most-one)|$(grep -c fake-alpha "$T/out" "$T/err" | grep -c ':[1-9]')" "0|at-most-one|0"
check "nothing is left after either" "$(ls -A "$T/tmp")" ""

echo "== a signal to tackroom itself"
conf "$(scope one ONE "$T/a")"
# each reader writes its .done file only when nothing holds its stream any more, what tackroom left behind included
rm -f "$T/out.done" "$T/err.done"
# the command stays until the test releases it, so the signal always finds tackroom waiting; 60 s is its own limit
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
env -i PATH="$PATH" HOME="$H" TMPDIR="$T/tmp" "${TR[@]}" run one -- \
  sh -c 'echo $$ > "$1"; i=0; while [ ! -e "$2" ] && [ $i -lt 600 ]; do sleep 0.1; i=$((i+1)); done' sh "$STARTED" "$T/release" > >(cat > "$T/out"; : > "$T/out.done") 2> >(cat > "$T/err"; : > "$T/err.done") &
pid=$!
for _ in $(seq 600); do [ -s "$STARTED" ] && break; sleep 0.1; done
check "tackroom writes no file of its own while the command runs" "$(ls -A "$T/tmp")" ""
kill -TERM "$pid"; wait "$pid" 2>/dev/null; rc=$?
check "TERM to tackroom: 128 and the signal, nothing left" "$rc|$(ls -A "$T/tmp")" "143|"
command_pid=$(cat "$STARTED")
check "the command is left running, as the README says" "$(kill -0 "$command_pid" 2>/dev/null && echo running)" running
: > "$T/release"
for _ in $(seq 100); do kill -0 "$command_pid" 2>/dev/null || break; sleep 0.1; done
kill "$command_pid" 2>/dev/null
for _ in $(seq 600); do [ -e "$T/out.done" ] && [ -e "$T/err.done" ] && break; sleep 0.1; done
check "all that tackroom left behind has finished" "$([ -e "$T/out.done" ] && [ -e "$T/err.done" ] && echo yes)" yes
check "nothing is printed when the command left behind ends" "$(same "$T/out" "")|$(same "$T/err" "")" "yes|yes"

echo "== a masking filter killed by SIGKILL: tackroom's one line, and no job line from bash"
# Which filter dies is chosen by stream, never by pid order: a stand-in awk first on PATH tells which stream it filters (its
# stdout is the caller's stderr file or not: same device and inode by perl's fstat and stat, which agree on Linux and macOS,
# where /dev/fd/1 does not), waits SHIM_LATE's turn so each launch order can be forced, logs its stream to $T/pids/order,
# writes its own pid to $T/pids/<stream> and becomes the real awk (same pid). The test waits until ps shows the real awk
# under each pid, checks the order seen, and kills the pid of the stream it names.
mkdir -p "$T/shim" "$T/pids"
real_awk=$(command -v awk)
cat > "$T/shim/awk" <<'SHIM'
#!/bin/sh
if perl -e 'my @a=stat(STDOUT); my @b=stat($ARGV[0]); exit !($a[0]==$b[0] && $a[1]==$b[1])' "$SHIM_ERR"; then s=err; else s=out; fi
[ "$s" != "$SHIM_LATE" ] || sleep 0.5
echo "$s" >> "$SHIM_PIDS/order"
echo $$ > "$SHIM_PIDS/$s.tmp" && mv "$SHIM_PIDS/$s.tmp" "$SHIM_PIDS/$s"
exec "$SHIM_REAL" "$@"
SHIM
chmod +x "$T/shim/awk"
conf "$(scope one ONE "$T/a")"
want="tackroom: store - scope -: the masking filter failed, so output was lost"
# a quiet child: it writes to stdout once, then waits for release and writes nothing, so tackroom's line is stderr's only one
for stream in err out; do
  for late in out err; do
    rm -rf "$T/pids"; mkdir "$T/pids"; rm -f "$T/release"
    # shellcheck disable=SC2016 # the single-quoted text is meant as it is
    env -i PATH="$T/shim:$PATH" HOME="$H" TMPDIR="$T/tmp" SHIM_ERR="$T/err" SHIM_PIDS="$T/pids" SHIM_REAL="$real_awk" \
      SHIM_LATE="$late" "${TR[@]}" run one -- \
      sh -c 'echo hello; i=0; while [ ! -e "$1" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i+1)); done' sh "$T/release" > "$T/out" 2> "$T/err" &
    pid=$!
    both=no
    for _ in $(seq 100); do
      if [ -s "$T/pids/out" ] && [ -s "$T/pids/err" ]; then
        # the pid file is written just before exec: wait until each pid is the real awk
        ok=yes
        for s in out err; do
          case $(ps -o args= -p "$(cat "$T/pids/$s")" 2>/dev/null) in "$real_awk"*) ;; *) ok=no ;; esac
        done
        [ "$ok" = no ] || { both=yes; break; }
      fi
      sleep 0.1
    done
    [ "$both" = no ] || [ "$(cat "$T/pids/out")" != "$(cat "$T/pids/err")" ] || both=no
    first=out; [ "$late" = out ] && first=err
    order=$(tr '\n' ' ' < "$T/pids/order" 2>/dev/null)
    killed=no; [ "$both" = no ] || { kill -KILL "$(cat "$T/pids/$stream")" 2>/dev/null && killed=yes; }
    : > "$T/release"
    wait "$pid" 2>/dev/null; rc=$?
    check "the $stream filter killed, the $late filter started last: both filters running as awk, started $first then $late, the kill reached it, exit 1, tackroom's one line and no other" \
      "$both|$order|$killed|$rc|$(same "$T/err" "$want"$'\n')" "yes|$first $late |yes|1|yes"
  done
done
rm -rf "$T/shim" "$T/pids" "$T/release"

echo "== tackroom's own failures"
conf "$(scope one ONE "$T/a")"
# an awk that reads its input and fails: the filter, and nothing else of tackroom, uses awk
mkdir -p "$T/badawk"; printf '#!/bin/sh\ncat >/dev/null\nexit 2\n' > "$T/badawk/awk"; chmod 755 "$T/badawk/awk"
# a filter that is gone before the command ends: writing the end mark to its pipe must not kill tackroom
printf '#!/bin/sh\nexit 2\n' > "$T/awk-gone"; chmod 755 "$T/awk-gone"; mkdir -p "$T/goneawk"; cp "$T/awk-gone" "$T/goneawk/awk"
# no awk at all: refused before the command starts, not found out after it ran (run.sh's command -v awk)
# noawk_path <folder> <PATH>: links into <folder> every program on that PATH but awk, each by its absolute path (a relative PATH
# entry would leave a link that dangles). An empty entry is ".", as the shell reads it; CDPATH is unset for the cd, which
# would otherwise print where it went and spoil the folder's name
noawk_path() {
  local d f dirs
  mkdir -p "$1"
  IFS=: read -r -a dirs <<< "$2"
  for d in "${dirs[@]}"; do
    d=$(unset CDPATH; cd -P -- "${d:-.}" 2>/dev/null && pwd -P) || continue
    for f in "$d"/*; do
      case ${f##*/} in awk | gawk | mawk | nawk | busybox) continue ;; esac
      if [ -f "$f" ] && [ -x "$f" ] && [ ! -e "$1/${f##*/}" ] && [ ! -L "$1/${f##*/}" ]; then ln -s "$f" "$1/${f##*/}"; fi
    done
  done
}
# a relative PATH entry with CDPATH exported: its programs are linked all the same, by absolute path
mkdir -p "$T/rel/tools"; printf '#!/bin/sh\n' > "$T/rel/tools/tk-rel-tool"; chmod 755 "$T/rel/tools/tk-rel-tool"
(cd "$T/rel" && export CDPATH="$T/rel" && noawk_path "$T/noawk-rel" "tools:$PATH")
check "a relative PATH entry with CDPATH exported: its program linked, by absolute path" \
  "$(readlink "$T/noawk-rel/tk-rel-tool")" "$(cd -P "$T/rel/tools" && pwd -P)/tk-rel-tool"
noawk_path "$T/noawk" "$PATH"
dangling=0
for f in "$T/noawk"/*; do [ -e "$f" ] || dangling=$((dangling + 1)); done
missing=
for tool in bash sh env cat find id tr dirname readlink ls stat mktemp rm mkdir; do [ -x "$T/noawk/$tool" ] || missing="$missing $tool"; done
check "the no-awk PATH: no link dangles, no awk, nothing tackroom needs missing" \
  "$dangling|$([ -e "$T/noawk/awk" ] && echo awk)|$missing" "0||"
env -i PATH="$T/noawk" HOME="$H" TMPDIR="$T/tmp" STARTED="$STARTED" "${TR[@]}" run one -- sh -c "$mark" > "$T/out" 2> "$T/err"; rc=$?
check "no awk on PATH: the command is not started" "$rc|$(started)" "1|not-started"
check "no awk on PATH: the error says so" "$(cat "$T/err")" "tackroom: store - scope -: awk, which masks the output, is missing"
# the refusal needs nothing from a store, so no store program runs before it (tackroom-run-awk-check-before-stores)
conf "scope.one.store=command" "scope.one.ref=touch '$T/store-ran'; echo fake-one-value" "scope.one.env=ONE" "scope.zz.store=command" "scope.zz.ref=echo x"
rm -f "$T/store-ran"
env -i PATH="$T/noawk" HOME="$H" TMPDIR="$T/tmp" STARTED="$STARTED" "${TR[@]}" run one -- sh -c "$mark" > "$T/out" 2> "$T/err"; rc=$?
check "no awk on PATH: the store program did not run, the command did not start, exit 1" "$rc|$([ -e "$T/store-ran" ] && echo store-ran || echo store-not-run)|$(started)" "1|store-not-run|not-started"
check "no awk on PATH, a store scope: the same line" "$(cat "$T/err")" "tackroom: store - scope -: awk, which masks the output, is missing"
rm -f "$T/store-ran"
env -i PATH="$T/noawk" HOME="$H" TMPDIR="$T/tmp" STARTED="$STARTED" "${TR[@]}" run one,unset -- sh -c "$mark" > "$T/out" 2> "$T/err"; rc=$?
check "no awk on PATH, one scope not set up: exit 3 comes first, no store ran" "$rc|$([ -e "$T/store-ran" ] && echo store-ran || echo store-not-run)" "3|store-not-run"
for stub in badawk goneawk; do
  env -i PATH="$T/$stub:$PATH" HOME="$H" TMPDIR="$T/tmp" "${TR[@]}" run one -- sleep 1 > "$T/out" 2> "$T/err"; rc=$?
  check "$stub: a filter that fails makes run exit 1 though the command succeeded" "$rc|$(grep -c '^tackroom: .*output was lost$' "$T/err")" "1|1"
done

echo "== the caller's fd 4 reaches the command as it was; the config's own descriptor never does"
conf "$(scope one ONE "$T/a")"
printf 'callers-fd4\n' > "$T/fd4"
# shellcheck disable=SC2016 # expanded by the command run starts
run run one -- sh -c 'cat <&4' 4< "$T/fd4"
check "an open fd 4: the command reads the caller's file through it" "$rc|$(same "$T/out" $'callers-fd4\n')" "0|yes"
# shellcheck disable=SC2016 # expanded by the command run starts
# a subshell: a failed redirection on a special builtin ends a POSIX sh (dash) outright
run run one -- sh -c 'if (: <&4) 2>/dev/null; then echo open; else echo closed; fi' 4<&-
check "a closed fd 4: closed in the command too, so no config reaches it" "$rc|$(same "$T/out" $'closed\n')" "0|yes"

echo "== a caller with stdout or stderr closed"
conf "$(scope one ONE "$T/a")"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
both='echo out $ONE; echo err $ONE >&2; exit 5'
run run one -- sh -c "$both"; check "both open" "$rc|$(same "$T/out" $'out ***\n')|$(same "$T/err" $'err ***\n')" "5|yes|yes"
env -i PATH="$PATH" HOME="$H" "${TR[@]}" run one -- sh -c "$both" > "$T/out" 2>&-; rc=$?
check "stderr closed: stdout as ever, the command's code" "$rc|$(same "$T/out" $'out ***\n')" "5|yes"
# more on stderr than a pipe holds: the command must not meet a broken pipe for it
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
env -i PATH="$PATH" HOME="$H" "${TR[@]}" run one -- \
  sh -c 'i=0; while [ $i -lt 20000 ]; do echo "err $ONE" >&2; i=$((i+1)); done; echo done; exit 5' > "$T/out" 2>&-; rc=$?
check "stderr closed and written to at length: the command runs to its end" "$rc|$(same "$T/out" $'done\n')" "5|yes"
env -i PATH="$PATH" HOME="$H" "${TR[@]}" run one -- sh -c "$both" >&- 2> "$T/err"; rc=$?
check "stdout closed: stderr as ever with no line of bash's, the command's code" "$rc|$(same "$T/err" $'err ***\n')" "5|yes"
env -i PATH="$PATH" HOME="$H" "${TR[@]}" run one -- sh -c "$both" >&- 2>&-; rc=$?
check "both closed: the command's code" "$rc" 5

echo "== a command that ends at once, many times over"
# with named pipes, macOS now and then left a filter waiting for ever; perl's alarm turns a hang into a failure
conf "$(scope one ONE "$T/a")"
bad=0
for _ in $(seq 150); do
  perl -e 'alarm 20; exec @ARGV' env -i PATH="$PATH" HOME="$H" "${TR[@]}" run one -- sh -c 'exit 1' >/dev/null 2>&1
  [ $? -eq 1 ] || { bad=$((bad + 1)); break; }
done
check "150 quick commands each end with their own code" "$bad" 0

echo "== usage"
conf "$(scope one ONE "$T/a")"
for args in 'run' 'run one' 'run one --' 'run one true' 'run -- true'; do
  # shellcheck disable=SC2086 # the words are the arguments
  run $args
  check "tackroom $args: exit 1 with one line" "$rc|$(wc -l < "$T/err" | tr -d ' ')|$(same "$T/out" "")" "1|1|yes"
done
exit $fail
