#!/usr/bin/env bash
# LIVE: tackroom's proton-pass store against a real Proton Pass account. It runs only with TACKROOM_LIVE=1, never in CI
# or a whole run, and prints no value and no token. It needs pass-cli, a vault tackroom-live holding a login item
# tackroom-live whose password is exactly tackroom-live-ok, and a throwaway access token that reads that vault only,
# in a file of mode 600 named by TACKROOM_LIVE_TOKEN. Afterwards delete the token and the vault.
# Usage: TACKROOM_LIVE=1 TACKROOM_LIVE_TOKEN=<path> bash tests/live/proton-pass.sh
set -u
if [ "${TACKROOM_LIVE-}" != 1 ]; then echo "skipped: a live test runs only with TACKROOM_LIVE=1"; exit 0; fi
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=tests/cli.sh
. "$root/tests/cli.sh"
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
if [ -z "${TACKROOM_LIVE_TOKEN-}" ] || [ ! -r "$TACKROOM_LIVE_TOKEN" ]; then
  echo "FAIL TACKROOM_LIVE_TOKEN names no readable token file"; exit 1
fi
LIVE_TOKEN=$(cat "$TACKROOM_LIVE_TOKEN") || exit 1
export PATH="$HOME/.local/bin:$PATH"
pass-cli --version || { echo "FAIL no pass-cli"; exit 1; }
T=$(mktemp -d) || exit 1
dir=$T/state/tackroom/sessions/proton-pass.LIVE_TOKEN
# logout: the session tackroom made, ended by force; sets nothing
logout() { PROTON_PASS_SESSION_DIR=$dir PROTON_PASS_KEY_PROVIDER=fs pass-cli logout --force > /dev/null 2>&1; }
trap '[ ! -d "$dir" ] || logout; rm -rf "$T"' EXIT
mkdir -p "$T/home/.config/tackroom" "$T/state"
chmod 700 "$T" "$T/home" "$T/state"
(umask 077; printf '%s\n' 'scope.live.store=proton-pass' 'scope.live.ref=pass://tackroom-live/tackroom-live/password' \
  'scope.live.env=LIVE_VALUE' 'scope.live.login-env=LIVE_TOKEN' > "$T/home/.config/tackroom/config")
export HOME="$T/home" XDG_STATE_HOME="$T/state" LIVE_TOKEN

# look <name>: get prints the item's value; a value that differs is reported by its length only
look() {
  local got rc
  got=$("${TR[@]}" get live); rc=$?
  check "$1: exit 0" "$rc" 0
  if [ "$got" = tackroom-live-ok ]; then echo "ok   $1: the value matches"; else check "$1: the value" "differs (${#got} characters)" matches; fi
}
stamp() { cut -d' ' -f1 "$dir.stamp" 2>/dev/null; }

look get
first=$(stamp)
# shellcheck disable=SC2016 # the command is meant to expand in tackroom's child
"${TR[@]}" run live -- sh -c '[ "$LIVE_VALUE" = tackroom-live-ok ] && [ -z "${LIVE_TOKEN-}${PROTON_PASS_PERSONAL_ACCESS_TOKEN-}" ]'
check "run: the command has the value and no token" "$?" 0
sleep 2
look second-get
check "the login is kept" "${first:-none}" "$(stamp)"
logout; check "a forced logout" "$?" 0
look get-after-logout
exit $fail
