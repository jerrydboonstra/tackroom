#!/usr/bin/env bash
# README.md as a reader meets it: the badge row under the title, the one bold line (the tagline images/logo.recipe.md
# holds) and no paragraph over 500 characters, so it reads on a phone. Usage: tests/unit/readme.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d) || exit 1; trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }

# long <file>: `<first line>:<characters>` for each paragraph or list item over 500 characters as shown: a link counts
# by its words, not its address. Fenced code, tables and headings are not paragraphs.
long() {
  awk '
    function shown(s) { gsub(/\]\([^)]*\)/, "]", s); gsub(/<\/?(p|img|a|br)([ \/][^>]*)?>/, "", s); gsub(/[][!*`]/, "", s); return s }
    function end() { if (n && length(shown(text)) > 500) print start ":" length(shown(text)); n = 0; text = "" }
    /^[[:space:]]*```/ { end(); code = !code; next }
    code { next }
    /^[[:space:]]*$/ || /^[|#]/ { end(); next }
    /^[[:space:]]*([-*]|[0-9]+\.) / { end() }
    { if (!n) { start = NR; text = $0 } else text = text " " $0; n++ }
    END { end() }
  ' "$1" | tr '\n' ' '
}
# x <count>: that many letters
x() { printf '%*s' "$1" '' | tr ' ' x; }
{ echo '# t'; echo; x 500; echo; echo; x 501; echo; } > "$T/over.md"
check "a paragraph of 501 characters is named, one of 500 is not" "$(long "$T/over.md")" "5:501 "
{ x 300; echo; x 300; echo; } > "$T/two.md"
check "the lines of one paragraph add up" "$(long "$T/two.md")" "1:601 "
{ echo '```sh'; x 600; echo; echo '```'; echo; printf '| %s |\n' "$(x 600)"; echo; printf '# %s\n' "$(x 600)"; } > "$T/skip.md"
check "code blocks, tables and headings are not counted" "$(long "$T/skip.md")" ""
printf '[a](https://example.invalid/%s) [![b](https://example.invalid/%s)](LICENSE)\n' "$(x 300)" "$(x 300)" > "$T/links.md"
check "a link's address is not counted" "$(long "$T/links.md")" ""
{ echo "- $(x 400)"; echo "- $(x 400)"; } > "$T/list.md"
check "each list item is its own paragraph" "$(long "$T/list.md")" ""
for page in README.md docs/config.md docs/moving-stores.md docs/setup.md; do
  check "$page has no paragraph over 500 characters" "$(long "$root/$page")" ""
done

# the badge row: the first line after the title
row=$(awk '/^# / { title = 1; next } title && NF { print; exit }' "$root/README.md")
check "the badge row is under the title, in the standard order" "$(printf '%s\n' "$row" | grep -o '\[!\[[^]]*\]' | sed 's/^\[!\[//; s/\]$//; s/:.*//' | tr '\n' ' ')" "CI license release "
repo=jerrydboonstra/tackroom
for want in "actions/workflow/status/$repo/tests.yml?label=CI" "](https://github.com/$repo/actions/workflows/tests.yml)" \
  '](LICENSE)' "img.shields.io/github/v/release/$repo)" "](https://github.com/$repo/releases)" \
  ; do
  check "the badge row holds $want" "$(printf '%s\n' "$row" | grep -c -F -e "$want")" 1
done

tagline=$(sed -n 's/.*with the tagline "\([^"]*\)".*/\1/p' "$root/images/logo.recipe.md")
check "the recipe holds one tagline" "$(printf '%s\n' "$tagline" | grep -c .)" 1
check "README's bold description line is that tagline, word for word" "$(grep -x '\*\*[^*]*\*\*' "$root/README.md" | head -n 1)" "**$tagline**"

# the password-manager grid: the table of "## Password managers", one `cell|cell|...` line a row, the header first
grid() {
  awk '/^## / { on = ($0 == "## Password managers"); next } on && /^\|/ && !/^\|[-: |]*$/ {
    sub(/^\|[[:space:]]*/, ""); sub(/[[:space:]]*\|[[:space:]]*$/, ""); gsub(/[[:space:]]*\|[[:space:]]*/, "|"); print }' "$1"
}
# wordy <file>: `<manager>:<words>` for each row whose Gap cell holds 13 words or more
wordy() { grid "$1" | awk -F'|' 'NR > 1 { n = split($3, w, /[[:space:]]+/); if (n >= 13) printf "%s:%d ", $1, n }'; }
# words <count>: that many words
words() { printf 'w%.0s ' $(seq "$1"); }
{ echo '## Password managers'; echo; echo '| Manager | Support | Gap | Effort | Next |'; echo '| --- | --- | --- | --- | --- |'
  echo "| a | x | $(words 12) | | |"; echo "| b | x | $(words 13) | | |"; } > "$T/gap.md"
check "a gap of 13 words fails, one of 12 does not" "$(wordy "$T/gap.md")" "b:13 "
check "the grid's five columns" "$(grid "$root/README.md" | head -n 1)" "Manager|Support|Gap|Expected effort|Next"
check "the grid's eight rows, in order" "$(grid "$root/README.md" | awk -F'|' 'NR > 1 { printf "%s;", $1 }')" \
  "1Password;Proton Pass;pass (password-store);macOS Keychain;KeePassXC;Bitwarden;Linux Secret Service;Anything else with a CLI;"
check "the grid's support marks" "$(grid "$root/README.md" | awk -F'|' 'NR > 1 { printf "%s;", $2 }')" \
  "✅ Full;✅ Full;◐ Partial;◐ Partial;◐ Partial;◐ Partial;◐ Partial;◐ Partial;"
# the exact wording of three gaps and two legend lines
for row in "pass (password-store)|gpg-agent must have the passphrase cached, or it prompts" \
  "Bitwarden|you run bw unlock first, and keep its session key" \
  "Linux Secret Service|needs an unlocked keyring; headless servers have none by default"; do
  check "${row%%|*}: the gap's words" "$(grid "$root/README.md" | awk -F'|' -v m="${row%%|*}" '$1 == m { print $3 }')" "${row#*|}"
done
check "the legend's Full line" "$(grep -c -x -F -e "- **Full:** tackroom reads the store itself and gives clear errors; it uses the store's own login (a token, or the app's sign-in)." "$root/README.md")" 1
check "the legend's effort line names the column" "$(grep -c -x -F -e '- **Expected effort:** ●○○○ to ●●●● is the work to reach full.' "$root/README.md")" 1
check "every gap is under 13 words" "$(wordy "$root/README.md")" ""
legend=$(awk '/^## / { on = ($0 == "## Password managers"); next } on && /^- \*\*/' "$root/README.md")
check "the legend's four lines" "$(printf '%s\n' "$legend" | sed 's/^- \*\*\([^*]*\)\*\*.*/\1/' | tr '\n' ' ')" "Full: Partial: Expected effort: Add one: "
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
check "the legend says where a full store goes and what Partial means" "$(printf '%s\n' "$legend" | grep -c -e 'command store' -e '`lib/tackroom/stores/`')" 2
check "the sections: managers, Install, Set up, usage, trust and License" "$(grep -x '## .*' "$root/README.md" | tr '\n' ';')" \
  "## The name;## Password managers;## Install;## Set up;## Use it from your tool;## How far to trust it;## License;"
