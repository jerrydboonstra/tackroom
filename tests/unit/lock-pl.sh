#!/usr/bin/env bash
# lib/tackroom/lock.pl: takes an exclusive flock on fd 5 (or the fd it is given), waiting up to <seconds>; exit 0 when it has it, 1 when another
# holder keeps it past the wait, 2 when fd 5 is not open. Usage: tests/unit/lock-pl.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d) || exit 1
holder=
trap '[ -z "$holder" ] || kill "$holder" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
pl=$root/lib/tackroom/lock.pl
: > "$T/lock"
check "a free lock: exit 0" "$( (perl "$pl" 1 5>> "$T/lock") > /dev/null 2>&1; echo $?)" 0
check "a lock on fd 8, named: exit 0, and fd 5 is not needed" "$( (exec 5>&-; perl "$pl" 1 8 8>> "$T/lock") > /dev/null 2>&1; echo $?)" 0
check "no fd 5: exit 2" "$( (exec 5>&-; perl "$pl" 1) > /dev/null 2>&1; echo $?)" 2
# another holder keeps it for 5 seconds; the wait is 1 second, so lock.pl gives up after 1 to 2 seconds (whole seconds)
perl -MFcntl=:flock -e 'open(my $h, ">>", $ARGV[0]) or die; flock($h, LOCK_EX) or die; print "held\n"; $| = 1; sleep 5' "$T/lock" > "$T/held" &
holder=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$T/held" ] && break; sleep 1; done
ms() { perl -MTime::HiRes=time -e 'printf "%d", time * 1000'; }
start=$(ms)
check "a held lock: exit 1" "$( (perl "$pl" 1 5>> "$T/lock") > /dev/null 2>&1; echo $?)" 1
took=$(($(ms) - start))
check "it waited its second before giving up" "$([ "$took" -ge 900 ] && echo yes)" yes
check "it gave up within 3 seconds" "$([ "$took" -le 3000 ] && echo yes)" yes
wait "$holder" 2>/dev/null; holder=
check "once the holder is gone: exit 0" "$( (perl "$pl" 1 5>> "$T/lock") > /dev/null 2>&1; echo $?)" 0
exit $fail
