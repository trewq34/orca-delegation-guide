#!/usr/bin/env bash
# Copies the Orca delegation guide into a repository.
#
#   .orca/install.sh [--local-only] [--no-model] <target-directory>
#
# - Copies the guide files into <target>/.orca/, replacing older copies.
# - Makes the guide's scripts executable, also where an older copy was not.
# - Never touches <target>/.orca/local.md.
# - Puts the pointer block into <target>/CLAUDE.md and <target>/AGENTS.md:
#   creates the file, appends the block, or refreshes a block already there.
#   Anything else in those files is left as it is. If one of the two is a link
#   to the other, the block goes into the real file only. If CLAUDE.md is an
#   ordinary file that holds nothing but imports, one of them a line that reads
#   @AGENTS.md or @./AGENTS.md, Claude gets the block through that import: once
#   AGENTS.md holds the block, CLAUDE.md gets none, and a whole block it
#   already holds is taken out. A CLAUDE.md that is not there yet is made such a
#   file, the one line @AGENTS.md, so that Claude also gets whatever else
#   AGENTS.md says. It is created with the block and becomes the import once
#   AGENTS.md holds the block; if AGENTS.md cannot be given it, for example
#   because it is a link elsewhere or its markers are damaged, the block stays.
# - Sets a model for Claude sessions in the target: the one the guide
#   recommends for the session that coordinates. It goes into the target's
#   .claude/settings.json, which is committed with the guide and so reaches
#   every clone. With --local-only it goes into .claude/settings.local.json,
#   the personal file, which is kept out of commits like the rest. A model the
#   file already names is left alone, as is everything else in it, and
#   --no-model leaves the file alone altogether.
# - With --local-only, also lists the guide in the repository's private
#   exclude file (.git/info/exclude) so it stays out of commits. If that file
#   cannot be used, nothing is installed. A CLAUDE.md that is not there yet is
#   then created with the block and keeps it, because AGENTS.md may reach a new
#   git worktree without the block. The import that an earlier run without
#   --local-only made is replaced by the block if Claude loses nothing by it.
# - Never writes through a symbolic link: it names the link and installs the
#   rest, or nothing if .orca itself is one.
# - The exit code is 1 if a file was refused, or if --local-only could not keep
#   the guide out of commits.
set -euo pipefail
unset CDPATH # with it set, cd can go to another directory and print its path

usage() {
  echo "usage: $0 [--local-only] [--no-model] <target-directory>" >&2
  exit 2
}

# The model and effort that "Your own seat" in README.md recommends for the session
# that coordinates. check.sh and that section name the same two.
seat_model="claude-opus-5-6"
seat_effort="high"

local_only=0
set_model=1
target=""
while [ $# -gt 0 ]; do
  case "$1" in
    --local-only) local_only=1 ;;
    --no-model) set_model=0 ;;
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

