#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$(mktemp -t translation_poc)"
trap 'rm -f "$BIN"' EXIT
swiftc -parse-as-library -O \
  -target "$(uname -m)-apple-macos14.0" \
  -sdk "$(xcrun --show-sdk-path)" \
  "$ROOT/tools/poc/translation_poc.swift" \
  -o "$BIN"
"$BIN" "$@"
