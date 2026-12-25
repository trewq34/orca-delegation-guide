#!/usr/bin/env bash
# Tests for .orca/install.sh: installs into scratch directories only.
# usage: tests/install-harness.sh <guide-directory>      (tests/run.sh runs this and the other tests)
set -u
unset CDPATH
TPL="$(cd "$1" && pwd -P)"
INS="$TPL/.orca/install.sh"
PTR="$TPL/.orca/pointer.md"
W="$(mktemp -d)"
W="$(cd "$W" && pwd -P)"
START='<!-- orca-delegation:start -->'
END='<!-- orca-delegation:end -->'
# Keep the user's own git settings (a global ignore file, for one) out of the results.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 HOME="$W/home" XDG_CONFIG_HOME="$W/home"
mkdir "$W/home"
printf '@AGENTS.md\n' > "$W/import" # what the installer makes of a CLAUDE.md that is not there

pass=0
fail=0
ok() { pass=$((pass + 1)); echo "PASS $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; [ -f "$W/out" ] && sed 's/^/     | /' "$W/out"; }
yes() { local name="$1"; shift; if "$@"; then ok "$name"; else bad "$name"; fi; }
no() { local name="$1"; shift; if "$@"; then bad "$name"; else ok "$name"; fi; }
want() { yes "$1" grep -qF -- "$2" "$W/out"; }
wantnot() { no "$1" grep -qF -- "$2" "$W/out"; }
wantrc() { yes "$1" [ "$(cat "$W/rc")" = "$2" ]; }
run() { bash "$INS" "$@" > "$W/out" 2>&1; echo $? > "$W/rc"; }
same() { cmp -s "$1" "$2"; }
blocks() { grep -cxF -- "$START" "$1"; }
mode() { ls -l "$1" | cut -c1-10; }
leftovers() { find "$1" -name '.orca-install.*' | grep -q .; }
untouched() { [ ! -e "$1/.orca" ] && [ ! -e "$1/CLAUDE.md" ] && [ ! -e "$1/AGENTS.md" ]; }
ignored() { [ -z "$(git -C "$1" ls-files --others --exclude-standard -- "$2")" ]; }

# I1 the normal paths: create, run again, append
mkdir "$W/new"
run "$W/new"
wantrc "I1 exit 0" 0
want "I1 says copied" "copied the guide to $W/new/.orca"
want "I1 says created" "created CLAUDE.md"
yes "I1 CLAUDE.md is the import of AGENTS.md" same "$W/import" "$W/new/CLAUDE.md"
yes "I1 AGENTS.md is the block" same "$PTR" "$W/new/AGENTS.md"
yes "I1 script is executable" [ -x "$W/new/.orca/check.sh" ]
: > "$W/plainfile"
yes "I1 new files get the usual permissions" [ "$(mode "$W/new/CLAUDE.md")" = "$(mode "$W/plainfile")" ]
no "I1 no temporary files left" leftovers "$W/new"
echo "my notes" > "$W/new/.orca/local.md"
echo "old" > "$W/new/.orca/routing.md"
chmod 644 "$W/new/.orca/check.sh"
run "$W/new"
want "I1b says refreshed" "refreshed the block in AGENTS.md"
yes "I1b block still there once" same "$PTR" "$W/new/AGENTS.md"
yes "I1b CLAUDE.md is still the import" same "$W/import" "$W/new/CLAUDE.md"
yes "I1b guide file replaced" same "$TPL/.orca/routing.md" "$W/new/.orca/routing.md"
yes "I1b an older script that was not executable is made so" [ -x "$W/new/.orca/check.sh" ]
yes "I1b local.md untouched" [ "$(cat "$W/new/.orca/local.md")" = "my notes" ]
mkdir "$W/append"
printf 'my rules\n' > "$W/append/CLAUDE.md"
chmod 640 "$W/append/CLAUDE.md"
{ printf 'my rules\n\n'; cat "$PTR"; } > "$W/expected"
run "$W/append"
want "I1c says added" "added the block to the end of CLAUDE.md"
yes "I1c appended after the old text" same "$W/expected" "$W/append/CLAUDE.md"
yes "I1c permissions kept" [ "$(mode "$W/append/CLAUDE.md")" = "-rw-r-----" ]

# I2 links: a guide file, the .orca directory, the pointer files
mkdir -p "$W/l1/.orca"
echo "my notes" > "$W/l1/.orca/local.md"
ln -s local.md "$W/l1/.orca/README.md"
run "$W/l1"
yes "I2 linked guide file: notes not overwritten" [ "$(cat "$W/l1/.orca/local.md")" = "my notes" ]
yes "I2 linked guide file: link still there" [ -L "$W/l1/.orca/README.md" ]
want "I2 linked guide file: says so" "refused: .orca/README.md is a symbolic link to local.md"
want "I2 linked guide file: says what to do" "then run the installer again"
yes "I2 linked guide file: the rest is copied" same "$TPL/.orca/routing.md" "$W/l1/.orca/routing.md"
wantnot "I2 linked guide file: does not claim a full copy" "copied the guide to"
wantrc "I2 linked guide file: exit 1" 1

mkdir "$W/l1x" "$W/l1x/.orca"
echo "a script of mine" > "$W/outside.sh"
chmod 644 "$W/outside.sh"
ln -s "$W/outside.sh" "$W/l1x/.orca/check.sh"
run "$W/l1x"
yes "I2 linked script: content outside untouched" [ "$(cat "$W/outside.sh")" = "a script of mine" ]
no "I2 linked script: permissions outside untouched" [ -x "$W/outside.sh" ]

mkdir "$W/l2" "$W/sibling"
ln -s ../sibling "$W/l2/.orca"
run "$W/l2"
yes "I2 linked .orca: nothing written through it" [ -z "$(ls -A "$W/sibling")" ]
no "I2 linked .orca: no pointer to a guide that is not there" [ -e "$W/l2/CLAUDE.md" ]
want "I2 linked .orca: says so" ".orca is a symbolic link to ../sibling"
want "I2 linked .orca: says what to do" "then run the installer again"
wantrc "I2 linked .orca: exit 1" 1

mkdir "$W/l3"
echo "outside" > "$W/outside.md"
ln -s ../outside.md "$W/l3/AGENTS.md"
ln -s ../not-there.md "$W/l3/CLAUDE.md"
run "$W/l3"
yes "I2 linked AGENTS.md: file outside untouched" [ "$(cat "$W/outside.md")" = "outside" ]
want "I2 linked AGENTS.md: says so" "refused: AGENTS.md is a symbolic link to ../outside.md"
no "I2 dangling CLAUDE.md link: nothing created through it" [ -e "$W/not-there.md" ]
want "I2 dangling CLAUDE.md link: says so" "refused: CLAUDE.md is a symbolic link to ../not-there.md"
yes "I2 linked pointers: the guide is still copied" same "$TPL/.orca/README.md" "$W/l3/.orca/README.md"
wantrc "I2 linked pointers: exit 1" 1
yes "I2 every refusal comes before the first write" [ "$(grep -oE '^(refused: [A-Z]*|copied)' "$W/out" | tr '\n' ' ')" = "refused: CLAUDE refused: AGENTS copied " ]

# I3 the harmless links: one pointer file is a link to the other
n=0
for pair in "AGENTS.md CLAUDE.md CLAUDE.md" "AGENTS.md CLAUDE.md ./CLAUDE.md" "CLAUDE.md AGENTS.md AGENTS.md" "AGENTS.md CLAUDE.md absolute"; do
  set -- $pair
  n=$((n + 1))
  d="$W/pair$n"
  mkdir "$d"
  to="$3"
  [ "$to" = absolute ] && to="$d/$2"
  echo "my rules" > "$d/$2"
  ln -s "$to" "$d/$1"
  run "$d"
  yes "I3.$n one block in $2" [ "$(blocks "$d/$2")" = 1 ]
  yes "I3.$n $1 is still a link" [ -L "$d/$1" ]
  no "I3.$n $2 is still a real file" [ -L "$d/$2" ]
  want "I3.$n says which is a link" "$1 is a link to $2"
  wantnot "I3.$n no refusal" "refused"
  wantrc "I3.$n exit 0" 0
  run "$d"
  yes "I3.$n still one block after a second run" [ "$(blocks "$d/$2")" = 1 ]
  wantrc "I3.$n second run exit 0" 0
done
mkdir "$W/pairnew"
ln -s CLAUDE.md "$W/pairnew/AGENTS.md"
run "$W/pairnew"
yes "I3b the real file is created when it is missing" same "$PTR" "$W/pairnew/CLAUDE.md"
wantrc "I3b exit 0" 0
mkdir "$W/loop"
ln -s CLAUDE.md "$W/loop/AGENTS.md"
ln -s AGENTS.md "$W/loop/CLAUDE.md"
run "$W/loop"
want "I3c links to each other are refused" "refused: CLAUDE.md is a symbolic link to AGENTS.md"
wantrc "I3c exit 1" 1
mkdir "$W/samename" "$W/samename/docs"
echo "docs" > "$W/samename/docs/CLAUDE.md"
ln -s docs/CLAUDE.md "$W/samename/AGENTS.md"
run "$W/samename"
yes "I3d same name in another directory is refused" [ "$(cat "$W/samename/docs/CLAUDE.md")" = "docs" ]
want "I3d says so" "refused: AGENTS.md is a symbolic link to docs/CLAUDE.md"

# I4 other names of the same file (hard links) keep their contents
mkdir -p "$W/hard/.orca"
echo "shared" > "$W/shared.md"
echo "shared guide" > "$W/shared-guide.md"
ln "$W/shared.md" "$W/hard/CLAUDE.md"
ln "$W/shared-guide.md" "$W/hard/.orca/README.md"
run "$W/hard"
yes "I4 hard-linked CLAUDE.md: other name keeps its content" [ "$(cat "$W/shared.md")" = "shared" ]
yes "I4 hard-linked guide file: other name keeps its content" [ "$(cat "$W/shared-guide.md")" = "shared guide" ]
yes "I4 the target got the block" [ "$(blocks "$W/hard/CLAUDE.md")" = 1 ]

# I5 things that are not regular files, or cannot be written
mkdir -p "$W/types/CLAUDE.md" "$W/types/.orca/setup.md"
run "$W/types"
yes "I5 a directory called CLAUDE.md stays empty" [ -z "$(ls -A "$W/types/CLAUDE.md")" ]
yes "I5 a directory called setup.md stays empty" [ -z "$(ls -A "$W/types/.orca/setup.md")" ]
want "I5 says so" "refused: CLAUDE.md is not a regular file"
wantrc "I5 exit 1" 1
mkdir "$W/orcafile"
echo "mine" > "$W/orcafile/.orca"
run "$W/orcafile"
want "I5b .orca is a file: says so" ".orca is not a directory"
yes "I5b .orca is a file: untouched" [ "$(cat "$W/orcafile/.orca")" = mine ]
if [ "$(id -u)" -ne 0 ]; then
  mkdir "$W/ro"
  echo "locked" > "$W/ro/CLAUDE.md"
  chmod 444 "$W/ro/CLAUDE.md"
  run "$W/ro"
  yes "I5c read-only CLAUDE.md untouched" [ "$(cat "$W/ro/CLAUDE.md")" = locked ]
  want "I5c says so" "refused: CLAUDE.md is a file you cannot read and write"
  yes "I5c AGENTS.md still done" same "$PTR" "$W/ro/AGENTS.md"
else
  echo "SKIP I5c read-only file (running as root)"
fi

# I6 a failure part-way leaves the old file whole
mkdir "$W/badcat" "$W/badmv" "$W/part"
printf '#!/bin/bash\nprintf partial\nexit 1\n' > "$W/badcat/cat"
printf '#!/bin/bash\ncase "$*" in *CLAUDE.md) exit 1 ;; esac\nexec /bin/mv "$@"\n' > "$W/badmv/mv"
chmod +x "$W/badcat/cat" "$W/badmv/mv"
{ echo "before"; echo "$START"; echo "old block"; echo "$END"; echo "after"; } > "$W/part/CLAUDE.md"
cp "$W/part/CLAUDE.md" "$W/expected"
PATH="$W/badcat:$PATH" run "$W/part"
yes "I6 failed write: old file whole" same "$W/expected" "$W/part/CLAUDE.md"
no "I6 failed write: no temporary files left" leftovers "$W/part"
want "I6 failed write: says so" "stopped while writing $W/part/CLAUDE.md"
wantrc "I6 failed write: exit 1" 1
PATH="$W/badmv:$PATH" run "$W/part"
yes "I6b failed rename: old file whole" same "$W/expected" "$W/part/CLAUDE.md"
no "I6b failed rename: no temporary files left" leftovers "$W/part"
want "I6b failed rename: says so" "stopped while writing $W/part/CLAUDE.md"
wantrc "I6b failed rename: exit 1" 1

# I6c the new file must end with the old one's permissions, or not replace it
mkdir "$W/bin1" "$W/bin2" "$W/bin3" "$W/bin4"
printf '#!/bin/bash\n[ "$1" = -p ] && exit 1\nexec /bin/cp "$@"\n' > "$W/bin1/cp"
printf '#!/bin/bash\n[ "$1" = -p ] && { shift; /bin/cat "$1" > "$2"; chmod 644 "$2"; exit 0; }\nexec /bin/cp "$@"\n' > "$W/bin2/cp"
printf '#!/bin/bash\nls -ld "$SEEN"/.orca-install.* | cut -c1-10 > "$SEEN.mode"\nexec /bin/cat "$@"\n' > "$W/bin3/cat"
chmod +x "$W/bin1/cp" "$W/bin2/cp" "$W/bin3/cat"
umask 022
for n in 1 2; do
  d="$W/private$n"
  mkdir "$d"
  echo "private rules" > "$d/CLAUDE.md"
  chmod 600 "$d/CLAUDE.md"
  PATH="$W/bin$n:$PATH" run "$d"
  yes "I6c.$n permissions cannot be copied: old file in place" [ "$(cat "$d/CLAUDE.md")" = "private rules" ]
  yes "I6c.$n permissions cannot be copied: still private" [ "$(mode "$d/CLAUDE.md")" = "-rw-------" ]
  want "I6c.$n permissions cannot be copied: says so" "stopped while writing $d/CLAUDE.md"
  wantrc "I6c.$n permissions cannot be copied: exit 1" 1
  no "I6c.$n permissions cannot be copied: no temporary files left" leftovers "$d"
done
SEEN="$W/private1" PATH="$W/bin3:$PATH" run "$W/private1"
yes "I6d private file replaced: still private" [ "$(mode "$W/private1/CLAUDE.md")" = "-rw-------" ]
yes "I6d private file replaced: it has the block" [ "$(blocks "$W/private1/CLAUDE.md")" = 1 ]
yes "I6d nobody else can reach the unfinished file" [ "$(grep -c -- '------$' "$W/private1.mode")" = 1 ]

# a file its group can read must not pass to another group
gid() { ls -ln "$1" | awk '{ print $4 }'; }
mkdir "$W/group"
echo "team rules" > "$W/group/CLAUDE.md"
usual="$(gid "$W/group/CLAUDE.md")"
for g in $(id -G); do
  [ "$g" != "$usual" ] && chgrp "$g" "$W/group/CLAUDE.md" 2> /dev/null && break
done
if [ "$(gid "$W/group/CLAUDE.md")" != "$usual" ]; then
  other="$(gid "$W/group/CLAUDE.md")"
  chmod 640 "$W/group/CLAUDE.md"
  printf '#!/bin/bash\n/bin/cp "$@" || exit 1\n[ "$1" = -p ] && chgrp %s "$3" && ls -ln "$3" > "$SEEN"\nexit 0\n' "$usual" > "$W/bin4/cp"
  chmod +x "$W/bin4/cp"
  SEEN="$W/changed" PATH="$W/bin4:$PATH" run "$W/group"
  # Only if the stand-in really gave the new file another group is there something to refuse.
  if [ "$(awk '{ print $4 }' "$W/changed" 2> /dev/null)" = "$usual" ]; then
    yes "I6e group cannot be kept: old file in place" [ "$(cat "$W/group/CLAUDE.md")" = "team rules" ]
    wantrc "I6e group cannot be kept: exit 1" 1
  else
    echo "SKIP I6e group cannot be kept (this account may not give a file the group $usual)"
  fi
  run "$W/group"
  yes "I6e group kept" [ "$(gid "$W/group/CLAUDE.md") $(mode "$W/group/CLAUDE.md")" = "$other -rw-r-----" ]
  yes "I6e the block was added" [ "$(blocks "$W/group/CLAUDE.md")" = 1 ]
else
  echo "SKIP I6e group of a replaced file (this account has only one group)"
fi

# I6f interrupted: nothing left behind. The whole group gets the signal, as with Ctrl-C.
for sig in INT TERM HUP; do
  mkdir "$W/bin$sig" "$W/stop$sig"
  printf '#!/bin/bash\nkill -%s 0\nsleep 1\n' "$sig" > "$W/bin$sig/cat"
  chmod +x "$W/bin$sig/cat"
  echo "my rules" > "$W/stop$sig/CLAUDE.md"
  python3 - "$W/bin$sig" "$INS" "$W/stop$sig" > "$W/out" 2>&1 <<'PY'
import os, signal, subprocess, sys
def fresh():
    os.setpgid(0, 0)
    for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(s, signal.SIG_DFL)
env = dict(os.environ, PATH=sys.argv[1] + ":" + os.environ["PATH"])
print("status", subprocess.call(["bash", sys.argv[2], sys.argv[3]], env=env, preexec_fn=fresh))
PY
  no "I6f $sig: no success" grep -qx "status 0" "$W/out"
  no "I6f $sig: no temporary files left" leftovers "$W/stop$sig"
  yes "I6f $sig: old file whole" [ "$(cat "$W/stop$sig/CLAUDE.md")" = "my rules" ]
done

# I7 the pointer block: refreshed only between one start line and one end line
mkdir "$W/block"
B="$W/block/CLAUDE.md"
# prints a file with the given lines; S and E stand for the markers
lines() { local l; for l in "$@"; do case "$l" in S) echo "$START" ;; E) echo "$END" ;; *) echo "$l" ;; esac; done; }
unchanged() { # name, message, lines...
  local name="$1" msg="$2"; shift 2
  lines "$@" > "$B"
  cp "$B" "$W/expected"
  run "$W/block"
  yes "$name: unchanged" same "$W/expected" "$B"
  want "$name: left unchanged" "warning: CLAUDE.md does not hold one start marker followed by one end marker; left unchanged"
  want "$name: says what was found" "Its marker lines, with their line numbers: $msg."
  want "$name: says what to do" "then run the installer again"
  wantnot "$name: no claim of a refresh" "the block in CLAUDE.md"
}
unchanged "I7 no end marker" "start 2" one S old two
unchanged "I7 no start marker" "end 3" one old E two
unchanged "I7 wrong order" "end 2 start 4" one E old S two
unchanged "I7 two blocks" "start 2 end 4 start 6 end 8" one S old E two S old E three
unchanged "I7 start repeated" "start 2 start 4 end 6" one S old S old E two
unchanged "I7 end repeated" "start 2 end 4 end 6" one S old E two E three

