#!/usr/bin/env bash
# Copies the Orca delegation guide into a repository.
#
#   .orca/install.sh [--local-only] <target-directory>
#
# - Copies the guide files into <target>/.orca/, replacing older copies.
# - Makes the guide's scripts executable, also where an older copy was not.
# - Never touches <target>/.orca/local.md.
# - Puts the pointer block into <target>/CLAUDE.md and <target>/AGENTS.md:
#   creates the file, appends the block, or refreshes a block already there.
#   Anything else in those files is left as it is. If one of the two is a link
#   to the other, the block goes into the real file only.
# - With --local-only, also lists the guide in the repository's private
#   exclude file (.git/info/exclude) so it stays out of commits. If that file
#   cannot be used, nothing is installed.
# - Never writes through a symbolic link: it names the link and installs the
#   rest, or nothing if .orca itself is one.
# - The exit code is 1 if a file was refused, or if --local-only could not keep
#   the guide out of commits.
set -euo pipefail
unset CDPATH # with it set, cd can go to another directory and print its path

usage() {
  echo "usage: $0 [--local-only] <target-directory>" >&2
  exit 2
}

local_only=0
target=""
while [ $# -gt 0 ]; do
  case "$1" in
    --local-only) local_only=1 ;;
    -h | --help) usage ;;
    -*) echo "unknown option: $1" >&2; usage ;;
    *) [ -z "$target" ] || usage; target="$1" ;;
  esac
  shift
done
[ -n "$target" ] || usage
[ -d "$target" ] || { echo "not a directory: $target" >&2; exit 1; }

src="$(cd "$(dirname "$0")" && pwd -P)"
given="$target"
target="$(cd "$given" && pwd -P)"
[ "$target" -ef "$given" ] || { echo "the name of the target ends in a line break; rename it, then run the installer again" >&2; exit 1; }
dest="$target/.orca"

if [ "$src" = "$dest" ]; then
  echo "the target already holds this copy of the guide; nothing to do" >&2
  exit 1
fi

guide_files="README.md routing.md workers.md mcp-and-media.md setup.md mcp-servers.json pointer.md install.sh check.sh openai-key.sh"
for f in $guide_files; do
  [ -f "$src/$f" ] || { echo "missing from the guide: $src/$f" >&2; exit 1; }
done

# ------------------------------------------- look at everything before writing

rc=0

refuse() { # <what is wrong> <what to do>
  echo "refused: $1." >&2
  echo "         $2, then run the installer again." >&2
  rc=1
}

not_a_link() { # <path> <name to show>
  [ -L "$1" ] || return 0
  refuse "$2 is a symbolic link to $(readlink "$1")" "Replace the link with a real file or directory"
  return 1
}

may_write() { # <path> <name to show>: the path must be free or hold a regular file
  not_a_link "$1" "$2" || return 1
  [ -e "$1" ] || return 0
  if [ ! -f "$1" ]; then
    refuse "$2 is not a regular file" "Move it away"
  elif [ ! -r "$1" ] || [ ! -w "$1" ]; then
    refuse "$2 is a file you cannot read and write" "Change its permissions or move it away"
  else
    return 0
  fi
  return 1
}

# is_link_to <name> <other>: succeeds if one pointer file is a link to the
# other one in the same directory, and that other one is not a link itself.
is_link_to() {
  local to
  [ -L "$target/$1" ] && [ ! -L "$target/$2" ] || return 1
  to="$(readlink "$target/$1")"
  case "$to" in
    /*) ;;
    *) to="$target/$to" ;;
  esac
  [ "${to##*/}" = "$2" ] && [ "$(cd -P "${to%/*}/" 2>/dev/null && pwd -P)" = "$target" ]
}

not_a_link "$dest" "$dest" && [ -e "$dest" ] && [ ! -d "$dest" ] && refuse "$dest is not a directory" "Move it away"
if [ "$rc" -ne 0 ]; then
  echo "nothing was installed" >&2
  exit 1
fi

copy_files=""
for f in $guide_files; do
  if may_write "$dest/$f" ".orca/$f"; then copy_files="$copy_files $f"; fi
