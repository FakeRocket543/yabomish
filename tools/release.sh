#!/bin/bash
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

source "$ROOT/tools/appintents_metadata.sh"

# Developer ID Application certificate (set via env or defaults)
: "${DEVELOPER_ID:=Developer ID Application: CHIH HSIAN LIN (2SYA986D7H)}"

# Notarization credentials (one of these groups required to notarize)
# 1. NOTARY_PROFILE (keychain profile stored via `xcrun notarytool store-credentials`)
# 2. APPLE_ID + APPLE_APP_SPECIFIC_PASSWORD + APPLE_TEAM_ID
# 3. ASC_PRIVATE_KEY (path or content) + ASC_KEY_ID + ASC_ISSUER_ID

VER=$(grep '^## \[' "$ROOT/CHANGELOG.md" | grep -v '\[Unreleased\]' | head -1 | sed 's/.*\[\(.*\)\].*/\1/')
HASH=$(git rev-parse --short HEAD 2>/dev/null || echo "unknown")
STAMP=$(date +%Y%m%d.%H%M)
IM_BUILD="$ROOT/YabomishIM/build"
IM_APP="$IM_BUILD/YabomishIM.app"
PREFS_DIR="$ROOT/YabomishPrefs"
PREFS_APP="$PREFS_DIR/YabomishPrefs.app"
INSTALLER_APP="$ROOT/build/安裝 Yabomish.app"
# nano 產品線：極簡二進位（-DMINIMAL）＋無偏好設定程式，獨立身分與 stable 並存，
# 描線版圖示、無語料無下載；DMG 為唯一散佈物。
NANO_APP_NAME="YabomishNano"
NANO_BID="com.yabomishim.inputmethod.YabomishIMNano"
NANO_DISPLAY="Yabomish nano"
NANO_INSTALLER_ID="com.yabomishim.inputmethod.YabomishInstallerNano"

ok()   { printf "\033[32m[OK] %s\033[0m\n" "$1"; }
info() { printf "\033[36m[>] %s\033[0m\n" "$1"; }
err()  { printf "\033[31m[ERR] %s\033[0m\n" "$1"; exit 1; }

check_xcode() {
    xcode-select -p &>/dev/null || err "Xcode Command Line Tools required"
}

# 核心資源單一清單（所有版本都包含：打字、查碼、繁簡轉換、英數聯想、語料下載）
# 與 yabomish.sh 的核心複製清單保持一致；build_im 複製後、create_installer 打包前
# 由 verify_core_resources 逐項核驗，缺任一項即中止——避免再次出現單邊漏抄（#26）。
CORE_RES="icon.tiff icon_en.tiff icon.icns mode_indicator_shrimp.png zhuyin_data.json pinyin_data.json t2s.json s2t.json tw_terms.json char_freq.json corpus_manifest.json english_10k.txt yabomish_mcp.py"
SOUND_RES="key-01.m4a key-02.m4a key-03.m4a key-04.m4a key-05.m4a key-06.m4a key-07.m4a key-08.m4a punctuation.m4a space.m4a backspace.m4a return.m4a error.m4a"

# 資源完整性檢查：$IM_APP/Contents/Resources 須含 CORE_RES 每項（nano 複製後
# 已刻意移除 icon.tiff/icon.icns，故 nano variant 豁免這兩項；其餘含 english_10k.txt 一律必備）
verify_core_resources() {
    local mode="${1:-lite}" f missing=""
    for f in $CORE_RES; do
        if [ "$mode" = "nano" ] && { [ "$f" = "icon.tiff" ] || [ "$f" = "icon.icns" ] ||
           [ "$f" = "zhuyin_data.json" ] || [ "$f" = "pinyin_data.json" ] || [ "$f" = "char_freq.json" ]; }; then
            continue
        fi
        # -s 排除 0 byte 檔（cp 截斷或損壞時 -f 仍過）；tables/ 目錄另外檢
        [ -s "$IM_APP/Contents/Resources/$f" ] || missing="$missing $f"
    done
    [ -d "$IM_APP/Contents/Resources/tables" ] || missing="$missing tables/"
    if [ -d "$IM_APP/Contents/Resources/Sounds" ]; then
        for f in $SOUND_RES; do
            [ -s "$IM_APP/Contents/Resources/Sounds/$f" ] || missing="$missing Sounds/$f"
        done
    else
        missing="$missing Sounds/"
    fi
    if [ -n "$missing" ]; then
        err "核心資源缺失，略過打包（$mode）：$missing"
    fi
    ok "核心資源完整性檢查通過 [$mode]"
}

# Universal binary：兩個 -target 各編譯一次後以 lipo 合併（codesign 會對所有 slice 簽署）
# YABOMISH_ARCH=arm64|x86_64 可只編譯單一架構以縮短編譯時間（預設 universal）
swiftc_universal() {
    local out="$1"; shift
    local archs="arm64 x86_64"
    case "${YABOMISH_ARCH:-universal}" in
        universal) ;;
        arm64|x86_64) archs="$YABOMISH_ARCH";;
        *) err "YABOMISH_ARCH 僅接受 universal|arm64|x86_64";;
    esac
    local tmps=() a tmp li
    for a in $archs; do
        tmp=$(mktemp -t "yabomish_${a}_")
        tmps+=("$tmp")
        info "swiftc -target ${a}-apple-macos14.0"
        swiftc -target "${a}-apple-macos14.0" "$@" -o "$tmp"
    done
    if [ "${#tmps[@]}" -gt 1 ]; then
        lipo -create -output "$out" "${tmps[@]}"
        li=$(lipo -info "$out" 2>&1)
        ok "$li"
    else
        mv "$tmp" "$out"
    fi
    rm -f "${tmps[@]}"
    chmod +x "$out"
}

