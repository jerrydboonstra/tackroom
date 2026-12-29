#!/usr/bin/env bash
# Tests for install.sh: a copy of the repository installs into a scratch HOME, a second run changes nothing, and each
# refusal comes before anything is written. Usage: tests/integration/install.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
R=$T/repo; H=$T/home
mkdir -p "$R" "$H" "$T/elsewhere"
cp -R "$root/bin" "$root/lib" "$R/"  # bash-only: install.sh installs the bash build
[ ! -f "$root/install.sh" ] || cp "$root/install.sh" "$R/"
# install [argument...]: the copy's install.sh, run from another folder; sets rc, output in $T/out
# sets: rc
install() { (cd "$T/elsewhere" && env -i PATH="$PATH" HOME="$H" "$BASH" "$R/install.sh" "$@") > "$T/out" 2>&1; rc=$?; }
fresh() { rm -rf "$H"; mkdir -p "$H"; }
# listing: everything under HOME, with where a link leads
listing() { local f; (cd "$H" && find . | sort | while IFS= read -r f; do if [ -L "$f" ]; then echo "$f -> $(readlink "$f")"; else echo "$f"; fi; done); }
# state: each installed file's checksum and modification time (perl: stat's options differ between macOS and Linux)
state() {
  local f
  (cd "$H" && find . \( -type f -o -type l \) | sort | while IFS= read -r f; do
    echo "$f $(perl -e 'print((lstat $ARGV[0])[9])' "$f") $(cksum < "$f")"
  done)
}
link=$H/.local/bin/tackroom
real=$H/.local/share/tackroom/bin/tackroom
# works: a command-store scope set up in the scratch HOME, read through the installed command from another folder
works() {
  mkdir -p "$H/.config/tackroom"
  printf 'scope.one.store=command\nscope.one.ref=echo fake-installed-value\n' > "$H/.config/tackroom/config"
  chmod 600 "$H/.config/tackroom/config"
  (cd "$T/elsewhere" && env -i PATH="$PATH" HOME="$H" "$BASH" "$link" get one 2>&1)
}

echo "== a caller's CDPATH (a folder holding another tackroom first, and the usual . first)"
mkdir -p "$T/parent" "$T/decoy/tackroom"
cp -R "$R" "$T/parent/tackroom"
for cdp in "$T/decoy:." ".:$T/decoy"; do
  fresh
  (cd "$T/parent" && env -i PATH="$PATH" HOME="$H" CDPATH="$cdp" "$BASH" tackroom/install.sh) > "$T/out" 2>&1; rc=$?
  check "tackroom/install.sh with CDPATH=$cdp: installs from its own folder, no output names the other folder" "$rc|$(grep -c "$T/decoy" "$T/out")|$(readlink "$link")" "0|0|$real"
done

echo "== install, then use it from another folder"
install
check "exit 0" "$rc" 0
check "the command is a link to the installed script" "$(readlink "$link")" "$real"
check "get through it prints the value" "$(works)" fake-installed-value
check "every file of lib/tackroom is installed as it is" "$(diff -r "$R/lib/tackroom" "$H/.local/share/tackroom/lib/tackroom" 2>&1)" ""

echo "== only tackroom's own files are installed"
# a copy of the clone with what an editor or a file browser leaves behind; the list is taken before they are planted
S=$T/stray; mkdir -p "$S"; cp -R "$R/bin" "$R/lib" "$R/install.sh" "$S/"  # bash-only: install.sh installs the bash build
# libfiles <folder>: the files of its lib/tackroom
libfiles() { (cd "$1" && find lib/tackroom -type f | LC_ALL=C sort); }
own=$(libfiles "$S")  # bash-only: install.sh installs the bash build
for stray in .DS_Store 'run.sh~' .run.sh.swp stores/command.sh.bak .hidden.sh .old/run.sh stores/.old/lock.pl; do
  f=$S/lib/tackroom/$stray; mkdir -p "${f%/*}"; echo stray > "$f"  # bash-only: install.sh installs the bash build
done
R_kept=$R; R=$S; fresh; install; R=$R_kept
check "exit 0" "$rc" 0
check "the installed lib files are the clone's own, and no stray" "$(libfiles "$H/.local/share/tackroom")" "$own"
fresh; install

echo "== a second run"
# an old time on every installed file, so a rewrite within the same second still shows
find "$H/.local" -type f -exec touch -t 202001010000 {} +
before=$(state)
install
check "exit 0" "$rc" 0
check "no installed file's bytes or modification time change" "$(state)" "$before"
check "it says nothing was installed" "$(cat "$T/out")" ""
echo '# changed' >> "$R/lib/tackroom/run.sh"
install
check "a changed file is installed again" "$rc|$(cmp -s "$R/lib/tackroom/run.sh" "$H/.local/share/tackroom/lib/tackroom/run.sh" && echo same)" "0|same"

# refused <name> <argument...>: exit 1, one line starting "install:", and HOME as it was
refused() {
  local name=$1 before
  shift
  before=$(listing)
  install "$@"
  check "$name: exit 1 with one line" "$rc|$(wc -l < "$T/out" | tr -d ' ')|$(grep -c '^install: ' "$T/out")" "1|1|1"
  check "$name: nothing written" "$(listing)" "$before"
}

