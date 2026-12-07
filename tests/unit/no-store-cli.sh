#!/usr/bin/env bash
# Guard: no file under bin/ or lib/ calls a secrets store's CLI, except a store adapter under lib/tackroom/stores/.
# A call is the CLI's name, with or without a path, quotes around it or a leading `\`, as a whole word in command position.
# Comments are ignored; tests and docs are not looked at. The guard is seen to fail on planted calls below.
# What it cannot see: a name held in a variable or built from parts (quotes inside it included); a call after a quoted `#`
# on its line; and a call behind a command that is not in the word list below, such as stdbuf, setsid, flock, doas or ssh.
# What it may flag wrongly: a name inside a string when what stands before it there looks like a command position, that
# is after any of ; & | ( ) { ` or !, after -c and a quote, or after one of the words in the list. A case label and
# `command -v <name>`, which only looks the name up, are not calls. Usage: tests/unit/no-store-cli.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }

clis='op|pass-cli|vault|bao|security|secret-tool|pass|keepassxc-cli|bws|doppler'
# command position: a line's start; after ; | & ( ) { ` ! or $( (the `)` ends a case pattern); after -c and a quote, as in
# sh -c; or after a word that takes a command, with any -flags (each with a value of its own, or not) and numbers. Then any
# assignments.
words='if|then|else|elif|do|while|until|exec|command|env|time|xargs|eval|nohup|sudo|timeout|nice|coproc'
start="(^|[;|&(){\`!]|-c[[:space:]]+[\"']|(^|[[:space:];])($words)([[:space:]]+(-[^[:space:]]*([[:space:]]+[^-[:space:]][^[:space:]]*)?|[0-9]+[smhd]?))*[[:space:]])[[:space:]]*"
assigns='([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*'
call="$start$assigns""[\\\\\"']?"'([^[:space:];|&()`"=]*/)?('"$clis"')'"[\"']?"'([[:space:];|&)<>`]|$)'
# debt: a comment is cut at the first # after a blank, even inside quotes; parse the shell if a call ever hides there

label="[A-Za-z0-9_*?.\"'-]+"
# calls <tree>: each offending file and line number. Comments, case labels and `command -v` lookups are cut first
calls() {
  local f
  (cd "$1" && find bin lib -type f ! -path 'lib/tackroom/stores/*' | while IFS= read -r f; do
    sed -E -e 's/(^|[[:space:]])#.*$/\1/' -e "s/(^|;;)[[:space:]]*$label([|]$label)*\)/\1 /g" \
      -e 's/command[[:space:]]+-v[[:space:]]+[^[:space:];|&)]+//g' "$f" | grep -n -E "$call" | sed "s|^\([0-9]*\):.*|$f:\1|"
  done)
}

check "the tree has no store CLI call outside an adapter" "$(calls "$root")" ""

plant() { rm -rf "$T/tree"; mkdir -p "$T/tree"; cp -R "$root/bin" "$root/lib" "$T/tree/"; printf '%s\n' "$2" >> "$T/tree/$1"; }
found() { calls "$T/tree" | cut -d: -f1; }
for cli in ${clis//|/ }; do
  plant lib/tackroom/run.sh "  $cli read x"
  check "a planted $cli call is found" "$(found)" lib/tackroom/run.sh
done
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
for planted in 'v=$(op read x)' 'true; pass show x' 'true && vault kv get x' 'false || bao kv get x' 'x | security -i' \
    'v=`secret-tool lookup a b`' 'if ! doppler secrets get X; then :; fi' 'OP_ACCOUNT=a op read x' '/usr/bin/security find-generic-password' \
    '( bws secret get x )' 'exec pass-cli run' 'command keepassxc-cli show x' \
    'x) op read x ;;' 'eval op read x' "sh -c 'op read x'" 'bash -c "pass show x"' 'env -i op read x' 'xargs -0 op read' \
    'time -p op read x' 'command -p op read x' 'nohup op read x' 'sudo security x' 'timeout 5 vault kv get x' 'nice -n 5 bao x' \
    'coproc doppler run' 'sudo -u agent security x' 'env -u X op read x' 'timeout -s KILL 5 vault x' 'xargs -I {} op read' \
    '  op) pass show x ;;' 'a) :;; b) op read x ;;' '(op)' 'v=$(op)' \
    '"op" read x' "'pass' show x" '\op read x' '"/usr/bin/security" find-generic-password' 'true && "bws" secret get x'; do
  plant bin/tackroom "$planted"
  check "planted: $planted" "$(found)" bin/tackroom
done
plant lib/tackroom/new-file 'op read x'
check "a new file under lib is looked at" "$(found)" lib/tackroom/new-file
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
for fine in '# op read x' 'true # then: pass show x' 'echo "the pass bar"' 'passed=1' 'password_manager x' 'op_name=x' 'echo vault' '  op) x=1 ;;' \
    '  pass|vault) : ;;' 'a) :;; op) : ;;' 'command -v op >/dev/null || exit 1' 'command  -v op' 'x="op"' '[ "$s" = "pass" ]'; do
  plant bin/tackroom "$fine"
  check "not a call: $fine" "$(calls "$T/tree")" ""
done
plant lib/tackroom/stores/command.sh 'op read x'
check "an adapter may call its CLI" "$(calls "$T/tree")" ""
exit $fail
