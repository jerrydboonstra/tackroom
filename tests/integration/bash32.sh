#!/usr/bin/env bash
# Runs a list of tackroom's integration suites under bash 3.2 (macOS's /bin/bash), which tackroom must keep working on.
# Elsewhere it says it skipped. With BASH32_REQUIRED=1 (set by the CI jobs that mean to run it), a bash that isn't 3.2
# fails the check instead, naming the version it found. BASH32_BIN names the bash to use (default /bin/bash), for its own test.
# Usage: tests/integration/bash32.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
bash32=${BASH32_BIN:-/bin/bash}
fail=0
# shellcheck disable=SC2016 # the version is read by the bash under test, so the single quotes are meant
version=$("$bash32" -c 'echo "${BASH_VERSINFO[0]}.${BASH_VERSINFO[1]}"' 2>/dev/null)
if [ "$version" != 3.2 ]; then
  if [ "${BASH32_REQUIRED:-}" = 1 ]; then echo "FAIL $bash32 is ${version:-missing}, not 3.2, and BASH32_REQUIRED=1 says this run must use bash 3.2: run it on macOS, where /bin/bash is 3.2, or point BASH32_BIN at a bash 3.2"; exit 1; fi
  echo "skipped: $bash32 is ${version:-missing}, not 3.2"; exit 0
fi
echo "bash32: $("$bash32" --version | head -1)"
for t in contract-get contract-run get run status login-env onepassword session proton-pass install login-file login-scrub login-own-store config-checks-first options errors canary capture; do
  if out=$("$bash32" "$root/tests/integration/$t.sh" 2>&1); then echo "ok   $t under $bash32 3.2"
  else echo "FAIL $t under $bash32 3.2"; printf '%s\n' "$out" | grep '^FAIL' | head -8; fail=1; fi
done
exit $fail
