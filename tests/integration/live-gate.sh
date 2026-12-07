#!/usr/bin/env bash
# The live tier's gate: without TACKROOM_LIVE=1 a live test skips and calls nothing. With it, and a fake pass-cli
# standing in for the account, the Proton Pass check goes through, printing no value and no token.
# Usage: tests/integration/live-gate.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
mkdir -p "$T/bin" "$T/home"
cat > "$T/bin/pass-cli" <<'FAKE'
#!/usr/bin/env bash
echo "$1" >> "$CALLS"
case $1 in
  --version) echo "fake pass-cli" ;;
  login) : > "$PROTON_PASS_SESSION_DIR/session" ;;
  info) [ -e "$PROTON_PASS_SESSION_DIR/session" ] ;;
  logout) rm -f "$PROTON_PASS_SESSION_DIR/session" ;;
  item) echo "${FAKE_VALUE-tackroom-live-ok}" ;;
esac
FAKE
chmod 755 "$T/bin/pass-cli"
printf 'fake-live-token\n' > "$T/token"; chmod 600 "$T/token"
# live <variable=value>...: the live script with the fake first on PATH; sets rc, output in $T/out
# sets: rc
live() {
  rm -f "$T/calls"
  env -i PATH="$T/bin:$PATH" HOME="$T/home" CALLS="$T/calls" TACKROOM_BIN="${TACKROOM_BIN-}" "$@" "$BASH" "$root/tests/live/proton-pass.sh" > "$T/out" 2>&1; rc=$?
}
calls() { if [ -e "$T/calls" ]; then awk 'END { print NR }' "$T/calls"; else echo 0; fi; }
for gate in TACKROOM_LIVE= TACKROOM_LIVE=0 TACKROOM_LIVE=yes; do
  live "$gate" TACKROOM_LIVE_TOKEN="$T/token"
  check "$gate: skipped, pass-cli not called" "$rc|$(grep -c '^skipped:' "$T/out")|$(calls)" "0|1|0"
done
live TACKROOM_LIVE=1 TACKROOM_LIVE_TOKEN="$T/token"
check "TACKROOM_LIVE=1: the check passes" "$rc|$(grep -c '^FAIL' "$T/out")" "0|0"
check "it prints no value and no token" "$(grep -c -E 'tackroom-live-ok|fake-live-token' "$T/out")" 0
live TACKROOM_LIVE=1 TACKROOM_LIVE_TOKEN="$T/token" FAKE_VALUE=another-value
check "a wrong value fails it, unprinted" "$rc|$(grep -c 'another-value' "$T/out")" "1|0"
live TACKROOM_LIVE=1 TACKROOM_LIVE_TOKEN="$T/none"
check "no token file: it fails before pass-cli" "$rc|$(calls)" "1|0"
exit $fail
