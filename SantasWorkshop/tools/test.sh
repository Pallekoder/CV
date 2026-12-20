#!/usr/bin/env bash
# Run pure-Luau unit tests: qa/tests/*.test.luau (plain luau, no Roblox API).
set -u
source "$(dirname "$0")/env.sh"
cd "$SWT_ROOT"
fail=0
for t in qa/tests/*.test.luau; do
  [ -e "$t" ] || continue
  if out=$("$LUAU" "$t" 2>&1); then echo "PASS $t"; else echo "FAIL $t"; echo "$out" | tail -20; fail=1; fi
done
exit $fail
