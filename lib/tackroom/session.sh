# shellcheck shell=bash
# The store session: for a store that logs in, one login kept on disk for each store and login-env name or login-file
# path, shared by every call on this host, and made again only when it is missing, dead, near its end or made with
# another token. Sourced by an adapter from its own file; uses bin/tackroom's die, letters and, for a file,
# login_file_token. It calls no store CLI: the adapter's functions do.
#
# The adapter defines <fn>_alive (exit 0 when the session in $TK_SESSION_DIR works), <fn>_login (logs in with the token
# in $TK_BOOTSTRAP, putting it only in that one CLI call's environment) and, if it can, <fn>_logout; <fn> is the store's
# name with - as _. Each runs in a subshell, with no input and its output thrown away: it cannot set the caller's
# variables, and a die inside it only fails that call. Then tk_session leaves TK_SESSION_DIR set and TK_BOOTSTRAP unset.
# Every name of its own starts with tk_, which no login-env may.
# debt: a login made again near its end can break a read another caller has in flight (the adapter retries once), and so
# can two tokens used under one variable name, each remaking the other's folder
# a caller's BASH_ENV does not run when tackroom is run by name: bin/tackroom's first line starts bash with -p

# tk_pl: this file's folder, which holds its perl helpers (sha256.pl, lock.pl), whoever sources it
if [[ ${BASH_SOURCE[0]} == */* ]]; then tk_pl=${BASH_SOURCE[0]%/*}; else tk_pl=.; fi
# the one private-file check, beside this file; bin/tackroom may have sourced it already
# shellcheck disable=SC1091 # found at run time, and linted on its own
if ! declare -F check_private > /dev/null; then . "$tk_pl/private.sh" || return 1; fi

# tk_fail <reason>: the error shape, with the token dropped first. The lock goes with the process.
tk_fail() { unset TK_BOOTSTRAP; die "$tk_s_store" "$tk_s_scope" "$1"; }

# tk_private <path>: check_private's secret: ours, not a link (none is followed), no bit for group or others, no ACL
# entry, and a file has one hard link
tk_private() { check_private "$1" secret || tk_fail "the session's files are not private"; }

# tk_private_if_there <path>: as tk_private, for what may not exist yet
tk_private_if_there() { if [ -e "$1" ] || [ -L "$1" ]; then tk_private "$1"; fi; }

# tk_folder <path>: it exists and is private; made, with what is above it, when nothing is there
tk_folder() {
  if [ ! -e "$1" ] && [ ! -L "$1" ]; then
    # another caller may make it first: what is there is checked either way
    (umask 077 && mkdir -p "$1") 2>/dev/null || [ -d "$1" ] || tk_fail "the session folder could not be made"
  fi
  tk_private "$1"
}

# tk_call <function>: one of the adapter's, apart from the caller: fd 8, the lock, is closed for good in it (and the
# caller's fd 5, which a store has no use for), so nothing it leaves running holds the lock. A redirect on the call
# itself would leave bash a copy that a forked child keeps.
tk_call() { (exec 5>&- 8>&-; "$1") < /dev/null > /dev/null 2>&1; }

# tk_scrub_perl <env program> <program> <argument>...: the program without the caller's PERL5OPT, PERL5LIB, PERLLIB and
# PERL5DB, which would load their code into a perl script that sees a token (stdin or fd 5 and 8 are kept). The one list of
# those four. The env program is an argument, never a variable: capture passes env's absolute path, tk_noperl passes `env`.
tk_scrub_perl() { local tk_e=$1; shift; "$tk_e" -u PERL5OPT -u PERL5LIB -u PERLLIB -u PERL5DB "$@"; }

# tk_noperl <program> <argument>...: tk_scrub_perl through env on PATH; every perl tackroom starts, ours or macOS's own
# (shasum is a perl script there; capture goes through tk_scrub_perl itself), goes through one of the two
tk_noperl() { tk_scrub_perl env "$@"; }

# tk_perl <argument>...: perl, through tk_noperl
tk_perl() { tk_noperl perl "$@"; }

tk_token_hash() {
  printf '%s' "$TK_BOOTSTRAP" | tk_perl "$tk_pl/sha256.pl" 8>&-
}

# tk_fresh <stamp> <hash> <age limit>: the stamp is readable, not from the future, young enough and of this token
tk_fresh() {
  local tk_s_at='' tk_s_had='' tk_s_now
  [ -f "$1" ] && read -r tk_s_at tk_s_had 2>/dev/null < "$1"
  # digits only, and few enough that arithmetic cannot wrap: nothing in the stamp is ever evaluated
  # shellcheck disable=SC2154 # set by bin/tackroom, which sources this file
  [[ -n $tk_s_at && $tk_s_at != *[!$digits]* && ${#tk_s_at} -le 12 && $tk_s_had == "$2" ]] || return 1
  tk_s_now=$(date +%s)
  ((10#$tk_s_at <= tk_s_now && tk_s_now - 10#$tk_s_at < $3))
}

# tk_session <store> <scope> <source> <lifetime seconds>: sets TK_SESSION_DIR to a session that is logged in. The source
# of the token is env:<login-env name> or file:<login-file path>; an env: name counts only when bin/tackroom's hold took it
# from the environment (tk_held)
# sets: TK_BOOTSTRAP TK_SESSION_DIR tk_taken tk_me
tk_session() {
  # the token must not be traced, and a caller's allexport must not put tackroom's variables in a child's environment
  { set +x; } 2>/dev/null
  set +a
  export -n TK_BOOTSTRAP TK_SESSION_DIR # a caller may have exported them
  local tk_s_store=$1 tk_s_scope=$2 tk_s_source=$3 tk_s_life=$4 tk_s_fn=${1//-/_}
  local tk_s_env='' tk_s_path='' tk_s_base tk_s_name tk_s_dir tk_s_lock tk_s_stamp tk_s_wait tk_s_margin tk_s_hash tk_s_try tk_s_at
  # shellcheck disable=SC2015 # either failure is meant to take the right side
  [[ -n $tk_s_life && $tk_s_life != *[!$digits]* && ${#tk_s_life} -le 9 ]] && ((10#$tk_s_life >= 60)) ||
    tk_fail "the store's session lifetime is not at least 60 seconds"
  tk_s_life=$((10#$tk_s_life))
  # who owns what is checked below, asked once for this session (`id` stays unqualified: the tests stub it on PATH)
  # shellcheck disable=SC2034 # read by private.sh's checks
  tk_me=$(id -u) || tk_me=
  case $tk_s_source in
    env:?*)
      tk_s_env=${tk_s_source#env:}
      # from the environment, else it is one of tackroom's own variables (`value` holds the scope read before) and no token
      # shellcheck disable=SC2154 # set by bin/tackroom, which sources this file
      [[ ${tk_held-} == *" $tk_s_env "* ]] && [ -n "${!tk_s_env-}" ] || tk_fail "no login token"
      TK_BOOTSTRAP=${!tk_s_env}
      # the shell keeps the value for a later call; no process started from here on is given it
      # shellcheck disable=SC2163 # tk_s_env holds the name to stop exporting
      export -n "$tk_s_env"
      tk_taken="${tk_taken- }$tk_s_env "
      ;;
    file:?*)
      tk_s_path=${tk_s_source#file:}
      TK_BOOTSTRAP=$(login_file_token "$tk_s_store" "$tk_s_scope" "$tk_s_path") || exit 1
      ;;
    *) tk_fail "no login token" ;;
  esac
  command -v perl > /dev/null 2>&1 || tk_fail "perl, which a store session needs, is missing"

  if [[ ${XDG_STATE_HOME-} == /* ]]; then tk_s_base=$XDG_STATE_HOME; else tk_s_base=$HOME/.local/state; fi
  tk_s_base=$tk_s_base/tackroom
  if [ -n "$tk_s_env" ]; then
    tk_s_name=$tk_s_store.$tk_s_env # unchanged since 0.1.0, so a session a host has is kept
  else
    # `f-`, which no variable's name can start with, then the first 16 hex digits of the path's SHA-256
    tk_s_name=$(printf '%s' "$tk_s_path" | tk_perl "$tk_pl/sha256.pl" 16) || tk_s_name=
    [ "${#tk_s_name}" = 16 ] || tk_fail "the token file's path could not be hashed"
    tk_s_name=$tk_s_store.f-$tk_s_name
  fi
  tk_s_dir=$tk_s_base/sessions/$tk_s_name
  tk_s_lock=$tk_s_dir.lock
  tk_s_stamp=$tk_s_dir.stamp
  tk_folder "$tk_s_base"
  # and no other user can change the folders above it
  check_parents "$tk_s_base" || tk_fail "the session's files are not private"
  tk_folder "$tk_s_base/sessions"
  tk_private_if_there "$tk_s_lock"

  # the lock: an flock, which the kernel drops when its holder dies, on fd 8, one of tackroom's own: the caller's fds
  # 3 to 5 stay as they are. bash 3.2 on macOS has no flock command.
  tk_s_wait=${TACKROOM_LOCK_WAIT_S-}
  [[ -n $tk_s_wait && $tk_s_wait != *[!$digits]* && $tk_s_wait == *[!0]* ]] || tk_s_wait=150
  local tk_s_umask
  tk_s_umask=$(umask)
  umask 077
  { exec 8>> "$tk_s_lock"; } 2>/dev/null || tk_fail "the session lock could not be opened"
  umask "$tk_s_umask"
  tk_private "$tk_s_lock"
  tk_perl "$tk_pl/lock.pl" "$tk_s_wait" 8 2>/dev/null || tk_fail "the session lock was not free in time"

  # under the lock: another caller may have been remaking these
  tk_private_if_there "$tk_s_dir"
  tk_private_if_there "$tk_s_stamp"
  TK_SESSION_DIR=$tk_s_dir
  tk_s_hash=$(tk_token_hash) && [ -n "$tk_s_hash" ] || tk_fail "the token could not be hashed"
  tk_s_margin=$((tk_s_life / 6))
  ((tk_s_margin <= 1200)) || tk_s_margin=1200

  if ! { [ -d "$tk_s_dir" ] && tk_fresh "$tk_s_stamp" "$tk_s_hash" $((tk_s_life - tk_s_margin)) && tk_call "${tk_s_fn}_alive"; }; then
    for tk_s_try in 1 2; do
      if [ "$tk_s_try" = 1 ] || ! declare -F "${tk_s_fn}_logout" > /dev/null; then
        rm -rf "$tk_s_dir" 8>&- || tk_fail "the old session could not be removed"
      fi
      rm -f "$tk_s_stamp" 8>&- || : # one left behind is overwritten below, or its write fails with its own line
      tk_folder "$tk_s_dir"
      tk_s_at=$(date +%s) # the session's life starts no later than this
      ! tk_call "${tk_s_fn}_login" || break
      [ "$tk_s_try" = 1 ] || tk_fail "login failed"
      ! declare -F "${tk_s_fn}_logout" > /dev/null || tk_call "${tk_s_fn}_logout" || : # the second login says what is wrong
    done
    (umask 077 && printf '%s %s\n' "$tk_s_at" "$tk_s_hash" > "$tk_s_stamp") 2>/dev/null ||
      tk_fail "the session's stamp could not be written"
  fi
  exec 8>&-
  unset TK_BOOTSTRAP
}
