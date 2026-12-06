#!/usr/bin/env bash
# LICENSE is the canonical Apache License 2.0 text, byte for byte (it starts with a blank line). The checksum below is
# that text's. Usage: tests/unit/license.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
want=cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30
[ -f "$root/LICENSE" ] || { echo "FAIL LICENSE is missing"; exit 1; }
if command -v shasum >/dev/null 2>&1; then got=$(shasum -a 256 < "$root/LICENSE"); else got=$(sha256sum < "$root/LICENSE"); fi
got=${got%% *}
[ "$got" = "$want" ] || { echo "FAIL LICENSE is not the Apache 2.0 text: got '$got', want '$want'"; exit 1; }
echo "ok   LICENSE is the Apache 2.0 text"
