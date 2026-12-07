# shellcheck shell=bash
# `tackroom status`: one line for each scope the config or the environment names, `<scope> <store> <state>`, the state one
# of ok, deprecated, moved-ok, moved-failed. Only a moved scope's value is read, and it is thrown away. Sourced by
# bin/tackroom.

# named_scopes: `<config key or -><tab><scope name>` for every scope key in the config, whatever its name, and every
# TACKROOM_<SCOPE>_STORE variable with a scope's name; repeats included
named_scopes() {
  local line key var name
  if [ -n "$config" ]; then
    # shellcheck disable=SC2154 # set by bin/tackroom, which sources this file
    for line in ${tk_config_lines[@]+"${tk_config_lines[@]}"}; do
      case $line in '#'*) continue ;; *=*) key=${line%%=*} ;; *) continue ;; esac
      case $key in scope.*.store | scope.*.ref | scope.*.env | scope.*.login-env | scope.*.login-file) name=${key#scope.}; printf '%s\t%s\n' "$key" "${name%.*}" ;; esac
    done
  fi
  for var in $(compgen -e); do
    case $var in TACKROOM_*_STORE) ;; *) continue ;; esac
    name=${var#TACKROOM_} name=${name%_STORE}
    # shellcheck disable=SC2154 # set by bin/tackroom, which sources this file
    [[ $name != *[!$upper${digits}_]* ]] || continue
    # shellcheck disable=SC2154 # set by bin/tackroom, which sources this file
    name=$(printf '%s' "$name" | tr "${upper}_" "$lower-")
    if is_name "$name"; then printf -- '-\t%s\n' "$name"; fi
  done
}

# scope_job <command> [argument...]: one scope's check, apart, with errexit and an ERR trap of its own, since bash turns
# both off for everything inside an `if` or `||`. Sets tk_job_rc: the command's status, or 70 for a failure the code did
# not catch, whose line is then already out on the stderr status had (fd 9 here). Call it plainly. A subshell in the
# foreground, not a background job: that would ignore Ctrl-C, for good on bash 3.2.
# sets: tk_job_rc tk_job_level
scope_job() {
  set +e
  trap - ERR
  (
    set -e
    tk_job_level=$BASH_SUBSHELL
    trap 'if [ "$BASH_SUBSHELL" -eq "$tk_job_level" ]; then tk_internal "${BASH_SOURCE[0]-}" "$LINENO" 70 2>&9; fi' ERR
    "$@"
  ) 9>&2 3<&-
  tk_job_rc=$?
  set -e
  tk_trap_internal
}

# check_moved <scope>: the check and the read of a scope on a replacement store. The value is read and thrown away, and
# nothing a store says, and no value, gets out
check_moved() {
  {
    check_scope "$1"
    # shellcheck disable=SC2154 # set by check_scope
    fetch_value "$store" "$1" "$ref" "$login_env" "$login_file"
  } < /dev/null > /dev/null 2>&1
}

# show_status: never returns; exit 1 when a scope is deprecated, failed or set up wrong
show_status() {
  local tk_key tk_scope tk_seen=' ' tk_state tk_rc=0
  trust_config -
  hold_logins # a moved scope's store is asked before the scopes after it are read
  while IFS=$'\t' read -r tk_key tk_scope <&3; do
    case $tk_seen in *" $tk_scope "*) continue ;; esac
    tk_seen="$tk_seen$tk_scope "
    if ! is_name "$tk_scope"; then # a typo in the config has to show up somewhere
      (die - "$(plain "$tk_scope")" "the config key $(plain "$tk_key") breaks the scope name rule: lower-case letters, digits and -, starting with a letter") || :
      tk_rc=1
      continue
    fi
    (refuse_reserved "$tk_scope") || { tk_rc=1; continue; } # before its variables are read
    read_scope "$tk_scope"
    # shellcheck disable=SC2154 # set by bin/tackroom, which sources this file
    replacement_of "$store"
    if [ -n "$replacement" ]; then
      if ! is_name "$replacement"; then (bad_replacement "$store" "$tk_scope") || :; tk_rc=1; continue; fi
      tk_state=deprecated tk_rc=1
      warn_deprecated "$tk_scope" "$store" "$replacement"
    elif is_replacement "$store"; then
      scope_job check_moved "$tk_scope"
      case $tk_job_rc in
        0) tk_state=moved-ok ;;
        70) tk_rc=1; continue ;; # the internal-error line is all there is to say
        *) tk_state=moved-failed tk_rc=1 ;;
      esac
    else
      scope_job check_scope "$tk_scope"
      [ "$tk_job_rc" -eq 0 ] || { tk_rc=1; continue; }
      tk_state=ok
    fi
    # as get's write: a failed write is the one line, with nothing of bash's and nothing left in a buffer
    (trap '' PIPE; printf '%s %s %s\n' "$tk_scope" "$(plain "$store")" "$tk_state") 2>/dev/null || die - - "the status could not be written"
  done 3< <(named_scopes)
  exit "$tk_rc"
}
