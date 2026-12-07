#!/usr/bin/env bash
# docs/config.md and docs/contract.md say what a Proton Pass token made for AI agents needs, and what tackroom does about it.
# Usage: tests/unit/agent-reason-doc.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
sentence='A token made with '\''Use for AI agent'\'' ticked makes pass-cli require PROTON_PASS_AGENT_REASON on every call; tackroom sets it for you (to your own value if you set one, else `tackroom: scope <scope>`).'
for f in docs/config.md docs/contract.md; do
  check "$f holds the agent reason sentence" "$(grep -q -F -e "$sentence" "$root/$f" && echo yes)" yes
done
exit $fail
