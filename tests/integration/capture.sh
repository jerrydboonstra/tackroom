#!/usr/bin/env bash
# `tackroom capture`: the token alone out of a copied token block, onto the clipboard, and cleared later. pbpaste, pbcopy,
# uname, shasum and sleep are stubs on PATH that keep the clipboard in a file of this test's: the real clipboard is never
# touched. tests/fixtures/token-block.txt is the sample block: this is also its contract test.
# Usage: tests/integration/capture.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d)
# a clearing helper still alive (a failed case) and its sleep are ended before the folder they write to goes
# shellcheck disable=SC2016 # expanded when the trap runs
trap 'kill $(cat "$T/rec/helpers" "$T/rec/sleeps" 2>/dev/null) 2>/dev/null; rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
# capture runs pbpaste, pbcopy and shasum from /usr/bin: a copy of this tree, with that folder the stubs' own, is run
program=$T/tree/bin/tackroom # bash-only: capture is run from a copy of this tree
mkdir -p "$T/tree"; cp -R "$root/bin" "$root/lib" "$T/tree/" # bash-only: a copy of the bash tree
# cap_src: capture.sh with the stubs' folder where the shipped one has /usr/bin; every copy below starts from it
cap_src=$T/capture.sh
sed "s|^tk_cap_bin=/usr/bin\$|tk_cap_bin=$T/bin|" "$root/lib/tackroom/capture.sh" > "$cap_src" # bash-only: the stubs' folder
# guard_tree <capture.sh>: stops the whole test (exit 1) unless (the slowed copy's own pause line aside) that copy reaches the clipboard and shasum only through the
# stubs' folder: tk_cap_bin is the stubs' folder, and no /usr/bin program (pbpaste and pbcopy included) is named anywhere
guard_tree() {
  [ "$(grep -c "^tk_cap_bin=$T/bin\$" "$1")" = 1 ] || { echo "FAIL $1: the stubs' folder did not go in"; exit 1; }
  [ "$(grep -v '^  ( [^ ]*sleep 0\.5$' "$1" | grep -c '/usr/bin')" = 0 ] || { echo "FAIL $1: it names a /usr/bin program: the real clipboard could be reached"; exit 1; }
}
guard_tree "$cap_src"
cp "$cap_src" "$T/tree/lib/tackroom/capture.sh"
sample=$root/tests/fixtures/token-block.txt
token='pst_fakeFAKE0000::fakeFAKEfakeFAKE0000'
CLIP=$T/clipboard REC=$T/rec # the trap above names $T/rec
mkdir -p "$T/bin" "$T/home" "$T/tmp" "$T/state" "$REC"

# each stub notes its arguments and environment, so the test can look for the token in them
# stub <name> <body>
# shellcheck disable=SC2016 # the stub's lines are meant as they are
stub() { printf '#!/bin/sh\n{ echo "%s $*"; /usr/bin/env; } >> "$REC/started"\n%s\n' "$1" "$2" > "$T/bin/$1"; chmod +x "$T/bin/$1"; }
# shellcheck disable=SC2016 # the stubs' bodies are meant as they are
{
stub uname 'echo "${FAKE_OS:-Darwin}"'
printf '#!/bin/sh\nexec /usr/bin/env "$@"\n' > "$T/bin/env"; chmod +x "$T/bin/env" # not a logging stub: they run env
stub pbpaste '[ -z "${PASTE_FAILS-}" ] || exit 1; cat "$CLIP"'
stub pbcopy '[ -z "${COPY_FAILS-}" ] || exit 1; cat > "$CLIP"'
real_sum=$(command -v shasum) && real_sum="$real_sum -a 256" || real_sum=$(command -v sha256sum)
stub shasum "[ -z \"\${SUM_FAILS-}\" ] || exit 1; shift 2; exec $real_sum"
# the clearing helper's sleep: notes the helper's pid and the delay asked for; the default delay is not waited out
stub sleep "echo \"\$PPID\" > \"\$REC/helper\"; echo \"\$PPID\" >> \"\$REC/helpers\"; echo \"\$\$\" >> \"\$REC/sleeps\"; echo \"\$1\" > \"\$REC/delay\"; [ \"\$1\" != 60 ] || set -- 1; exec $(command -v sleep) \"\$1\""
}
for s in pbpaste pbcopy uname; do
  [ "$(PATH="$T/bin:$PATH" command -v $s)" = "$T/bin/$s" ] || { echo "FAIL the $s stub is not first on PATH"; exit 1; }
