#!/usr/bin/env bash
# A live test of .orca/openai-key.sh against a real desktop keyring on Linux.
# usage: tests/linux-keyring-live.sh <guide-directory>
# It stores a dummy key under its own item name, reads it back and removes it. It makes
# no network request. It needs a session with an unlocked keyring, so tests/run.sh does
# not run it; the GitHub workflow does.
set -u
TPL="$1"
K="$TPL/.orca/openai-key.sh"
export ORCA_GUIDE_KEY_SERVICE=orca-delegation-guide-selftest
export ORCA_GUIDE_KEY_STORE=secret-service
unset OPENAI_API_KEY
ACCOUNT=openai-api-key
DUMMY="sk-proj-selftest_0123456789-ABCDEFGHIJ"
pass=0
fail=0
ok() { pass=$((pass + 1)); echo "PASS $1"; }
no() { fail=$((fail + 1)); echo "FAIL $1${2:+  ($2)}"; }
is() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1" "got [$2], wanted [$3]"; fi; }

[ "$(uname -s)" = Linux ] || { echo "SKIP this test is for Linux"; exit 0; }
command -v secret-tool > /dev/null 2>&1 || { echo "FAIL secret-tool is not installed"; exit 1; }

secret-tool clear service "$ORCA_GUIDE_KEY_SERVICE" account "$ACCOUNT" > /dev/null 2>&1

# What the real tool does when nothing is stored: the script relies on these.
found="$(secret-tool search service "$ORCA_GUIDE_KEY_SERVICE" account "$ACCOUNT" 2>&1)"; rc=$?
echo "NOTE search with nothing stored: status $rc, $(printf '%s' "$found" | wc -c | tr -d ' ') characters of output"
found="$(secret-tool lookup service "$ORCA_GUIDE_KEY_SERVICE" account "$ACCOUNT" 2>&1)"; rc=$?
echo "NOTE lookup with nothing stored: status $rc, $(printf '%s' "$found" | wc -c | tr -d ' ') characters of output"

out="$(bash "$K" status 2>&1)"; rc=$?
echo "NOTE status with nothing stored says: $(printf '%s\n' "$out" | head -n 1)"
is "nothing stored: status exits 1" "$rc" 1

out="$(printf '%s\n' "$DUMMY" | bash "$K" set 2>&1)"; rc=$?
echo "NOTE set says: $(printf '%s\n' "$out" | tail -n 1)"
is "set exits 0" "$rc" 0
is "the keyring holds the key" "$(secret-tool lookup service "$ORCA_GUIDE_KEY_SERVICE" account "$ACCOUNT" 2> /dev/null)" "$DUMMY"

out="$(bash "$K" status 2>&1)"; rc=$?
echo "NOTE status with a key stored says: $(printf '%s\n' "$out" | head -n 1)"
is "a key stored: status exits 0" "$rc" 0
case "$out" in *"$DUMMY"*) no "status does not print the key" ;; *) ok "status does not print the key" ;; esac

out="$(bash "$K" remove 2>&1)"; rc=$?
echo "NOTE remove says: $(printf '%s\n' "$out" | tail -n 1)"
is "remove exits 0" "$rc" 0
secret-tool lookup service "$ORCA_GUIDE_KEY_SERVICE" account "$ACCOUNT" > /dev/null 2>&1
is "the keyring no longer holds the key" "$?" 1
bash "$K" status > /dev/null 2>&1
is "after remove: status exits 1" "$?" 1
out="$(bash "$K" remove 2>&1)"; rc=$?
echo "NOTE a second remove says: $(printf '%s\n' "$out" | tail -n 1)"
is "a second remove exits 0" "$rc" 0

echo "passed=$pass failed=$fail"
[ "$fail" -eq 0 ]