lines one S old E "The block opens with $START and then" "keep this" "it closes with $END here" "keep this too" > "$B"
{ echo one; cat "$PTR"; tail -n +5 "$B"; } > "$W/expected"
run "$W/block"
yes "I7b markers quoted in a sentence do not count" same "$W/expected" "$B"
want "I7b refreshed" "refreshed the block in CLAUDE.md"
lines "The block opens with $START" "and closes with $END" > "$B"
{ cat "$B"; echo; cat "$PTR"; } > "$W/expected"
run "$W/block"
yes "I7c a file that only quotes the markers gets the block" same "$W/expected" "$B"

{ printf 'tab\there \r\nbytes \377\376 and \000 nul\n\n\n'; lines S old E; printf '\n  after\r\nno final newline'; } > "$B"
{ printf 'tab\there \r\nbytes \377\376 and \000 nul\n\n\n'; cat "$PTR"; printf '\n  after\r\nno final newline'; } > "$W/expected"
run "$W/block"
yes "I7d everything outside the block byte for byte" same "$W/expected" "$B"
{ lines S old E; echo after; } > "$B"
{ cat "$PTR"; echo after; } > "$W/expected"
run "$W/block"
yes "I7e a block on the first line" same "$W/expected" "$B"
printf 'one\r\n%s\r\nold\r\n%s\r\ntwo\r\n' "$START" "$END" > "$B"
{ printf 'one\r\n'; cat "$PTR"; printf 'two\r\n'; } > "$W/expected"
run "$W/block"
yes "I7f Windows line endings: refreshed, not added twice" same "$W/expected" "$B"
printf 'one\n%s\nold\n%s' "$START" "$END" > "$B"
{ echo one; cat "$PTR"; } > "$W/expected"
run "$W/block"
yes "I7g end marker on a last line with no newline" same "$W/expected" "$B"

