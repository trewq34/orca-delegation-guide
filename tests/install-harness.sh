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
yes "I1 CLAUDE.md is the block" same "$PTR" "$W/new/CLAUDE.md"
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
yes "I1b block still there once" same "$PTR" "$W/new/CLAUDE.md"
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
printf '# my last comment\n/.orca/\n/CLAUDE.md\n/AGENTS.md\n' > "$W/expected"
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
yes "I9 CDPATH=.: pointer in the target" same "$PTR" "$W/cd/work/target/CLAUDE.md"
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

# I10 a brand-new repository with no commits gets the guide and nothing else from here
names() { ls -A "$1" | LC_ALL=C sort | tr '\n' ' '; }
plain() { [ -f "$1" ] && [ ! -L "$1" ]; }
# Written out here, and not read from the installer, so that a file it drops or adds shows up.
installed="README.md check.sh install.sh mcp-and-media.md mcp-servers.json openai-key.sh pointer.md routing.md setup.md workers.md"
repo "$W/fresh"
run "$W/fresh"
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
  yes "I10 new repository: $f is the pointer block" same "$PTR" "$W/fresh/$f"
done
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

echo "passed=$pass failed=$fail"
chmod -R u+wX "$W"
rm -rf "$W"
[ "$fail" -eq 0 ]
