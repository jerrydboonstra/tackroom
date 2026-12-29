# shellcheck shell=bash
# `tackroom run`: resolve every scope, then start the command with each value in its variable, its stdout and stderr each
# passing through a filter that prints every value as ***. Sourced by bin/tackroom, whose functions and letters it uses.
# Every name of its own starts with tk_, which no scope may name as its variable.

# tk_env_ok <name>: a variable name that bash will hold exactly as given (RANDOM, UID and the like will not)
tk_env_ok() {
  # shellcheck disable=SC2154 # set by bin/tackroom, which sources this file
  [[ $1 == [$lower${upper}_]* && $1 != *[!$lower$upper${digits}_]* && $1 != [tT][kK]_* ]] || return 1
  (export "$1=tk-probe" && [ "${!1-}" = tk-probe ]) 2>/dev/null
}

# tk_filter: stdin to stdout, line by line, with every value in tk_mask_1..tk_mask_<tk_mask_n> as ***. Every match of
# every value is marked before any is replaced, so values that overlap leave no part behind. tk_mask_end is the mark
# tackroom writes after the command: it is dropped, and a line it ends keeps no newline. A line that holds a value is
# rebuilt a stretch at a time, so a long one (minified JSON, say) takes about as long as one without a value.
tk_filter() {
  LC_ALL=C exec awk '
    BEGIN { n = ENVIRON["tk_mask_n"] + 0; for (i = 1; i <= n; i++) v[i] = ENVIRON["tk_mask_" i]; end = ENVIRON["tk_mask_end"] }
    {
      line = $0; nl = "\n"; at = index(line, end)
      if (at) {
        if (at + length(end) - 1 == length(line)) nl = ""
        line = substr(line, 1, at - 1) substr(line, at + length(end))
      }
      split("", hit); found = 0
      for (i = 1; i <= n; i++) {
        from = 1
        while ((p = index(substr(line, from), v[i])) > 0) {
          s = from + p - 1
          for (k = s; k < s + length(v[i]); k++) hit[k] = 1
          found = 1; from = s + 1
        }
      }
      if (found) {
        out = ""; len = length(line); k = 1
        while (k <= len) {
          if (k in hit) { out = out "***"; while (k <= len && (k in hit)) k++ }
          else { s = k; while (k <= len && !(k in hit)) k++; out = out substr(line, s, k - s) }
        }
        line = out
      }
      printf "%s%s", line, nl
      fflush()
    }'
}