printf 'one\n%s  \nold\n%s\t \r\ntwo\n' "$START" "$END" > "$B"
{ echo one; cat "$PTR"; echo two; } > "$W/expected"
run "$W/block"
yes "I7h spaces or tabs after a marker: refreshed, not added twice" same "$W/expected" "$B"
{ echo " $START"; echo "$START x"; echo "$END."; } > "$B"
{ cat "$B"; echo; cat "$PTR"; } > "$W/expected"
run "$W/block"
yes "I7i anything else on the line: not a marker" same "$W/expected" "$B"

# I8 --local-only
repo() { mkdir -p "$1"; git -C "$1" init -q; mkdir -p "$1/.git/info"; }
commit() { git -C "$1" -c user.email=t@example.invalid -c user.name=t commit -qm test; }
repo "$W/r1"
run --local-only "$W/r1"
want "I8 says so" "kept out of commits: /.orca/"
want "I8 pointer too" "kept out of commits: /CLAUDE.md"
yes "I8 nothing shows up" [ -z "$(git -C "$W/r1" status --porcelain)" ]
wantrc "I8 exit 0" 0
cp "$W/r1/.git/info/exclude" "$W/expected"
run --local-only "$W/r1"
yes "I8 a second run adds nothing" same "$W/expected" "$W/r1/.git/info/exclude"
no "I8 no temporary files left" leftovers "$W/r1"

repo "$W/r2"
printf '# my last comment' > "$W/r2/.git/info/exclude"
printf '# my last comment\n/.orca/\n/CLAUDE.md\n/AGENTS.md\n/.claude/settings.local.json\n' > "$W/expected"
run --local-only "$W/r2"
yes "I8b no final newline: rule on its own line" same "$W/expected" "$W/r2/.git/info/exclude"
yes "I8b nothing shows up" ignored "$W/r2" .

repo "$W/r3"
odd='team[one] *new?\x'
mkdir -p "$W/r3/$odd"
run --local-only "$W/r3/$odd"
yes "I8c special characters in the path: nothing shows up" ignored "$W/r3" .
want "I8c rule is escaped" '/team\[one\] \*new\?\\x/.orca/'
wantrc "I8c exit 0" 0
mkdir -p "$W/r3/teamo *new?x/.orca"
echo x > "$W/r3/teamo *new?x/.orca/README.md"
no "I8c a similar path is not hidden" ignored "$W/r3" "teamo *new?x"

repo "$W/r4"
mkdir "$W/r4/.orca"
echo old > "$W/r4/.orca/README.md"
git -C "$W/r4" add .orca/README.md
commit "$W/r4"
run --local-only "$W/r4"
want "I8d tracked guide file: named" "  .orca/README.md"
want "I8d tracked guide file: says it still shows" "git already tracks"
no "I8d tracked guide file: no plain claim" grep -qxF "kept out of commits: /.orca/" "$W/out"
wantnot "I8d untracked guide files not named" "  .orca/routing.md"
wantrc "I8d exit 1" 1

oddpath='r5 $(touch pwned) "x'"'"'y'
mkdir "$W/$oddpath"
ln -s "$oddpath" "$W/r5"
repo "$W/r5"
printf '!.orca/\n!CLAUDE.md\n' > "$W/r5/.gitignore"
run --local-only "$W/r5"
want "I8e overridden rule: warns" "warning: git still shows"
want "I8e overridden rule: names a file" "  .orca/README.md"
want "I8e overridden rule: says how to find it" "check-ignore -v"
wantnot "I8e overridden rule: no claim" "kept out of commits: /.orca/"
wantnot "I8e overridden pointer: no claim" "kept out of commits: /CLAUDE.md"
want "I8e the other pointer is fine" "kept out of commits: /AGENTS.md"
wantrc "I8e exit 1" 1
cmd="$(sed -n 's/^ *\(git .*check-ignore.*\)/\1/p' "$W/out" | head -n 1)"
(cd "$W/home" && eval "$cmd" > "$W/found" 2>&1)
yes "I8e the printed command works when pasted, whatever the path" grep -qF '.gitignore:1:!.orca/' "$W/found"
no "I8e pasting it runs nothing from the path" [ -e "$W/home/pwned" ]

repo "$W/r6"
echo "shared rules" > "$W/shared-exclude"
rm -f "$W/r6/.git/info/exclude"
ln -s "$W/shared-exclude" "$W/r6/.git/info/exclude"
run --local-only "$W/r6"
yes "I8f linked exclude file: not written through" [ "$(cat "$W/shared-exclude")" = "shared rules" ]
want "I8f linked exclude file: says so" "is a symbolic link to $W/shared-exclude"
wantnot "I8f linked exclude file: no claim" "kept out of commits"
yes "I8f linked exclude file: nothing installed" untouched "$W/r6"
want "I8f linked exclude file: says nothing was installed" "nothing was installed"
wantrc "I8f exit 1" 1
repo "$W/r7"
mkdir "$W/shared-info"
rm -rf "$W/r7/.git/info"
ln -s "$W/shared-info" "$W/r7/.git/info"
run --local-only "$W/r7"
yes "I8g linked info directory: not written through" [ -z "$(ls -A "$W/shared-info")" ]
yes "I8g linked info directory: nothing installed" untouched "$W/r7"
wantrc "I8g exit 1" 1

repo "$W/r8"
ln -s CLAUDE.md "$W/r8/AGENTS.md"
run --local-only "$W/r8"
want "I8h linked pair: the real file is kept out" "kept out of commits: /CLAUDE.md"
wantnot "I8h linked pair: the link is not hidden" "kept out of commits: /AGENTS.md"
want "I8h linked pair: says so" "note: AGENTS.md is a link that was already here, so it was not excluded"
wantrc "I8h exit 0" 0

repo "$W/r9"
echo hello > "$W/r9/file"
echo "my rules" > "$W/r9/CLAUDE.md"
git -C "$W/r9" add file CLAUDE.md
commit "$W/r9"
git -C "$W/r9" worktree add -q "$W/r9wt" 2> /dev/null
rm -rf "$W/r9/.git/info"
run --local-only "$W/r9wt"
want "I8i tracked CLAUDE.md: says so" "note: CLAUDE.md is tracked by git, so the block in it will show up as a change"
yes "I8i git worktree with no info directory yet" ignored "$W/r9wt" .
wantrc "I8i exit 0" 0
mkdir "$W/nogit"
run --local-only "$W/nogit"
want "I8j not a repository: says so" "$W/nogit is not inside a git repository"
want "I8j not a repository: says what to do" "leave out --local-only"
yes "I8j not a repository: nothing installed" untouched "$W/nogit"
wantrc "I8j exit 1" 1

# I8k a linked .git, from the top directory and from one below it
mkdir "$W/r10" "$W/r10/sub"
git -C "$W/r10" init -q
mv "$W/r10/.git" "$W/realgit"
ln -s ../realgit "$W/r10/.git"
echo "# theirs" > "$W/realgit/info/exclude"
for d in "$W/r10" "$W/r10/sub"; do
  run --local-only "$d"
  yes "I8k linked .git (${d##*/}): not written through" [ "$(cat "$W/realgit/info/exclude")" = "# theirs" ]
  want "I8k linked .git (${d##*/}): says so" ".git is a symbolic link to ../realgit"
  wantnot "I8k linked .git (${d##*/}): no claim" "kept out of commits"
  yes "I8k linked .git (${d##*/}): nothing installed" untouched "$d"
  wantrc "I8k linked .git (${d##*/}): exit 1" 1
done
# a separate git directory is fine
git init -q --separate-git-dir="$W/sepgit" "$W/r11"
mkdir "$W/r11/sub"
for d in "$W/r11" "$W/r11/sub"; do
  run --local-only "$d"
  wantrc "I8l separate git directory (${d##*/}): exit 0" 0
  yes "I8l separate git directory (${d##*/}): nothing shows up" ignored "$d" .
done

# I8m Git for Windows prints C:/... for a linked worktree. The stand-in does the same: it drops
# the start of the path, so that C:/... leads to the real place from the current directory.
mkdir -p "$W/drive/C:" "$W/winbin"
repo "$W/drive/C:/main"
echo hello > "$W/drive/C:/main/file"
git -C "$W/drive/C:/main" add file
commit "$W/drive/C:/main"
git -C "$W/drive/C:/main" worktree add -q "$W/winwt" 2> /dev/null
cat > "$W/winbin/git" <<STUB
#!/bin/bash
case "\$*" in
  *--git-path*) out="\$($(command -v git) "\$@")" || exit 1; printf '%s\n' "\${out#$W/drive/}" ;;
  *) exec $(command -v git) "\$@" ;;
esac
STUB
chmod +x "$W/winbin/git"
(cd "$W/drive" && PATH="$W/winbin:$PATH" bash "$INS" --local-only "$W/winwt" > "$W/out" 2>&1; echo $? > "$W/rc")
yes "I8m drive path: rule in the real exclude file" grep -qxF "/.orca/" "$W/drive/C:/main/.git/info/exclude"
no "I8m drive path: no stray directory in the target" [ -e "$W/winwt/C:" ]
yes "I8m drive path: nothing shows up" ignored "$W/winwt" .
wantrc "I8m drive path: exit 0" 0

