# shellcheck shell=bash
# The one check of whether a file or folder tackroom trusts is private: the config, a login-file and the store session's
# files, and the folders above them. Every file-trust decision in bin/ and lib/ calls check_private or check_parents
# (tests/unit/private-one-check.sh fails on a find -perm or -user anywhere else). Sourced by bin/tackroom and by
# lib/tackroom/session.sh. Every name of its own starts with tk_. Runs on bash 3.2.
# The caller sets tk_me to `id -u` once for each thing it checks (the config, a login-file, a store session), and these
# read it: one answer for every path of that check.
# A file that passes is then opened once, and check_open confirms the open descriptor is the file that was checked, so a
# swap between the check and the read is refused (Jerry's 108d).

# tk_acl <file|folder> <path>...: whether any of them has an ACL entry that matters: for a file any entry, for a folder
# one that grants something (macOS gives every home folder an entry that only denies). macOS's `ls -le` lists the entries
# under each path's line; GNU ls has no -e and marks a path with an ACL by a + after its mode. An ls that fails counts as
# an entry.
# tk_ls and tk_stat: on macOS its own, by path. A GNU coreutils first on PATH (Homebrew's gnubin) has an ls with no -e,
# whose + cannot tell the entry that only denies, on every home folder, from one that grants, and a stat that reads -f
# as --file-system: each would refuse every config and token file. On Linux the ones on PATH.
if [ -d /proc/self/fd ]; then tk_ls=ls tk_stat=stat; else tk_ls=/bin/ls tk_stat=/usr/bin/stat; fi
tk_acl() {
  local tk_kind=$1 tk_out tk_line tk_mode
  shift
  if tk_out=$("$tk_ls" -lde -- "$@" 2>/dev/null); then
    while IFS= read -r tk_line; do
      case $tk_line in
        ' '[0-9]*': '*) [ "$tk_kind" = folder ] && [[ $tk_line != *' allow '* ]] || return 0 ;;
      esac
    done <<< "$tk_out"
    return 1
  fi
  tk_out=$("$tk_ls" -ld -- "$@" 2>/dev/null) || return 0
  while IFS= read -r tk_line; do
    tk_mode=${tk_line%% *}
    [ "${tk_mode:10:1}" != + ] || return 0
  done <<< "$tk_out"
  return 1
}

# check_private <path> <secret|config>: 0 when the path itself is private. It is not a link (none is followed), it is
# yours, it is a folder or a regular file with one hard link, and it has no ACL entry; secret: no bit at all for group or
# others; config: neither group nor others can write it.
check_private() {
  local tk_bits
  [ -n "${tk_me-}" ] && [ ! -L "$1" ] || return 1
  case $2 in
    secret) tk_bits='! -perm -g+r ! -perm -g+w ! -perm -g+x ! -perm -o+r ! -perm -o+w ! -perm -o+x' ;;
    config) tk_bits='! -perm -g+w ! -perm -o+w' ;;
    *) return 1 ;;
  esac
  # shellcheck disable=SC2086 # tk_bits is find's own arguments, split on purpose
  [ -n "$(find "$1" -prune -user "$tk_me" \( -type d -o -type f -links 1 \) $tk_bits 2>/dev/null)" ] || return 1
  if [ -d "$1" ]; then ! tk_acl folder "$1"; else ! tk_acl file "$1"; fi
}

# tk_readlink <path>: sets tk_link to the link's target, every byte of it. readlink -n adds no newline of its own (GNU's
# readlink always ends with one, macOS's only when the target lacks one), and $(...) drops trailing newlines, which can
# be part of the name, so a mark goes after the target and only the mark comes off
# sets: tk_link
tk_readlink() {
  tk_link=$(readlink -n -- "$1" && echo x) || return 1
  tk_link=${tk_link%x}
  [ -n "$tk_link" ]
}

# tk_link_ok <path>: 0 when the link at <path> is yours or root's. Anyone else who owns a link can replace it, even in a
# sticky folder, since the sticky bit lets an entry's owner rename or remove it
tk_link_ok() {
  [ -n "$(find "$1" -prune -type l \( -user "$tk_me" -o -user 0 \) -print 2> /dev/null)" ]
}

