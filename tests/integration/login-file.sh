#!/usr/bin/env bash
# Tests for a scope's login-file, a file holding a store's login token: the store that logs in gets its first line, no
# other call or run's command does, and a file that is not private is refused before any store program runs. Fake
# `pass-cli` and `op` stand first on PATH; no real store is asked. Usage: tests/integration/login-file.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; STATE=$T/state; CONF=$H/.config/tackroom/config; CALLS=$T/calls
mkdir -p "$H/.config/tackroom" "$T/bin" "$T/keys" "$T/other"
cat > "$T/bin/pass-cli" <<'FAKE'
#!/usr/bin/env bash
verb=$1; [ "$1" != item ] || verb="$1 $2"
echo "$verb|token=${PROTON_PASS_PERSONAL_ACCESS_TOKEN-unset}|seen=$(env | grep -c fake-token)|dir=${PROTON_PASS_SESSION_DIR-unset}" >> "$CALLS"
case $1 in
  login) : > "$PROTON_PASS_SESSION_DIR/session" ;;
  info) [ -e "$PROTON_PASS_SESSION_DIR/session" ] ;;
  logout) rm -f "$PROTON_PASS_SESSION_DIR/session" ;;
  item) echo the-secret ;;
esac
FAKE
cat > "$T/bin/op" <<'FAKE'
#!/usr/bin/env bash
echo "$1|token=${OP_SERVICE_ACCOUNT_TOKEN-unset}|seen=$(env | grep -c fake-token)" >> "$CALLS"
echo the-secret
FAKE
chmod +x "$T/bin/pass-cli" "$T/bin/op"

# swapbin <dir>: a find first on PATH that counts the real finds checking $TARGET itself down from the number in $SWAP,
# and after the one that reaches 0 moves $EVIL over $TARGET, once: the swap lands after the last check of the file and
# before tackroom opens it (a login-file is checked once when its scope is set up, and again just before its read)
swapbin() {
  mkdir -p "$1"
  # shellcheck disable=SC2016 # the stub's own variables, expanded when it runs
  printf '#!/bin/sh\n%s "$@"; rc=$?\nif [ -s "$SWAP" ] && [ "$1" = "$TARGET" ]; then n=$(($(cat "$SWAP") - 1)); if [ "$n" -le 0 ]; then rm -f "$SWAP"; mv -f "$EVIL" "$TARGET"; else echo "$n" > "$SWAP"; fi; fi\nexit $rc\n' "$(command -v find)" > "$1/find"
  chmod 755 "$1/find"
}
KEY=$T/keys/automation
# key <mode> <text>: the token file, made anew
key() { rm -rf "$KEY"; printf '%b' "$2" > "$KEY"; chmod "$1" "$KEY"; }
conf() { rm -rf "$STATE" "$CALLS"; printf '%s\n' "$@" > "$CONF"; chmod 600 "$CONF"; }
# scope <name> <store> [login-file]: its env is VALUE_<name>
scope() {
  local ref=pass://share/item/$1
  [ "$2" != onepassword ] || ref=op://vault/item/$1
  [ "$2" != command ] || ref='echo the-secret'
  printf 'scope.%s.store=%s\nscope.%s.ref=%s\nscope.%s.env=VALUE_%s\n' "$1" "$2" "$1" "$ref" "$1" "$1"
  [ -z "${3-}" ] || printf 'scope.%s.login-file=%s\n' "$1" "$3"
}
# run <variable=value>... -- <tackroom arguments>...: sets rc; stdout in $T/out, stderr in $T/err; the calls' log is new
# sets: rc
run() {
  local vars=()
  while [ "$1" != -- ]; do vars+=("$1"); shift; done
  shift
  : > "$CALLS"
  (cd "$T" && env -i PATH="$T/bin:$PATH" HOME="$H" XDG_STATE_HOME="$STATE" CALLS="$CALLS" ${vars[@]+"${vars[@]}"} "${TR[@]}" "$@") > "$T/out" 2> "$T/err"; rc=$?
}
same() { printf '%s' "$2" | cmp -s - "$1" && echo yes || echo "no: $(cat "$1")"; }
calls() { cat "$CALLS" 2>/dev/null; }
logins() { grep '^login|' "$CALLS" | cut -d'|' -f2; }
# hashed <path>: the session folder's name for a token file
hashed() { printf '%s' "$1" | perl -MDigest::SHA=sha256_hex -0777 -ne 'print substr(sha256_hex($_), 0, 16)'; }