# I8n a line break in the path cannot go into the exclude file
repo "$W/r12"
nl=$'team\nrelease'
mkdir "$W/r12/$nl" "$W/r12/team"
echo x > "$W/r12/team/notes"
echo "# mine" > "$W/r12/.git/info/exclude"
run --local-only "$W/r12/$nl"
yes "I8n line break in the path: no rule written" [ "$(cat "$W/r12/.git/info/exclude")" = "# mine" ]
no "I8n line break in the path: other files not hidden" ignored "$W/r12" team
want "I8n line break in the path: says so" "has a line break in it"
want "I8n line break in the path: says what to do" "then run the installer again"
wantnot "I8n line break in the path: no claim" "kept out of commits"
yes "I8n line break in the path: nothing installed" untouched "$W/r12/$nl"
wantrc "I8n line break in the path: exit 1" 1
# an exclude file that cannot be written
repo "$W/r13"
rm -rf "$W/r13/.git/info"
echo "in the way" > "$W/r13/.git/info"
run --local-only "$W/r13"
yes "I8p info is a file: nothing installed" untouched "$W/r13"
want "I8p info is a file: says so" "refused: $W/r13/.git/info is not a directory you can write to"
wantrc "I8p info is a file: exit 1" 1
if [ "$(id -u)" -ne 0 ]; then
  repo "$W/r14"
  chmod 555 "$W/r14/.git/info"
  run --local-only "$W/r14"
  yes "I8p read-only info: nothing installed" untouched "$W/r14"
  want "I8p read-only info: says so" "refused: $W/r14/.git/info is not a directory you can write to"
  chmod 755 "$W/r14/.git/info"
  rm -rf "$W/r14/.git/info"
  chmod 555 "$W/r14/.git"
  run --local-only "$W/r14"
  yes "I8p no info, read-only .git: nothing installed" untouched "$W/r14"
  wantrc "I8p no info, read-only .git: exit 1" 1
  repo "$W/r17"
  rm -f "$W/r17/.git/info/exclude"
  chmod 600 "$W/r17/.git/info"
  run --local-only "$W/r17"
  yes "I8p info without search permission: nothing installed" untouched "$W/r17"
  want "I8p info without search permission: says so" "refused: $W/r17/.git/info is not a directory you can write to"
  wantrc "I8p info without search permission: exit 1" 1
  repo "$W/r15"
  echo "# mine" > "$W/r15/.git/info/exclude"
  chmod 444 "$W/r15/.git/info/exclude"
  run --local-only "$W/r15"
  yes "I8p read-only exclude file: nothing installed" untouched "$W/r15"
  wantrc "I8p read-only exclude file: exit 1" 1
else
  echo "SKIP I8p read-only git directories (running as root)"
fi
# other refusals still stop only their own file
repo "$W/r16"
ln -s ../outside.md "$W/r16/AGENTS.md"
run --local-only "$W/r16"
want "I8q linked AGENTS.md: the rest is installed and kept out" "kept out of commits: /CLAUDE.md"
wantrc "I8q linked AGENTS.md: exit 1" 1

mkdir "$W/end" "$W/end"$'\n'
run "$W/end"$'\n'
yes "I8o line break at the end of the path: no other directory used" [ -z "$(ls -A "$W/end")" ]
wantrc "I8o line break at the end of the path: exit 1" 1

# I9 CDPATH must not change where the guide goes
mkdir -p "$W/cd/work/target" "$W/cd/elsewhere/target"
(cd "$W/cd/work" && CDPATH=. bash "$INS" target > "$W/out" 2>&1; echo $? > "$W/rc")
yes "I9 CDPATH=.: guide in the target" same "$TPL/.orca/README.md" "$W/cd/work/target/.orca/README.md"
yes "I9 CDPATH=.: pointer in the target" same "$PTR" "$W/cd/work/target/AGENTS.md"
yes "I9 CDPATH=.: import in the target" same "$W/import" "$W/cd/work/target/CLAUDE.md"
yes "I9 CDPATH=.: nothing beside the target" [ "$(ls -A "$W/cd/work")" = target ]
wantrc "I9 exit 0" 0
rm -rf "$W/cd/work/target"
mkdir "$W/cd/work/target"
(cd "$W/cd/work" && CDPATH="$W/cd/elsewhere" bash "$INS" target > "$W/out" 2>&1; echo $? > "$W/rc")
yes "I9b CDPATH elsewhere: that directory stays empty" [ -z "$(ls -A "$W/cd/elsewhere/target")" ]
yes "I9b CDPATH elsewhere: guide in the target" same "$TPL/.orca/README.md" "$W/cd/work/target/.orca/README.md"
mkdir "$W/cd/run"
cp -R "$TPL/.orca" "$W/cd/run/.orca"
mkdir "$W/cd/run/t"
(cd "$W/cd/run" && CDPATH=. bash .orca/install.sh t > "$W/out" 2>&1; echo $? > "$W/rc")
yes "I9c the installer finds its own files too" same "$TPL/.orca/README.md" "$W/cd/run/t/.orca/README.md"

# I10 a brand-new repository with no commits gets the guide and nothing else from here (the model file has I12)
names() { ls -A "$1" | LC_ALL=C sort | tr '\n' ' '; }
plain() { [ -f "$1" ] && [ ! -L "$1" ]; }
# Written out here, and not read from the installer, so that a file it drops or adds shows up.
installed="README.md check.sh install.sh mcp-and-media.md mcp-servers.json openai-key.sh pointer.md routing.md setup.md workers.md"
repo "$W/fresh"
run --no-model "$W/fresh"
wantrc "I10 new repository: exit 0" 0
no "I10 new repository: the installer commits nothing" git -C "$W/fresh" rev-parse -q --verify HEAD
yes "I10 new repository: holds the guide and the two pointer files only" [ "$(names "$W/fresh")" = ".git .orca AGENTS.md CLAUDE.md " ]
yes "I10 new repository: .orca holds exactly the guide's files" [ "$(names "$W/fresh/.orca")" = "$installed " ]
for f in $installed; do
  yes "I10 new repository: $f is an ordinary file" plain "$W/fresh/.orca/$f"
  yes "I10 new repository: $f is the guide's" same "$TPL/.orca/$f" "$W/fresh/.orca/$f"
done
for f in CLAUDE.md AGENTS.md; do
  yes "I10 new repository: $f is an ordinary file" plain "$W/fresh/$f"
done
yes "I10 new repository: AGENTS.md is the pointer block" same "$PTR" "$W/fresh/AGENTS.md"
yes "I10 new repository: CLAUDE.md is the import of AGENTS.md" same "$W/import" "$W/fresh/CLAUDE.md"
yes "I10 new repository: the installer stages nothing" [ "$(git -C "$W/fresh" ls-files 2>&1; echo "rc=$?")" = "rc=0" ]
yes "I10 new repository: everything can be staged" git -C "$W/fresh" add -A
yes "I10 new repository: and committed" commit "$W/fresh"
tree="$(git -C "$W/fresh" ls-tree -r --name-only HEAD | LC_ALL=C sort | tr '\n' ' ')"
want_tree="$(for f in $installed; do printf '.orca/%s ' "$f"; done)AGENTS.md CLAUDE.md "
yes "I10 new repository: the first commit holds exactly those files" [ "$tree" = "$want_tree" ]
yes "I10 new repository: nothing is left uncommitted" [ "$(git -C "$W/fresh" status --porcelain 2>&1; echo "rc=$?")" = "rc=0" ]
# Where the file system cannot record the executable bit, git does not record it either.
if [ "$(git -C "$W/fresh" config core.filemode)" != false ]; then
  for f in check.sh install.sh openai-key.sh; do
    yes "I10 new repository: $f is committed as executable" [ "$(git -C "$W/fresh" ls-tree HEAD ".orca/$f" | cut -c1-6)" = 100755 ]
  done
  for f in $installed; do
    case "$f" in *.sh) continue ;; esac
    yes "I10 new repository: $f is committed as an ordinary file" [ "$(git -C "$W/fresh" ls-tree HEAD ".orca/$f" | cut -c1-6)" = 100644 ]
  done
  for f in CLAUDE.md AGENTS.md; do
    yes "I10 new repository: $f is committed as an ordinary file" [ "$(git -C "$W/fresh" ls-tree HEAD "$f" | cut -c1-6)" = 100644 ]
  done
fi

