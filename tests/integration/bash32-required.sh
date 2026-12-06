#!/usr/bin/env bash
# The bash32 check's switch: with BASH32_REQUIRED=1, a /bin/bash that isn't 3.2 fails the check and names the version it
# found; without it, the check says it skipped and exits 0, as before. BASH32_BIN points the check at a stand-in bash here,
# so the test runs the same on any host. Usage: tests/integration/bash32-required.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
# a stand-in bash that says it is 5.2, whatever it is asked
printf '#!/bin/sh\necho 5.2\n' > "$T/bash5"; chmod +x "$T/bash5"

out=$(BASH32_BIN="$T/bash5" BASH32_REQUIRED=1 bash "$root/tests/integration/bash32.sh" 2>&1); rc=$?
check "required, and the bash is 5.2: it fails" "$([ "$rc" != 0 ] && echo fails || echo "exit $rc")" fails
check "required: it names the version it found" "$(grep -c 'is 5\.2, not 3\.2' <<<"$out" | tr -d ' ')" 1
check "required: it says what to do" "$(grep -c 'BASH32_BIN' <<<"$out" | tr -d ' ')" 1
check "required: it does not say skipped" "$(grep -c skipped <<<"$out" | tr -d ' ')" 0

out=$(BASH32_BIN="$T/bash5" bash "$root/tests/integration/bash32.sh" 2>&1); rc=$?
check "not required: exit 0" "$rc" 0
check "not required: it says it skipped, naming 5.2" "$(grep -c 'skipped: .*5\.2.*not 3\.2' <<<"$out" | tr -d ' ')" 1

out=$(BASH32_BIN="$T/none" BASH32_REQUIRED=1 bash "$root/tests/integration/bash32.sh" 2>&1); rc=$?
check "required, and there is no such bash: it fails, saying missing" "$([ "$rc" != 0 ] && grep -q missing <<<"$out" && echo fails)" fails

exit $fail
