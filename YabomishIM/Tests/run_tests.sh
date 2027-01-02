#!/bin/bash
set -euo pipefail
TEST_BIN="$(mktemp -t yabomish_tests)"
cd "$(dirname "$0")/.."

# UI-only files to exclude
EXCLUDE="CINImportCoordinator|PrefsWindow|CandidatePanel|DomainCardView|DomainCollectionController|DomainOrderManager|ModeToast|AppDelegate|YabomishInputController|InputKeyRouter|InputEngineEventHandler|InputCursorLocator|ClipboardActionCoordinators|EnglishSuggestionCoordinator|HUDToastPresenter|DebugLog|ModeIndicatorUI|AFMCompletionCoordinator|LLMCommandCoordinator"

SOURCES=$(find Sources Sources/Shared -maxdepth 1 -name '*.swift' | grep -Ev "$EXCLUDE" | sort -u)
# test_horizontal_panel.swift is a standalone GUI E2E with its own harness — compiled separately
TEST_SOURCES=$(find Tests -name '*.swift' ! -name 'test_horizontal_panel.swift' | sort)

echo "Compiling test runner..."
swiftc \
    -module-name YabomishTests \
    -target "$(uname -m)-apple-macos14.0" \
    -sdk "$(xcrun --show-sdk-path)" \
    -framework Foundation \
    -framework AppKit \
    -framework Cocoa \
    -framework AVFoundation \
    -framework Carbon \
    -framework NaturalLanguage \
    -lsqlite3 \
    -O \
    -o "$TEST_BIN" \
    $SOURCES $TEST_SOURCES 2>&1

echo "Running tests..."
"$TEST_BIN"

echo "Running settings CLI tests..."
python3 ../tools/test_yabomishctl.py

 echo "Running skill workflow tests..."
 python3 ../tools/test_skill_workflow.py

 echo "Running personal word-quick generator tests..."
 python3 ../tools/test_word_quick_personal.py

echo "Running offline word-quick rerank PoC tests..."
python3 ../tools/test_experiment_wordquick_rerank.py
