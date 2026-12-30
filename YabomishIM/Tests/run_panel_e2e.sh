#!/bin/bash
# 獨立 GUI E2E:CandidatePanel 版面/定位/fixedOverride 幾何斷言。
# 與 run_tests.sh 的 headless harness 分開編譯(此支要真的開 NSWindow 量 frame)。
# 用法: bash YabomishIM/Tests/run_panel_e2e.sh
set -euo pipefail
cd "$(dirname "$0")/.."
BIN="$(mktemp -t yabomish_panel_e2e)"
EXCLUDE="CINImportCoordinator|PrefsWindow|DomainCardView|DomainCollectionController|DomainOrderManager|ModeToast|AppDelegate|YabomishInputController|InputKeyRouter|InputEngineEventHandler|InputCursorLocator|ClipboardActionCoordinators|EnglishSuggestionCoordinator|HUDToastPresenter|DebugLog|ModeIndicatorUI|CandidatePanel|AFMCompletionCoordinator|LLMCommandCoordinator"
SOURCES=$(find Sources Sources/Shared -maxdepth 1 -name '*.swift' | grep -Ev "$EXCLUDE" | sort -u)
echo "Compiling panel e2e..."
swiftc \
  -module-name PanelE2E \
  -target "$(uname -m)-apple-macos14.0" \
  -sdk "$(xcrun --show-sdk-path)" \
  -framework Foundation -framework AppKit -framework Cocoa -framework AVFoundation -framework Carbon -lsqlite3 \
  -o "$BIN" \
  $SOURCES Sources/DebugLog.swift Sources/CandidatePanel*.swift Tests/Stubs.swift Tests/test_horizontal_panel.swift
echo "Running panel e2e..."
"$BIN"