# I11 a CLAUDE.md that is nothing but imports, AGENTS.md among them, gets the block through the import
imp() { mkdir -p "$W/$1"; printf '@AGENTS.md\n@.claude/working-agreements.md\n' > "$W/$1/CLAUDE.md"; }
with_block() { { cat "$1"; echo; cat "$PTR"; } > "$2"; } # what the installer makes of a file it appends the block to
imp i1
cp "$W/i1/CLAUDE.md" "$W/imports"
printf '# Agents\n\nRules.\n' > "$W/i1/AGENTS.md"
with_block "$W/i1/AGENTS.md" "$W/expected"
run --no-model "$W/i1"
wantrc "I11 import: exit 0" 0
want "I11 import: says why CLAUDE.md is left alone" "CLAUDE.md imports AGENTS.md, which holds the block, so it needs none of its own"
yes "I11 import: CLAUDE.md unchanged" same "$W/imports" "$W/i1/CLAUDE.md"
yes "I11 import: AGENTS.md is its text and then the block" same "$W/expected" "$W/i1/AGENTS.md"
yes "I11 import: nothing else was made" [ "$(ls -A "$W/i1" | LC_ALL=C sort | tr '\n' ' ')" = ".orca AGENTS.md CLAUDE.md " ]
no "I11 import: no temporary files left" leftovers "$W/i1"
run --no-model "$W/i1"
yes "I11b second run: CLAUDE.md still unchanged" same "$W/imports" "$W/i1/CLAUDE.md"
want "I11b second run: AGENTS.md refreshed" "refreshed the block in AGENTS.md"
yes "I11b second run: AGENTS.md unchanged" same "$W/expected" "$W/i1/AGENTS.md"
imp i2
run --no-model "$W/i2"
yes "I11c no AGENTS.md yet: it is created as the block" same "$PTR" "$W/i2/AGENTS.md"
yes "I11c no AGENTS.md yet: CLAUDE.md unchanged" same "$W/imports" "$W/i2/CLAUDE.md"
# an earlier install left a block in CLAUDE.md: it is taken out again
imp i3
with_block "$W/imports" "$W/i3/CLAUDE.md"
chmod 640 "$W/i3/CLAUDE.md"
cp "$PTR" "$W/i3/AGENTS.md"
run --no-model "$W/i3"
wantrc "I11d earlier block: exit 0" 0
want "I11d earlier block: says it was taken out" "took the block out of CLAUDE.md: it imports AGENTS.md, which holds the block"
yes "I11d earlier block: CLAUDE.md is the two imports again" same "$W/imports" "$W/i3/CLAUDE.md"
yes "I11d earlier block: permissions kept" [ "$(mode "$W/i3/CLAUDE.md")" = "-rw-r-----" ]
yes "I11d earlier block: AGENTS.md keeps its block" same "$PTR" "$W/i3/AGENTS.md"
no "I11d earlier block: no temporary files left" leftovers "$W/i3"
# takeout "label" "CLAUDE.md before, as printf %b takes it, with BLOCK where the block is" "CLAUDE.md after"
takeout() {
  rm -rf "$W/out-of"; mkdir "$W/out-of"
  printf '%b' "${2%%BLOCK*}" > "$W/out-of/CLAUDE.md"
  cat "$PTR" >> "$W/out-of/CLAUDE.md"
  printf '%b' "${2#*BLOCK}" >> "$W/out-of/CLAUDE.md"
  printf '%b' "$3" > "$W/expected"
  run --no-model "$W/out-of"
  yes "I11e $1" same "$W/expected" "$W/out-of/CLAUDE.md"
  yes "I11e $1: AGENTS.md holds the block" same "$PTR" "$W/out-of/AGENTS.md"
}
takeout "block in the middle: the imports around it stay, one empty line apart" '@AGENTS.md\n\nBLOCK\n@docs/more.md\n' '@AGENTS.md\n\n@docs/more.md\n'
takeout "an import straight after the block does not join the line before" '@AGENTS.md\n\nBLOCK@docs/more.md\n' '@AGENTS.md\n\n@docs/more.md\n'
takeout "block at the top: only the import is left" 'BLOCK@AGENTS.md\n' '@AGENTS.md\n'
takeout "no empty line before the block: nothing else goes" '@AGENTS.md\nBLOCK' '@AGENTS.md\n'
takeout "a line of spaces before the block is not the installer's and stays" '@AGENTS.md\n  \nBLOCK' '@AGENTS.md\n  \n'
takeout "Windows line ends are kept" '@AGENTS.md\r\n\r\nBLOCK@docs/more.md\r\n' '@AGENTS.md\r\n\r\n@docs/more.md\r\n'
# which files count as nothing but imports
# form "label" yes|no "content, as printf %b takes it"
form() {
  rm -rf "$W/form"; mkdir "$W/form"
  printf '%b' "$3" > "$W/form/CLAUDE.md"
  cp "$W/form/CLAUDE.md" "$W/before"
  run --no-model "$W/form"
  if [ "$2" = yes ]; then
    yes "I11f $1: counts, so CLAUDE.md is left as it was" same "$W/before" "$W/form/CLAUDE.md"
  else
    with_block "$W/before" "$W/expected"
    yes "I11f $1: does not count, so CLAUDE.md gets the block after its own text" same "$W/expected" "$W/form/CLAUDE.md"
  fi
  yes "I11f $1: AGENTS.md holds the block" same "$PTR" "$W/form/AGENTS.md"
}
form "the one line" yes '@AGENTS.md\n'
form "with ./ in front" yes '@./AGENTS.md\n'
form "spaces after it and Windows line ends" yes '@AGENTS.md  \r\n@docs/x.md\r\n'
form "last line without a newline" yes '@docs/x.md\n@AGENTS.md'
form "empty lines and other imports around it" yes '\n@~/notes.md\n\n@AGENTS.md\n \t\n@.claude/working-agreements.md\n'
form "a heading as well" no '# Rules\n@AGENTS.md\n'
form "a sentence as well" no 'Follow these.\n\n@AGENTS.md\n'
form "in a sentence" no 'See @AGENTS.md for the rules.\n'
form "inside a code block" no '```\n@AGENTS.md\n```\n'
form "after a code block that is closed" no '```\ncode\n```\n@AGENTS.md\n'
form "after a longer fence that a shorter one does not close" no '````\n```\n@AGENTS.md\n'
form "inside a ~~~ block" no '~~~\n@AGENTS.md\n~~~\n'
form "inside an HTML comment" no '<!--\n@AGENTS.md\n-->\n'
form "inside front matter" no '---\nkey: "start\n@AGENTS.md\nend"\n---\n'
form "indented" no '    @AGENTS.md\n'
form "in a list" no '- @AGENTS.md\n'
form "in a code span" no '`@AGENTS.md`\n'
form "a file of that name elsewhere" no '@docs/AGENTS.md\n'
form "a longer name" no '@AGENTS.md.bak\n'
form "two paths on the line" no '@AGENTS.md @docs/x.md\n'
form "old Mac line ends" no '@docs/x.md\r@AGENTS.md\r'
form "a byte order mark in front" no '\0357\0273\0277@AGENTS.md\n'
# a NUL byte after the name: printf %b cannot carry one in an argument, so the file is written directly
rm -rf "$W/form"; mkdir "$W/form"
printf '@AGENTS.md\000rest\n' > "$W/form/CLAUDE.md"
run --no-model "$W/form"
yes "I11f a NUL byte after the name: does not count, so CLAUDE.md gets the block" [ "$(blocks "$W/form/CLAUDE.md")" = 1 ]
# the import is inside the block itself: nothing outside it imports AGENTS.md
rm -rf "$W/form"; mkdir "$W/form"
{ sed -n 1p "$PTR"; echo '@AGENTS.md'; sed 1d "$PTR"; } > "$W/form/CLAUDE.md"
run --no-model "$W/form"
yes "I11g import only inside the block: CLAUDE.md keeps a block, refreshed" same "$PTR" "$W/form/CLAUDE.md"
wantnot "I11g import only inside the block: nothing taken out" "took the block out"
# AGENTS.md cannot end up with one whole block: CLAUDE.md is treated like any other file
imp i7
printf '%s\nhalf a block\n' "$START" > "$W/i7/AGENTS.md"
cp "$W/i7/AGENTS.md" "$W/before"
with_block "$W/imports" "$W/expected"
run --no-model "$W/i7"
yes "I11h damaged AGENTS.md: CLAUDE.md gets its own block" same "$W/expected" "$W/i7/CLAUDE.md"
yes "I11h damaged AGENTS.md: left as it was" same "$W/before" "$W/i7/AGENTS.md"
want "I11h damaged AGENTS.md: warned" "warning: AGENTS.md does not hold one start marker followed by one end marker"
imp i8
with_block "$W/imports" "$W/i8/CLAUDE.md"
cp "$W/i8/CLAUDE.md" "$W/expected"
mkdir "$W/i8/AGENTS.md"
run --no-model "$W/i8"
yes "I11i AGENTS.md cannot be written: the block in CLAUDE.md stays" same "$W/expected" "$W/i8/CLAUDE.md"
wantnot "I11i AGENTS.md cannot be written: nothing taken out" "took the block out"
wantrc "I11i AGENTS.md cannot be written: exit 1" 1
imp i9
printf '@AGENTS.md\n%s\n' "$START" > "$W/i9/CLAUDE.md"
cp "$W/i9/CLAUDE.md" "$W/expected"
run --no-model "$W/i9"
yes "I11j half a block in CLAUDE.md: left unchanged" same "$W/expected" "$W/i9/CLAUDE.md"
want "I11j half a block in CLAUDE.md: warned" "warning: CLAUDE.md does not hold one start marker followed by one end marker"
# a guide whose own pointer.md is damaged installs nothing, so no file loses a whole block
for damage in "no end marker" "no mention of the guide" "the guide named after the block only" "no newline at the end"; do
  rm -rf "$W/halfguide" "$W/i10"
  mkdir "$W/halfguide"
  cp -R "$TPL/.orca" "$W/halfguide/.orca"
  case "$damage" in
    "no end marker") grep -vxF -- "$END" "$PTR" > "$W/halfguide/.orca/pointer.md" ;;
    "no mention of the guide") grep -vF -- '.orca/README.md' "$PTR" > "$W/halfguide/.orca/pointer.md" ;;
    "the guide named after the block only") printf '%s\n%s\nSee .orca/README.md\n' "$START" "$END" > "$W/halfguide/.orca/pointer.md" ;;
    *) printf '%s' "$(cat "$PTR")" > "$W/halfguide/.orca/pointer.md" ;;
  esac
  imp i10
  with_block "$W/imports" "$W/i10/CLAUDE.md"
  cp "$W/i10/CLAUDE.md" "$W/expected"
  printf '# Agents\n' > "$W/i10/AGENTS.md"
  bash "$W/halfguide/.orca/install.sh" --no-model "$W/i10" > "$W/out" 2>&1; echo $? > "$W/rc"
  wantrc "I11k damaged pointer.md ($damage): exit 1" 1
  want "I11k damaged pointer.md ($damage): says so" "the guide's own pointer.md does not hold one whole block"
  yes "I11k damaged pointer.md ($damage): CLAUDE.md keeps its whole block" same "$W/expected" "$W/i10/CLAUDE.md"
  yes "I11k damaged pointer.md ($damage): AGENTS.md untouched" [ "$(cat "$W/i10/AGENTS.md")" = "# Agents" ]
  yes "I11k damaged pointer.md ($damage): no guide copied" [ ! -e "$W/i10/.orca" ]
