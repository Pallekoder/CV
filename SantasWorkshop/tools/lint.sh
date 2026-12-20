#!/usr/bin/env bash
# Type-check Luau with Roblox definitions. Usage: bash tools/lint.sh [files...]
# No args = whole src/. 0 errors required before reporting done.
set -u
source "$(dirname "$0")/env.sh"
cd "$SWT_ROOT"
"$ROJO" sourcemap default.project.json -o qa/sourcemap.json >/dev/null 2>&1 || { echo "rojo sourcemap failed"; exit 2; }
targets=("$@"); [ ${#targets[@]} -eq 0 ] && targets=(src)
"$LUAU_LSP" analyze --sourcemap=qa/sourcemap.json --definitions="$ROBLOX_DEFS" \
  --flag:LuauSolverV2=false --no-strict-dm-types "${targets[@]}" 2>&1 | grep -v '^$'
rc=${PIPESTATUS[0]}
[ $rc -eq 0 ] && echo "lint: 0 errors" || echo "lint: errors above (exit $rc)"
exit $rc
