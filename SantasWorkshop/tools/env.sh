# Source me: paths to the cloud toolchain (scratchpad) with PC fallbacks.
SWT_TOOLS="${SWT_TOOLS:-/tmp/claude-0/s/032216125390/scratchpad/tools}"
export SWT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export BPY="${BPY:-/tmp/claude-0/s/032216125390/scratchpad/blender/.venv/bin/python}"
export LUAU="${LUAU:-$SWT_TOOLS/luau/luau}"
export LUAU_LSP="${LUAU_LSP:-$SWT_TOOLS/lsp/luau-lsp}"
export ROBLOX_DEFS="${ROBLOX_DEFS:-$SWT_TOOLS/globalTypes.d.luau}"
export ROJO="${ROJO:-$SWT_TOOLS/rojo/rojo}"