# run_scopes <scope,scope...> <command> [argument...]: never returns
run_scopes() {
  local tk_rest=$1, tk_name tk_i tk_j tk_n=0 tk_unset='' tk_mark tk_report tk_rc
  local tk_names tk_stores tk_refs tk_envs tk_vals tk_repls tk_logins tk_files
  shift

  # a stdout or stderr the caller closed becomes /dev/null: the plumbing below needs both, and the command then ends with
  # its own code. Closed stderr is tried without redirecting it, so the test sees it as it is.
  (exec 8>&1) 2>/dev/null || exec 1>/dev/null
  (exec 9>&2) || exec 2>/dev/null

  # first, everything the config alone can tell, for every scope
  while [ -n "$tk_rest" ]; do
    tk_name=${tk_rest%%,*}
    tk_rest=${tk_rest#*,}
    check_name "$tk_name"
    check_scope "$tk_name"
    if [ -z "$any" ]; then
      [ -n "$tk_unset" ] || tk_unset=$tk_name
      continue
    fi
    # shellcheck disable=SC2154 # set by bin/tackroom, which sources this file
    [ -n "$env" ] || die "$store" "$tk_name" "no env variable is set for run"
    tk_env_ok "$env" || die "$store" "$tk_name" "env is not a variable name run can set"
    for ((tk_j = 0; tk_j < tk_n; tk_j++)); do
      [ "${tk_names[tk_j]}" != "$tk_name" ] || die "$store" "$tk_name" "the scope is named twice"
      [ "${tk_envs[tk_j]}" != "$env" ] || die "$store" "$tk_name" "another scope names the same variable"
    done
    # shellcheck disable=SC2154 # set by bin/tackroom, which sources this file
    tk_names[tk_n]=$tk_name tk_stores[tk_n]=$store tk_refs[tk_n]=$ref tk_envs[tk_n]=$env tk_repls[tk_n]=$replacement tk_logins[tk_n]=$login_env tk_files[tk_n]=$login_file
    tk_n=$((tk_n + 1))
  done
  # then exit 3, before any store is asked: the caller falls back and would use no value
  [ -z "$tk_unset" ] || not_set_up "$tk_unset"
  # every warning before the first store is read
  for ((tk_i = 0; tk_i < tk_n; tk_i++)); do
    [ -z "${tk_repls[tk_i]}" ] || warn_deprecated "${tk_names[tk_i]}" "${tk_stores[tk_i]}" "${tk_repls[tk_i]}"
  done
  # awk needs nothing from a store: refused before any store program runs (a login store would prompt for nothing)
  command -v awk >/dev/null || die - - "awk, which masks the output, is missing"

  for ((tk_i = 0; tk_i < tk_n; tk_i++)); do
    fetch_value "${tk_stores[tk_i]}" "${tk_names[tk_i]}" "${tk_refs[tk_i]}" "${tk_logins[tk_i]}" "${tk_files[tk_i]}"
    # shellcheck disable=SC2154 # set by the store that fetch_value runs
    [[ $value != *$'\n'* ]] || die "${tk_stores[tk_i]}" "${tk_names[tk_i]}" "the value holds a newline, which run cannot mask"
    tk_vals[tk_i]=$value
  done
  unset value

  tk_mark=tackroom-end-$$-$RANDOM$RANDOM$RANDOM

  # The pipes are the shell's own: with named pipes, macOS can leave a filter waiting for ever when the command ends at
  # once. Descriptors: 8 is stdout and 9 stderr as tackroom got them; 7 carries back the command's code and a filter's
  # failure; 6 holds the pipe to the stderr filter while bash's own messages go nowhere.
  exec 8>&1 9>&2
  # no `||` on this line: it would switch -e and the ERR trap off for everything inside
  # If a signal kills tk_command, its code never comes on fd 7, and run must say so with its one line (below):
  # - pipefail is off for this line only, so that death does not end run here, through errexit, as an internal error;
  #   tk_command and tk_masked turn it back on for themselves.
  # - the shell that waits on tk_command has /dev/null for its stderr, so the job line bash prints for it goes nowhere;
  #   tk_command gets the stderr pipe on fd 6, one of tackroom's own (closed after), so this line leaves the caller's
  #   fds 3 to 5 alone.
  set +o pipefail
  tk_report=$( { { { tk_command "$@" 2>&6 6>&- | tk_masked >&8 6>&-; } 6>&2 2>/dev/null; } 2>&1 | tk_masked drain >&9; } 7>&1 )
  set -o pipefail

  # when stderr cannot take even this line there is nobody to tell, and the command's own code stands
  case $tk_report in
    *lost*) (printf '%s\n' "tackroom: store - scope -: the masking filter failed, so output was lost" >&9) >/dev/null 2>&1 && exit 1 ;;
  esac
  tk_rc=${tk_report#*code }
  tk_rc=${tk_rc%%[!0-9]*}
  [ -n "$tk_rc" ] || die - - "the command's exit code was not read"
  exit "$tk_rc"
}

# the values reach the filters and the command as environment variables, set only in their own subshells
# sets: tk_mask_n tk_mask_end
tk_masks() {
  local tk_i
  export tk_mask_n=$tk_n tk_mask_end=$tk_mark
  for ((tk_i = 0; tk_i < tk_n; tk_i++)); do export "tk_mask_$((tk_i + 1))=${tk_vals[tk_i]}"; done
}

# tk_masked [drain]: one filter, stdin to stdout, saying nothing of its own. One ended by SIGPIPE (141) lost nothing
# anyone wanted: its reader stopped, as `| head` does. With drain (the stderr filter), a filter that fails goes on taking
# what the command writes, so a stderr that cannot be written (closed, which bash 5 hides by opening this file's script
# there) never ends the command with a broken pipe.
tk_masked() {
  set -o pipefail
  local tk_st=0
  # the job line bash prints when a signal kills the filter is written by this shell, to its own stderr: the braces send it nowhere
  { (tk_masks; tk_filter) 2>/dev/null; } 2>/dev/null || tk_st=$?
  if [ "$tk_st" -eq 0 ] || [ "$tk_st" -eq 141 ]; then return; fi
  tk_report_back lost
  [ "${1-}" != drain ] || cat >/dev/null || :
}

# tk_report_back <word>: to the parent. If a signal ended tackroom, nobody reads: say nothing then. The subshell and its
# /dev/null keep what bash could not write from turning up in the caller's output later.
tk_report_back() { (trap '' PIPE; printf '%s\n' "$1" >&7) >/dev/null 2>&1 || :; }

# tk_command <command> [argument...]: the command, without any scope's login variable (nor OP_SERVICE_ACCOUNT_TOKEN when a
# scope is on onepassword) and with each value in its variable; then the end mark on both streams
tk_command() {
  set -o pipefail
  local tk_i tk_name tk_rc=0 tk_found
  # when a signal ends the command, bash prints a job line with this source in it: that goes nowhere
  {
    (
      # the caller's own store tokens go to the command, unless the lines below take them away
      for tk_name in OP_SERVICE_ACCOUNT_TOKEN PROTON_PASS_PERSONAL_ACCESS_TOKEN; do
        # shellcheck disable=SC2163 # tk_name holds the name to export
        ! held "$tk_name" || export "$tk_name"
      done
      # every login variable first, so one that is also a scope's env keeps that scope's value
      # shellcheck disable=SC2154 # set by bin/tackroom, which sources this file
      for tk_name in $tk_logins_all; do unset -v "$tk_name"; done
      # op's own token variable too, whoever set it, when the run reads from 1Password
      [[ " ${tk_stores[*]} " != *" onepassword "* ]] || unset -v OP_SERVICE_ACCOUNT_TOKEN
      # pass-cli's own token variable too, whoever set it, when the run reads from Proton Pass
      [[ " ${tk_stores[*]} " != *" proton-pass "* ]] || unset -v PROTON_PASS_PERSONAL_ACCESS_TOKEN
      for ((tk_i = 0; tk_i < tk_n; tk_i++)); do export "${tk_envs[tk_i]}=${tk_vals[tk_i]}"; done
      tk_theirs
      # a command not found: 127, and one that cannot run: 126, each with a shell's own line, on bash 3.2 (whose exec gives
      # 126 for a missing path) as on 5, and no line naming this file
      if [[ $1 == */* ]]; then
        [ -e "$1" ] || { printf '%s: No such file or directory\n' "$1" >&6 || :; exit 127; }
        [ ! -d "$1" ] || { printf '%s: Is a directory\n' "$1" >&6 || :; exit 126; }
        [ -x "$1" ] || { printf '%s: Permission denied\n' "$1" >&6 || :; exit 126; }
      else
        # type -P gives the first executable file on PATH, else the first file of that name, which exec then cannot run
        tk_found=$(type -P -- "$1") || { printf '%s: command not found\n' "$1" >&6 || :; exit 127; }
        [ -x "$tk_found" ] || { printf '%s: Permission denied\n' "$1" >&6 || :; exit 126; }
      fi
      exec -- "$@" 2>&6 6>&- 7>&- 8>&- 9>&-
    ) || tk_rc=$? # the command's own code, whatever it is: not a failure of tackroom's
  } 6>&2 2>/dev/null
  # a filter may be gone already: no signal and no message for that
  trap '' PIPE
  printf '%s\n' "$tk_mark" 2>/dev/null || :
  printf '%s\n' "$tk_mark" >&2 2>/dev/null || :
  tk_report_back "code $tk_rc"
}