# Modes: dl（網路版，預設：完整程式碼、不含語料，首次啟動自 GitHub Releases 下載）
#        lite（內含基礎語料）／full（全打包）／min（極簡，無聯想）／nano（極簡＋獨立身分，無偏好設定）
build_im() {
    local mode="${1:-dl}"
    info "Building YabomishIM ($mode)..."
    rm -rf "$IM_BUILD"
    mkdir -p "$IM_APP/Contents/MacOS" "$IM_APP/Contents/Resources"

    cp "$ROOT/YabomishIM/Resources/Info.plist" "$IM_APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VER" "$IM_APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${VER}.${STAMP}.${HASH}" "$IM_APP/Contents/Info.plist"

    # Core resources（須與 yabomish.sh 核心清單一致；設 CORE_RES 單一來源，見 verify_core_resources）
    for f in $CORE_RES; do
        [ -f "$ROOT/YabomishIM/Resources/$f" ] && cp "$ROOT/YabomishIM/Resources/$f" "$IM_APP/Contents/Resources/"
    done
    [ -d "$ROOT/YabomishIM/Resources/Sounds" ] && cp -R "$ROOT/YabomishIM/Resources/Sounds" "$IM_APP/Contents/Resources/"
    [ -d "$ROOT/YabomishIM/Resources/tables" ] && cp -R "$ROOT/YabomishIM/Resources/tables" "$IM_APP/Contents/Resources/"
    [ -d "$ROOT/YabomishIM/Resources/Plugins" ] && cp -R "$ROOT/YabomishIM/Resources/Plugins" "$IM_APP/Contents/Resources/"
    # 本機 MCP helper（#107）：stdlib-only；full/min/nano/dl 都打包進 Resources
    [ -f "$ROOT/tools/yabomish_mcp.py" ] && cp "$ROOT/tools/yabomish_mcp.py" "$IM_APP/Contents/Resources/"

    # mode 名稱本地化（輸入法選單名稱走 InfoPlist.loctable，非 .lproj）
    [ -f "$ROOT/YabomishIM/Resources/InfoPlist.loctable" ] && cp "$ROOT/YabomishIM/Resources/InfoPlist.loctable" "$IM_APP/Contents/Resources/"

    # nano：獨立身分（與 stable 並存）、描線版圖示、template 遮罩。版號同 stable。
    if [ "$mode" = "nano" ]; then
        local PLIST="$IM_APP/Contents/Info.plist"
        sed -i '' "s/com.yabomishim.inputmethod.YabomishIM/$NANO_BID/g" "$PLIST"
        /usr/libexec/PlistBuddy -c "Set :CFBundleName $NANO_APP_NAME" "$PLIST"
        /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $NANO_DISPLAY" "$PLIST"
        /usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $NANO_APP_NAME" "$PLIST"
        /usr/libexec/PlistBuddy -c "Set :tsInputMethodIconFileKey icon_nano.tiff" "$PLIST"
        for k in tsInputModeIconFileKey tsInputModeMenuIconFileKey tsInputModePaletteIconFileKey; do
            /usr/libexec/PlistBuddy -c "Set :ComponentInputModeDict:tsInputModeListKey:$NANO_BID:$k icon_nano.tiff" "$PLIST"
        done
        /usr/libexec/PlistBuddy -c "Set :TISIconIsTemplate true" "$PLIST"
        /usr/libexec/PlistBuddy -c "Set :CFBundleIconFile icon_nano.icns" "$PLIST"
        cp "$ROOT/YabomishIM/Resources/icon_nano.tiff" "$ROOT/YabomishIM/Resources/icon_nano.icns" "$IM_APP/Contents/Resources/"
        # 描線 template 下 stable 彩色蝦圖示用不到——移除省體積；英文模式沿用 icon_en.tiff
        rm -f "$IM_APP/Contents/Resources/icon.tiff" "$IM_APP/Contents/Resources/icon.icns"
        # variant-matrix zhuyin-input/pinyin-input: 模式編譯期剔除後,三份 JSON 成死重(610KB),nano 不帶
        rm -f "$IM_APP/Contents/Resources/zhuyin_data.json" "$IM_APP/Contents/Resources/pinyin_data.json" "$IM_APP/Contents/Resources/char_freq.json"
        if [ -f "$IM_APP/Contents/Resources/InfoPlist.loctable" ]; then
            sed -e "s/com.yabomishim.inputmethod.YabomishIM/$NANO_BID/g" \
                -e "s/>Yabomish</>$NANO_DISPLAY</g" \
                -e "s/>Yabo</>Yabo nano</g" \
                "$IM_APP/Contents/Resources/InfoPlist.loctable" > "$IM_APP/Contents/Resources/InfoPlist.loctable.new"
            mv "$IM_APP/Contents/Resources/InfoPlist.loctable.new" "$IM_APP/Contents/Resources/InfoPlist.loctable"
        fi
    fi

    # 基礎語料（極簡版與網路版不含；網路版首次啟動由 DataDownloader 依
    # corpus_manifest.json 自 GitHub Releases 下載並解壓至 Application Support，
    # WikiCorpus.resolvePath 優先讀 Application Support，下載後即生效）
    if [ "$mode" != "min" ] && [ "$mode" != "dl" ] && [ "$mode" != "nano" ]; then
        for f in emoji_char_map.json bigram.bin trigram.bin word_ngram.bin english_bigram.bin word_news.bin chengyu.bin \
                 phrases.bin ner_phrases.bin yoji.bin region_tw.txt region_cn.txt; do
            [ -f "$ROOT/YabomishIM/Resources/$f" ] && cp "$ROOT/YabomishIM/Resources/$f" "$IM_APP/Contents/Resources/"
        done
    fi


    # Professional dictionaries
    if [ "$mode" = "full" ]; then
        for f in "$ROOT/YabomishIM/Resources"/terms_*.bin; do
            [ -f "$f" ] && cp "$f" "$IM_APP/Contents/Resources/"
        done
    fi

    verify_core_resources "$mode"

    local flags=""
    if [ "$mode" = "min" ] || [ "$mode" = "nano" ]; then flags="-DMINIMAL"; fi

    local srcs=()
    while IFS= read -r f; do srcs+=("$f"); done < <(find "$ROOT/YabomishIM/Sources" -name "*.swift" | sort)
    local exe="YabomishIM"
    [ "$mode" = "nano" ] && exe="$NANO_APP_NAME"
    swiftc_universal "$IM_APP/Contents/MacOS/$exe" \
        -module-name YabomishIM \
        -sdk "$(xcrun --show-sdk-path)" -O $flags \
        -framework AVFoundation -framework Carbon -framework NaturalLanguage \
        "${srcs[@]}"
    ok "YabomishIM.app [$mode] build ${STAMP}.${HASH}"
}

