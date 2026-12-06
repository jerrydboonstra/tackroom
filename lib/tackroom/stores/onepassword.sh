# shellcheck shell=bash
# The onepassword store: ref is an op:// secret reference, read with `op read`. With a login-env name or a login-file path, the
# variable or the file's first line holds a 1Password service account token, which only that one op call gets, as OP_SERVICE_ACCOUNT_TOKEN. With
# none, op uses its own sign-in, and its desktop app may prompt: nothing checks first, since `op whoami` can fail where
# `op read` would have prompted and worked. Never `op signin`. tackroom keeps no session: op keeps its own. op gets no
# stdin and what it writes to stderr is discarded. Sourced by bin/tackroom.
# `exec` runs the op on PATH, never a shell function the caller exported. Locals start with tk_: a login-env may not, so
# none can hide the variable it names.
# debt: one `op read` for each scope, and 1Password caps how many reads a service account token gets in an hour; if
# `run` meets that cap, read a run's references through one op call

# check_onepassword <scope> <ref> <login-env> <login-file>: what the config and the host alone decide, before any store is
# read; ends tackroom with the error shape
check_onepassword() {
  [[ $2 == op://* ]] || die onepassword "$1" "not an op:// reference"
  # -P: a program on PATH, which is what exec in store_onepassword runs
  type -P op >/dev/null || die onepassword "$1" "op is not on your PATH"
}

# store_onepassword <scope> <ref> <login-env> <login-file>: sets value, or ends tackroom with the error shape. check_scope
# has run check_onepassword first
# sets: value OP_SERVICE_ACCOUNT_TOKEN
store_onepassword() {
  local tk_token=
  export -n tk_token # a caller's allexport must not hand it to a child
  if [ -n "$3" ]; then
    # held: it came from the environment, so a variable of tackroom's own with that name is never sent as the token
    held "$3" && tk_token=${!3-} && [ -n "$tk_token" ] || die onepassword "$1" "no login token"
  elif [ -n "${4-}" ]; then
    tk_token=$(login_file_token onepassword "$1" "$4") || exit 1
  fi
  # the braces' redirect also swallows bash's own warnings about the output
  {
    value=$(
      # shellcheck disable=SC2154 # tk_logins_all: set by bin/tackroom, which sources this file
      if [ -n "$tk_token" ]; then
        [ -z "$3" ] || unset -v "$3"
        export OP_SERVICE_ACCOUNT_TOKEN="$tk_token"
      elif held OP_SERVICE_ACCOUNT_TOKEN && [[ $tk_logins_all != *" OP_SERVICE_ACCOUNT_TOKEN "* ]]; then
        export OP_SERVICE_ACCOUNT_TOKEN # the caller's own, as op would have had it, when no scope names it as its login-env
      fi
      tk_theirs
      exec op read -- "$2" </dev/null
    )
  } 2>/dev/null || die onepassword "$1" "op read failed"
  [[ $value == *[![:space:]]* ]] || die onepassword "$1" "op read printed no value"
}
