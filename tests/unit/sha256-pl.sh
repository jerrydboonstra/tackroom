#!/usr/bin/env bash
# lib/tackroom/sha256.pl: the SHA-256 of stdin in hex, or its first <length> hex digits.
# Usage: tests/unit/sha256-pl.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
pl=$root/lib/tackroom/sha256.pl
check "abc" "$(printf 'abc' | perl "$pl" 2>&1)" ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
check "abc, first 16" "$(printf 'abc' | perl "$pl" 16 2>&1)" ba7816bf8f01cfea
check "nothing" "$(printf '' | perl "$pl" 2>&1)" e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
# e-acute and a newline, as bytes: its SHA-256, from shasum -a 256
check "bytes, not characters" "$(printf '\303\251\n' | perl "$pl" 2>&1)" edd3a863872a04239eb29ad4bc12fc892b3d4ae57cc7e786a3697816f8e141c2
# a length that isn't 1 to 64 prints nothing and exits 2
for n in 0 65 x 016; do
  check "length $n is refused" "$(printf 'abc' | perl "$pl" "$n" 2>&1; echo "|$?")" "|2"
done
exit $fail