build_prefs() {
    local mode="${1:-stable}"
    info "Building YabomishPrefs ($mode)..."
    rm -rf "$PREFS_APP"
    mkdir -p "$PREFS_APP/Contents/MacOS" "$PREFS_APP/Contents/Resources"

    cp "$PREFS_DIR/Resources/Info.plist" "$PREFS_APP/Contents/Info.plist"
    cp "$PREFS_DIR/Resources/AppIcon.icns" "$PREFS_APP/Contents/Resources/"
    # 說明頁的共用文件與設定關聯圖（HelpTab 從 bundle Resources 讀取）
    cp "$PREFS_DIR/Resources/help.md" "$PREFS_APP/Contents/Resources/"
    cp "$PREFS_DIR/Resources/help-deps.png" "$PREFS_APP/Contents/Resources/"
    [ -d "$ROOT/YabomishIM/Resources/Sounds" ] && cp -R "$ROOT/YabomishIM/Resources/Sounds" "$PREFS_APP/Contents/Resources/"
    for f in $SOUND_RES; do
        [ -s "$PREFS_APP/Contents/Resources/Sounds/$f" ] || err "偏好設定音效資源缺失：Sounds/$f"
    done
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VER" "$PREFS_APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${VER}.${STAMP}.${HASH}" "$PREFS_APP/Contents/Info.plist"

    # Xcode 27.2 起 SwiftUI macro plugin 搬到 MacOSX.platform 下（同 yabomish.sh）
    local DEV_DIR SWUI_PLUGIN
    DEV_DIR=$(xcode-select -p 2>/dev/null || echo "/Applications/Xcode.app/Contents/Developer")
    SWUI_PLUGIN="$DEV_DIR/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib"
    local PLUGIN_FLAGS=()
    [ -f "$SWUI_PLUGIN" ] && PLUGIN_FLAGS=(-load-plugin-library "$SWUI_PLUGIN")
    local prefs_flags=""
    [ "$mode" = "nano" ] && prefs_flags="-DMINIMAL"
    swiftc_universal "$PREFS_APP/Contents/MacOS/YabomishPrefs" \
        -module-name YabomishPrefs \
        -sdk "$(xcrun --show-sdk-path)" -O $prefs_flags \
        -framework SwiftUI -framework AppKit -framework UniformTypeIdentifiers \
        -framework AVFoundation -framework NaturalLanguage \
        "${PLUGIN_FLAGS[@]}" \
        "$PREFS_DIR"/Sources/*.swift \
        "$ROOT/YabomishIM/Sources/Shared/ContextProfile.swift" \
        "$ROOT/YabomishIM/Sources/Shared/CINTableProfile.swift" \
        "$ROOT/YabomishIM/Sources/Shared/UserEnglishDict.swift" \
        "$ROOT/YabomishIM/Sources/Shared/AIKeychain.swift" \
        "$ROOT/YabomishIM/Sources/Shared/AIConfigValidation.swift" \
        "$ROOT/YabomishIM/Sources/Shared/SuggestionLayerOrder.swift" \
        "$ROOT/YabomishIM/Sources/Shared/StatusIndicatorPolicy.swift" \
        "$ROOT/YabomishIM/Sources/Shared/TranslationSupport.swift" \
        "$ROOT/YabomishIM/Sources/Shared/SoundEffectPolicy.swift" \
        "$ROOT/YabomishIM/Sources/Shared/OutlinedLabel.swift" \
        "$ROOT/YabomishIM/Sources/Shared/WordQuickTable.swift" \
        "$ROOT/YabomishIM/Sources/Shared/WordQuickGenerator.swift" \
        "$ROOT/YabomishIM/Sources/Shared/ChineseWordSegmenter.swift"
    # Shared/ 下的 UserEnglishDict、AIKeychain、AIConfigValidation、OutlinedLabel 與 IM 共用，
    # 須與 yabomish.sh build_prefs 同步（單獨編 Prefs/Sources 會缺型別）
    if [ "$mode" != "nano" ]; then
        yb_generate_appintents_metadata "$PREFS_APP" || err "App Intents metadata generation failed"
        grep -q 'YabomishAFMIntent' "$PREFS_APP/Contents/Resources/Metadata.appintents/extract.actionsdata" \
            || err "App Intents metadata missing YabomishAFMIntent"
    fi
    ok "YabomishPrefs.app"
}

# nano 偏好設定 wrapper（比照 yabomish.sh install_prefs 的 nano 分支）：
# MINIMAL 編譯的 prefs binary 內嵌於 wrapper，launch 以 -prefsSuite 指 nano suite；
# 安裝器 install 腳本將 wrapper 複製至 ~/Applications（使用者層、免 sudo）。
# 簽名：binary 與 wrapper 本體由 sign_apps 以 Developer ID 簽（identifier 為 nano prefs）。
NANO_PREFS_WRAPPER="$ROOT/build/YabomishNanoPrefs.app"
build_nano_prefs_wrapper() {
    info "Building YabomishNanoPrefs wrapper..."
    [ -d "$PREFS_APP" ] || err "MINIMAL prefs 未建置，先跑 build_prefs nano"
    rm -rf "$NANO_PREFS_WRAPPER"
    mkdir -p "$NANO_PREFS_WRAPPER/Contents/MacOS" "$NANO_PREFS_WRAPPER/Contents/Resources"
    cp "$PREFS_APP/Contents/MacOS/YabomishPrefs" "$NANO_PREFS_WRAPPER/Contents/MacOS/"
    cp -R "$PREFS_APP/Contents/Resources/." "$NANO_PREFS_WRAPPER/Contents/Resources/" 2>/dev/null || true
    rm -rf "$NANO_PREFS_WRAPPER/Contents/Resources/Metadata.appintents"
    cp "$ROOT/YabomishIM/Resources/icon_nano.icns" "$NANO_PREFS_WRAPPER/Contents/Resources/"
    cat > "$NANO_PREFS_WRAPPER/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key><string>${NANO_BID}.prefs</string>
	<key>CFBundleName</key><string>YabomishNanoPrefs</string>
	<key>CFBundleDisplayName</key><string>Yabomish nano 偏好設定</string>
	<key>CFBundleExecutable</key><string>launch</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleIconFile</key><string>icon_nano</string>
	<key>CFBundleShortVersionString</key><string>$VER</string>
	<key>CFBundleVersion</key><string>$VER</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
</dict>
</plist>
EOF
    cat > "$NANO_PREFS_WRAPPER/Contents/MacOS/launch" <<EOF
#!/bin/bash
cd "\$(dirname "\$0")" && exec ./YabomishPrefs -prefsSuite $NANO_BID
EOF
    chmod +x "$NANO_PREFS_WRAPPER/Contents/MacOS/launch" "$NANO_PREFS_WRAPPER/Contents/MacOS/YabomishPrefs"
    ok "YabomishNanoPrefs.app (wrapper staging)"
}

sign_apps() {
    local mode="${1:-full}"
    local im_id="com.yabomishim.inputmethod.YabomishIM"
    local im_app="$IM_APP"
    if [ "$mode" = "nano" ]; then
        im_id="$NANO_BID"
        im_app="$IM_APP"   # staging bundle 固定名；nano 身分（名稱/ID/執行檔）在 plist 內
    fi
    info "Signing with: $DEVELOPER_ID"
    codesign --force --deep --sign "$DEVELOPER_ID" \
        --identifier "$im_id" \
        --entitlements "$ROOT/tools/YabomishIM.entitlements" \
        --options runtime --timestamp \
        "$im_app"
    if [ "$mode" != "nano" ]; then
        codesign --force --deep --sign "$DEVELOPER_ID" \
            --identifier com.yabomish.prefs \
            --options runtime --timestamp \
            "$PREFS_APP"
        codesign --verify --deep --strict --verbose=2 "$PREFS_APP"
    else
        # nano prefs wrapper：內嵌 binary 與 wrapper 本體同 identifier 簽署
        codesign --force --sign "$DEVELOPER_ID" \
            --identifier "${NANO_BID}.prefs" \
            --options runtime --timestamp \
            "$NANO_PREFS_WRAPPER/Contents/MacOS/YabomishPrefs"
        codesign --force --deep --sign "$DEVELOPER_ID" \
            --identifier "${NANO_BID}.prefs" \
            --options runtime --timestamp \
            "$NANO_PREFS_WRAPPER"
        codesign --verify --deep --strict --verbose=2 "$NANO_PREFS_WRAPPER"
    fi
    codesign --verify --deep --strict --verbose=2 "$im_app"
    ok "Apps signed and verified"
}

create_installer() {
    local variant="${1:-lite}"
    local is_nano=0; [ "$variant" = "nano" ] && is_nano=1
    local im_src_name="YabomishIM" im_src="$IM_APP"
    local im_src_id="com.yabomishim.inputmethod.YabomishIM"
    local app_name="安裝 Yabomish" inst_id="com.yabomishim.inputmethod.YabomishInstaller"
    local APP="$INSTALLER_APP"
    if [ "$is_nano" = "1" ]; then
        # staging bundle 固定名 YabomishIM.app；nano 身分（名稱/ID/執行檔）在 plist 內——
        # 進安裝器時必須連目錄名一起換成 YabomishNano.app：root_install.sh 以目錄名
        # 裝到 /Library/Input Methods/，留舊名會覆蓋 stable 的 YabomishIM.app
        im_src_name="$NANO_APP_NAME"
        im_src_id="$NANO_BID"
        app_name="安裝 $NANO_DISPLAY"; inst_id="$NANO_INSTALLER_ID"
        APP="$ROOT/build/安裝 $NANO_DISPLAY.app"
    fi
    info "Building installer app ($variant)..."
    rm -rf "$APP"
    mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
    local icon_name="icon.icns"
    [ "$is_nano" = "1" ] && icon_name="icon_nano.icns"
    local icon_line="    <key>CFBundleIconFile</key><string>$icon_name</string>"

    cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$app_name</string>
    <key>CFBundleDisplayName</key><string>$app_name</string>
    <key>CFBundleIdentifier</key><string>$inst_id</string>
    <key>CFBundleExecutable</key><string>install</string>
    <key>CFBundlePackageType</key><string>APPL</string>$icon_line
    <key>CFBundleShortVersionString</key><string>$VER</string>
    <key>CFBundleVersion</key><string>$VER</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
EOF
    echo -n "APPL????" > "$APP/Contents/PkgInfo"
    cp "$ROOT/YabomishIM/Resources/$icon_name" "$APP/Contents/Resources/"

    cp -R "$im_src" "$APP/Contents/Resources/$im_src_name.app"
    if [ "$is_nano" = "1" ]; then
        # nano：偏好設定以 wrapper 形式內嵌（使用者層安裝，見 install 腳本 nano 段）
        [ -d "$NANO_PREFS_WRAPPER" ] && cp -R "$NANO_PREFS_WRAPPER" "$APP/Contents/Resources/YabomishNanoPrefs.app"
    else
        cp -R "$PREFS_APP" "$APP/Contents/Resources/"
        [ -f "$ROOT/YabomishIM/Resources/yabomish_capture.sh" ] && cp "$ROOT/YabomishIM/Resources/yabomish_capture.sh" "$APP/Contents/Resources/"
        [ -f "$ROOT/YabomishIM/Resources/commands-example.json" ] && cp "$ROOT/YabomishIM/Resources/commands-example.json" "$APP/Contents/Resources/"
    fi

    local baked_im_name="YabomishIM" baked_has_prefs="1"
    [ "$is_nano" = "1" ] && { baked_im_name="$NANO_APP_NAME"; baked_has_prefs="0"; }
    cat > "$APP/Contents/Resources/root_install.sh" <<'EOF'
#!/bin/bash
set -e
IM_SRC="$1"; PREFS_SRC="$2"
IM_NAME="__BAKED_IM_NAME__"
APP="/Library/Input Methods/$IM_NAME.app"
killall "$IM_NAME" 2>/dev/null || true; sleep 1
rm -rf "$APP"
cp -R "$IM_SRC" "/Library/Input Methods/"
chmod -R a+rX "$APP"

if [ "__BAKED_HAS_PREFS__" = "1" ]; then
    # 換檔前先殺運行中的 stable prefs:rm -rf 對活體換檔,舊進程成半殘殭屍,
    # 使用者再開會喚醒殭屍而非新版。三變體進程同名,stable 的特徵是
    # 「無 -prefsSuite 參數」——逐 pid 過濾精準殺,不誤傷 dev/nano。
    # 用 -x（行程名）不用 -f：-f 會連 install 的 osascript 命令列
    # （內含 YabomishPrefs.app 路徑）一起命中並 SIGTERM，導致安裝器誤報取消。
    for spid in $(pgrep -x YabomishPrefs 2>/dev/null); do
        ps -p "$spid" -o command= 2>/dev/null | grep -q "prefsSuite" || kill "$spid" 2>/dev/null
    done
    for _k in 1 2 3 4 5 6 7 8 9 10; do
        _alive=0
        for apid in $(pgrep -x YabomishPrefs 2>/dev/null); do
            ps -p "$apid" -o command= 2>/dev/null | grep -q "prefsSuite" || _alive=1
        done
        [ "$_alive" = "0" ] && break
        sleep 0.1
    done
    for spid in $(pgrep -x YabomishPrefs 2>/dev/null); do
        ps -p "$spid" -o command= 2>/dev/null | grep -q "prefsSuite" || kill -9 "$spid" 2>/dev/null
    done
    rm -rf "/Applications/YabomishPrefs.app"
    cp -R "$PREFS_SRC" "/Applications/"
    chmod -R a+rX "/Applications/YabomishPrefs.app"
fi
EOF
    sed -i '' -e "s/__BAKED_IM_NAME__/$baked_im_name/" -e "s/__BAKED_HAS_PREFS__/$baked_has_prefs/" \
        "$APP/Contents/Resources/root_install.sh"
    chmod +x "$APP/Contents/Resources/root_install.sh"

    cat > "$APP/Contents/MacOS/install" <<'EOF'
#!/bin/bash
set -e
RES="$(cd "$(dirname "$0")/../Resources" && pwd)"
IM_NAME="__BAKED_IM_NAME__"
IM_DISPLAY="__BAKED_IM_DISPLAY__"
IM_SRC="$RES/$IM_NAME.app"
PREFS_SRC="$RES/YabomishPrefs.app"
VARIANT="__BAKED_VARIANT__"

SYS_LANG=$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2s/[[:space:]"]*\([^,)]*\).*/\1/p')
case "$SYS_LANG" in
    zh-Hans*|zh-CN*|zh_SG*)
        L_DONE="安装完成。"; L_STEP="最后一步：到「系统设置 → 键盘 → 输入方式」按 + 添加 $IM_DISPLAY。"; L_BTN="打开键盘设置"; L_CANCEL="已取消安装。"
        if [ "$VARIANT" != "nano" ]; then L_NOTE="首次使用精灵会引导选择联想语料（基本款15MB/全量100MB/暂不使用）。"
        elif [ "$VARIANT" = "nano" ]; then L_NOTE="$IM_DISPLAY：无联想语料、不下载任何东西——打字、查码、繁简转换全离线。"
        else L_NOTE="首次打字时会自动从 GitHub 下载联想语料（约15MB）。"; fi;;
    zh*)
        L_DONE="安裝完成。"; L_STEP="最後一步：到「系統設定 → 鍵盤 → 輸入方式」按 + 加入 $IM_DISPLAY。"; L_BTN="打開鍵盤設定"; L_CANCEL="已取消安裝。"
        if [ "$VARIANT" != "nano" ]; then L_NOTE="首次使用精靈會引導選擇聯想語料（基本款15MB/全量100MB/暫不使用）。"
        elif [ "$VARIANT" = "nano" ]; then L_NOTE="$IM_DISPLAY：無聯想語料、不下載任何東西——打字、查碼、繁簡轉換全離線。"
        else L_NOTE="首次打字時會自動從 GitHub 下載聯想語料（約15MB）。"; fi;;
    *)
        L_DONE="Installation complete."; L_STEP="Final step: System Settings → Keyboard → Input Sources, press + to add $IM_DISPLAY."; L_BTN="Open Keyboard Settings"; L_CANCEL="Installation cancelled."
        if [ "$VARIANT" != "nano" ]; then L_NOTE="The setup wizard guides you to pick a suggestion corpus (basic ~15MB / full ~100MB / none) on first launch."
        elif [ "$VARIANT" = "nano" ]; then L_NOTE="$IM_DISPLAY has no suggestion corpus and downloads nothing — typing, code lookup and conversion are fully offline."
        else L_NOTE="The suggestion corpus (~15MB) downloads automatically on first use."; fi;;
