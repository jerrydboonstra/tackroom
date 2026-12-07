# shellcheck shell=bash
# The proton-pass store: ref is a pass://<share>/<item>/<field> reference, read with `pass-cli item view`. pass-cli logs
# in with the token in the variable login-env names or the file login-file names, and lib/tackroom/session.sh keeps that login on disk for two hours
# at a time, so most reads make none. The token reaches only the login call, as PROTON_PASS_PERSONAL_ACCESS_TOKEN. Every
# call gets tackroom's own session folder, with pass-cli's key kept in it and not in the system keyring (a logout removes
# the key it uses), and pass-cli's logging off. `logout --force` removes the local session only and revokes no token.
# pass-cli gets no stdin, and what it writes to stderr is discarded. Every call also gets PROTON_PASS_AGENT_REASON, which
# pass-cli requires for a token made for AI agents: the caller's own value, else `tackroom: scope <scope>`. Sourced by bin/tackroom.

# shellcheck disable=SC1091,SC2015,SC2154 # found at run time, and linted on its own; set by bin/tackroom, which sources this file
[ -r "$lib/session.sh" ] && . "$lib/session.sh" || die proton-pass - "tackroom's own files are missing"

# proton_pass_cli <argument>...: the pass-cli on PATH (`exec`: never a function a caller exported), on this session. A
# subshell, so nothing set here stays. It gets a token only when TK_PROTON_TOKEN holds one. TK_PROTON_REASON is the
# scope's name, set by store_proton_pass.
# sets: PROTON_PASS_PERSONAL_ACCESS_TOKEN PROTON_PASS_SESSION_DIR PROTON_PASS_KEY_PROVIDER PASS_LOG_LEVEL PROTON_PASS_AGENT_REASON
proton_pass_cli() (
  unset -v PROTON_PASS_PERSONAL_ACCESS_TOKEN
  [ -z "${TK_PROTON_TOKEN-}" ] || export PROTON_PASS_PERSONAL_ACCESS_TOKEN="$TK_PROTON_TOKEN"
  unset -v TK_PROTON_TOKEN
  export PROTON_PASS_SESSION_DIR="$TK_SESSION_DIR" PROTON_PASS_KEY_PROVIDER=fs PASS_LOG_LEVEL=off
  # a login variable of some scope (a onepassword scope's token, say) is never sent as the reason
  # shellcheck disable=SC2154 # set by bin/tackroom, which sources this file
  [[ $tk_logins_all != *" PROTON_PASS_AGENT_REASON "* ]] || unset -v PROTON_PASS_AGENT_REASON
  export PROTON_PASS_AGENT_REASON="${PROTON_PASS_AGENT_REASON:-tackroom: scope $TK_PROTON_REASON}"
  tk_theirs
  exec pass-cli "$@" < /dev/null
)

# the three functions session.sh calls, each with its output thrown away
proton_pass_alive() { TK_PROTON_TOKEN='' proton_pass_cli info; }
proton_pass_login() { TK_PROTON_TOKEN=$TK_BOOTSTRAP proton_pass_cli login; }
proton_pass_logout() { TK_PROTON_TOKEN='' proton_pass_cli logout --force; }

# proton_pass_read <ref>: sets value, trailing newlines removed; fails as pass-cli does
# sets: value
proton_pass_read() {
  # the braces' redirect also swallows bash's own warnings about the output
  { value=$(TK_PROTON_TOKEN='' proton_pass_cli item view -- "$1"); } 2>/dev/null
}

# check_proton_pass <scope> <ref> <login-env> <login-file>: what the config and the host alone decide, before any store is
# read; ends tackroom with the error shape
check_proton_pass() {
  # exactly share, item and field: without a field pass-cli shows the whole item
  [[ $2 == pass://?*/?*/?* && $2 != pass://*/*/*/* && $2 != *$'\n'* ]] || die proton-pass "$1" "not a pass:// reference"
  # the token would be sent as the reason
  [ "$3" != PROTON_PASS_AGENT_REASON ] || die proton-pass "$1" "bad login-env"
  [ -n "$3" ] || [ -n "${4-}" ] || die proton-pass "$1" "no login token"
  # -P: a program on PATH, which is what exec runs; before any session folder or lock is made
  type -P pass-cli > /dev/null || die proton-pass "$1" "pass-cli is not on your PATH"
}

# store_proton_pass <scope> <ref> <login-env> <login-file>: sets value, or ends tackroom with the error shape. check_scope
# has run check_proton_pass first
store_proton_pass() {
  local tk_source=
  [ -z "$3" ] || tk_source=env:$3
  [ -z "${4-}" ] || tk_source=file:$4
  # local: every pass-cli call below sees it, tk_session's included, and it is gone before `run` starts its command
  local TK_PROTON_REASON=$1
  export -n TK_PROTON_REASON # a caller may have exported the name
  tk_session proton-pass "$1" "$tk_source" 7200
  if ! proton_pass_read "$2"; then
    # the session may have ended early: tk_session asks `pass-cli info` under its lock, keeps a session that works and
    # logs in again for one that does not. The stamp is left alone: a wrong reference costs no login, and another
    # caller's read in the same folder is not thrown away.
    # debt: if `pass-cli info` passes on a session whose reads Proton refuses, the scope fails until the session is remade
    # (at most about 100 minutes); upgrade path: log in again on a read that fails twice with a session that works
    tk_session proton-pass "$1" "$tk_source" 7200
    proton_pass_read "$2" || die proton-pass "$1" "the read failed"
  fi
  [[ $value == *[![:space:]]* ]] || die proton-pass "$1" "pass-cli printed no value"
}
