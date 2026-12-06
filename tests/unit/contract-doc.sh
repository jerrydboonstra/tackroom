#!/usr/bin/env bash
# docs/contract.md against the contract tests: its "contract" block is tests/contract-lines (the codes and fixed lines the
# contract tests assert), and it names no other exit code or tackroom line. README links it. Usage: tests/unit/contract-doc.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
doc=$root/docs/contract.md
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
block=$(sed -n '/^```contract$/,/^```$/p' "$doc" 2>/dev/null | sed '1d;$d')
check "the contract block is the table the contract tests read" "$block" "$(cat "$root/tests/contract-lines")"
for t in contract-get contract-run; do
  check "$t reads the table" "$(grep -q 'tests/contract-lines' "$root/tests/integration/$t.sh" && echo yes)" yes
done
# exit codes named in the text, written "exit N": those of the table, no others
codes=$(grep -o -E 'exits?( code)? [0-9]+' "$doc" 2>/dev/null | grep -o -E '[0-9]+' | sort -un | tr '\n' ' ')
check "exit codes named in the text" "$codes" "$(cut -f1 "$root/tests/contract-lines" | sort -un | tr '\n' ' ')"
# strays <doc>: how many times its text outside the contract block says "tackroom: " other than as a quoted table line
strays() {
  local text line rest n=0
  # shellcheck disable=SC2016 # the single-quoted text is meant as it is
  text=$(sed '/^```contract$/,/^```$/d' "$1" 2>/dev/null)
  while IFS= read -r line; do
    [ -z "$line" ] || text=${text//"\`$line\`"/}
  done < <(cut -f3 "$root/tests/contract-lines")
  # the agent reason is a value tackroom sends to pass-cli, not a line it prints
  # shellcheck disable=SC2016 # the single-quoted text is meant as it is
  text=${text//'`tackroom: scope <scope>`'/}
  rest=$text
  while [[ $rest == *"tackroom: "* ]]; do rest=${rest#*"tackroom: "}; n=$((n+1)); done
  echo "$n"
}
check "no other tackroom line in the text" "$(strays "$doc")" 0
T=$(mktemp); trap 'rm -f "$T"' EXIT
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
printf 'a\n`tackroom: usage of its own`\nand tackroom: scope x gone\n' > "$T"
check "a differing line, quoted or not, is seen" "$(strays "$T")" 2
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
printf 'it prints `%s`.\n' "$(sed -n '2p' "$root/tests/contract-lines" | cut -f3)" > "$T"
check "a table line, quoted, is fine" "$(strays "$T")" 0
check "README links the contract" "$(grep -q '](docs/contract.md)' "$root/README.md" && echo yes)" yes
check "the contract says run's exception for exit 3" "$(grep -q -i 'only when.*not set up. line' "$doc" 2>/dev/null && echo yes)" yes
check "the contract says exit 3 comes before any store is asked" "$(grep -q -i 'before any store' "$doc" 2>/dev/null && echo yes)" yes
check "the proton-pass section: a failed read is tried once more, after a new login only if the session no longer works" "$(grep -c 'A read that fails is tried once more, after a new login only if the session no longer works\.' "$doc")" 1
check "the proton-pass section no longer says a wrong reference costs a login each time" "$(grep -c 'costs one login each time' "$doc")" 0
for f in docs/config.md docs/contract.md; do
  # shellcheck disable=SC2016 # the single-quoted text is meant as it is
  check "$f lists the reserved ending" "$(grep -q 'may not end in `-login`' "$root/$f" && echo yes)" yes
done
exit $fail