echo "== refusals"
fresh; mkdir -p "$T/lone"; [ ! -f "$R/install.sh" ] || cp "$R/install.sh" "$T/lone/"
R_kept=$R; R=$T/lone; refused "outside tackroom's folder"; R=$R_kept
fresh; mkdir -p "$H/.local/bin"; echo mine > "$link"
refused "another file in the command's place"
check "that file is kept" "$(cat "$link")" mine
fresh; mkdir -p "$H/.local/bin"; ln -s "$T/elsewhere/other" "$link"
refused "another link in the command's place"
fresh; mkdir -p "$link"
refused "a folder in the command's place, even with --force" --force
fresh; mkdir -p "$H/.local/share"; echo mine > "$H/.local/share/tackroom"
refused "a file where an install folder goes"
fresh; mkdir -p "$H/.local/share/tackroom/lib/tackroom/run.sh"
refused "a folder where an installed file goes"
fresh
refused "an unknown argument" --other

echo "== --force replaces what is in the command's place"
fresh; mkdir -p "$H/.local/bin"; echo mine > "$link"
install --force
check "exit 0, and the link" "$rc|$(readlink "$link")" "0|$real"
fresh; mkdir -p "$H/.local/bin" "$T/folder"; ln -s "$T/folder" "$link"
install --force
check "a link to a folder is replaced, and nothing goes into the folder" "$rc|$(readlink "$link")|$(ls -A "$T/folder")" "0|$real|"

echo "== make install, where there is a Makefile"
if [ -f "$root/Makefile" ] && command -v make >/dev/null; then
  cp "$root/Makefile" "$R/"; fresh
  # sets: rc
  mk() { env -i PATH="$PATH" HOME="$H" make -C "$R" "$@" > "$T/out" 2>&1; rc=$?; }
  mk install
  check "make install: exit 0, and get prints the value" "$rc|$(works)" "0|fake-installed-value"
  rm -f "$link"; echo mine > "$link"
  mk install
  check "make install leaves another file alone" "$([ "$rc" -ne 0 ] && echo refused)|$(cat "$link")" "refused|mine"
  mk install FORCE=1
  check "make install FORCE=1 replaces it" "$rc|$(readlink "$link")" "0|$real"
else
  echo "skipped: no Makefile or no make"
fi

# A failure part-way: one `install:` line and no temp file left. planted <program> <call>: that call of the program fails,
# the rest run the real one
# sets: rc
planted() {
  local real
  real=$(command -v "$1")
  fresh; rm -rf "$T/stub" "$T/calls"; mkdir -p "$T/stub"
  # shellcheck disable=SC2016 # the stub's own $( ) is meant as it is
  printf '#!/bin/sh\necho x >> "%s"\n[ "$(grep -c x "%s")" != %s ] || exit 1\nexec "%s" "$@"\n' \
    "$T/calls" "$T/calls" "$2" "$real" > "$T/stub/$1"
  chmod 755 "$T/stub/$1"
  (cd "$T/elsewhere" && env -i PATH="$T/stub:$PATH" HOME="$H" "$BASH" "$R/install.sh") > "$T/out" 2> "$T/err"; rc=$?
}
# one_line <name> <pattern>: exit 1, and exactly one line of stderr starts "install:", the one wanted
one_line() { check "$1: exit 1, one install: line" "$rc|$(grep -c '^install: ' "$T/err")|$(grep -c -E "$2" "$T/err")" "1|1|1"; }
installed() { (cd "$H" && find . -type f | wc -l | tr -d ' '); }
internal='^install: internal error at install\.sh:[0-9]+$'

echo "== a failure part-way through"
planted mv 2; one_line "the second mv fails" "$internal"
check "only the first file is there, no temp" "$(installed)" 1
planted chmod 2; one_line "the second chmod fails" "$internal"
check "only the first file is there, no temp" "$(installed)" 1
planted cat 2; one_line "the second copy fails" '^install: could not copy '
check "only the first file is there, no temp" "$(installed)" 1
planted mktemp 2; one_line "the second mktemp fails" '^install: could not make a temporary file '
check "only the first file is there, no temp" "$(installed)" 1
planted mkdir 1; one_line "the first mkdir fails" '^install: could not make the folder '
planted find 1; one_line "the files cannot be listed" "^install: could not list tackroom's files\$"
check "nothing written" "$(installed)" 0
planted dirname 1; one_line "its own folder cannot be found" "^install: could not find tackroom's folder\$"
planted ln 1; one_line "the link cannot be made" "$internal"

echo "== README"
section=$(awk '/^## / { on = ($0 == "## Install"); next } on' "$root/README.md")
check "the Install section's command is make install" "$(printf '%s\n' "$section" | awk '/^```/ { on = !on; next } on')" "make install"
# shellcheck disable=SC2016 # the single-quoted text is meant as it is
check "it names ./install.sh for a machine without make" "$(printf '%s\n' "$section" | grep -q '`./install.sh`' && echo yes)" yes
check "no 'Not released yet' paragraph" "$(grep -c 'Not released yet' "$root/README.md")" 0
exit $fail