done

# capture [variable=value]... [-- argument...]: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
capture() {
  local vars=()
  while [ $# -gt 0 ] && [ "$1" != -- ]; do vars+=("$1"); shift; done
  [ $# -eq 0 ] || shift
  rm -f "$REC/helper" "$REC/delay"
  env -i PATH="$T/bin:$PATH" HOME="$T/home" TMPDIR="$T/tmp" XDG_STATE_HOME="$T/state" CLIP="$CLIP" REC="$REC" \
    ${vars[@]+"${vars[@]}"} "$BASH" "$program" capture "$@" > "$T/out" 2> "$T/err"; rc=$?
}
out() { cat "$T/out"; }
err() { cat "$T/err"; }
held() { cmp -s "$CLIP" <(printf '%s' "$1") && echo yes || echo "no: $(cat "$CLIP")"; }
# helper_pid: waits for the clearing helper to reach its sleep
helper_pid() { local _; for _ in $(seq 100); do [ -s "$REC/helper" ] && break; command sleep 0.05; done; cat "$REC/helper" 2>/dev/null; }
# helper_done: waits for the clearing helper to end; a helper that doesn't, or never started, fails the test
# sets: fail
helper_done() {
  local p _
  p=$(helper_pid)
  if [ -n "$p" ]; then for _ in $(seq 200); do kill -0 "$p" 2>/dev/null || return 0; command sleep 0.05; done; fi
  echo "FAIL the clearing helper ${p:-never reached its sleep} did not end"; fail=1; return 1
}
files() { find "$T/tmp" "$T/state" "$T/home" | sort; }

echo "== the sample block (the contract test)"
# contract <block file>: capture takes exactly the sample's token from it
contract() { cp "$1" "$CLIP"; capture TACKROOM_CAPTURE_CLEAR_SECONDS=3; [ "$rc" = 0 ] && [ "$(held "$token")" = yes ]; }
check "the sample block gives its token" "$(contract "$sample" && echo yes)" yes
check "the line, with no token text" "$(out)|$(err)" "tackroom: token captured (${#token} characters); the clipboard clears in 3 seconds|"
helper_done
for edit in 's/PROTON_PASS_PERSONAL_ACCESS_TOKEN=/PROTON_PASS_TOKEN=/' 's/ACCESS_TOKEN="\([^"]*\)"/ACCESS_TOKEN=\1/' 's/pst_/pat_/' 's/::/:/'; do
  sed "$edit" "$sample" > "$T/edited"
  check "the token line changed by $edit fails the contract" "$(! cmp -s "$sample" "$T/edited" && ! contract "$T/edited" && echo yes)" yes
done

echo "== one token"
cp "$sample" "$CLIP"; before=$(files)
capture
check "the default delay is said and used" "$rc|$(out)" "0|tackroom: token captured (${#token} characters); the clipboard clears in 60 seconds"
helper_done; check "the delay asked of sleep" "$(cat "$REC/delay")" 60
check "no new file under TMPDIR, the state folder or HOME" "$(files)" "$before"
for bad in '' 2x -1 ' 3'; do
  cp "$sample" "$CLIP"; capture "TACKROOM_CAPTURE_CLEAR_SECONDS=$bad"; helper_done
  check "a delay of '$bad' is 60" "$rc|$(cat "$REC/delay")" "0|60"
done

echo "== none, or more than one"
# refused <name> <block> <line>: exit 1, the line, the clipboard byte for byte as it was, and no helper
refused() {
  printf '%s' "$2" > "$CLIP"; cp "$CLIP" "$T/was"
  capture TACKROOM_CAPTURE_CLEAR_SECONDS=1
  check "$1" "$rc|$(out)|$(err)|$(cmp -s "$T/was" "$CLIP" && echo same)|$(cat "$REC/delay" 2>/dev/null)" "1||tackroom: capture: $3|same|"
}
line="PROTON_PASS_PERSONAL_ACCESS_TOKEN=\"$token\""
refused "an empty clipboard" '' "no token found"
refused "other text, trailing newlines kept" $'hello\n\n\n' "no token found"
refused "a token shape under another name" "OTHER=\"$token\""$'\n' "no token found"
refused "a longer name ending the same" "X$line" "no token found"
refused "a value with a space" 'PROTON_PASS_PERSONAL_ACCESS_TOKEN="pst_a b::c"' "no token found"
refused "two tokens on two lines" "$line"$'\n'"$line"$'\n' "more than one token found"
refused "two tokens on one line" "$line $line" "more than one token found"
cp "$sample" "$CLIP"; printf 'OTHER="pst_other::other"\n' >> "$CLIP"
capture TACKROOM_CAPTURE_CLEAR_SECONDS=3
check "a token shape elsewhere does not count" "$rc|$(held "$token")" "0|yes"
helper_done

echo "== the clearing helper"
cp "$sample" "$CLIP"; start=$SECONDS
said=$(env -i PATH="$T/bin:$PATH" HOME="$T/home" CLIP="$CLIP" REC="$REC" TACKROOM_CAPTURE_CLEAR_SECONDS=6 "$BASH" "$program" capture 2>&1)
check "capture returns at once, its output closed" "$([ $((SECONDS - start)) -lt 5 ] && echo yes)|${said%% (*}" "yes|tackroom: token captured"
helper_done # waited out: killing it would leave its sleep behind
cp "$sample" "$CLIP"; capture TACKROOM_CAPTURE_CLEAR_SECONDS=3
check "the token is there before the delay" "$(held "$token")" yes
helper_done
check "and the clipboard is empty after it" "$rc|$(wc -c < "$CLIP" | tr -d ' ')" "0|0"
cp "$sample" "$CLIP"; capture TACKROOM_CAPTURE_CLEAR_SECONDS=4
helper_pid > /dev/null; printf 'something else' > "$CLIP"
helper_done
check "what was copied in between stays" "$(held 'something else')" yes
# a closed terminal sends HUP to the helper's own shell, not only its sleep: it must still clear the token (g097)
cp "$sample" "$CLIP"; capture TACKROOM_CAPTURE_CLEAR_SECONDS=3
p=$(helper_pid); kill -HUP "$p" 2>/dev/null; command sleep 0.5
check "a HUP to the helper's shell does not end it" "$(kill -0 "$p" 2>/dev/null && echo alive)" alive
helper_done
check "and it still clears the token after the delay" "$rc|$(wc -c < "$CLIP" | tr -d ' ')" "0|0"
# a closed terminal can hang up the moment capture returns, before the helper has run a line: HUP is ignored from the
# fork. The helper shares capture's process group, so a group of its own (set -m) lets the HUP reach it at once. A copy of
# the tree pauses the helper for half a second before its first line, so the HUP always comes before it.
# hup_at_once: prints the bytes left on the clipboard once the helper has had time to clear it, then capture's status
hup_at_once() {
  local pid rc _
  cp "$sample" "$CLIP"; rm -f "$REC/helper"
  set -m
  env -i PATH="$T/bin:$PATH" HOME="$T/home" CLIP="$CLIP" REC="$REC" TACKROOM_CAPTURE_CLEAR_SECONDS=1 \
    "$BASH" "$T/slow/bin/tackroom" capture > /dev/null 2>&1 & # bash-only: the slowed copy
  pid=$!
  set +m
  wait "$pid"; rc=$?
  kill -HUP -- "-$pid" 2>/dev/null
  for _ in $(seq 60); do [ -s "$CLIP" ] || break; command sleep 0.05; done
  echo "$(wc -c < "$CLIP" | tr -d ' ')|$rc"
  kill -KILL -- "-$pid" 2>/dev/null
}
rm -rf "$T/slow"; mkdir -p "$T/slow"; cp -R "$root/bin" "$root/lib" "$T/slow/"  # bash-only: a pause planted in a copy of the bash tree
sed "s|^  ($|  ( $(command -v sleep) 0.5|" "$cap_src" > "$T/slow/lib/tackroom/capture.sh"  # bash-only: the pause
guard_tree "$T/slow/lib/tackroom/capture.sh"
check "the pause went in" "$(grep -c '^  ( .*sleep 0.5$' "$T/slow/lib/tackroom/capture.sh")" 1
lost=0; for _ in 1 2; do [ "$(hup_at_once)" = "0|0" ] || lost=$((lost + 1)); done
check "a HUP as soon as capture returns: the token is cleared every time" "$lost" 0

echo "== the token and the block stay in tackroom's own memory"
rm -f "$REC/started"; cp "$sample" "$CLIP"
capture TACKROOM_CAPTURE_CLEAR_SECONDS=3 tk_token=x tk_block=x token=x block=x
p=$(helper_pid)
if [ -r "/proc/$p/environ" ]; then seen=$(cat "/proc/$p/cmdline" "/proc/$p/environ" | tr '\0' ' '); else seen=$(ps -Eww -o command= -p "$p"); fi
# macOS shows no environment of its own /bin/bash: the helper's arguments are read everywhere, and what it exports is
# also in its sleep's environment, which the next check reads
check "the helper was looked at" "$([[ $seen == *"tackroom capture"* ]] && echo yes)" yes
check "and holds no token" "$(printf '%s' "$seen" | grep -c fakeFAKE)" 0
check "its sleep's environment was noted" "$(grep -c '^sleep 3$' "$REC/started")" 1
helper_done
check "no program was given the token, even through names the caller exported" "$rc|$(grep -c fakeFAKE "$REC/started")|$(grep -c '^pbcopy' "$REC/started")" "0|0|2"
check "stdout and stderr hold no part of the block" "$(cat "$T/out" "$T/err" | grep -c -E 'fake|pst_|PROTON|pass-cli|"fs"')" 0
# the helper is a copy of capture's shell: the token and the block are dropped before it is made (g096). A copy of the
# tree has the helper write its shell variables before it sleeps; the shipped helper writes nothing.
rm -rf "$T/tree"; mkdir -p "$T/tree"; cp -R "$root/bin" "$root/lib" "$T/tree/"  # bash-only: a probe planted in a copy of the bash tree
# shellcheck disable=SC2016 # the probe's text is meant as it is
sed 's|^\(    sleep "\$tk_delay"\)$|    set > "$REC/dump"; \1|' "$cap_src" > "$T/tree/lib/tackroom/capture.sh"  # bash-only: the probe
guard_tree "$T/tree/lib/tackroom/capture.sh"
# shellcheck disable=SC2016 # the probe's text is meant as it is
check "the probe went in" "$(grep -c 'set > "$REC/dump"' "$T/tree/lib/tackroom/capture.sh")" 1
cp "$sample" "$CLIP"; rm -f "$REC/dump"
program=$T/tree/bin/tackroom capture TACKROOM_CAPTURE_CLEAR_SECONDS=3 # bash-only: the probed copy
helper_pid > /dev/null
check "the helper's shell variables were written" "$(grep -c '^tk_sum=' "$REC/dump" 2>/dev/null)" 1
check "and none holds the token or the block" "$(grep -c -E 'fakeFAKE|fake-session' "$REC/dump" 2>/dev/null)" 0
helper_done

echo "== macOS's shasum is a perl script: none of the caller's perl inputs reach it (tackroom-env-inputs)"
# a stub shasum in perl that notes the four inputs it was given, then hashes its stdin; the same stub for the helper's sum
perl_bin=$(command -v perl)
cat > "$T/bin/shasum" <<PL
#!$perl_bin
open my \$o, '>>', "\$ENV{REC}/perlenv" or die;
print \$o join(',', map { "\$_=" . (defined \$ENV{\$_} ? \$ENV{\$_} : '') } qw(PERL5OPT PERL5LIB PERLLIB PERL5DB)), "\n";
close \$o;
use Digest::SHA qw(sha256_hex);
local \$/; my \$in = <STDIN>; \$in = '' unless defined \$in;
print sha256_hex(\$in), "  -\n";
PL
chmod 755 "$T/bin/shasum"
for var in PERL5OPT PERL5LIB PERLLIB PERL5DB; do
  cp "$sample" "$CLIP"; : > "$REC/perlenv"
  planted=planted-$var; [ "$var" != PERL5OPT ] || planted=-w # a real perl option, so it would act if it got through
  capture TACKROOM_CAPTURE_CLEAR_SECONDS=1 "$var=$planted"
  check "$var: extraction, hashing and copying succeeded" "$rc|$(held "$token")" "0|yes"
  helper_done
  check "$var: the clipboard was cleared" "$(wc -c < "$CLIP" | tr -d ' ')" 0
  check "$var: the perl shasum ran for the sum and for the helper, and held none of the four" "$(wc -l < "$REC/perlenv" | tr -d ' ')|$(grep -c -v '^PERL5OPT=,PERL5LIB=,PERLLIB=,PERL5DB=$' "$REC/perlenv")" "2|0"
done
shasum_stub_back() { stub shasum "[ -z \"\${SUM_FAILS-}\" ] || exit 1; shift 2; exec $real_sum"; }
shasum_stub_back

echo "== a program of the same name earlier on PATH never runs, each tried alone"
# the programs capture runs by absolute path (the helper and its sum included): a stub of one name first on PATH, which
# notes that it ran. uname and sleep are the stubs' own, run by name on purpose.
mkdir -p "$T/hostile"
for p in pbpaste pbcopy shasum env perl; do
  rm -f "$T/hostile/"* "$REC/hostile"
  printf '#!/bin/sh\necho %s >> "%s/hostile"\ncat\n' "$p" "$REC" > "$T/hostile/$p"; chmod 755 "$T/hostile/$p"
  cp "$sample" "$CLIP"
  capture TACKROOM_CAPTURE_CLEAR_SECONDS=1 PATH="$T/hostile:$T/bin:$PATH"
  helper_done
  check "$p on PATH: capture succeeded, the clipboard cleared, and it never ran" "$rc|$(wc -c < "$CLIP" | tr -d ' ')|$(cat "$REC/hostile" 2>/dev/null | wc -l | tr -d ' ')" "0|0|0"
done

echo "== this test cannot reach the real clipboard"
# a copy that also calls /usr/bin/pbpaste directly: the guard stops the test (exit 1) before anything runs it
# shellcheck disable=SC2016 # the planted line is meant as it is
{ cat "$cap_src"; printf '%s\n' '/usr/bin/pbpaste > "$REC/real-pbpaste-ran"'; } > "$T/planted.sh" # bash-only: a planted direct call
rm -f "$REC/real-pbpaste-ran"
planted_out=$( (guard_tree "$T/planted.sh") 2>&1 ); planted_rc=$?
check "a planted direct /usr/bin/pbpaste call stops the test before it runs" "$planted_rc|$(printf %s "$planted_out" | grep -c 'names a /usr/bin program')|$([ -e "$REC/real-pbpaste-ran" ] && echo 1 || echo 0)" "1|1|0"
check "the stubs' folder is the one capture uses" "$(grep -c "^tk_cap_bin=$T/bin\$" "$T/tree/lib/tackroom/capture.sh")" 1

echo "== refusals"
cp "$sample" "$CLIP"
capture FAKE_OS=Linux
check "not on macOS: one line, and the clipboard is not read" "$rc|$(err)|$(held "$(cat "$sample")"$'\n')" "1|tackroom: capture: only on macOS|yes"
capture PASTE_FAILS=1
check "a clipboard that cannot be read" "$rc|$(err)" "1|tackroom: capture: the clipboard could not be read"
capture SUM_FAILS=1
check "a token that cannot be summed: refused, and nothing copied (g095)" "$rc|$(out)|$(err)|$(held "$(cat "$sample")"$'\n')|$(cat "$REC/delay" 2>/dev/null)" "1||tackroom: capture: the token could not be summed|yes|"
capture COPY_FAILS=1
check "a clipboard that cannot be written" "$rc|$(out)|$(err)|$(cat "$REC/delay" 2>/dev/null)" "1||tackroom: capture: the clipboard could not be written|"
capture -- extra
check "an argument gets the usage line" "$rc|$(cut -d' ' -f1-3 "$T/err")" "1|tackroom: usage: tackroom"
exit $fail