echo "== proton-pass logs in with the file's first line"
key 600 'fake-token\r\nsecond-line\n'
conf "$(scope a proton-pass "$KEY")"; run -- get a
check "the value" "$rc|$(same "$T/out" $'the-secret\n')|$(same "$T/err" "")" "0|yes|yes"
check "the login call gets the token, its CR and later lines gone" "$(logins)" token=fake-token
check "no other pass-cli call has it" "$(grep -c '^item view|' "$CALLS")|$(grep -v '^login|' "$CALLS" | grep -v -c '|token=unset|seen=0|')" "1|0"
check "the session folder is named for the file's path" "$(grep -v -c "|dir=$STATE/tackroom/sessions/proton-pass.f-$(hashed "$KEY")\$" "$CALLS")" 0
run -- get a
check "a second get keeps the session" "$rc|$(logins)|$(grep -c '^info|' "$CALLS")" "0||1"
# the token is read again and no login follows, so this call must not get it: an exported TK_BOOTSTRAP would show here
check "the check of a kept session does not get the token" "$(grep '^info|' "$CALLS" | cut -d'|' -f2,3)" "token=unset|seen=0"
key 600 'fake-token'; conf "$(scope a proton-pass "$KEY")"; run -- get a
check "a file with no newline at its end" "$rc|$(logins)" "0|token=fake-token"
cp -p "$KEY" "$T/keys/dev"
conf "$(scope a proton-pass "$KEY")" "$(scope b proton-pass "$T/keys/dev")"; run -- run a,b -- true
check "two token files: two sessions" "$rc|$(grep -c '^login|' "$CALLS")|$(grep '^login|' "$CALLS" | cut -d'|' -f4 | sort -u | wc -l | tr -d ' ')" "0|2|2"

echo "== run's command does not get the token"
# the ref says clean or seen: a count would itself be a value, and masked in what the command prints
conf "$(scope a proton-pass "$KEY")" "$(printf 'scope.c.store=command\nscope.c.ref=env | grep -q fake-token && echo seen || echo clean\nscope.c.env=C')"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
run -- run a,c -- sh -c 'env | grep -c fake-token; [ "$C" = clean ] && echo ref-ok'
check "neither the command nor a later ref sees it" "$rc|$(same "$T/out" $'0\nref-ok\n')" "0|yes"
check "nor any call but the login" "$(grep -c '^item view|' "$CALLS")|$(grep -v '^login|' "$CALLS" | grep -v -c '|token=unset|seen=0|')" "1|0"
conf "$(scope a proton-pass "$KEY")"; run SHELLOPTS=allexport:xtrace -- run a -- sh -c 'env | grep -c fake-token || true'
check "nor with a caller's allexport and xtrace, and nothing traces it" "$rc|$(same "$T/out" $'0\n')|$(grep -c fake-token "$T/err")" "0|yes|0"

echo "== onepassword"
conf "$(scope a onepassword "$KEY")"; run -- get a
check "op's one call gets the token as its own variable" "$rc|$(calls)" "0|read|token=fake-token|seen=1"
run -- run a -- sh -c 'env | grep -c fake-token || true'
check "run's command does not" "$rc|$(same "$T/out" $'0\n')" "0|yes"
run OP_SERVICE_ACCOUNT_TOKEN=callers-own -- get a
check "the file's token wins over the caller's own" "$rc|$(calls)" "0|read|token=fake-token|seen=1"

key 400 'fake-token\n'; conf "$(scope a proton-pass "$KEY")"; run -- get a
check "a file only its owner may read (400) is taken" "$rc|$(logins)" "0|token=fake-token"

