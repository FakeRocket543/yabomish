#!/bin/bash
# Generate App Intents metadata for a built app bundle (issue #65 PoC).
#
# Usage (source this file, then call):
#   yb_generate_appintents_metadata <app-bundle> [source-relative-path]
#
# Requirements:
# - Xcode (appintentsmetadataprocessor + Swift frontend); CLT-only returns 2 so
#   non-release builds can warn and continue without Shortcuts actions.
# - The source file must compile standalone with -parse-as-library and contain
#   AppIntent / AppShortcutsProvider conformances.
# - Metadata must be written before codesign so it is sealed into the app.
#
# The Swift const-values extraction uses the source path relative to the repo
# root; keep the same relative path in the processor's source-file-list.
yb_generate_appintents_metadata() {
    local app="${1:-}" src="${2:-YabomishPrefs/Sources/YabomishIntents.swift}"
    local root="${ROOT:-$(pwd)}"
    [ -n "$app" ] || return 2
    [ -d "$app/Contents" ] || return 2
    [ -f "$root/$src" ] || return 2

    local processor swiftc_bin
    processor="$(xcrun --find appintentsmetadataprocessor 2>/dev/null || true)"
    swiftc_bin="$(xcrun --find swiftc 2>/dev/null || true)"
    if [ -z "$processor" ] || [ ! -x "$processor" ] || [ -z "$swiftc_bin" ] || [ ! -x "$swiftc_bin" ]; then
        echo "warning: appintentsmetadataprocessor unavailable (Xcode required); skipping App Intents metadata" >&2
        return 2
    fi

    local sdk toolchain xcode_version arch tmp bundle_id
    sdk="$(xcrun --sdk macosx --show-sdk-path)" || return 1
    # xcrun --find swiftc → .../Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc;
    # appintentsmetadataprocessor expects the toolchain root, not usr/.
    toolchain="$(dirname "$(dirname "$(dirname "$swiftc_bin")")")"
    xcode_version="$(xcodebuild -version 2>/dev/null | sed -n 's/^Build version //p' | head -1)"
    [ -n "$xcode_version" ] || xcode_version="unknown"
    arch="${ARCH:-$(uname -m)}"
    bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null || true)"
    tmp="$(mktemp -d -t yabomish_appintents)" || return 1

    printf '["AppIntent", "AppShortcutsProvider", "AppEnum", "AppEntity", "TransientAppEntity"]\n' > "$tmp/protocols.json"
    local constvals="$tmp/yabomish.swiftconstvalues"
    if ! (cd "$root" && "$swiftc_bin" -frontend -typecheck -parse-as-library \
        -primary-file "$src" \
        -emit-const-values-path "$constvals" \
        -const-gather-protocols-file "$tmp/protocols.json" \
        -sdk "$sdk" -target "${arch}-apple-macos14.0" -module-name YabomishPrefs); then
        rm -rf "$tmp"
        return 1
    fi
    if [ ! -s "$constvals" ]; then
        rm -rf "$tmp"
        echo "warning: no App Intents const values extracted from $src" >&2
        return 1
    fi

    printf '%s\n' "$src" > "$tmp/sources.txt"
    printf '%s\n' "$constvals" > "$tmp/constvals.txt"
    local outdir="$app/Contents/Resources"
    mkdir -p "$outdir"
    rm -rf "$outdir/Metadata.appintents"
    local bundle_args=()
    [ -n "$bundle_id" ] && bundle_args=(--bundle-identifier "$bundle_id")
    if ! (cd "$root" && "$processor" \
        --output "$outdir" \
        --toolchain-dir "$toolchain" \
        --module-name YabomishPrefs \
        --sdk-root "$sdk" \
        --xcode-version "$xcode_version" \
        --platform-family macOS \
        --deployment-target 14.0 \
        --target-triple "${arch}-apple-macos14.0" \
        "${bundle_args[@]}" \
        --compile-time-extraction \
        --deployment-aware-processing \
        --no-app-shortcuts-localization \
        --source-file-list "$tmp/sources.txt" \
        --swift-const-vals-list "$tmp/constvals.txt"); then
        rm -rf "$tmp" "$outdir/Metadata.appintents"
        return 1
    fi
    rm -rf "$tmp"
    [ -s "$outdir/Metadata.appintents/extract.actionsdata" ] &&
        grep -q '"actions"' "$outdir/Metadata.appintents/extract.actionsdata"
}