esac

case "$RES$IM_SRC$PREFS_SRC" in
    *\'*) osascript -e 'display dialog "安裝路徑含單引號，無法繼續安裝。Path contains a single quote. 請將本 App 移至不含特殊字元的資料夾後再試。" buttons {"OK"} default button 1 with title "Yabomish"' || true
        exit 1;;
esac

if ! osascript -e "do shell script \"bash '$RES/root_install.sh' '$IM_SRC' '$PREFS_SRC'\" with administrator privileges with prompt \"Yabomish\""; then
    osascript -e "display dialog \"$L_CANCEL\" buttons {\"OK\"} default button 1 with title \"Yabomish\"" || true
    exit 0
fi

if [ "$VARIANT" = "nano" ]; then
    # nano 偏好設定：使用者層安裝 wrapper（免 sudo），與原始碼安裝路徑同一位置
    if [ -d "$RES/YabomishNanoPrefs.app" ]; then
        mkdir -p "$HOME/Applications"
        rm -rf "$HOME/Applications/YabomishNanoPrefs.app"
        cp -R "$RES/YabomishNanoPrefs.app" "$HOME/Applications/"
    fi
fi

if [ "$VARIANT" != "nano" ]; then
    UD="$HOME/Library/Application Support/Yabomish"
    mkdir -p "$UD/tables"
    [ -f "$RES/yabomish_capture.sh" ] && cp "$RES/yabomish_capture.sh" "$UD/" && chmod +x "$UD/yabomish_capture.sh"
    [ ! -f "$UD/commands.json" ] && [ -f "$RES/commands-example.json" ] && cp "$RES/commands-example.json" "$UD/commands.json"

    # 僅首裝寫入:corpusVariant 已是用戶偏好(精靈可選 full/none),
    # 重裝/升級無條件覆寫會把「暫不用」打回 lite 偷跑下載
    defaults read com.yabomishim.inputmethod.YabomishIM corpusVariant >/dev/null 2>&1 || \
    defaults write com.yabomishim.inputmethod.YabomishIM corpusVariant "lite"
