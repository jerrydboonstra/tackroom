#!/usr/bin/env bash
# Tests for the onepassword store, with a fake `op` first on PATH that logs its arguments and what it sees of the
# environment, and writes the token and other text to stderr. No real 1Password is asked. The last part holds a sample of
# a real op's `read` help (tests/samples/, from op 2.39.0, captured in an empty home) to what the adapter relies on: after
# an op update, capture the same file into a folder and run with TACKROOM_OP_SAMPLES=<folder>. Usage: tests/integration/onepassword.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; CONF=$H/.config/tackroom/config; CALLS=$T/calls
mkdir -p "$H/.config/tackroom" "$T/bin"
cat > "$T/bin/op" <<'FAKE'
#!/usr/bin/env bash
printf '%s|token=%s|TOK=%s|stdin=%s\n' "$*" "${OP_SERVICE_ACCOUNT_TOKEN-unset}" "${TOK-unset}" "$(cat | head -c 20)" >> "$CALLS"
echo "op-noise ${OP_SERVICE_ACCOUNT_TOKEN-} for $*" >&2
case $1 in
  read) printf '%b' "${FAKE_VALUE-the-secret\n}"; exit "${FAKE_READ_RC:-0}" ;;
esac
exit 64
FAKE
chmod +x "$T/bin/op"

conf() { printf '%s\n' "$@" > "$CONF"; chmod 600 "$CONF"; }
# scope <name> [login-env] [ref]: a onepassword scope whose env is VALUE_<name>
scope() {
  printf 'scope.%s.store=onepassword\nscope.%s.ref=%s\nscope.%s.env=VALUE_%s\n' "$1" "$1" "${3-op://vault/item/$1}" "$1" "$1"
  [ -z "${2-}" ] || printf 'scope.%s.login-env=%s\n' "$1" "$2"
}
# run <variable=value>... -- <tackroom arguments>...: sets rc; stdout in $T/out, stderr in $T/err; the fake's log is new
# sets: rc
run() {
  local vars=()
  while [ "$1" != -- ]; do vars+=("$1"); shift; done
  shift
  rm -f "$CALLS"
  (cd "$T" && echo callers-stdin | env -i PATH="$T/bin:$PATH" HOME="$H" CALLS="$CALLS" ${vars[@]+"${vars[@]}"} "${TR[@]}" "$@") > "$T/out" 2> "$T/err"; rc=$?
}
same() { printf '%s' "$2" | cmp -s - "$1" && echo yes || echo "no: $(cat "$1")"; }
calls() { cat "$CALLS" 2>/dev/null; }
subcommands() { calls | cut -d'|' -f1 | cut -d' ' -f1 | tr '\n' ' '; }
# error <reason>: yes when stderr is exactly the one line for scope a; then yes when stdout is empty
error() { echo "$(same "$T/err" "tackroom: store onepassword scope a: $1"$'\n')|$(same "$T/out" '')"; }

echo "== get with no login-env"
conf "$(scope a)"
run -- get a
check "the value and nothing else" "$rc|$(same "$T/out" $'the-secret\n')|$(same "$T/err" '')" "0|yes|yes"
check "one read with the ref after --, nothing asked first, no stdin" "$(calls)" "read -- op://vault/item/a|token=unset|TOK=unset|stdin="
run OP_SERVICE_ACCOUNT_TOKEN=callers-own -- get a
check "the caller's own service account token is left for op" "$rc|$(calls | grep -c 'token=callers-own')" "0|1"

echo "== get with a login-env"
conf "$(scope a TOK)"
run TOK=tok-123 -- get a
check "one read, with the token as op's own variable and not under its name" "$rc|$(calls)" \
  "0|read -- op://vault/item/a|token=tok-123|TOK=unset|stdin="
check "the value and nothing else" "$(same "$T/out" $'the-secret\n')|$(same "$T/err" '')" "yes|yes"
run TOK=tok-123 OP_SERVICE_ACCOUNT_TOKEN=callers-own -- get a
check "the named token wins over the caller's own" "$rc|$(calls | grep -c 'token=tok-123')" "0|1"
run -- get a
check "an unset login variable: the error shape, op not run" "$rc|$(error 'no login token')|$(calls)" "1|yes|yes|"
run TOK= -- get a
check "an empty one: the same" "$rc|$(error 'no login token')|$(calls)" "1|yes|yes|"
conf "$(scope a ref)"
run -- get a
check "a login-env named like a variable tackroom uses is not read from it" "$rc|$(error 'no login token')|$(calls)" "1|yes|yes|"
conf "$(scope a OP_SERVICE_ACCOUNT_TOKEN)"
run OP_SERVICE_ACCOUNT_TOKEN=tok-9 -- get a
check "login-env may be op's own variable" "$rc|$(calls | grep -c 'token=tok-9')" "0|1"