# check_parents <absolute path>: 0 when no other user can change what is at that path. The path is followed one part at
# a time, as the system follows it: each linked folder on the way must be yours or root's (tk_link_ok), and its target is
# followed from there, so a link that leads through another link has every folder it reaches checked. Each folder
# reached is yours or root's, neither group nor others can write it unless it has the sticky bit (then they cannot
# rename or remove what is yours in it), and it has no ACL entry that grants anything. The last part, the file itself, is
# check_private's.
check_parents() {
  local tk_rest tk_at=/ tk_part tk_next tk_link tk_hops=0 tk_list=(/) tk_bad
  [[ $1 == /* ]] && [ -n "${tk_me-}" ] || return 1
  tk_rest=${1#/}
  while [[ $tk_rest == */* ]]; do
    tk_part=${tk_rest%%/*} tk_rest=${tk_rest#*/}
    case $tk_part in
      '' | .) continue ;;
      ..) tk_at=${tk_at%/*}; [ -n "$tk_at" ] || tk_at=/; continue ;;
    esac
    tk_next=${tk_at%/}/$tk_part
    if [ -L "$tk_next" ]; then
      tk_hops=$((tk_hops + 1))
      [ "$tk_hops" -le 40 ] && tk_link_ok "$tk_next" && tk_readlink "$tk_next" || return 1
      case $tk_link in /*) tk_at=/ tk_rest=${tk_link#/}/$tk_rest ;; *) tk_rest=$tk_link/$tk_rest ;; esac
      continue
    fi
    [ -d "$tk_next" ] || return 1
    tk_at=$tk_next
    tk_list+=("$tk_at")
  done
  tk_bad=$(find "${tk_list[@]}" -prune \( ! -type d -o ! \( -user "$tk_me" -o -user 0 \) \
    -o \( -perm -g+w ! -perm -1000 \) -o \( -perm -o+w ! -perm -1000 \) \) -print 2> /dev/null) || return 1
  [ -z "$tk_bad" ] || return 1
  ! tk_acl folder "${tk_list[@]}"
}

# tk_id <path>: "<inode> <device>" of the path itself, no link followed (GNU stat on Linux, BSD stat elsewhere)
tk_id() {
  if [ -d /proc/self/fd ]; then "$tk_stat" -c '%i %d' -- "$1"; else "$tk_stat" -f '%i %d' -- "$1"; fi
}

# check_open <fd> <inode device>: 0 when the open descriptor <fd> is that file. Linux: stat of /proc/self/fd/<fd> by the
# stat process itself, which shares the descriptor. macOS: lsof of this shell's descriptor (bash 3.2 has no BASHPID, so a
# sh exec'd in a command substitution names this shell as its parent), its inode, and its device in hex; about 40 ms.
# Fails when the tool is missing or says nothing.
check_open() {
  local tk_got tk_pid tk_line tk_ino='' tk_dev='' tk_lsof
  if [ -d /proc/self/fd ]; then
    tk_got=$("$tk_stat" -L -c '%i %d' "/proc/self/fd/$1" 2> /dev/null) || return 1
  else
    # shellcheck disable=SC2016 # the sh expands $PPID
    # /bin/sh by its path: a PATH may have no sh
    tk_pid=$(exec /bin/sh -c 'echo "$PPID"') || return 1
    # macOS keeps lsof in /usr/sbin, which cron's and env -i's PATH lack; a system path also keeps a lsof earlier on PATH
    # from answering for the check
    tk_lsof=/usr/sbin/lsof
    [ -x "$tk_lsof" ] || tk_lsof=lsof
    tk_got=$("$tk_lsof" -n -P -p "$tk_pid" -a -d "$1" -F inD 2> /dev/null) || return 1
    while IFS= read -r tk_line; do
      case $tk_line in
        i[0-9]*) tk_ino=${tk_line#i} ;;
        D0x[0-9a-fA-F]*) tk_dev=$((16#${tk_line#D0x})) ;;
      esac
    done <<< "$tk_got"
    [ -n "$tk_ino" ] && [ -n "$tk_dev" ] || return 1
    tk_got="$tk_ino $tk_dev"
  fi
  [ -n "$2" ] && [ "$tk_got" = "$2" ]
}