fi

killall "$IM_NAME" 2>/dev/null || true; sleep 1
killall TextInputMenuAgent 2>/dev/null || true
open "/Library/Input Methods/$IM_NAME.app" 2>/dev/null || true

osascript -e "display dialog \"$L_DONE\n\n$L_STEP\n\n$L_NOTE\" buttons {\"$L_BTN\"} default button 1 with title \"$IM_DISPLAY\"" || true
open "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?InputSources" 2>/dev/null || true
EOF
    local baked_display="Yabomish"   # lite/full 對話框顯示名；只有 nano 換產品名
    [ "$is_nano" = "1" ] && baked_display="$NANO_DISPLAY"
    sed -i '' -e "s/__BAKED_VARIANT__/$variant/" \
              -e "s/__BAKED_IM_NAME__/$baked_im_name/" \
              -e "s/__BAKED_IM_DISPLAY__/$baked_display/" \
        "$APP/Contents/MacOS/install"
    chmod +x "$APP/Contents/MacOS/install"

    # 巢狀 App 由內而外逐一簽署：--deep 對巢狀 bundle 不會套用 runtime/timestamp，
    # 曾導致公證 Invalid（nested binary 缺 secure timestamp 與 hardened runtime）
    codesign --force --deep --sign "$DEVELOPER_ID" \
        --identifier "$im_src_id" \
        --entitlements "$ROOT/tools/YabomishIM.entitlements" \
        --options runtime --timestamp \
        "$APP/Contents/Resources/$im_src_name.app"
    if [ "$is_nano" != "1" ]; then
        codesign --force --deep --sign "$DEVELOPER_ID" \
            --identifier com.yabomish.prefs \
            --options runtime --timestamp \
            "$APP/Contents/Resources/YabomishPrefs.app"
    else
        if [ -d "$APP/Contents/Resources/YabomishNanoPrefs.app" ]; then
            codesign --force --sign "$DEVELOPER_ID" \
                --identifier "${NANO_BID}.prefs" \
                --options runtime --timestamp \
                "$APP/Contents/Resources/YabomishNanoPrefs.app/Contents/MacOS/YabomishPrefs"
            codesign --force --deep --sign "$DEVELOPER_ID" \
                --identifier "${NANO_BID}.prefs" \
                --options runtime --timestamp \
                "$APP/Contents/Resources/YabomishNanoPrefs.app"
        fi
    fi
    codesign --force --sign "$DEVELOPER_ID" \
        --options runtime --timestamp "$APP"
    codesign --verify --deep --strict "$APP"
    ok "$app_name ($variant)"
}

