# shellcheck shell=bash
# The command store: ref is an `sh -c` template whose stdout, trailing newlines removed, is the value. It runs in the
# home folder with no stdin, and what it writes to stderr is discarded. A non-zero exit, or a value that is empty or
# only whitespace, is an error. Sourced by bin/tackroom.

# check_command <scope> <ref>: nothing the config or the host alone could tell is wrong
check_command() { :; }

# store_command <scope> <ref>: sets value, or ends tackroom with the error shape
# sets: value
store_command() {
  # a function the caller exported travels in the environment as BASH_FUNC_<name>%%, and a bash that runs `sh` (macOS) would
  # import it over a program the ref names: the program gets none
  local tk_u=() tk_l
  while IFS= read -r tk_l; do
    case $tk_l in BASH_FUNC_*%%=*) tk_u+=(-u "${tk_l%%=*}") ;; esac
  done < <(env)
  # the braces' redirect also swallows bash's own warnings about the output
  # debt: bash drops NUL bytes from $(), so a value holding one arrives shortened; read through a pipe if a store ever
  # hands out binary values
  { value=$(cd "$HOME" && tk_theirs && exec env ${tk_u[@]+"${tk_u[@]}"} sh -c "$2" </dev/null); } 2>/dev/null || die command "$1" "the command failed"
  [[ $value == *[![:space:]]* ]] || die command "$1" "the command printed no value"
}
