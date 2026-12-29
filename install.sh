#!/usr/bin/env bash
# Installs tackroom for this user: bin/tackroom and lib/tackroom/ to ~/.local/share/tackroom, and ~/.local/bin/tackroom
# as a link to that script (tackroom finds its lib beside the file the link leads to). A ~/.local/bin/tackroom that is
# not this link is left alone, and nothing is installed, unless --force. Safe to run again: a file that is already right
# is not touched. A failure exits 1 with one `install:` line (after the failing program's own words, if any) and leaves
# no temp file; one that no `die` covers names the file and line. Bash 3.2 compatible. Usage: ./install.sh [--force]
# debt: a file a later version drops stays in the installed lib; remove what the clone lacks when one is first dropped
set -Eeuo pipefail # -E: the ERR trap below reaches functions and $(...)
die() { echo "install: $1" >&2 || :; exit 1; }
# Only the main shell speaks: in a $(...) the failing status goes up to the `|| die` that names it, so there is one line.
# bash 3.2 gives the failing function's first line, not the failing one.
trap 'if [ "$BASH_SUBSHELL" -eq 0 ]; then die "internal error at ${BASH_SOURCE[0]##*/}:$LINENO"; fi' ERR
temps=() # every temp file this run made; the EXIT trap removes those still there
clean() { [ "${#temps[@]}" -eq 0 ] || rm -f -- "${temps[@]}" || :; }
trap clean EXIT

force=no
case $# in
  0) ;;
  1) [ "$1" = --force ] || die "unknown argument: $1 (the only one is --force)"; force=yes ;;
  *) die "the only argument is --force" ;;
esac
[[ ${HOME-} == /* ]] || die "HOME is not an absolute path"
# a caller's CDPATH would make `cd` look elsewhere and print the folder it found
unset CDPATH
# dirname's own failure is taken first: before bash 5.3, `cd ""` succeeds and stays where it is
here=$(d=$(dirname "$0") && cd "$d" && pwd) || die "could not find tackroom's folder"
share=$HOME/.local/share/tackroom
real=$share/bin/tackroom
link=$HOME/.local/bin/tackroom

# all the refusals come before the first write
[ -f "$here/bin/tackroom" ] && [ -f "$here/lib/tackroom/run.sh" ] || die "run this from tackroom's own folder"
# from lib/tackroom only its own kinds of file, so nothing an editor or a file browser left there is installed
files=$(cd "$here" && echo bin/tackroom && find lib/tackroom -name '.*' -prune -o -type f \( -name '*.sh' -o -name '*.pl' \) -print) || die "could not list tackroom's files"
[ ! -d "$link" ] || [ -L "$link" ] || die "$link is a folder; move it away first"
if { [ -e "$link" ] || [ -L "$link" ]; } && [ "$(readlink "$link" || true)" != "$real" ]; then
  [ $force = yes ] || die "$link is there and is not tackroom's link; run make install FORCE=1, or ./install.sh --force"
fi
# folder <path>: nothing but a folder, or nothing, stands where one of the install's folders goes
folder() { [ -d "$1" ] || { [ ! -e "$1" ] && [ ! -L "$1" ]; } || die "$1 is not a folder; move it away first"; }
folder "$HOME/.local"; folder "$HOME/.local/bin"; folder "$HOME/.local/share"; folder "$share"
while IFS= read -r f; do
  d=$f
  while [[ $d == */* ]]; do d=${d%/*}; folder "$share/$d"; done
  [ ! -d "$share/$f" ] || die "$share/$f is a folder; move it away first"
done <<< "$files"

# put <file under tackroom's folder> <mode>: copy through a temp file beside the target, so a running copy is never half
# written
# sets: temps
put() {
  local src=$here/$1 dst=$share/$1 dir tmp
  if [ ! -L "$dst" ] && [ -f "$dst" ] && cmp -s "$src" "$dst"; then chmod "$2" "$dst"; return 0; fi
  dir=${dst%/*}
  mkdir -p "$dir" || die "could not make the folder $dir"
  tmp=$(mktemp "$dst.XXXXXX") || die "could not make a temporary file beside $dst"
  temps+=("$tmp")
  cat -- "$src" > "$tmp" || die "could not copy $src"
  chmod "$2" "$tmp"
  mv -f "$tmp" "$dst" # replaces a link itself, never the file it points to
  echo "installed $dst"
}

# the library first, then the script, then the link, so nothing is installed before what it needs
while IFS= read -r f; do
  [ "$f" = bin/tackroom ] || put "$f" 644
done <<< "$files"
put bin/tackroom 755
if [ "$(readlink "$link" 2>/dev/null || true)" != "$real" ]; then
  mkdir -p "$HOME/.local/bin"
  rm -f "$link" # first: ln would write into a folder that a link there leads to
  ln -s "$real" "$link"
  echo "installed $link"
fi
