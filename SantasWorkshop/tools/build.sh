#!/usr/bin/env bash
# Build the place file: SantasWorkshop.rbxlx (open it in Studio).
set -eu
source "$(dirname "$0")/env.sh"
cd "$SWT_ROOT"
"$ROJO" build default.project.json -o SantasWorkshop.rbxlx && echo "built SantasWorkshop.rbxlx"