create_dmg() {
    local variant="${1:-lite}"
    # 檔名帶版號（v0.4.x 起），沿用 GH Release 資產命名慣例
    local DMG_NAME="$ROOT/Yabomish-${VER}-lite.dmg"
    [ "$variant" = "stable" ] && DMG_NAME="$ROOT/Yabomish-${VER}.dmg"
    [ "$variant" = "nano" ] && DMG_NAME="$ROOT/Yabomish-${VER}-nano.dmg"
    local volname="Yabomish"
    [ "$variant" = "nano" ] && volname="Yabomish nano"
    local installer="$ROOT/build/安裝 Yabomish.app"
    [ "$variant" = "nano" ] && installer="$ROOT/build/安裝 $NANO_DISPLAY.app"
    info "Creating $(basename "$DMG_NAME")..."
    rm -rf "$ROOT/build/dmg_staging"
    mkdir -p "$ROOT/build/dmg_staging"
    cp -R "$installer" "$ROOT/build/dmg_staging/"
    if [ "$variant" = "nano" ]; then
        # 引號 heredoc＋ASCII 佔位符＋sed：未引號 heredoc 在長 CJK 行內直接展開
        # $VAR 會觸發 macOS bash 的多位元組斷字 bug（展開點後的字元被吃）
        cat > "$ROOT/build/dmg_staging/README.txt" <<'EOF'
Yabomish nano 安裝說明
======================
1. 雙擊「安裝 __BAKED_NANO_DISPLAY__.app」，輸入管理員密碼（輸入法 → /Library/Input Methods）
2. 安裝完成會自動開啟「輸入方式」列表：按 + 加入「__BAKED_NANO_DISPLAY__」（繁體中文）
3. 完成——nano 沒有聯想語料、不下載任何東西：打字、查碼、繁簡轉換全離線
（約 2MB；獨立輸入法身分，與已安裝的 Yabomish 並存不干擾。要聯想請改用精簡版／全量版。）

macOS 14.0+（Apple Silicon 與 Intel）適用。
EOF
        sed -i '' "s/__BAKED_NANO_DISPLAY__/$NANO_DISPLAY/g" "$ROOT/build/dmg_staging/README.txt"
    elif [ "$variant" = "stable" ]; then
        cat > "$ROOT/build/dmg_staging/README.txt" <<'EOF'
Yabomish 安裝說明
=================
1. 雙擊「安裝 Yabomish.app」，輸入管理員密碼
   （輸入法 → /Library/Input Methods；偏好設定 → /Applications）
2. 安裝完成會自動開啟「輸入方式」列表：按 + 加入 Yabomish
3. 首次開啟偏好設定時，精靈會引導選擇聯想語料
   （基本款約 15MB／全量約 100MB 含 28 部專業詞典／暫不使用），
   SHA-256 驗證後存於 ~/Library/Application Support/Yabomish/）
離線時打字、查碼、繁簡轉換不受影響，僅聯想功能等語料就緒後生效。

macOS 14.0+（Apple Silicon 與 Intel）適用。
EOF
    else
        cat > "$ROOT/build/dmg_staging/README.txt" <<'EOF'
Yabomish 安裝說明（精簡版）
==========================
1. 雙擊「安裝 Yabomish.app」，輸入管理員密碼
   （輸入法 → /Library/Input Methods；偏好設定 → /Applications）
2. 安裝完成會自動開啟「輸入方式」列表：按 + 加入 Yabomish
3. 首次打字時自動從 GitHub 下載聯想語料（約 15MB，
   SHA-256 驗證後存於 ~/Library/Application Support/Yabomish/）
離線時打字、查碼、繁簡轉換不受影響，僅聯想功能等語料就緒後生效。
需要 28 部專業詞典請改用「全量版」。

macOS 14.0+（Apple Silicon 與 Intel）適用。
EOF
    fi

    local rw_dmg="$ROOT/Yabomish_rw.dmg"
    rm -f "$rw_dmg" "$DMG_NAME"
    hdiutil create -srcfolder "$ROOT/build/dmg_staging" \
        -volname "$volname" \
        -fs HFS+J \
        -format UDRW \
        -size 200m \
        "$rw_dmg"
    hdiutil convert "$rw_dmg" -format UDZO -o "$DMG_NAME"
    rm -f "$rw_dmg"
    ok "DMG: $DMG_NAME"
}

create_pkg() {
    local variant="${1:-lite}"
    local PKG_OUT="$ROOT/Yabomish-${VER}-lite.pkg"
    [ "$variant" = "stable" ] && PKG_OUT="$ROOT/Yabomish-${VER}.pkg"
    make_one_pkg "$variant" "$PKG_OUT"
}

