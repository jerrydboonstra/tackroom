#!/usr/bin/env bash
# One whole use case, offline: a scope whose token is in a login file and a scope of the command store, then `get` and a
# `run` whose output shows neither value. The login store is a fake pass-cli. Usage: tests/functional/command-store.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; STATE=$T/state
mkdir -p "$H/.config/tackroom" "$T/bin" "$T/keys"
cat > "$T/bin/pass-cli" <<'FAKE'
#!/usr/bin/env bash
case $1 in
  login) [ "${PROTON_PASS_PERSONAL_ACCESS_TOKEN-}" = fake-file-token ] && : > "$PROTON_PASS_SESSION_DIR/session" ;;
  info) [ -e "$PROTON_PASS_SESSION_DIR/session" ] ;;
  logout) rm -f "$PROTON_PASS_SESSION_DIR/session" ;;
  item) [ -e "$PROTON_PASS_SESSION_DIR/session" ] && echo fake-vault-value ;;
esac
FAKE
chmod 755 "$T/bin/pass-cli"
printf 'fake-file-token\n' > "$T/keys/token"; printf 'fake-local-value\n' > "$T/keys/local"
chmod 600 "$T/keys/token" "$T/keys/local"
printf '%s\n' 'scope.vault.store=proton-pass' 'scope.vault.ref=pass://share/item/field' 'scope.vault.env=VAULT_VALUE' \
  "scope.vault.login-file=$T/keys/token" 'scope.local.store=command' "scope.local.ref=cat $T/keys/local" \
  'scope.local.env=LOCAL_VALUE' > "$H/.config/tackroom/config"
chmod 600 "$H/.config/tackroom/config"
# tackroom <argument>...: sets rc; stdout in $T/out, stderr in $T/err
# sets: rc
tackroom() { env -i PATH="$T/bin:$PATH" HOME="$H" XDG_STATE_HOME="$STATE" "${TR[@]}" "$@" > "$T/out" 2> "$T/err"; rc=$?; }

tackroom get local
check "get from the command store" "$rc|$(cat "$T/out")" "0|fake-local-value"
tackroom get vault
check "get with the login file's token" "$rc|$(cat "$T/out")" "0|fake-vault-value"
# shellcheck disable=SC2016 # the command is meant to expand in tackroom's child
tackroom run local,vault -- sh -c 'echo "$LOCAL_VALUE $VAULT_VALUE"; echo "${#LOCAL_VALUE} ${#VAULT_VALUE}"; echo "$VAULT_VALUE" >&2'
check "run: the command has both values and shows neither" "$rc|$(tr '\n' '|' < "$T/out")$(cat "$T/err")" "0|*** ***|16 16|***"
tackroom status
check "status of both scopes succeeds and shows no value" "$rc|$(cat "$T/out" "$T/err" | grep -c -E 'fake-(file-token|local-value|vault-value)')" "0|0"
exit $fail
