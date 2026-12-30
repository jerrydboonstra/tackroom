#!/usr/bin/env bash
# The README trim against its frozen source, README.md at 37ba675ed56b: settings, capture and migration keep their words.
# Usage: tests/unit/readme-move.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
source=$root/tests/fixtures/readme-37ba675ed56b
# between <file> <start line> <end line>: the passage without its boundary lines; heading levels alone are ignored
between() {
  awk -v start="$2" -v end="$3" '$0 == end { on = 0 } on { sub(/^#+ /, "# "); print } $0 == start { on = 1 }' "$1"
}
# the AI-agent note: the moved line was reworded for the login-env rule, so the word-for-word check stops before it
ai_note_old=$(grep -F "A token made with 'Use for AI agent'" "$source")
ai_note=$(grep -F "A token made with 'Use for AI agent'" "$root/docs/config.md")
check "README is under 5,000 characters" "$([ "$(perl -CSD -0777 -ne 'print length' "$root/README.md")" -lt 5000 ] && echo yes)" yes
check "CHANGELOG is linked once, at the end" "$(grep -c -F '](CHANGELOG.md)' "$root/README.md")" 1
check "the settings, five examples and token-file rules keep their words" \
  "$(between "$root/docs/config.md" '# Configuration' "$ai_note")" \
  "$(between "$source" '## Use it from your tool' "$ai_note_old")"
check "the AI-agent note carries the new reason rule" "$(grep -c -F "If a scope's config names that variable as its login, tackroom never sends it as the reason." "$root/docs/config.md")" 1
check "manager-specific capture keeps its words" \
  "$(between "$root/docs/config.md" '## Manager-specific features' '## Install')" \
  "$(between "$source" '## Manager-specific features' '## Install')"
check "migration keeps its words" \
  "$(between "$root/docs/moving-stores.md" '# Move from one store to another' '## License')" \
  "$(between "$source" '## Move from one store to another' '## License')"
check "the entire password-manager grid and legend stay unchanged" \
  "$(between "$root/README.md" '## Password managers' '## Install')" \
  "$(between "$source" '## Password managers' '## Use it from your tool')"
for page in config moving-stores; do
  check "README links $page" "$(grep -c -F "(docs/$page.md)" "$root/README.md")" 1
done
for fact in 'Each script or agent' 'access token' 'personal access token' 'service account token' 'vault access' \
    'revoke that one token; the others keep working' 'master password' 'only you can read' 'environment variable'; do
  check "the setup page explains $fact" \
    "$(between "$root/docs/setup.md" '## Why a token per agent' '## Vault access, for both stores' | grep -q -i -F "$fact" && echo yes)" yes
done
check "the glossary defines personal access token" \
  "$(between "$root/docs/glossary.md" '## personal access token' '## service account token' | head -n 1)" \
  "Proton Pass's [bootstrap token](#bootstrap-token), with provider permissions that control its vault access."
check "the glossary defines service account token" \
  "$(between "$root/docs/glossary.md" '## service account token' '## vault' | head -n 1)" \
  "1Password's [bootstrap token](#bootstrap-token), with provider permissions that control its vault access."
check "the glossary defines vault" \
  "$(between "$root/docs/glossary.md" '## vault' '## bootstrap token' | head -n 1)" \
  "A container in a secrets store that you can grant a [bootstrap token](#bootstrap-token) access to."
[ -f "$root/dev-only.txt" ] || { echo "skipped: no dev-only.txt here, so what stays exported is not checked"; exit $fail; }
# The export list treats a trailing / as a folder, and other entries as globs crossing / (export-tree.sh).
for page in "$root"/docs/*.md; do
  kept=yes
  while IFS= read -r entry; do
    entry=${entry%%#*}; entry=$(printf '%s' "$entry" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    case $entry in '') continue ;; */) entry=$entry'*' ;; esac
    # shellcheck disable=SC2254 # export entries are globs
    case ${page#"$root/"} in $entry) kept=no ;; esac
  done < "$root/dev-only.txt"
  check "${page#"$root/"} stays exported" "$kept" yes
done
exit $fail
