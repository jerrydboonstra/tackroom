# shellcheck shell=bash
# `tackroom capture`, sourced by bin/tackroom: takes the one token out of a copied Proton Pass token block on the
# clipboard, leaves only the token there, and clears it later. The block and the token stay in this shell's own memory:
# no argument, no program's environment, no file (so no here-string or here-document, which bash may write to disk).

# said <reason>: capture's one stderr line; it never holds anything from the clipboard
said() { tk_say "tackroom: capture: $1"; exit 1; }

# sum_of_stdin: the sha256 line of what it reads
# tk_cap_bin: where macOS keeps them. By absolute path, so a PATH or a function of the caller's cannot stand in for them
# while the token goes through them
tk_cap_bin=/usr/bin
# shasum is a perl script on macOS: tk_scrub_perl (session.sh) keeps the caller's PERL5OPT and the rest out of it
sum_of_stdin() { tk_scrub_perl "$tk_cap_bin/env" "$tk_cap_bin/shasum" -a 256; }

capture() {
  local tk_block tk_rest tk_token='' tk_count=0 tk_delay tk_sum
  export -n tk_block tk_rest tk_token # a caller's exported variable of the same name would pass its mark on
  # the assignment on the token line; a longer name that ends the same is another name
  local tk_re='(^|[[:space:]])PROTON_PASS_PERSONAL_ACCESS_TOKEN="(pst_[^[:space:]:"]+::[^[:space:]"]+)"'
  [ "$(uname -s)" = Darwin ] || said "only on macOS"
  local tk_p
  for tk_p in pbpaste pbcopy shasum env; do [ -x "$tk_cap_bin/$tk_p" ] || said "$tk_p is missing"; done
  # the group's redirection keeps bash's warning about a zero byte on the clipboard away
  { tk_block=$("$tk_cap_bin/pbpaste" 2>/dev/null); } 2>/dev/null || said "the clipboard could not be read"
  tk_rest=$tk_block
  while [[ $tk_rest =~ $tk_re ]]; do
    tk_count=$((tk_count + 1)) tk_token=${BASH_REMATCH[2]}
    tk_rest=${tk_rest#*"${BASH_REMATCH[0]}"}
  done
  [ "$tk_count" -ne 0 ] || said "no token found"
  [ "$tk_count" -eq 1 ] || said "more than one token found"
  tk_delay=${TACKROOM_CAPTURE_CLEAR_SECONDS-} # for the tests; anything but a number is the usual delay
  # shellcheck disable=SC2154 # digits is bin/tackroom's, which sources this file
  [[ -n $tk_delay && $tk_delay != *[!$digits]* ]] || tk_delay=60
  # the sum first: without it the helper could not tell the token from what you copy later, so nothing is copied
  tk_sum=$(printf '%s' "$tk_token" | sum_of_stdin 2>/dev/null) || said "the token could not be summed"
  printf '%s' "$tk_token" | "$tk_cap_bin/pbcopy" 2>/dev/null || said "the clipboard could not be written"
  local tk_length=${#tk_token} tk_hup
  # the helper below is a copy of this shell: drop the token and the block before it is made
  tk_block='' tk_rest='' tk_token=''
  # shellcheck disable=SC2050 # a match of its own, so BASH_REMATCH holds the token no more
  [[ x =~ x ]]
  # the helper holds the sum alone, and clears the clipboard only while it still holds what was put there. Closing the
  # terminal must not leave the token there: HUP is ignored before the fork, so the helper is never without it, even
  # when the hang-up comes before it has run a line. This shell's own setting is put back after.
  tk_hup=$(trap -p HUP)
  trap '' HUP
  (
    sleep "$tk_delay"
    [ "$("$tk_cap_bin/pbpaste" | sum_of_stdin)" != "$tk_sum" ] || "$tk_cap_bin/pbcopy" </dev/null
  ) </dev/null >/dev/null 2>&1 &
  disown
  eval "${tk_hup:-trap - HUP}"
  printf 'tackroom: token captured (%s characters); the clipboard clears in %s seconds\n' "$tk_length" "$tk_delay"
}