# imports_only [with-block]: reads a CLAUDE.md on standard input and succeeds if it
# holds nothing but imports, one of them AGENTS.md. Every line has to be empty or an
# import and nothing else (@ and a path, from the first column), and one of them has
# to read @AGENTS.md or @./AGENTS.md. Claude then loads AGENTS.md with the file. Any
# other line fails the test, because telling whether Claude follows an import next
# to headings, code, comments or front matter would take a Markdown parser: such a
# file gets a block of its own. So does a file of more than 64 KiB, far below the
# size at which Claude Code stops loading one. With the argument, one whole pointer
# block may be in the file as well, and its lines are not looked at: that is the
# question before the block is taken out, and the file without the block is then
# put to the test with no argument. check.sh uses the same rule.
imports_only() {
  LC_ALL=C tr '\000' '\001' | LC_ALL=C awk -v block="${1:-}" '
    { bytes += length($0) + 1; if (bytes > 65536) bad = 1 }
    { sub(/[ \t]*\r?$/, "") }
    $0 == "<!-- orca-delegation:start -->" { if (block == "" || starts || ends) bad = 1; starts++; inside = 1; next }
    $0 == "<!-- orca-delegation:end -->" { if (!inside) bad = 1; ends++; inside = 0; next }
    inside { next }
    $0 == "" { next }
    index($0, "\r") || index($0, "\001") { bad = 1; next }
    $0 == "@AGENTS.md" || $0 == "@./AGENTS.md" { found = 1; next }
    /^@[^ \t`<>]+$/ { next }
    { bad = 1 }
    END { exit (found && !bad && !inside) ? 0 : 1 }
  '
}

# A marker line is the marker, then optional spaces or tabs, then an optional
# carriage return, and nothing else. check.sh uses the same rule.
marker_line='^<!-- orca-delegation:(start|end) -->[[:blank:]]*'$'\r''?$'

# markers_in <file>: its marker lines in the order they come, for example: start 3 end 17
# It fails if the file cannot be read, so that an unreadable file is not taken for one
# without a block.
markers_in() {
  local lines status=0
  lines="$(LC_ALL=C grep -naE "$marker_line" "$1")" || status=$?
  if [ "$status" -gt 1 ]; then
    echo "cannot read $1" >&2
    return 1
  fi
  printf '%s\n' "$lines" | LC_ALL=C sed -E 's/^([0-9]+):<!-- orca-delegation:([a-z]+).*/\2 \1/' | tr '\n' ' '
}

# one_block <marker lines>: succeeds for one start marker followed by one end marker.
one_block() {
  [ $# -eq 4 ] && [ "$1 $3" = "start end" ]
}

# can_hold_block <file>: succeeds for a file that is not there yet, has no marker
# line, or has one whole block. Those are the files this run writes a block into.
can_hold_block() {
  local found
  [ -e "$1" ] || return 0
  found="$(markers_in "$1")" || return 1
  [ -z "${found// /}" ] || one_block $found
}

# only_block <file>: succeeds if the file is an ordinary file that is one whole block
# from its first line to its last.
only_block() {
  holds_block "$1" || return 1
  set -- "$1" $(markers_in "$1")
  [ "$3" -eq 1 ] && [ "$5" -eq "$(LC_ALL=C awk 'END { print NR }' "$1")" ]
}

# is_the_import <file>: succeeds if the file is exactly what the installer makes of a
# CLAUDE.md that imports AGENTS.md.
is_the_import() {
  [ -f "$1" ] && [ ! -L "$1" ] && printf '@AGENTS.md\n' | cmp -s - "$1"
}

# is_there <path>: succeeds for anything of that name, a link that leads nowhere too.
is_there() {
  [ -e "$1" ] || [ -L "$1" ]
}

# holds_block <file>: succeeds if the file is an ordinary file with one whole block.
holds_block() {
  local found
  [ -f "$1" ] && [ ! -L "$1" ] || return 1
  found="$(markers_in "$1")" || return 1
  one_block $found
}

# The block comes from the guide's own pointer.md. A damaged one would be written
# into both files, so it is looked at before anything is: one start marker, then
# .orca/README.md named, then one end marker, and a newline at the end of the file.
# check.sh asks the same of a block.
whole_pointer() {
  [ -z "$(tail -c 1 "$1")" ] && LC_ALL=C awk '
    { sub(/[ \t]*\r?$/, "") }
    $0 == "<!-- orca-delegation:start -->" { starts++; if (ends) wrong = 1; inside = 1 }
    inside && index($0, ".orca/README.md") { named = 1 }
    $0 == "<!-- orca-delegation:end -->" { ends++; if (!inside) wrong = 1; inside = 0 }
    END { exit (starts == 1 && ends == 1 && !wrong && named) ? 0 : 1 }
  ' "$1"
}
if ! whole_pointer "$src/pointer.md"; then
  echo "the guide's own pointer.md does not hold one whole block that names .orca/README.md: $src/pointer.md" >&2
  echo "nothing was installed" >&2
  exit 1
fi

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
not_there=" " # the pointer files that this run is to create
for f in CLAUDE.md AGENTS.md; do
  if [ "$f" = CLAUDE.md ]; then other=AGENTS.md; else other=CLAUDE.md; fi
  if is_link_to "$f" "$other"; then
    linked_file="$f"
    echo "$f is a link to $other, so it needs no block of its own"
  elif may_write "$target/$f" "$f"; then
    pointer_files="$pointer_files $f"
    if ! is_there "$target/$f"; then not_there="$not_there$f "; fi
  fi
done

# A CLAUDE.md that is nothing but imports, AGENTS.md among them, gets the block
# through that import, and a block of its own would be loaded twice. Both have to be
# ordinary files that this run may write. Whether CLAUDE.md really goes without a
# block is settled further down, once AGENTS.md has been written and holds one.
imported_file=""
if [ "$pointer_files" = " CLAUDE.md AGENTS.md" ] && [ -f "$target/CLAUDE.md" ] &&
  imports_only with-block < "$target/CLAUDE.md" && can_hold_block "$target/AGENTS.md"; then
  imported_file=CLAUDE.md
fi

# A CLAUDE.md that is not there yet is to become such a file, if AGENTS.md can hold the
# block. With --local-only it keeps the block: a new git worktree gets a tracked
# AGENTS.md as last committed, without the block, and an import would lead to that.
make_import=0
if [ "$local_only" -eq 0 ] && [ "$pointer_files" = " CLAUDE.md AGENTS.md" ] &&
  [ "$not_there" != "${not_there/ CLAUDE.md /}" ] && can_hold_block "$target/AGENTS.md"; then
  make_import=1
fi

# The file that gets the model for Claude sessions in the target. The shared settings
# file is committed with the guide, so the model reaches every clone. With --local-only
# nothing of the guide is committed, and the model goes into the personal file.
model_file=".claude/settings.json"
if [ "$local_only" -eq 1 ]; then model_file=".claude/settings.local.json"; fi
if [ "$set_model" -eq 1 ]; then
  if not_a_link "$target/.claude" ".claude"; then
    if [ -e "$target/.claude" ] && [ ! -d "$target/.claude" ]; then
      refuse ".claude is not a directory" "Move it away"
      set_model=0
    elif [ -d "$target/.claude" ] && { [ ! -w "$target/.claude" ] || [ ! -x "$target/.claude" ]; }; then
      refuse ".claude is a directory you cannot write to" "Change its permissions"
      set_model=0
    elif ! may_write "$target/$model_file" "$model_file"; then
      set_model=0
    fi
  else
    set_model=0
  fi
fi

# What git makes of the model file, for the notes further down.
model_tracked=0
model_ignored=0
if [ "$set_model" -eq 1 ] && command -v git > /dev/null 2>&1 && git -C "$target" rev-parse --git-dir > /dev/null 2>&1; then
  if git -C "$target" ls-files --error-unmatch -- "$model_file" > /dev/null 2>&1; then
    model_tracked=1
  elif git -C "$target" check-ignore -q -- "$model_file" 2> /dev/null; then
    model_ignored=1
  fi
fi

if [ "$local_only" -eq 1 ] && [ "$model_tracked" -eq 1 ]; then
  set_model=0
  echo "note: git tracks $model_file here, so a model set in it would show up as a change; none was set."
fi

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
  # The path goes into a pattern, so characters with a meaning there are escaped.
  prefix="$(printf '%s' "$prefix" | LC_ALL=C sed 's/[][*?\\]/\\&/g')"
fi

# An earlier run without --local-only may have made CLAUDE.md the import. Nothing in the
# file tells it from somebody's own, so it is replaced by the block only where Claude
# loses nothing by it: AGENTS.md is the block and no more, and git does not track
# CLAUDE.md. The guide also has to be there without its exclude rule, which is how a run
# without --local-only leaves it; after a run with it, the import is not the installer's.
import_to_block=0
if [ "$local_only" -eq 1 ] && [ "$imported_file" = CLAUDE.md ] &&
  is_the_import "$target/CLAUDE.md" && only_block "$target/AGENTS.md" && [ -f "$dest/pointer.md" ] &&
  { [ ! -e "$exclude" ] || ! grep -qxF -- "/${prefix}.orca/" "$exclude"; } &&
  ! git -C "$target" ls-files --error-unmatch -- CLAUDE.md > /dev/null 2>&1; then
  import_to_block=1
  imported_file=""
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

# drop_new: gives up a file that new_file started; what was there stays as it is.
drop_new() {
  rm -rf "$tmp"
  tmp=""
  writing=""
}

# leave_alone <name> <what happened>: for a pointer file that somebody else touched meanwhile.
leave_alone() {
  if [ -n "$tmp" ]; then drop_new; fi
  rc=1
  echo "warning: $1 $2 while the installer ran; left unchanged. Run the installer again." >&2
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

# With an importing CLAUDE.md, AGENTS.md is written first, so that the block is in
# place there before CLAUDE.md goes without one.
order="$pointer_files"
if [ -n "$imported_file" ]; then order=" AGENTS.md CLAUDE.md"; fi
taken_out=""
for f in $order; do
  file="$target/$f"
  if [ "$not_there" != "${not_there/ $f /}" ] && is_there "$file"; then
    leave_alone "$f" appeared
    if [ "$f" = CLAUDE.md ]; then make_import=0; fi
    continue
  fi
  if [ "$f" = "$imported_file" ]; then
    # AGENTS.md has just been written. Unless it now holds a whole block, and CLAUDE.md
    # is still nothing but imports, CLAUDE.md is treated like any other file.
    if ! holds_block "$target/AGENTS.md" || ! imports_only with-block < "$file"; then imported_file=""; fi
  fi
  if [ ! -e "$file" ]; then
    new_file "$file"
    cat "$src/pointer.md" > "$tmp/new"
    # Looked at again right before the rename, which would replace a file.
    if is_there "$file"; then
      leave_alone "$f" appeared
      if [ "$f" = CLAUDE.md ]; then make_import=0; fi
      continue
    fi
    put_in_place "$file"
    echo "created $f"
    continue
  fi
  if [ "$f" = CLAUDE.md ] && [ "$import_to_block" -eq 1 ]; then
    new_file "$file"
    cat "$src/pointer.md" > "$tmp/new"
    if is_the_import "$file"; then
      put_in_place "$file"
      echo "replaced the import in $f with the block, so that the block does not depend on AGENTS.md"
    else
      leave_alone "$f" changed
    fi
    continue
  fi

  markers="$(markers_in "$file")"
  set -- $markers
  if [ "$f" = "$imported_file" ] && [ $# -eq 0 ]; then
    echo "$f imports AGENTS.md, which holds the block, so it needs none of its own"
  elif [ "$f" = "$imported_file" ] && one_block "$@"; then
    first="$2"
    last="$4"
    # The installer puts an empty line before a block it appends. An empty line there
    # goes too, unless an import follows the block directly and would then join the
    # line before it.
    if [ "$first" -gt 1 ] && [ -z "$(LC_ALL=C sed -n "$((first - 1))p" "$file" | tr -d '\r')" ]; then
      if [ "$last" -ge "$(LC_ALL=C awk 'END { print NR }' "$file")" ] || [ -z "$(LC_ALL=C sed -n "$((last + 1))p" "$file" | tr -d '\r')" ]; then
        first=$((first - 1))
      fi
    fi
    new_file "$file"
    {
      if [ "$first" -gt 1 ]; then head -n "$((first - 1))" "$file"; fi
      tail -n "+$((last + 1))" "$file"
    } > "$tmp/new"
    # What is about to replace the file has to be nothing but imports itself.
    if imports_only < "$tmp/new"; then
      put_in_place "$file"
      taken_out="$f"
      echo "took the block out of $f: it imports AGENTS.md, which holds the block"
    else
      leave_alone "$f" changed
    fi
  elif [ $# -eq 0 ]; then
    new_file "$file"
    { cat "$file"; echo; cat "$src/pointer.md"; } > "$tmp/new"
    put_in_place "$file"
    echo "added the block to the end of $f"
  elif one_block "$@"; then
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

# The CLAUDE.md created above holds the block, so Claude had it whatever happened to
# AGENTS.md. Now that AGENTS.md should hold it too, CLAUDE.md becomes the import. Both
# are looked at right before the rename: without a whole block in AGENTS.md, CLAUDE.md
# keeps its own, and a CLAUDE.md that somebody has changed is left alone.
if [ "$make_import" -eq 1 ]; then
  file="$target/CLAUDE.md"
  if [ -f "$file" ] && [ ! -L "$file" ]; then
    new_file "$file"
    echo "@AGENTS.md" > "$tmp/new"
  fi
  if [ ! -f "$file" ] || [ -L "$file" ] || ! cmp -s "$src/pointer.md" "$file"; then
    leave_alone CLAUDE.md changed
  elif ! holds_block "$target/AGENTS.md"; then
    drop_new
    echo "AGENTS.md does not hold the block, so CLAUDE.md keeps its own"
  else
    put_in_place "$file"
    echo "made CLAUDE.md an import of AGENTS.md, which holds the block, so it needs none of its own"
  fi
fi

# ------------------------------------------------- the model for Claude sessions

# Claude Code reads a repository's .claude/settings.json after a person's own settings,
# and its .claude/settings.local.json after that. A model named in either is the one
# Claude sessions in the target use, unless they are started with a model of their own
# or the person's local file says otherwise. A model the file already names is
# somebody's choice and stays, and so does everything else in it: the two entries are
# put in after the opening brace, nothing else is rewritten (a last line gets its
# newline if it lacked one), and the result is read back. Reading the file takes jq;
# without it a file that is already there is left alone and the two entries are
# printed.
model_written=0
how_to_set() {
  echo "      To set the model yourself, give that file these two entries: \"model\": \"$seat_model\", \"effortLevel\": \"$seat_effort\""
}
# settings_state <file>: what the file holds. empty: nothing, or an object with no
# entries. has: a model name. odd: a "model" entry that is not a name. effort: no model,
# but an effort. none: neither. bad: anything but one JSON object, or one with a number
# in it that JSON cannot hold, which jq reads and Claude Code does not.
settings_state() {
  local state
  state="$(jq -rs '
    def name: type == "string" and length > 0 and (explode | all(.[]; . > 32 and . < 127));
    if length == 0 then "empty"
    elif length != 1 or (.[0] | type) != "object" then "bad"
    elif ([.[0] | .. | numbers | select(isinfinite or isnan)] | length) > 0 then "bad"
    else .[0]
      | if has("model") then (if (.model | name) then "has" else "odd" end)
        elif length == 0 then "empty"
        elif has("effortLevel") then "effort"
        else "none" end
    end' "$1" 2> /dev/null | tr -d '\r')" || state=bad
  echo "${state:-bad}"
}
if [ "$set_model" -eq 1 ]; then
  file="$target/$model_file"
  mkdir -p "$target/.claude"
  # new_file copies the file as it is now. The decision is made on a copy of that,
  # and the file is replaced only if it still equals the copy.
  new_file "$file"
  if [ -e "$tmp/new" ]; then cp "$tmp/new" "$tmp/old"; fi
  if [ ! -s "$tmp/old" ]; then
    state=empty
  elif command -v jq > /dev/null 2>&1; then
    state="$(settings_state "$tmp/old")"
  else
    state=nojq
  fi
  case "$state" in
    has)
      echo "$model_file already names a model for Claude sessions in this repository ($(jq -r '.model' "$tmp/old" | tr -d '\r')); left as it is"
      drop_new
      ;;
    odd)
      drop_new
      echo "note: the \"model\" entry in $model_file is not a model name, so the file was left as it is."
      how_to_set
      ;;
    nojq)
      drop_new
      echo "note: $model_file is already there and jq is not installed, so it was left as it is."
      how_to_set
      ;;
    bad)
      drop_new
      echo "note: $model_file does not hold one JSON object, so it was left as it is."
      how_to_set
      ;;
    empty | none | effort)
      kept=""
      done_well=1
      # The new content goes into the copy that new_file made, which has the old
      # file's permissions. A file with nothing in it is written afresh.
      if [ "$state" = empty ]; then
        printf '{\n  "model": "%s",\n  "effortLevel": "%s"\n}\n' "$seat_model" "$seat_effort" > "$tmp/new"
      else
        entries=$'\n''  "model": "'"$seat_model"'",'
        if [ "$state" = none ]; then entries="$entries"$'\n''  "effortLevel": "'"$seat_effort"'",'; fi
        # The entries reach awk through the environment, which hands them over as they are.
        ENTRIES="$entries" LC_ALL=C awk '
          !placed { at = index($0, "{"); if (at) { $0 = substr($0, 1, at) ENVIRON["ENTRIES"] substr($0, at + 1); placed = 1 } }
          { print }' "$tmp/old" > "$tmp/new"
        # Read back: one object, with the model, and everything else as it was.
        if [ "$(jq -rs --arg model "$seat_model" --slurpfile was "$tmp/old" '
          length == 1 and (.[0] | type) == "object" and .[0].model == $model
          and (.[0] | del(.model, .effortLevel)) == ($was[0] | del(.model, .effortLevel))
          and (if ($was[0] | has("effortLevel")) then .[0].effortLevel == $was[0].effortLevel else true end)' \
          "$tmp/new" 2> /dev/null | tr -d '\r')" != true ]; then
          done_well=0
        fi
        if [ "$state" = effort ]; then kept="$(jq -r '.effortLevel | tostring' "$tmp/old" | tr -d '\r')"; fi
      fi
      if [ -e "$tmp/old" ]; then cmp -s "$tmp/old" "$file" || done_well=2; elif [ -e "$file" ]; then done_well=2; fi
      if [ "$done_well" -eq 1 ]; then
        rm -f "$tmp/old"
        put_in_place "$file"
        model_written=1
        if [ "$state" = empty ]; then
          echo "set the model for Claude sessions in this repository to $seat_model at $seat_effort, in $model_file"
        elif [ "$state" = none ]; then
          echo "added the model for Claude sessions in this repository, $seat_model at $seat_effort, to $model_file"
        else
          echo "added the model for Claude sessions in this repository, $seat_model, to $model_file; the effort already set there ($kept) was kept"
        fi
      else
        drop_new
        if [ "$done_well" -eq 2 ]; then
          echo "note: $model_file changed while the installer ran, so it was left as it is. Run the installer again."
        else
          echo "note: the two entries could not be added to $model_file safely, so it was left as it is."
          how_to_set
        fi
      fi
      ;;
  esac
  if [ "$model_written" -eq 1 ] && [ "$model_tracked" -eq 1 ]; then
    echo "note: $model_file is tracked by git, so the model set in it shows up as a change"
  elif [ "$model_written" -eq 1 ] && [ "$model_ignored" -eq 1 ] && [ "$local_only" -eq 0 ]; then
    echo "note: git ignores $model_file here, so the model set in it will not reach other clones"
  fi
fi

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
fi

if [ "$local_only" -eq 1 ]; then
  keep_out "/${prefix}.orca/" .orca
  for f in $pointer_files; do
    if [ "$f" = "$imported_file" ]; then
      # A CLAUDE.md that gets the block through its import needs no exclude entry.
      if [ "$f" = "$taken_out" ] && git -C "$target" ls-files --error-unmatch -- "$f" > /dev/null 2>&1; then
        echo "note: the block was taken out of $f, which git tracks; git shows any difference from what it has staged"
      elif is_the_import "$target/$f" && [ -n "$(git -C "$target" ls-files --others --exclude-standard -- "$f")" ]; then
        echo "note: $f was already here as an import of AGENTS.md and may be your own, so it was left as it is and not excluded."
        echo "      If the installer made it, delete it and run this again: $f then gets the block and is kept out of commits."
      fi
      continue
    fi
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
  # The local settings file is a personal one whoever made it, so it is kept out as well.
  if [ "$set_model" -eq 1 ] && [ "$model_tracked" -eq 0 ] && [ -e "$target/$model_file" ]; then
    keep_out "/${prefix}${model_file}" "$model_file"
  fi
  echo "note: files kept out of commits do not appear in new git worktrees,"
  echo "      so a worker started in a new worktree will not see the guide"
  echo "      unless a .worktreeinclude file lists them: see \"Which worktree\" in .orca/workers.md"
fi

exit "$rc"