make_one_pkg() {
    local variant="$1" pkg_out="$2"
    info "Building $(basename "$pkg_out")..."
    local STAGE="$ROOT/build/pkg_stage"
    rm -rf "$STAGE"
    mkdir -p "$STAGE/payload/Library/Input Methods" "$STAGE/payload/Applications" \
             "$STAGE/scripts" "$STAGE/res/en.lproj" "$STAGE/res/zh_TW.lproj" "$STAGE/res/zh_CN.lproj"
    cp -R "$IM_APP" "$STAGE/payload/Library/Input Methods/"
    cp -R "$PREFS_APP" "$STAGE/payload/Applications/"
    [ -f "$ROOT/YabomishIM/Resources/yabomish_capture.sh" ] && cp "$ROOT/YabomishIM/Resources/yabomish_capture.sh" "$STAGE/scripts/"
    [ -f "$ROOT/YabomishIM/Resources/commands-example.json" ] && cp "$ROOT/YabomishIM/Resources/commands-example.json" "$STAGE/scripts/"

    cat > "$STAGE/scripts/postinstall" <<'EOF'
#!/bin/bash
set -e
CONSOLE_USER=$(stat -f%Su /dev/console)
CONSOLE_UID=$(stat -f%u /dev/console)
CONSOLE_HOME=$(dscl . -read "/Users/$CONSOLE_USER" NFSHomeDirectory | awk '{print $2}')

killall YabomishIM 2>/dev/null || true; sleep 1

# 僅首裝寫入(理由同安裝器):重裝不覆寫用戶已選
/usr/bin/sudo -u "$CONSOLE_USER" defaults read com.yabomishim.inputmethod.YabomishIM corpusVariant >/dev/null 2>&1 || \
/usr/bin/sudo -u "$CONSOLE_USER" defaults write com.yabomishim.inputmethod.YabomishIM corpusVariant "lite"

UD="$CONSOLE_HOME/Library/Application Support/Yabomish"
mkdir -p "$UD/tables"
# postinstall 以 root 執行，目錄擁有者須還給 console user，否則 IM 寫不進自己的資料
chown -R "$CONSOLE_USER":staff "$UD"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$SCRIPT_DIR/yabomish_capture.sh" ]; then
    cp "$SCRIPT_DIR/yabomish_capture.sh" "$UD/"
    chown "$CONSOLE_USER" "$UD/yabomish_capture.sh"; chmod +x "$UD/yabomish_capture.sh"
fi
if [ ! -f "$UD/commands.json" ] && [ -f "$SCRIPT_DIR/commands-example.json" ]; then
    cp "$SCRIPT_DIR/commands-example.json" "$UD/commands.json"
    chown "$CONSOLE_USER" "$UD/commands.json"
fi

killall TextInputMenuAgent 2>/dev/null || true
launchctl asuser "$CONSOLE_UID" /usr/bin/open "/Library/Input Methods/YabomishIM.app" 2>/dev/null || true
launchctl asuser "$CONSOLE_UID" /usr/bin/open "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?InputSources" 2>/dev/null || true

exit 0
EOF
    sed -i '' "s/__BAKED_VARIANT__/$variant/" "$STAGE/scripts/postinstall"
    chmod +x "$STAGE/scripts/postinstall"

    local WELCOME_NOTE="網路版：首次打字時自動從 GitHub 下載聯想語料（約 15MB）；離線時打字、查碼、繁簡轉換不受影響。"
    [ "$variant" = "stable" ] && WELCOME_NOTE="首次使用精靈會引導選擇聯想語料（基本款 15MB／全量 100MB／暫不使用）。"

    cat > "$STAGE/res/zh_TW.lproj/welcome.html" <<EOF
<!DOCTYPE html><html><head><meta charset="utf-8"><style>body{font-family:-apple-system,"PingFang TC";font-size:13px;line-height:1.6}</style></head>
<body><h1>Yabomish 安裝</h1>
<p>將安裝：</p><ul>
<li>輸入法 → <code>/Library/Input Methods</code></li>
<li>偏好設定 → <code>/Applications</code></li></ul>
<p>安裝後請到「系統設定 → 鍵盤 → 輸入方式」按 <b>+</b> 加入 <b>Yabomish</b>（繁體中文）。</p>
<p>$WELCOME_NOTE</p>
</body></html>
EOF
    cat > "$STAGE/res/zh_CN.lproj/welcome.html" <<EOF
<!DOCTYPE html><html><head><meta charset="utf-8"><style>body{font-family:-apple-system,"PingFang SC";font-size:13px;line-height:1.6}</style></head>
<body><h1>Yabomish 安装</h1>
<p>将安装：</p><ul>
<li>输入法 → <code>/Library/Input Methods</code></li>
<li>偏好设置 → <code>/Applications</code></li></ul>
<p>安装后请到「系统设置 → 键盘 → 输入方式」按 <b>+</b> 添加 <b>Yabomish</b>（繁体中文）。</p>
<p>$WELCOME_NOTE</p>
</body></html>
EOF
    cat > "$STAGE/res/en.lproj/welcome.html" <<EOF
<!DOCTYPE html><html><head><meta charset="utf-8"><style>body{font-family:-apple-system;font-size:13px;line-height:1.6}</style></head>
<body><h1>Install Yabomish</h1>
<p>Installs:</p><ul>
<li>Input method → <code>/Library/Input Methods</code></li>
<li>Preferences → <code>/Applications</code></li></ul>
<p>After installing, add Yabomish in System Settings → Keyboard → Input Sources (Traditional Chinese).</p>
<p>$(echo "The setup wizard guides corpus selection (basic ~15MB / full ~100MB / none) on first launch.")</p>
</body></html>
EOF
    cat > "$STAGE/res/zh_TW.lproj/conclusion.html" <<'EOF'
<!DOCTYPE html><html><head><meta charset="utf-8"><style>body{font-family:-apple-system,"PingFang TC";font-size:13px;line-height:1.6}</style></head>
<body><h2>安裝完成</h2>
<p>最後一步：到「系統設定 → 鍵盤 → 輸入方式」按 <b>+</b> 加入 <b>Yabomish</b>（繁體中文）。輸入方式列表已為你自動開啟。</p>
</body></html>
EOF
    cat > "$STAGE/res/zh_CN.lproj/conclusion.html" <<'EOF'
<!DOCTYPE html><html><head><meta charset="utf-8"><style>body{font-family:-apple-system,"PingFang SC";font-size:13px;line-height:1.6}</style></head>
<body><h2>安装完成</h2>
<p>最后一步：到「系统设置 → 键盘 → 输入方式」按 <b>+</b> 添加 <b>Yabomish</b>（繁体中文）。输入方式列表已为你自动开启。</p>
</body></html>
EOF
    cat > "$STAGE/res/en.lproj/conclusion.html" <<'EOF'
<!DOCTYPE html><html><head><meta charset="utf-8"><style>body{font-family:-apple-system;font-size:13px;line-height:1.6}</style></head>
<body><h2>Installation Complete</h2>
<p>Final step: add Yabomish in System Settings → Keyboard → Input Sources (Traditional Chinese). The Input Sources list has been opened for you.</p>
</body></html>
EOF

    local COMP="$STAGE/Yabomish-component.pkg"
    pkgbuild --root "$STAGE/payload" \
             --scripts "$STAGE/scripts" \
             --identifier com.yabomishim.inputmethod.YabomishIM \
             --version "$VER" \
             --install-location / \
             "$COMP"

    local GEN="$STAGE/gen.pkg"
    productbuild --package "$COMP" "$GEN"
    local FLAT="$STAGE/flat"
    pkgutil --expand "$GEN" "$FLAT"
    python3 - "$FLAT/Distribution" <<'PYINNER'
import sys
p = sys.argv[1]
s = open(p).read()
inject = ('    <title>Yabomish</title>\n'
          '    <welcome file="welcome.html"/>\n'
          '    <conclusion file="conclusion.html"/>\n')
anchor = '<installer-gui-script minSpecVersion="1">'
assert anchor in s, "Distribution.xml anchor not found"
s = s.replace(anchor, anchor + "\n" + inject, 1)
open(p, "w").write(s)
PYINNER

    if security find-identity -v -p codesigning 2>/dev/null | grep -q "Developer ID Installer"; then
        local PKG_IDENTITY
        PKG_IDENTITY=$(security find-identity -v -p codesigning | grep "Developer ID Installer" | head -1 | sed 's/^.*"\(.*\)".*/\1/')
        info "Signing pkg with: $PKG_IDENTITY"
        productbuild --distribution "$FLAT/Distribution" --resources "$STAGE/res" \
                     --package-path "$STAGE" --sign "$PKG_IDENTITY" "$pkg_out"
    else
        info "找不到 Developer ID Installer 憑證，產出未簽署 pkg（僅供本機測試；散佈前需簽署＋公證）"
        productbuild --distribution "$FLAT/Distribution" --resources "$STAGE/res" \
                     --package-path "$STAGE" "$pkg_out"
    fi
    rm -rf "$STAGE"
    ok "Yabomish pkg ($(basename "$pkg_out"))"
}

