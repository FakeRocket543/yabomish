#!/bin/bash
# Verify the Lean 4 abstract specs in verification/lean.
# Optional: not part of ./yabomish.sh test because Lean is not a runtime dependency.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ -d "$HOME/.elan/bin" ]; then export PATH="$HOME/.elan/bin:$PATH"; fi
if ! command -v lake >/dev/null 2>&1; then
  echo "lake/Lean 4 is not installed (see verification/lean/README.md)" >&2
  exit 1
fi
cd "$ROOT/verification/lean"
lake build
