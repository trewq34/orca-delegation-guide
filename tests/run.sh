#!/usr/bin/env bash
# Runs the guide's own tests. usage: tests/run.sh
# They exercise the scripts in .orca/ with stand-in commands and dummy keys.
# They start no workers, call no outside service and spend nothing.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
root="$(dirname "$here")"
rc=0
for h in check-harness.sh install-harness.sh key-harness.sh; do
  echo "== $h"
  out="$(bash "$here/$h" "$root" 2>&1)"
  code=$?
  printf '%s\n' "$out" | grep -E '^(FAIL|SKIP)' || true
  printf '%s\n' "$out" | grep -E '^passed=' | tail -1
  if [ "$code" -ne 0 ]; then
    rc=1
    printf '%s\n' "$out" | grep -q '^passed=' || printf '%s\n' "$out" | tail -20
  fi
done
exit "$rc"
