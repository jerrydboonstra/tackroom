#!/usr/bin/env bash
# docs/where-this-holds.md: its table has the three column headers and the eight rows, in order (each row's label, then
# ": " and what the mode is), one line a cell, each
# cell filled; the page ends with a "How we checked" list; the README links it once, right under its opening paragraph.
# Usage: tests/unit/where-this-holds.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
page=$root/docs/where-this-holds.md
check "the page is there" "$([ -f "$page" ] && echo yes)" yes
# the table: its first line, then its rows after the |---| line
check "the column headers" "$(grep -m 1 -E '^\|' "$page" 2>/dev/null)" "| How it's run | What tackroom guards | What it doesn't |"
check "the separator line" "$(grep -E '^\|' "$page" 2>/dev/null | sed -n 2p)" "| --- | --- | --- |"
check "the row labels, in order" "$(grep -E '^\|' "$page" 2>/dev/null | sed '1,2d' | awk -F ' \\| ' '{ sub(/^\| /, "", $1); sub(/: .*/, "", $1); print $1 }' | tr '\n' '|')" \
  "Claude Code, default mode|Claude Code, auto mode|Claude Code, skip permissions|Codex, read-only|Codex, workspace-write|Codex, full access|A plain script|cron or launchd|"
check "every row has three filled cells and nothing breaks a cell's line" \
  "$(grep -E '^\|' "$page" 2>/dev/null | sed '1,2d' | awk -F '|' 'NF != 5 || $2 ~ /^ *$/ || $3 ~ /^ *$/ || $4 ~ /^ *$/ || /<br/ { bad++ } END { print bad + 0 }')" 0
check "the How we checked list" "$(grep -c -x '## How we checked' "$page" 2>/dev/null)" 1
# nothing else: the page's only headings are its title and How we checked, and two lines of lead come before the table
check "the page's headings" "$(grep -E '^#' "$page" 2>/dev/null | tr '\n' '|')" "# Where this holds|## How we checked|"
check "two lines of lead before the table" "$(awk '/^\|/ { exit } NR > 1 && NF { n++ } END { print n + 0 }' "$page" 2>/dev/null)" 2
# the README: one link, on the line after the paragraph that opens "Name each secret once", with a blank line between
readme=$root/README.md
check "README links the page once" "$(grep -o -F '](docs/where-this-holds.md)' "$readme" | wc -l | tr -d ' ')" 1
opening=$(grep -n -F 'Name each secret once and say where it lives.' "$readme" | head -n 1 | cut -d: -f1)
check "README's link sits right under its opening paragraph" \
  "$([ -n "$opening" ] && sed -n "$((opening + 2))p" "$readme" | grep -c -F '](docs/where-this-holds.md)')" 1
exit $fail
