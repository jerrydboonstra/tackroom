#!/usr/bin/env bash
# tk_acl and the checks that use it, on both of its paths: macOS's `ls -le` entry lines (a file refuses any entry, a
# folder only one that grants) and GNU ls's + after the mode, with a stub ls that behaves as GNU's does, so the Linux
# path is proved on every host. On macOS, a GNU ls and stat first on PATH (Homebrew's coreutils) change nothing.
# Usage: tests/unit/private-acl.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d); trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
# shellcheck source=lib/tackroom/private.sh
. "$root/lib/tackroom/private.sh"
tk_me=$(id -u)
yes_no() { if "$@"; then echo yes; else echo no; fi; }
mkdir -p "$T/d/sub" "$T/gnu"; chmod 700 "$T" "$T/d" "$T/d/sub"; printf 'x\n' > "$T/d/sub/f"; chmod 600 "$T/d/sub/f"

echo "== GNU ls: a + after the mode is an ACL (a stub ls that refuses -e, as GNU's does)"
tk_mac_ls=$tk_ls tk_ls=ls # the ls on PATH, as on Linux, so the stub below is the one asked on every host
# shellcheck disable=SC2016 # the stub's own variables, expanded when it runs
printf '#!/bin/sh\ncase $1 in *e*) exit 2 ;; esac\nfor p; do case $p in -*) continue ;; esac\n  case $p in *acl*) m="-rw-------+" ;; *) m="-rw-------" ;; esac\n  echo "$m 1 u g 2 Jan 1 00:00 $p"; done\n' > "$T/gnu/ls"
chmod 755 "$T/gnu/ls"
check "a path GNU marks with +: an ACL" "$(PATH="$T/gnu:$PATH" yes_no tk_acl file "$T/has-acl")" yes
check "a path GNU does not mark: none" "$(PATH="$T/gnu:$PATH" yes_no tk_acl file "$T/plain")" no
check "a folder GNU marks with +: an ACL (GNU cannot tell allow from deny, so it refuses)" "$(PATH="$T/gnu:$PATH" yes_no tk_acl folder "$T/acl-dir")" yes
check "one marked among several: an ACL" "$(PATH="$T/gnu:$PATH" yes_no tk_acl folder "$T/plain" "$T/acl-dir")" yes
printf '#!/bin/sh\nexit 1\n' > "$T/gnu/ls"
check "an ls that fails: counted as an entry" "$(PATH="$T/gnu:$PATH" yes_no tk_acl file "$T/plain")" yes
tk_ls=$tk_mac_ls

echo "== macOS: a GNU ls and stat first on PATH are not the ones asked"
if [ ! -d /proc/self/fd ]; then
  # stubs that behave as GNU's do here: ls refuses -e and marks every path with +, stat reads -f as --file-system
  # shellcheck disable=SC2016 # the stub's own variables, expanded when it runs
  printf '#!/bin/sh\ncase $1 in *e*) exit 2 ;; esac\nfor p; do case $p in -*) continue ;; esac; echo "drwx------+ 1 u g 2 Jan 1 00:00 $p"; done\n' > "$T/gnu/ls"
  printf '#!/bin/sh\necho "stat: cannot read file system information for %%i %%d" >&2; exit 1\n' > "$T/gnu/stat"
  chmod 755 "$T/gnu/ls" "$T/gnu/stat"
  check "a private file: still passes" "$(PATH="$T/gnu:$PATH" yes_no check_private "$T/d/sub/f" secret)" yes
  check "and the folders above it" "$(PATH="$T/gnu:$PATH" yes_no check_parents "$T/d/sub/f")" yes
  check "its inode and device: macOS's stat's" "$(PATH="$T/gnu:$PATH" tk_id "$T/d/sub/f")" "$(/usr/bin/stat -f '%i %d' -- "$T/d/sub/f")"
  rm -f "$T/gnu/stat"
else
  echo "ok   the macOS GNU-on-PATH cases: skipped, Linux asks the ls and stat on PATH"
fi

echo "== macOS: entry lines under each path"
if chmod +a 'group:everyone allow read' "$T/d/sub/f" 2>/dev/null; then
  check "a file with an entry that grants: refused" "$(yes_no check_private "$T/d/sub/f" secret)" no
  chmod -a 'group:everyone allow read' "$T/d/sub/f"
  chmod +a 'group:everyone deny write' "$T/d/sub/f"
  check "a file with an entry that only denies: refused all the same" "$(yes_no check_private "$T/d/sub/f" secret)" no
  chmod -N "$T/d/sub/f"
  check "control: the file with no entry passes" "$(yes_no check_private "$T/d/sub/f" secret)" yes
  chmod +a 'group:everyone deny delete' "$T/d/sub"
  check "a folder above with an entry that only denies (as every macOS home has): passes" "$(yes_no check_parents "$T/d/sub/f")" yes
  chmod -N "$T/d/sub"; chmod +a 'group:everyone allow add_file,delete_child' "$T/d/sub"
  check "a folder above with an entry that grants: refused" "$(yes_no check_parents "$T/d/sub/f")" no
  chmod -N "$T/d/sub"
else
  echo "ok   the macOS entry-line cases: skipped, chmod +a is macOS only (the GNU path is proved above)"
fi
exit $fail
