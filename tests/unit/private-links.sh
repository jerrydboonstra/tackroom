#!/usr/bin/env bash
# check_parents and linked folders: a path through a link through another link has every folder it reaches checked,
# the middle one included; and a link is trusted only when it is yours or root's, since its owner can replace it even
# in a sticky folder. "Another user's link" needs no second user: tk_me is set to a uid that is not this user's, on a
# path whose every folder is root's, so this user's own link there counts as someone else's. Usage:
# tests/unit/private-links.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"; rm -f "${TL-}"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
# shellcheck source=lib/tackroom/private.sh
. "$root/lib/tackroom/private.sh"
me=$(id -u)
yes_no() { if "$@"; then echo yes; else echo no; fi; }
T=$(cd -P "$T" && pwd -P); chmod 700 "$T"

echo "== a link through a link: every folder reached is checked"
mkdir -p "$T/safe" "$T/shared" "$T/real/sub"; chmod 700 "$T/safe" "$T/real" "$T/real/sub"; chmod 777 "$T/shared"
ln -s "$T/shared/hop" "$T/safe/link"; ln -s "$T/real" "$T/shared/hop"
tk_me=$me
check "safe/link -> shared/hop -> real, shared open to all: refused" "$(yes_no check_parents "$T/safe/link/sub/f")" no
chmod 700 "$T/shared"
check "the same with shared private: passes" "$(yes_no check_parents "$T/safe/link/sub/f")" yes
chmod 777 "$T/shared"; rm "$T/shared/hop"; ln -s ../real "$T/shared/hop"
check "a relative second hop, shared open to all: refused" "$(yes_no check_parents "$T/safe/link/sub/f")" no
ln -s loop "$T/safe/loop"
check "a link to itself: refused" "$(yes_no check_parents "$T/safe/loop/f")" no

echo "== a link target that ends in a newline names that folder, not the one without it"
nl=$'\n'
mkdir -p "$T/v/unsafe$nl" "$T/v/unsafe" "$T/w"; chmod 700 "$T/v" "$T/v/unsafe" "$T/w"; chmod 777 "$T/v/unsafe$nl"
ln -s "$T/v/unsafe$nl" "$T/w/abs"
check "an absolute target ending in a newline, that folder open to all: refused" "$(yes_no check_parents "$T/w/abs/f")" no
ln -s "../v/unsafe$nl" "$T/w/rel"
check "a relative target ending in a newline, the same: refused" "$(yes_no check_parents "$T/w/rel/f")" no
ln -s "$T/v/unsafe" "$T/w/plain"
check "control: the private folder without the newline passes" "$(yes_no check_parents "$T/w/plain/f")" yes

echo "== a link is trusted only when it is yours or root's"
# the system's sticky temp folder, whose folders above are root's
st=$(cd -P /tmp && pwd -P)
TL=$st/tackroom-links-test.$$.$RANDOM
if [ -k "$st" ] && ln -s /usr "$TL" 2>/dev/null; then
  tk_me=$me
  check "control: your own link in $st, to /usr: passes" "$(yes_no check_parents "$TL/bin/env")" yes
  tk_me=$((me + 1))
  check "the same link as another user's (tk_me not its owner): refused" "$(yes_no check_parents "$TL/bin/env")" no
  tk_me=$me
else
  echo "ok   another user's link: skipped, $st is not sticky or a link cannot be made there"
fi
exit $fail