echo "== failures"
conf "$(scope a)"
run FAKE_READ_RC=1 -- get a
check "op read fails: the error shape, op's text and its value kept" "$rc|$(error 'op read failed')|$(subcommands)" "1|yes|yes|read "
run FAKE_VALUE= -- get a
check "op prints nothing" "$rc|$(error 'op read printed no value')|$(subcommands)" "1|yes|yes|read "
run 'FAKE_VALUE= \n\t\n' -- get a
check "op prints only whitespace" "$rc|$(error 'op read printed no value')" "1|yes|yes"
run 'FAKE_VALUE= two\nlines \n\n\n' -- get a
check "only trailing newlines are removed" "$rc|$(same "$T/out" $' two\nlines \n')" "0|yes"
for ref in '--help' 'vault/item/a' 'OP://vault/item/a'; do
  conf "$(scope a '' "$ref")"
  run -- get a
  check "ref $ref: the error shape, op not run" "$rc|$(error 'not an op:// reference')|$(calls)" "1|yes|yes|"
done
conf "$(scope a TOK)"
run TOK=tok-123 FAKE_READ_RC=1 -- get a
check "a failing read with a token: no token on stderr" "$rc|$(error 'op read failed')" "1|yes|yes"

echo "== no op on PATH"
mkdir "$T/noop"
for tool in dirname readlink id find tr printenv ls stat lsof; do ! p=$(command -v "$tool") || ln -s "$p" "$T/noop/$tool"; done  # lsof: macOS only
for login in '' TOK; do
  conf "$(scope a $login)"
  run PATH="$T/noop" TOK=tok-123 -- get a
  check "login-env '$login': the error line says op is missing" "$rc|$(error 'op is not on your PATH')" "1|yes|yes"
done

echo "== run"
# shows: what the command that run starts sees
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
shows='echo "${TOK-gone} ${OP_SERVICE_ACCOUNT_TOKEN-gone}"'
conf "$(scope a TOK)"
run TOK=tok-123 -- run a -- sh -c "$shows"
check "with a login-env, the command has neither variable" "$rc|$(same "$T/out" $'gone gone\n')" "0|yes"
check "and the read had the token only as op's variable" "$(calls)" "read -- op://vault/item/a|token=tok-123|TOK=unset|stdin="
run TOK=tok-123 OP_SERVICE_ACCOUNT_TOKEN=callers-own -- run a -- sh -c "$shows"
check "nor the caller's own service account token" "$rc|$(same "$T/out" $'gone gone\n')" "0|yes"
conf "$(scope a)"
run OP_SERVICE_ACCOUNT_TOKEN=callers-own -- run a -- sh -c "$shows"
check "without a login-env, the command does not get the caller's token either" "$rc|$(same "$T/out" $'gone gone\n')" "0|yes"
conf 'scope.c.store=command' 'scope.c.ref=echo v' 'scope.c.env=C' "$(scope a)"
run OP_SERVICE_ACCOUNT_TOKEN=callers-own -- run c,a -- sh -c "$shows"
check "nor when it is one scope of several" "$rc|$(same "$T/out" $'gone gone\n')" "0|yes"
conf 'scope.c.store=command' 'scope.c.ref=echo v' 'scope.c.env=C'
run OP_SERVICE_ACCOUNT_TOKEN=callers-own -- run c -- sh -c "$shows"
check "a run with no onepassword scope keeps it" "$rc|$(same "$T/out" $'gone callers-own\n')" "0|yes"
conf "$(scope a | sed 's/env=VALUE_a/env=OP_SERVICE_ACCOUNT_TOKEN/')"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run -- run a -- sh -c '[ "$OP_SERVICE_ACCOUNT_TOKEN" = the-secret ] && echo its-value'
check "a scope whose env is that name gets its value" "$rc|$(same "$T/out" $'its-value\n')" "0|yes"

echo "== status reads a moved scope"
conf 'store.old.deprecated=onepassword' "$(scope a TOK)"
run TOK=tok-123 -- status
check "moved-ok" "$rc|$(same "$T/out" $'a onepassword moved-ok\n')|$(same "$T/err" '')" "0|yes|yes"

echo "== a real op's command line, as sampled"
samples=${TACKROOM_OP_SAMPLES:-$root/tests/samples}
# usage <file>: its Usage line, single-spaced
usage() { sed -n 's/^Usage:  *//p' "$samples/$1" 2>/dev/null | tr -s ' ' | sed 's/ *$//'; }
# has <file> <text>: yes when the file holds it
has() { grep -q -F -- "$2" "$samples/$1" 2>/dev/null && echo yes; }
check "read takes one reference" "$(usage op-read-help.txt)" "op read <reference> [flags]"
check "a reference is an op:// one" "$(has op-read-help.txt 'op read op://')" yes
exit $fail