done

pointer_files=""
linked_file=""
for f in CLAUDE.md AGENTS.md; do
  if [ "$f" = CLAUDE.md ]; then other=AGENTS.md; else other=CLAUDE.md; fi
  if is_link_to "$f" "$other"; then
    linked_file="$f"
    echo "$f is a link to $other, so it needs no block of its own"
  elif may_write "$target/$f" "$f"; then
    pointer_files="$pointer_files $f"
  fi
done

exclude="" # stays empty when it cannot be used
if [ "$local_only" -eq 1 ]; then
  if ! exclude="$(git -C "$target" rev-parse --git-path info/exclude 2>/dev/null)"; then
    refuse "$target is not inside a git repository" "Run git init there or leave out --local-only"
    exclude=""
  else
    case "$exclude" in
      /* | [A-Za-z]:[/\\]*) ;; # Git for Windows prints C:/...
      *) exclude="$target/$exclude" ;;
    esac
    info="${exclude%/*}"
    gitdir="${info%/*}"
    prefix="$(git -C "$target" rev-parse --show-prefix)"
    parent="$info" # where the new file goes; git may not have made info yet
    if [ ! -e "$info" ]; then parent="$gitdir"; fi
    # In a linked worktree, or with a separate git directory, .git is a file and
    # git prints the real directory. Only a .git that is itself a link is refused.
    if [[ "$prefix" == *$'\n'* ]]; then
      refuse "the path $prefix has a line break in it, which git's exclude file cannot hold" "Rename the directory"
      exclude=""
    elif ! not_a_link "$gitdir" "$gitdir" || ! not_a_link "$info" "$info" || ! may_write "$exclude" "$exclude"; then
      exclude=""
    elif [ ! -d "$parent" ] || [ ! -w "$parent" ] || [ ! -x "$parent" ]; then
      refuse "$parent is not a directory you can write to" "Check what is there and its permissions"
      exclude=""
    fi
  fi
  if [ -z "$exclude" ]; then
    echo "nothing was installed, because --local-only could not keep the guide out of commits" >&2
    exit 1
  fi
fi

# --------------------------------------------------------------------- writing

# A file is replaced by preparing a new one beside it and renaming that over it:
# new_file <path>, then write to "$tmp/new", then put_in_place <path>.
# If anything fails before the rename, the old file is still whole.
tmp=""
writing=""
clean_up() {
  if [ -n "$tmp" ]; then rm -rf "$tmp"; fi
  if [ -n "$writing" ]; then
    echo "stopped while writing $writing; what was there before is unchanged." >&2
    echo "Fix the problem shown above, then run the installer again." >&2
  fi
}
trap clean_up EXIT

# Who can use a file: its mode, and its group if that gives the group more than everybody has.
access() {
  ls -ln "$1" | awk 'NR == 1 { print substr($1, 1, 10), (substr($1, 5, 2) == substr($1, 8, 2) ? "" : $4) }'
}

new_file() {
  writing="$1"
  # The directory is private, so nobody else can open the file while it is being prepared.
  tmp="$(mktemp -d "${1%/*}/.orca-install.XXXXXX")"
  [ -e "$1" ] || return 0
  # Start from a copy of the old file, to keep its permissions. Its content is then replaced.
  cp -p "$1" "$tmp/new"
  if [ "$(access "$1")" != "$(access "$tmp/new")" ]; then
    echo "cannot give the new $1 the permissions and group of the old one" >&2
    exit 1
  fi
}

put_in_place() {
  mv -f "$tmp/new" "$1"
  writing=""
  rmdir "$tmp"
  tmp=""
}

mkdir -p "$dest"
for f in $copy_files; do
  new_file "$dest/$f"
  cp "$src/$f" "$tmp/new"
  case "$f" in *.sh) chmod +x "$tmp/new" ;; esac
  put_in_place "$dest/$f"
done
if [ "$copy_files" = " $guide_files" ]; then
  echo "copied the guide to $dest"
else
  echo "copied the rest of the guide to $dest"
fi

# A marker line is the marker, then optional spaces or tabs, then an optional
# carriage return, and nothing else. check.sh uses the same rule.
marker_line='^<!-- orca-delegation:(start|end) -->[[:blank:]]*'$'\r''?$'

for f in $pointer_files; do
  file="$target/$f"
  if [ ! -e "$file" ]; then
    new_file "$file"
    cat "$src/pointer.md" > "$tmp/new"
    put_in_place "$file"
    echo "created $f"
    continue
  fi

  # The marker lines in the order they come, for example: start 3 end 17
  markers="$({ LC_ALL=C grep -naE "$marker_line" "$file" || true; } |
    LC_ALL=C sed -E 's/^([0-9]+):<!-- orca-delegation:([a-z]+).*/\2 \1/' | tr '\n' ' ')"
  set -- $markers
  if [ $# -eq 0 ]; then
    new_file "$file"
    { cat "$file"; echo; cat "$src/pointer.md"; } > "$tmp/new"
    put_in_place "$file"
    echo "added the block to the end of $f"
  elif [ $# -eq 4 ] && [ "$1 $3" = "start end" ]; then
    # head and tail pass on every byte as it is, including a missing last newline.
    new_file "$file"
    {
      if [ "$2" -gt 1 ]; then head -n "$(($2 - 1))" "$file"; fi
      cat "$src/pointer.md"
      tail -n "+$(($4 + 1))" "$file"
    } > "$tmp/new"
    put_in_place "$file"
    echo "refreshed the block in $f"
  else
    echo "warning: $f does not hold one start marker followed by one end marker; left unchanged" >&2
    echo "         Its marker lines, with their line numbers: ${markers% }." >&2
    echo "         Delete every line that belongs to the block, markers included, then run the installer again." >&2
  fi
done

# ---------------------------------------------------------------- --local-only

# keep_out <rule> <path in the target>: adds the rule to the exclude file, then
# asks git whether it works.
keep_out() {
  local showing
  if [ ! -e "$exclude" ] || ! grep -qxF -- "$1" "$exclude"; then
    new_file "$exclude"
    {
      if [ -s "$exclude" ]; then
        cat "$exclude"
        # The last line may lack its newline; the rule must not join on to it.
        if [ -n "$(tail -c 1 "$exclude")" ]; then echo; fi
      fi
      printf '%s\n' "$1"
    } > "$tmp/new"
    put_in_place "$exclude"
  fi
  showing="$(git -C "$target" ls-files --cached --others --exclude-standard -- "$2")"
  if [ -z "$showing" ]; then
    echo "kept out of commits: $1"
    return 0
  fi
  rc=1
  echo "warning: git still shows these files, although $1 is in $exclude:" >&2
  echo "$showing" | sed 's/^/  /' >&2
  echo "         Either git already tracks them, or a .gitignore rule overrides the exclude file. To see such a rule, run:" >&2
  echo "         git -C $(printf '%q' "$target") check-ignore -v --no-index $2" >&2
}

if [ -n "$exclude" ]; then
  mkdir -p "$info"
  # The path goes into a pattern, so characters with a meaning there are escaped.
  prefix="$(printf '%s' "$prefix" | LC_ALL=C sed 's/[][*?\\]/\\&/g')"

  keep_out "/${prefix}.orca/" .orca
  for f in $pointer_files; do
    if git -C "$target" ls-files --error-unmatch -- "$f" > /dev/null 2>&1; then
      echo "note: $f is tracked by git, so the block in it will show up as a change"
    elif cmp -s "$src/pointer.md" "$target/$f"; then
      keep_out "/${prefix}${f}" "$f"
    else
      echo "note: $f holds other content too, so it was not excluded"
    fi
  done
  if [ -n "$linked_file" ]; then
    echo "note: $linked_file is a link that was already here, so it was not excluded"
  fi
  echo "note: files kept out of commits do not appear in new git worktrees,"
  echo "      so a worker started in a new worktree will not see the guide"
  echo "      unless a .worktreeinclude file lists them: see \"Which worktree\" in .orca/workers.md"
fi

exit "$rc"