done
# AGENTS.md cannot be written when its turn comes: CLAUDE.md, which comes after it, keeps its block
if [ "$(id -u)" != 0 ]; then
  imp i14
  bash "$INS" --no-model "$W/i14" > /dev/null 2>&1
  with_block "$W/imports" "$W/i14/CLAUDE.md"
  cp "$W/i14/CLAUDE.md" "$W/expected"
  cp "$W/i14/AGENTS.md" "$W/before"
  chmod 555 "$W/i14"
  run --no-model "$W/i14"
  chmod 755 "$W/i14"
  no "I11o the write to AGENTS.md fails: exit is not 0" [ "$(cat "$W/rc")" = 0 ]
  yes "I11o the write to AGENTS.md fails: CLAUDE.md keeps its block" same "$W/expected" "$W/i14/CLAUDE.md"
  yes "I11o the write to AGENTS.md fails: AGENTS.md is as it was" same "$W/before" "$W/i14/AGENTS.md"
  wantnot "I11o the write to AGENTS.md fails: nothing taken out" "took the block out"
else
  echo "SKIP I11o needs a user who is not root"
fi
# a link is never treated as the import layout
imp i11
printf '# Agents\n' > "$W/real-agents.md"
ln -s "$W/real-agents.md" "$W/i11/AGENTS.md"
with_block "$W/imports" "$W/expected"
run --no-model "$W/i11"
yes "I11l AGENTS.md is a link elsewhere: CLAUDE.md gets its own block" same "$W/expected" "$W/i11/CLAUDE.md"
wantrc "I11l AGENTS.md is a link elsewhere: exit 1" 1
# --local-only
repo "$W/i12"
printf '@AGENTS.md\n' > "$W/i12/CLAUDE.md"
git -C "$W/i12" add CLAUDE.md
commit "$W/i12"
run --local-only --no-model "$W/i12"
wantrc "I11m local-only: exit 0" 0
want "I11m local-only: AGENTS.md is kept out of commits" "kept out of commits: /AGENTS.md"
wantnot "I11m local-only: no note about CLAUDE.md, which was not touched" "note: CLAUDE.md"
wantnot "I11m local-only: no rule for CLAUDE.md" "kept out of commits: /CLAUDE.md"
yes "I11m local-only: git shows nothing" [ "$(git -C "$W/i12" status --porcelain 2>&1; echo "rc=$?")" = "rc=0" ]
repo "$W/i13"
with_block "$W/imports" "$W/i13/CLAUDE.md"
git -C "$W/i13" add CLAUDE.md
commit "$W/i13"
run --local-only --no-model "$W/i13"
want "I11n local-only, block taken out of a tracked file: says what git shows" "note: the block was taken out of CLAUDE.md, which git tracks; git shows any difference from what it has staged"
yes "I11n local-only: the block is out of the file" same "$W/imports" "$W/i13/CLAUDE.md"
yes "I11n local-only: git shows the change" [ "$(git -C "$W/i13" status --porcelain)" = " M CLAUDE.md" ]

# I12 the model for Claude sessions in the target: the shared settings file, or the local one with --local-only
SET=".claude/settings.json"
LSET=".claude/settings.local.json"
printf '{\n  "model": "claude-opus-5-6",\n  "effortLevel": "high"\n}\n' > "$W/model.json"
yes "I12 the guide names the same file, model and effort as the installer writes" grep -qF '`.claude/settings.json` names `claude-opus-5-6` at `high`' "$TPL/.orca/README.md"
yes "I12 the check looks for the same model" grep -qxF 'seat_model="claude-opus-5-6"' "$TPL/.orca/check.sh"
mkdir "$W/m1"
run "$W/m1"
wantrc "I12 new: exit 0" 0
want "I12 new: says so" "set the model for Claude sessions in this repository to claude-opus-5-6 at high, in $SET"
yes "I12 new: the shared file holds the two entries" same "$W/model.json" "$W/m1/$SET"
yes "I12 new: the personal file is not made" [ ! -e "$W/m1/$LSET" ]
yes "I12 new: usual permissions" [ "$(mode "$W/m1/$SET")" = "$(mode "$W/plainfile")" ]
no "I12 new: no temporary files left" leftovers "$W/m1"
run "$W/m1"
want "I12 again: left alone, and names what is there" "$SET already names a model for Claude sessions in this repository (claude-opus-5-6); left as it is"
yes "I12 again: unchanged" same "$W/model.json" "$W/m1/$SET"
mkdir "$W/m2"
run --no-model "$W/m2"
yes "I12 --no-model: no .claude directory" [ ! -e "$W/m2/.claude" ]
wantnot "I12 --no-model: says nothing about a model" "Claude sessions"
# settings "label" "file before, as printf %b takes it" "file after" "message"
settings() {
  rm -rf "$W/m3"; mkdir -p "$W/m3/.claude"
  printf '%b' "$2" > "$W/m3/$SET"
  chmod 600 "$W/m3/$SET"
  printf '%b' "$3" > "$W/expected"
  run "$W/m3"
  yes "I12 $1: the file is exactly as expected" same "$W/expected" "$W/m3/$SET"
  want "I12 $1: says so" "$4"
  yes "I12 $1: permissions kept" [ "$(mode "$W/m3/$SET")" = "-rw-------" ]
  no "I12 $1: no temporary files left" leftovers "$W/m3"
  wantrc "I12 $1: exit 0" 0
}
if command -v jq > /dev/null 2>&1; then
  ADDED="added the model for Claude sessions in this repository, claude-opus-5-6 at high, to $SET"
  settings "another model is there" '{"model":"claude-sonnet-5-6"}\n' '{"model":"claude-sonnet-5-6"}\n' "$SET already names a model for Claude sessions in this repository (claude-sonnet-5-6); left as it is"
  settings "other settings on one line" '{"env":{"A":"b"}}\n' '{\n  "model": "claude-opus-5-6",\n  "effortLevel": "high","env":{"A":"b"}}\n' "$ADDED"
  settings "other settings over several lines" '{\n  "env": {}\n}\n' '{\n  "model": "claude-opus-5-6",\n  "effortLevel": "high",\n  "env": {}\n}\n' "$ADDED"
  settings "an effort is there" '{"permissions":{"allow":["Bash(ls:*)"]},"effortLevel":"low"}\n' '{\n  "model": "claude-opus-5-6","permissions":{"allow":["Bash(ls:*)"]},"effortLevel":"low"}\n' "added the model for Claude sessions in this repository, claude-opus-5-6, to $SET; the effort already set there (low) was kept"
  settings "a key twice and a number too long for some jq: every byte kept" '{"allow":["one"],"allow":["two"],"big":9007199254740993}\n' '{\n  "model": "claude-opus-5-6",\n  "effortLevel": "high","allow":["one"],"allow":["two"],"big":9007199254740993}\n' "$ADDED"
  settings "Windows line ends are kept" '{\r\n  "env": {}\r\n}\r\n' '{\n  "model": "claude-opus-5-6",\n  "effortLevel": "high",\r\n  "env": {}\r\n}\r\n' "$ADDED"
  settings "space before the brace" '\n  {"env":{}}' '\n  {\n  "model": "claude-opus-5-6",\n  "effortLevel": "high","env":{}}\n' "$ADDED"
  SETNEW="set the model for Claude sessions in this repository to claude-opus-5-6 at high, in $SET"
  settings "an empty file" '' '{\n  "model": "claude-opus-5-6",\n  "effortLevel": "high"\n}\n' "$SETNEW"
  settings "an object with nothing in it" '{ }\n' '{\n  "model": "claude-opus-5-6",\n  "effortLevel": "high"\n}\n' "$SETNEW"
  for odd in '{"model":null}' '{"model":7}' '{"model":""}' '{"model":["claude-opus-5-6"]}' '{"model":"\\r"}' '{"model":"two words"}'; do
    settings "a model entry that is not a name ($odd)" "$odd\n" "$odd\n" "note: the \"model\" entry in $SET is not a model name, so the file was left as it is."
    want "I12 a model entry that is not a name ($odd): says what to set" '"model": "claude-opus-5-6", "effortLevel": "high"'
  done
  for bad in 'not json' '["model"]' '{"model": }' '{"env":{}}\n{}' '{"env":{},}' '{"env":{}} // mine' '{"env":Infinity}' '{"env":[1,NaN]}'; do
    settings "not one JSON object ($bad)" "$bad\n" "$bad\n" "note: $SET does not hold one JSON object, so it was left as it is."
  done
else
  echo "SKIP I12 the cases that read a settings file need jq"
fi
# without jq a file that is already there is left alone
mkdir "$W/nojq"
for tool in bash dirname pwd mkdir mktemp cp mv rm rmdir cat ls awk sed grep tr head tail chmod cmp readlink git id; do
  if [ -x "$(command -v "$tool")" ]; then ln -s "$(command -v "$tool")" "$W/nojq/$tool"; fi