echo "== a file that is not private"
# refused <name> <store>: the error shape naming login-file, no store program run, and never the token
refused() {
  check "$1: exit 1, nothing on stdout, no store program" "$rc|$(same "$T/out" "")|$(calls)" "1|yes|"
  check "$1: one line naming the store and login-file, without the token" \
    "$(wc -l < "$T/err" | tr -d ' ')|$(grep -c "^tackroom: store $2 scope a: .*login-file" "$T/err")|$(grep -c fake-token "$T/err")" "1|1|0"
}
for store in proton-pass onepassword; do
  for mode in 640 620 610 604 602 601; do
    key "$mode" 'fake-token\n'; conf "$(scope a "$store" "$KEY")"; run -- get a
    refused "$store, mode $mode" "$store"
  done
  # made under umask 077: on macOS the link's own bits are then private too, so only the link check refuses it
  key 600 'fake-token\n'; (umask 077 && ln -sf "$KEY" "$T/keys/link"); conf "$(scope a "$store" "$T/keys/link")"; run -- get a
  refused "$store, a symbolic link" "$store"
  key 600 'fake-token\n'; ln -f "$KEY" "$T/keys/hard"
  check "$store: the token file has two hard links" "$(find "$KEY" -links 2 | grep -c .)" 1
  conf "$(scope a "$store" "$T/keys/hard")"; run -- get a
  refused "$store, a second hard link" "$store"
  rm -f "$T/keys/hard"
  mkdir -p "$T/pub"; chmod 777 "$T/pub"; printf 'fake-token\n' > "$T/pub/tok"; chmod 600 "$T/pub/tok"
  conf "$(scope a "$store" "$T/pub/tok")"; run -- get a
  refused "$store, in a folder others can write" "$store"
  chmod 757 "$T/pub"; run -- get a
  refused "$store, in a folder only others can write" "$store"
  chmod 777 "$T/pub"
  ln -sfn "$T/keys" "$T/pub/keys"; key 600 'fake-token\n'; conf "$(scope a "$store" "$T/pub/keys/automation")"; run -- get a
  refused "$store, through a linked folder in a folder others can write" "$store"
  # a private folder whose link leads into the open folder: the path as written is private, where it leads is not
  mkdir -p "$T/priv"; chmod 700 "$T/priv"; ln -sfn "$T/pub" "$T/priv/link"
  conf "$(scope a "$store" "$T/priv/link/tok")"; run -- get a
  refused "$store, through a private folder's link into a folder others can write" "$store"
  rm -rf "$T/priv"
  # a link through a link whose middle folder others can write: that folder is checked too
  mkdir -p "$T/safe" "$T/real2"; chmod 700 "$T/safe" "$T/real2"; printf 'fake-token\n' > "$T/real2/tok"; chmod 600 "$T/real2/tok"
  ln -sfn "$T/pub/hop" "$T/safe/link"; ln -sfn "$T/real2" "$T/pub/hop"
  conf "$(scope a "$store" "$T/safe/link/tok")"; run -- get a
  refused "$store, a link through a link in a folder others can write" "$store"
  rm -rf "$T/safe" "$T/real2" "$T/pub/hop"
  chmod 1777 "$T/pub"; conf "$(scope a "$store" "$T/pub/tok")"; run -- get a
  check "$store, in a folder others can write with its sticky bit: accepted" "$rc" 0
  rm -rf "$T/pub"
  # swapped between its check and its read: the open file is not the checked one
  swapbin "$T/swapbin"; key 600 'fake-token\n'; printf 'evil-token\n' > "$T/evil"; chmod 600 "$T/evil"; echo 2 > "$T/swap"  # at set-up, then just before the read
  conf "$(scope a "$store" "$KEY")"; run PATH="$T/swapbin:$T/bin:$PATH" SWAP="$T/swap" EVIL="$T/evil" TARGET="$KEY" -- get a
  check "$store: the swap happened" "$([ -e "$T/swap" ] && echo not-swapped || echo swapped)" swapped
  refused "$store, swapped after its check" "$store"
  check "$store, swapped: no store got the other file's token" "$(grep -c evil-token "$CALLS" "$T/err" 2>/dev/null | awk -F: '{n+=$NF} END {print n+0}')" 0
  key 600 'fake-token\n'
  if chmod +a 'group:everyone allow read' "$KEY" 2>/dev/null; then
    conf "$(scope a "$store" "$KEY")"; run -- get a
    refused "$store, macOS: an ACL entry" "$store"
  else
    echo "ok   $store, an ACL entry: skipped, chmod +a is macOS only"
  fi
  conf "$(scope a "$store" keys/automation)"; run -- get a
  refused "$store, a relative path" "$store"
  conf "$(scope a "$store" "$T/keys/none")"; run -- get a
  refused "$store, no such file" "$store"
  conf "$(scope a "$store" "$T/keys")"; run -- get a
  refused "$store, a folder" "$store"
  # another user's: `id` says one thing for the config's check and another for the token file's
  rm -f "$T/other/seen"
  printf '#!/bin/sh\nif [ -e "%s" ]; then echo 54321; else : > "%s"; exec %s -u; fi\n' "$T/other/seen" "$T/other/seen" "$(command -v id)" > "$T/other/id"
  chmod 755 "$T/other/id"
  conf "$(scope a "$store" "$KEY")"; run PATH="$T/other:$T/bin:$PATH" -- get a
  refused "$store, another user's" "$store"
  key 600 '\nfake-token\n'; conf "$(scope a "$store" "$KEY")"; run -- get a
  check "$store: an empty first line is no token" "$rc|$(same "$T/err" "tackroom: store $store scope a: no login token"$'\n')|$(calls)" "1|yes|"