# the intro's Proton Pass line is one short line: no login, variable or audit-command detail before the first section
check "the intro has the short Proton Pass line and none of the login detail" \
  "$(awk '/^## / { exit } { print }' "$root/README.md" | grep -c -F -e '- **Proton Pass:** an access token means no sign-in, and Proton can log each read an agent makes.'):$(awk '/^## / { exit } { print }' "$root/README.md" | grep -c -e 'login-env' -e 'login-file' -e 'PROTON_PASS_AGENT_REASON' -e 'pass-cli')" 1:0
check "capture is a subsection of the one manager's features in config" "$(awk '/^## / { on = ($0 == "## Manager-specific features"); next } on && /^### /' "$root/docs/config.md")" "### Proton Pass: keep a new token"
# the page's head and foot: the logo, the changelog line and the footer tile
check "the logo is at the top, with alt text" "$(head -n 1 "$root/README.md" | grep -c -E '<img src="images/logo\.png" alt="[^"]+"')" 1
check "the line under the badges is the tagline, and the changelog line is not there" \
  "$(awk '/^\[!\[CI\]/ { badge = 1; next } badge && NF { print; exit }' "$root/README.md" | grep -c -x -F "**$tagline**"):$(grep -c -F -e 'What changed in each release: [CHANGELOG.md](CHANGELOG.md)' "$root/README.md")" "1:1"
check "the changelog link is at the end, in the License section" "$(awk '/^## License$/ { on = 1 } on && /CHANGELOG.md/' "$root/README.md" | grep -c .)" 1
check "the value sentences say at scale" "$(awk '/^## / { exit } on; /^\*\*[^*]*\*\*$/ { on = 1 }' "$root/README.md" | grep -c 'at scale')" 1
check "the value sentences name Proton Pass and 1Password" "$(awk '/^## / { exit } on; /^\*\*[^*]*\*\*$/ { on = 1 }' "$root/README.md" | grep -c -F -e 'works directly with Proton Pass and 1Password')" 1
check "README has no Where it's heading section" "$(grep -c -F "heading" "$root/README.md")" 0
trust=$(awk '/^## How far to trust it$/ { on = 1; next } /^## / { on = 0 } on' "$root/README.md")
check "the trust section links tests and CI, with no writer's note" "$(printf '%s\n' "$trust" | grep -c -F -e neckbeard):$(printf '%s\n' "$trust" | grep -c -F -e '(tests/)'):$(printf '%s\n' "$trust" | grep -c -F -e 'workflows/tests.yml')" 0:1:1
check "setup.md is linked from the README" "$(grep -c -F -e '(docs/setup.md)' "$root/README.md")" 1
tile=https://raw.githubusercontent.com/jerrydboonstra/imagegen/imagegen-v0.3.0/docs/assets/built-with-imagegen
foot=$(awk '/^## License$/ { on = 1 } on' "$root/README.md")
for want in 'href="https://github.com/jerrydboonstra/imagegen"' "srcset=\"$tile-dark.svg\"" "src=\"$tile-light.svg\"" 'alt="Logo made with imagegen"'; do
  check "the footer tile holds $want" "$(printf '%s\n' "$foot" | grep -c -F -e "$want")" 1
done
# the opening, between the tagline and the first section, says how any other manager works
opening=$(awk '/^## / { exit } on; /^\*\*[^*]*\*\*$/ { on = 1 }' "$root/README.md")
check "the opening names the built-in managers and the command store, and links the grid" \
  "$(printf '%s\n' "$opening" | grep -c -F -e '1Password and Proton Pass'):$(printf '%s\n' "$opening" | grep -c -F -e 'command store'):$(printf '%s\n' "$opening" | grep -c -F -e '(#password-managers)')" 1:1:1
# the example commands follow the command store settings to the config page
for cmd in 'pass show' 'security find-generic-password' 'keepassxc-cli show' 'bw get password' 'secret-tool lookup'; do
  check "$cmd: shown in config" "$(grep -v '^|' "$root/docs/config.md" | grep -c -F -e "$cmd" | sed 's/^[1-9].*/yes/')" yes
done
exit $fail
