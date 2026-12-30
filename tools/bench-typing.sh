#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$(mktemp -t yabomish_bench_typing)"
trap 'rm -f "$BIN"' EXIT
swiftc -parse-as-library -O \
  -module-name BenchTyping \
  -target "$(uname -m)-apple-macos14.0" \
  -sdk "$(xcrun --show-sdk-path)" \
  -framework Foundation -framework AppKit -framework Cocoa -framework AVFoundation -framework Carbon \
  -o "$BIN" \
  "$ROOT/tools/bench-typing.swift" \
  "$ROOT/YabomishIM/Sources/Prefs.swift" \
  "$ROOT/YabomishIM/Sources/Prefs+Sounds.swift" \
  "$ROOT/YabomishIM/Sources/SoundEffectPlayer.swift" \
  "$ROOT/YabomishIM/Sources/Shared/SoundEffectPolicy.swift" \
  "$ROOT/YabomishIM/Sources/Shared/StatusIndicatorPolicy.swift" \
  "$ROOT/YabomishIM/Sources/Shared/TranslationSupport.swift"
"$BIN" "$@"