done
key 640 'fake-token\n'; conf "$(scope a proton-pass "$KEY")"; run -- get a
check "the line names the file" "$(grep -c -F "$KEY" "$T/err")" 1

echo "== login-env and login-file together"
key 600 'fake-token\n'
both() { check "$1" "$rc|$(same "$T/err" "tackroom: store $2 scope a: both login-env and login-file"$'\n')|$(calls)" "1|yes|"; }
for store in proton-pass onepassword command; do
  conf "$(scope a "$store" "$KEY")" 'scope.a.login-env=TOK'; run TOK=env-token -- get a
  both "$store: the error shape, no store program" "$store"
done
conf "$(scope a proton-pass "$KEY")"; run TACKROOM_A_LOGIN_ENV=TOK TOK=env-token -- get a
both "one from the environment, one from the file" proton-pass
conf "$(scope a proton-pass "$KEY")" 'scope.a.login-env=TOK'; run TACKROOM_A_LOGIN_ENV= -- get a
check "an empty override leaves only the file" "$rc|$(logins)" "0|token=fake-token"

echo "== the environment's path wins"
conf "$(scope a proton-pass "$T/keys/none")"; run TACKROOM_A_LOGIN_FILE="$KEY" -- get a
check "over the file's key" "$rc|$(logins)" "0|token=fake-token"
conf "$(scope a proton-pass)"; run TACKROOM_A_LOGIN_FILE="$KEY" -- get a
check "and with no key at all" "$rc|$(logins)" "0|token=fake-token"
run login_file="$KEY" -- get a
check "a caller's variable named login_file is not read" "$rc|$(same "$T/err" $'tackroom: store proton-pass scope a: no login token\n')" "1|yes"

echo "== the command store takes no token"
conf "$(scope a command "$T/keys/none")"; run -- get a
check "it works whatever login-file names" "$rc|$(same "$T/out" $'the-secret\n')" "0|yes"

echo "== status"
conf 'store.old.deprecated=proton-pass' "$(scope a proton-pass "$KEY")"; run -- status
check "a moved scope with a login-file is read" "$rc|$(same "$T/out" $'a proton-pass moved-ok\n')" "0|yes"
conf "scope.a.login-file=$KEY"; run -- status
check "a scope with only that key is listed" "$rc|$(grep -c 'scope a: no store is set' "$T/err")" "1|1"
exit $fail