done
mkdir -p "$W/m8/.claude"
printf '{"env":{"A":"b"}}\n' > "$W/m8/$SET"
cp "$W/m8/$SET" "$W/before"
PATH="$W/nojq" bash "$INS" "$W/m8" > "$W/out" 2>&1; echo $? > "$W/rc"
wantrc "I12 no jq: exit 0" 0
yes "I12 no jq: the file is unchanged" same "$W/before" "$W/m8/$SET"
want "I12 no jq: says why" "note: $SET is already there and jq is not installed, so it was left as it is."
want "I12 no jq: says what to set" '"model": "claude-opus-5-6", "effortLevel": "high"'
mkdir "$W/m9"
PATH="$W/nojq" bash "$INS" "$W/m9" > "$W/out" 2>&1; echo $? > "$W/rc"
yes "I12 no jq, no file yet: it is written all the same" same "$W/model.json" "$W/m9/$SET"
# never through a link, and never over something that is not a file
mkdir "$W/m10" "$W/elsewhere"
ln -s "$W/elsewhere" "$W/m10/.claude"
run "$W/m10"
want "I12 .claude is a link: refused" "refused: .claude is a symbolic link to $W/elsewhere"
yes "I12 .claude is a link: nothing written through it" [ -z "$(ls -A "$W/elsewhere")" ]
wantrc "I12 .claude is a link: exit 1" 1
yes "I12 .claude is a link: the guide is installed all the same" same "$TPL/.orca/README.md" "$W/m10/.orca/README.md"
mkdir -p "$W/m11/.claude"
echo '{}' > "$W/real-settings.json"
ln -s "$W/real-settings.json" "$W/m11/$SET"
run "$W/m11"
want "I12 the settings file is a link: refused" "refused: $SET is a symbolic link"
yes "I12 the settings file is a link: its target is unchanged" [ "$(cat "$W/real-settings.json")" = "{}" ]
wantrc "I12 the settings file is a link: exit 1" 1
mkdir "$W/m12"
echo x > "$W/m12/.claude"
run "$W/m12"
want "I12 .claude is a file: refused" "refused: .claude is not a directory"
wantrc "I12 .claude is a file: exit 1" 1
if [ "$(id -u)" != 0 ]; then
  mkdir -p "$W/m18/.claude"
  chmod 555 "$W/m18/.claude"
  run "$W/m18"
  chmod 755 "$W/m18/.claude"
  want "I12 .claude cannot be written to: refused" "refused: .claude is a directory you cannot write to"
  wantrc "I12 .claude cannot be written to: exit 1" 1
  yes "I12 .claude cannot be written to: the guide is installed all the same" same "$PTR" "$W/m18/AGENTS.md"
else
  echo "SKIP I12 the unwritable directory needs a user who is not root"
fi
# in a git repository the shared file is there to be committed with the guide
repo "$W/m13"
run "$W/m13"
wantrc "I12 in git: exit 0" 0
wantnot "I12 in git: nothing is kept out of commits" "kept out of commits"
yes "I12 in git: no exclude rule is written" [ -z "$(grep -F '.claude' "$W/m13/.git/info/exclude" 2> /dev/null)" ]
git -C "$W/m13" add -A
commit "$W/m13"
yes "I12 in git: a commit of everything holds the settings file with the guide" [ "$(git -C "$W/m13" ls-tree -r --name-only HEAD -- .claude)" = "$SET" ]
git clone -q "$W/m13" "$W/m13clone" 2> /dev/null
yes "I12 in git: a clone has the model without the installer being run there" same "$W/model.json" "$W/m13clone/$SET"
repo "$W/m14"
echo '/.claude/' > "$W/m14/.gitignore"
run "$W/m14"
want "I12 in git, ignored: says it will not travel" "note: git ignores $SET here, so the model set in it will not reach other clones"
if command -v jq > /dev/null 2>&1; then
  repo "$W/m16"
  mkdir "$W/m16/.claude"
  printf '{"env":{"A":"b"}}\n' > "$W/m16/$SET"
  git -C "$W/m16" add "$SET"
  commit "$W/m16"
  run "$W/m16"
  want "I12 in git, a tracked file: says the change shows" "note: $SET is tracked by git, so the model set in it shows up as a change"
  yes "I12 in git, a tracked file: git shows it" [ "$(git -C "$W/m16" status --porcelain -- .claude)" = " M $SET" ]
fi
# --local-only: the personal file, kept out of commits
repo "$W/m15"
run --local-only "$W/m15"
wantrc "I12 local-only: exit 0" 0
want "I12 local-only: says where the model went" "set the model for Claude sessions in this repository to claude-opus-5-6 at high, in $LSET"
yes "I12 local-only: the personal file holds the two entries" same "$W/model.json" "$W/m15/$LSET"
yes "I12 local-only: the shared file is not made" [ ! -e "$W/m15/$SET" ]
want "I12 local-only: kept out of commits" "kept out of commits: /$LSET"
yes "I12 local-only: git shows nothing" [ "$(git -C "$W/m15" status --porcelain 2>&1; echo "rc=$?")" = "rc=0" ]
run --local-only "$W/m15"
yes "I12 local-only, again: still nothing in git" [ "$(git -C "$W/m15" status --porcelain 2>&1; echo "rc=$?")" = "rc=0" ]
if command -v jq > /dev/null 2>&1; then
  repo "$W/m17"
  mkdir "$W/m17/.claude"
  printf '{"model":"claude-sonnet-5-6"}\n' > "$W/m17/$LSET"
  cp "$W/m17/$LSET" "$W/before"
  run --local-only "$W/m17"
  yes "I12 local-only, a personal file with its own model: unchanged" same "$W/before" "$W/m17/$LSET"
  want "I12 local-only, a personal file with its own model: kept out of commits all the same" "kept out of commits: /$LSET"
  yes "I12 local-only, a personal file with its own model: git shows nothing" [ "$(git -C "$W/m17" status --porcelain 2>&1; echo "rc=$?")" = "rc=0" ]
  repo "$W/m19"
  mkdir "$W/m19/.claude"
  printf '{"env":{"A":"b"}}\n' > "$W/m19/$LSET"
  git -C "$W/m19" add -f "$LSET"
  commit "$W/m19"
  cp "$W/m19/$LSET" "$W/before"
  run --local-only "$W/m19"
  want "I12 local-only, a tracked personal file: no model is set, and it says why" "note: git tracks $LSET here, so a model set in it would show up as a change; none was set."
  yes "I12 local-only, a tracked personal file: unchanged" same "$W/before" "$W/m19/$LSET"
  yes "I12 local-only, a tracked personal file: git shows nothing" [ "$(git -C "$W/m19" status --porcelain 2>&1; echo "rc=$?")" = "rc=0" ]
  wantnot "I12 local-only, a tracked personal file: no rule that could not work" "kept out of commits: /$LSET"
fi

# I13 a CLAUDE.md that is not there is created as the import of AGENTS.md
CREATED="made CLAUDE.md an import of AGENTS.md, which holds the block, so it needs none of its own"
IMPORTS="CLAUDE.md imports AGENTS.md, which holds the block, so it needs none of its own"
mkdir "$W/c1"
printf '# Agents\n\nRules.\n' > "$W/c1/AGENTS.md"
with_block "$W/c1/AGENTS.md" "$W/expected"
run --no-model "$W/c1"
wantrc "I13 AGENTS.md with content: exit 0" 0
want "I13 AGENTS.md with content: says how CLAUDE.md was made" "$CREATED"
yes "I13 AGENTS.md with content: CLAUDE.md is the one line" same "$W/import" "$W/c1/CLAUDE.md"
yes "I13 AGENTS.md with content: its text is kept, then the block" same "$W/expected" "$W/c1/AGENTS.md"
yes "I13 AGENTS.md with content: the import comes after the block is in AGENTS.md" [ "$(grep -oE '^(added the block to the end of AGENTS|made CLAUDE)' "$W/out" | tr '\n' ' ')" = "added the block to the end of AGENTS made CLAUDE " ]
no "I13 AGENTS.md with content: no temporary files left" leftovers "$W/c1"
run --no-model "$W/c1"
wantrc "I13 second run: exit 0" 0
want "I13 second run: says why CLAUDE.md is left alone" "$IMPORTS"
wantnot "I13 second run: nothing created" "created"
yes "I13 second run: CLAUDE.md unchanged" same "$W/import" "$W/c1/CLAUDE.md"
yes "I13 second run: AGENTS.md unchanged" same "$W/expected" "$W/c1/AGENTS.md"
rm "$W/c1/CLAUDE.md"
run --no-model "$W/c1"
yes "I13 AGENTS.md already holds the block: CLAUDE.md is the one line" same "$W/import" "$W/c1/CLAUDE.md"
yes "I13 AGENTS.md already holds the block: still once" same "$W/expected" "$W/c1/AGENTS.md"
mkdir "$W/c2"
run --no-model "$W/c2"
wantrc "I13b neither file: exit 0" 0
want "I13b neither file: AGENTS.md created" "created AGENTS.md"
want "I13b neither file: CLAUDE.md created" "$CREATED"
yes "I13b neither file: AGENTS.md is the block" same "$PTR" "$W/c2/AGENTS.md"
yes "I13b neither file: CLAUDE.md is the one line" same "$W/import" "$W/c2/CLAUDE.md"
yes "I13b neither file: usual permissions" [ "$(mode "$W/c2/CLAUDE.md")" = "$(mode "$W/plainfile")" ]
# AGENTS.md cannot hold the block: CLAUDE.md is created with the block itself
# fallback "label" exit-code: looks at what a run on $W/c3 made
fallback() {
  run --no-model "$W/c3"
  yes "I13c $1: CLAUDE.md is the block itself" same "$PTR" "$W/c3/CLAUDE.md"
  wantnot "I13c $1: no import claimed" "import"
  wantrc "I13c $1: exit $2" "$2"
}
for damage in "S half" "one old E" "S old E S old E"; do
  rm -rf "$W/c3"; mkdir "$W/c3"
  lines $damage > "$W/c3/AGENTS.md"
  cp "$W/c3/AGENTS.md" "$W/before"
  fallback "damaged AGENTS.md ($damage)" 0
  want "I13c damaged AGENTS.md ($damage): warned" "warning: AGENTS.md does not hold one start marker followed by one end marker"
  yes "I13c damaged AGENTS.md ($damage): left as it was" same "$W/before" "$W/c3/AGENTS.md"
done
rm -rf "$W/c3"; mkdir "$W/c3"
echo "outside" > "$W/outside-agents.md"
ln -s ../outside-agents.md "$W/c3/AGENTS.md"
fallback "AGENTS.md is a link elsewhere" 1
yes "I13c AGENTS.md is a link elsewhere: not written through" [ "$(cat "$W/outside-agents.md")" = outside ]
rm -rf "$W/c3"; mkdir -p "$W/c3/AGENTS.md"
fallback "AGENTS.md is a directory" 1
if [ "$(id -u)" != 0 ]; then
  rm -rf "$W/c3"; mkdir "$W/c3"
  echo "locked" > "$W/c3/AGENTS.md"
  chmod 444 "$W/c3/AGENTS.md"
  fallback "read-only AGENTS.md" 1
  yes "I13c read-only AGENTS.md: untouched" [ "$(cat "$W/c3/AGENTS.md")" = locked ]
