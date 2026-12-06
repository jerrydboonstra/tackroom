#!/usr/bin/env bash
# No perl one-liner in lib/: perl lives in lib/tackroom/*.pl files, each with strict and warnings on, so CI can check them.
# Usage: tests/unit/perl-inline.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
# `perl -e`, and `perl -M<module> ... -e`, anywhere under lib/
inline=$(grep -rn -E 'perl([[:space:]]+-M[^[:space:]]+)*[[:space:]]+-e([[:space:]]|$)' "$root/lib" 2>/dev/null | sed "s|^$root/||")
check "no perl -e in lib/" "$inline" ""
n=0 bad=
for f in "$root"/lib/tackroom/*.pl; do
  [ -f "$f" ] || continue
  n=$((n + 1))
  grep -q -x 'use strict;' "$f" && grep -q -x 'use warnings;' "$f" || bad="$bad ${f##*/}"
done
check "the perl files are there" "$n" 2
check "each has use strict and use warnings" "$bad" ""
exit $fail
