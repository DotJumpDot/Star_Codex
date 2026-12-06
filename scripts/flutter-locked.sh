#!/usr/bin/env bash
# Serializes Flutter runs between parallel workers that share ONE working
# tree (2026-12-06 batch): two compiles racing on the same build/ and
# .dart_tool/ fail spuriously. The lock is a temp directory — `mkdir`
# succeeds for exactly one caller.
#
#   bash scripts/flutter-locked.sh test test/foo_test.dart > out.log 2>&1
#   bash scripts/flutter-locked.sh analyze > out.log 2>&1
#
# Never pipe Flutter output (dart.exe children hold the pipe and the shell
# hangs) — always redirect to a file and read that. A lock older than 20
# minutes counts as stale (a worker died holding it) and is taken over.
set -u
LOCK="${SC_FLUTTER_LOCK:-/tmp/starcodex-flutter-lock}"
export PATH="/c/tools/flutter/bin:$PATH"
cd "$(dirname "$0")/../app" || exit 97
if command -v flutter.bat >/dev/null 2>&1; then FLUTTER=flutter.bat; else FLUTTER=flutter; fi
for _ in $(seq 1 600); do
  if mkdir "$LOCK" 2>/dev/null; then
    trap 'rmdir "$LOCK" 2>/dev/null' EXIT
    "$FLUTTER" "$@"
    exit $?
  fi
  if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +20 2>/dev/null)" ]; then
    rmdir "$LOCK" 2>/dev/null
  fi
  sleep 3
done
echo "flutter-locked: gave up waiting for the lock ($LOCK)" >&2
exit 98