else
  echo "SKIP I13c read-only AGENTS.md needs a user who is not root"
fi
# AGENTS.md passes every check and then cannot be replaced: Claude still gets the block
mkdir "$W/failagents" "$W/hook"
printf '#!/bin/bash\ncase "$*" in */AGENTS.md) echo "mv: denied" >&2; exit 1 ;; esac\nexec /bin/mv "$@"\n' > "$W/failagents/mv"
chmod +x "$W/failagents/mv"
for was in there missing; do
  d="$W/c7$was"
  mkdir "$d"
  [ "$was" = there ] && echo "# Agents" > "$d/AGENTS.md"
  PATH="$W/failagents:$PATH" run --no-model "$d"
  wantrc "I13d the write to AGENTS.md ($was) fails: exit 1" 1
  want "I13d the write to AGENTS.md ($was) fails: says so" "stopped while writing $d/AGENTS.md"
  yes "I13d the write to AGENTS.md ($was) fails: CLAUDE.md is the block itself" same "$PTR" "$d/CLAUDE.md"
  no "I13d the write to AGENTS.md ($was) fails: no temporary files left" leftovers "$d"
done
yes "I13d the write to AGENTS.md fails: AGENTS.md is as it was" [ "$(cat "$W/c7there/AGENTS.md")" = "# Agents" ]
# Somebody else writes while the installer runs. The stand-ins for mv and cat do their
# work and then, if the last argument ends in $AT, run $HOOK in the target.
for tool in mv cat; do
  printf '#!/bin/bash\n/bin/%s "$@" || exit 1\nfor last; do :; done\ncase "$last" in *"$AT") cd "$IN" && eval "$HOOK" ;; esac\nexit 0\n' "$tool" > "$W/hook/$tool"
  chmod +x "$W/hook/$tool"
done
meanwhile() { # <last argument ends in> <command> [installer options]
  local at="$1" hook="$2"; shift 2
  rm -rf "$W/c8"; mkdir "$W/c8"
  IN="$W/c8" AT="$at" HOOK="$hook" PATH="$W/hook:$PATH" run --no-model "$@" "$W/c8"
}
APPEARED="warning: CLAUDE.md appeared while the installer ran; left unchanged. Run the installer again."
# early: before CLAUDE.md has its turn. late: when its new content is ready to be put in place.
for at in "early .orca/setup.md" "late .orca/pointer.md"; do
  set -- $at
  [ "$1" = late ] && hook='[ ! -d .orca/../.orca-install.* ] || [ -e CLAUDE.md ] || ' || hook=
  meanwhile "$2" "$hook"'echo mine > CLAUDE.md'
  yes "I13e a CLAUDE.md appears, $1: kept" [ "$(cat "$W/c8/CLAUDE.md")" = mine ]
  want "I13e a CLAUDE.md appears, $1: says so" "$APPEARED"
  wantrc "I13e a CLAUDE.md appears, $1: exit 1" 1
  no "I13e a CLAUDE.md appears, $1: no temporary files left" leftovers "$W/c8"
  meanwhile "$2" "$hook"'mkdir CLAUDE.md'
  yes "I13e a directory CLAUDE.md appears, $1: nothing put in it" [ -d "$W/c8/CLAUDE.md" -a -z "$(ls -A "$W/c8/CLAUDE.md")" ]
  want "I13e a directory CLAUDE.md appears, $1: says so" "$APPEARED"
  wantrc "I13e a directory CLAUDE.md appears, $1: exit 1" 1
  meanwhile "$2" "$hook"'ln -s nowhere.md CLAUDE.md'
  yes "I13e a link CLAUDE.md appears, $1: still the link" [ "$(readlink "$W/c8/CLAUDE.md")" = nowhere.md ]
  wantrc "I13e a link CLAUDE.md appears, $1: exit 1" 1
done
run --no-model "$W/c8"
wantrc "I13e the link is refused on the next run: exit 1" 1
meanwhile /AGENTS.md 'echo mine > CLAUDE.md'
yes "I13f CLAUDE.md is changed before it becomes the import: kept" [ "$(cat "$W/c8/CLAUDE.md")" = mine ]
want "I13f CLAUDE.md is changed before it becomes the import: says so" "warning: CLAUDE.md changed while the installer ran; left unchanged. Run the installer again."
wantrc "I13f CLAUDE.md is changed before it becomes the import: exit 1" 1
meanwhile /AGENTS.md 'echo mine > AGENTS.md'
yes "I13f the block is gone from AGENTS.md again: CLAUDE.md keeps its own" same "$PTR" "$W/c8/CLAUDE.md"
want "I13f the block is gone from AGENTS.md again: says so" "AGENTS.md does not hold the block, so CLAUDE.md keeps its own"
no "I13f no temporary files left" leftovers "$W/c8"
# --local-only: CLAUDE.md is created with the block itself, also next to an AGENTS.md with content
status() { git -C "$1" status --porcelain 2>&1; echo "rc=$?"; }
repo "$W/c4"
run --local-only --no-model "$W/c4"
wantrc "I13g local-only, neither file: exit 0" 0
yes "I13g local-only, neither file: CLAUDE.md is the block" same "$PTR" "$W/c4/CLAUDE.md"
yes "I13g local-only, neither file: git shows nothing" [ "$(status "$W/c4")" = "rc=0" ]
repo "$W/c5"
echo "# Agents" > "$W/c5/AGENTS.md"
git -C "$W/c5" add AGENTS.md
commit "$W/c5"
for n in first second; do
  run --local-only --no-model "$W/c5"
  wantrc "I13g local-only, tracked AGENTS.md, $n run: exit 0" 0
  yes "I13g local-only, tracked AGENTS.md, $n run: CLAUDE.md is the block" same "$PTR" "$W/c5/CLAUDE.md"
  want "I13g local-only, tracked AGENTS.md, $n run: CLAUDE.md is kept out of commits" "kept out of commits: /CLAUDE.md"
  yes "I13g local-only, tracked AGENTS.md, $n run: git shows AGENTS.md only" [ "$(git -C "$W/c5" status --porcelain)" = " M AGENTS.md" ]
done
# stopped before the exclude file was written: the next run puts it right
mkdir "$W/failexclude"
printf '#!/bin/bash\ncase "$*" in */info/exclude) exit 1 ;; esac\nexec /bin/mv "$@"\n' > "$W/failexclude/mv"
chmod +x "$W/failexclude/mv"
repo "$W/c6"
PATH="$W/failexclude:$PATH" run --local-only --no-model "$W/c6"
wantrc "I13h local-only, stopped at the exclude file: exit 1" 1
run --local-only --no-model "$W/c6"
wantrc "I13h local-only, run again: exit 0" 0
yes "I13h local-only, run again: git shows nothing" [ "$(status "$W/c6")" = "rc=0" ]
# a plain install first, then --local-only: the import becomes the block, unless something could be lost
repo "$W/c9"
run --no-model "$W/c9"
yes "I13i plain install first: CLAUDE.md is the import" same "$W/import" "$W/c9/CLAUDE.md"
PATH="$W/failexclude:$PATH" run --local-only --no-model "$W/c9"
wantrc "I13i then local-only, stopped at the exclude file: exit 1" 1
for n in first second; do
  run --local-only --no-model "$W/c9"
  wantrc "I13i then local-only, $n whole run: exit 0" 0
  yes "I13i then local-only, $n whole run: CLAUDE.md is the block" same "$PTR" "$W/c9/CLAUDE.md"
  yes "I13i then local-only, $n whole run: git shows nothing" [ "$(status "$W/c9")" = "rc=0" ]
done
mkdir -p "$W/c9/sub [1]"
run --no-model "$W/c9/sub [1]"
run --local-only --no-model "$W/c9/sub [1]"
want "I13i a directory below the top: says so" "replaced the import in CLAUDE.md with the block"
yes "I13i a directory below the top: git shows nothing" [ "$(status "$W/c9")" = "rc=0" ]
LEFT="note: CLAUDE.md was already here as an import of AGENTS.md and may be your own, so it was left as it is and not excluded."
repo "$W/c10"
echo "# Agents" > "$W/c10/AGENTS.md"
run --no-model "$W/c10"
run --local-only --no-model "$W/c10"
wantrc "I13j AGENTS.md says more than the block: exit 0" 0
yes "I13j AGENTS.md says more than the block: the import stays" same "$W/import" "$W/c10/CLAUDE.md"
want "I13j AGENTS.md says more than the block: says so" "$LEFT"
rm "$W/c10/CLAUDE.md"
run --local-only --no-model "$W/c10"
yes "I13j deleted and run again, as the note says: CLAUDE.md is the block" same "$PTR" "$W/c10/CLAUDE.md"
want "I13j deleted and run again, as the note says: kept out of commits" "kept out of commits: /CLAUDE.md"
repo "$W/c11"
cp "$W/import" "$W/c11/CLAUDE.md"
for n in first second; do
  run --local-only --no-model "$W/c11"
  yes "I13k an import that was there before the guide, $n run: stays" same "$W/import" "$W/c11/CLAUDE.md"
  want "I13k an import that was there before the guide, $n run: says so" "$LEFT"
  yes "I13k an import that was there before the guide, $n run: not hidden" [ "$(git -C "$W/c11" status --porcelain)" = "?? CLAUDE.md" ]
done
repo "$W/c12"
run --no-model "$W/c12"
git -C "$W/c12" add CLAUDE.md
commit "$W/c12"
run --local-only --no-model "$W/c12"
yes "I13l an import that git tracks: stays" same "$W/import" "$W/c12/CLAUDE.md"
yes "I13l an import that git tracks: git shows nothing" [ "$(status "$W/c12")" = "rc=0" ]

echo "passed=$pass failed=$fail"
chmod -R u+wX "$W"
rm -rf "$W"
[ "$fail" -eq 0 ]