notarize() {
    local variant="${1:-lite}"
    local DMG_NAME="$ROOT/Yabomish-${VER}-lite.dmg"
    [ "$variant" = "stable" ] && DMG_NAME="$ROOT/Yabomish-${VER}.dmg"
    [ "$variant" = "nano" ] && DMG_NAME="$ROOT/Yabomish-${VER}-nano.dmg"
    local PKG_OUT="$ROOT/Yabomish-${VER}-lite.pkg"
    [ "$variant" = "stable" ] && PKG_OUT="$ROOT/Yabomish-${VER}.pkg"
    [ "$variant" = "nano" ] && PKG_OUT=""   # nano：DMG 為唯一散佈物

    local args=()
    if [ -n "$NOTARY_PROFILE" ]; then
        args+=(--keychain-profile "$NOTARY_PROFILE")
    elif [ -n "$APPLE_ID" ] && [ -n "$APPLE_APP_SPECIFIC_PASSWORD" ] && [ -n "$APPLE_TEAM_ID" ]; then
        args+=(--apple-id "$APPLE_ID" --password "$APPLE_APP_SPECIFIC_PASSWORD" --team-id "$APPLE_TEAM_ID")
    elif [ -n "$ASC_PRIVATE_KEY" ] && [ -n "$ASC_KEY_ID" ] && [ -n "$ASC_ISSUER_ID" ]; then
        if [ -f "$ASC_PRIVATE_KEY" ]; then
            args+=(--key "$ASC_PRIVATE_KEY" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID")
        else
            local tmp_key
            tmp_key=$(mktemp -t asc_key)
            chmod 600 "$tmp_key"
            printf '%s\n' "$ASC_PRIVATE_KEY" > "$tmp_key"
            # 私鑰暫存檔在函式結束（含 return）時立即清除
            trap 'rm -f "$tmp_key"' RETURN
            args+=(--key "$tmp_key" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID")
        fi
    else
        info "No notarization credentials found. Skipping notarization."
        info "Set one of:"
        info "  NOTARY_PROFILE"
        info "  APPLE_ID + APPLE_APP_SPECIFIC_PASSWORD + APPLE_TEAM_ID"
        info "  ASC_PRIVATE_KEY + ASC_KEY_ID + ASC_ISSUER_ID"
        return 0
    fi

    info "Submitting $(basename "$DMG_NAME") to Apple notary service..."
    xcrun notarytool submit "$DMG_NAME" "${args[@]}" --wait
    info "Stapling $(basename "$DMG_NAME")..."
    xcrun stapler staple "$DMG_NAME"
    ok "Notarization complete: $DMG_NAME"

    if [ -f "$PKG_OUT" ]; then
        info "Submitting $(basename "$PKG_OUT") to Apple notary service..."
        xcrun notarytool submit "$PKG_OUT" "${args[@]}" --wait
        xcrun stapler staple "$PKG_OUT"
        ok "Notarization complete: $PKG_OUT"
    fi
}

# build-only 產物：安裝器 app 以 ditto 打 zip（保留簽章與 xattrs；一般 zip 會破壞簽章）。
# zip 無法 staple/公證——僅供 beta 內部散佈，正式版請走 DMG 流程。
create_zip() {
    local variant="${1:-lite}"
    local src="$INSTALLER_APP"
    [ "$variant" = "nano" ] && src="$ROOT/build/安裝 $NANO_DISPLAY.app"
    local out="$ROOT/Yabomish-${VER}-${variant}.zip"
    [ -d "$src" ] || err "安裝器不存在：$src"
    rm -f "$out"
    ditto -c -k --keepParent "$src" "$out"
    codesign --verify --deep --strict "$src" || err "zip 前簽章驗證失敗（$variant）"
    ok "ZIP: $out（$(du -h "$out" | cut -f1)，未公證；下載後需右鍵「打開」）"
}

main() {
    check_xcode
    # 精簡（基礎語料）／全量（全量語料＋專業詞典）／nano（極簡＋獨立身分、描線版圖示）。
    # NO_DMG=1：build-only（安裝器 app 簽名後以 ditto zip 出貨，跳過 DMG/pkg/公證）；beta 內部測用。
    # 方案 C(0.5.4):lite/full SKU 消滅——stable 單一出貨,語料等級改由精靈直選。
    # 內部焙入值仍為 lite(保守預設,15MB);full 參數視同 stable 相容舊呼叫。
    local variant="${1:-stable}"
    case "$variant" in nano) ;; *) variant="stable";; esac
    if [ "$variant" = "nano" ]; then
        # nano：極簡二進位（-DMINIMAL）＋MINIMAL prefs wrapper、無語料無 pkg
        build_im nano
        build_prefs nano
        build_nano_prefs_wrapper
        create_installer nano
        sign_apps nano
        if [ "${NO_DMG:-0}" = "1" ]; then create_zip nano; return; fi
        create_dmg nano
        notarize nano
        return
    fi
    build_im dl
    build_prefs
    create_installer "$variant"
    sign_apps "$variant"
    if [ "${NO_DMG:-0}" = "1" ]; then create_zip "$variant"; return; fi
    create_dmg "$variant"
    if security find-identity -v -p codesigning 2>/dev/null | grep -q "Developer ID Installer"; then
        create_pkg "$variant"
    elif [ "${WITH_PKG:-0}" = "1" ]; then
        info "WITH_PKG=1：產出未簽署 pkg（本機測試用）"
        create_pkg "$variant"
    else
        info "略過 pkg（無 Developer ID Installer 憑證；WITH_PKG=1 可強制產出）——DMG 為唯一散佈物"
    fi
    notarize "$variant"
}

main "$@"
