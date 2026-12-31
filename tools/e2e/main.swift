// controller 層 e2e:實體化 YabomishInputController + mock client,
// 以合成 NSEvent 驗證 issue #18 中英切換鍵邏輯(shift/capslock/both/none)
// 與 secure-input 靜音旗標。
// 編譯:全部 YabomishIM/Sources + 本檔 → 獨立 binary(不需安裝/啟用 IM)。
import Cocoa
import InputMethodKit
import IOKit

var passed = 0, failed = 0
func check(_ c: Bool, _ m: String) {
    if c { passed += 1; print("PASS \(m)") }
    else { failed += 1; print("FAIL \(m)") }
}

/// IMKTextInput 全部 required(無 @optional)——受測路徑用的記錄值,其餘 stub。
final class MockClient: NSObject, IMKTextInput {
    var inserted: [String] = []
    var marked: String = ""
    var inputModeSet: String? = nil

    func insertText(_ string: Any!, replacementRange: NSRange) {
        marked = ""   // 真實 IMK：insertText 以送出文字取代 marked 組字
        if let s = string as? String { inserted.append(s) }
        else if let s = string as? NSAttributedString { inserted.append(s.string) }
    }
    func setMarkedText(_ string: Any!, selectionRange: NSRange, replacementRange: NSRange) {
        marked = (string as? String) ?? (string as? NSAttributedString)?.string ?? ""
    }
    func selectedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }
    func markedRange() -> NSRange {
        // 真實 client：有組字時回組字範圍；無組字時 location=NSNotFound、length=0。
        // controller 的英文聯想以 length==engPrefix.count 偵測 marked 是否被外部收編。
        NSRange(location: marked.isEmpty ? NSNotFound : 0, length: marked.count)
    }
    func attributedSubstring(from range: NSRange) -> NSAttributedString! { nil }
    func length() -> Int { 0 }
    func characterIndex(for point: NSPoint, tracking mappingMode: Int, inMarkedRange: UnsafeMutablePointer<ObjCBool>!) -> Int { NSNotFound }
    func attributes(forCharacterIndex index: Int, lineHeightRectangle lineRect: UnsafeMutablePointer<NSRect>!) -> [AnyHashable: Any]! { nil }
    func validAttributesForMarkedText() -> [Any]! { [] }
    func overrideKeyboard(withKeyboardNamed keyboardUniqueName: String!) {}
    func selectMode(_ modeIdentifier: String!) { inputModeSet = modeIdentifier }
    func supportsUnicode() -> Bool { true }
    func bundleIdentifier() -> String! { "com.yabomish.e2e" }
    func windowLevel() -> Int32 { 0 }
    func supportsProperty(_ property: TSMDocumentPropertyTag) -> Bool { false }
    func uniqueClientIdentifierString() -> String! { "e2e-client" }
    func string(from range: NSRange, actualRange: NSRangePointer!) -> String! { nil }
    func firstRect(forCharacterRange aRange: NSRange, actualRange: NSRangePointer!) -> NSRect { .zero }
}

func flagsEvent(_ keyCode: UInt16, _ flags: NSEvent.ModifierFlags, ts: TimeInterval? = nil) -> NSEvent {
    NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: flags,
                     timestamp: ts ?? ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                     context: nil, characters: "", charactersIgnoringModifiers: "",
                     isARepeat: false, keyCode: keyCode)!
}
func keyEvent(_ keyCode: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                     context: nil, characters: "", charactersIgnoringModifiers: "",
                     isARepeat: false, keyCode: keyCode)!
}

func newController() -> (YabomishInputController, MockClient) {
    let c = YabomishInputController(server: nil, delegate: nil, client: nil)!
    let m = MockClient()
    return (c, m)
}

/// 記錄模式 HUD 文字的 controller：覆寫 showModeToast 而不真的開窗。
final class RecordingController: YabomishInputController {
    var hudTexts: [String] = []
    override func showModeToast(_ text: String) {
        hudTexts.append(text)
    }
}

func setToggle(_ v: String) {
    YabomishPrefs.defaults.set(v, forKey: "englishToggleKey")
    // setter 走 defaults.set + refreshSnapshot;直接寫 key 也要 refresh → 走公開 setter
    YabomishPrefs.englishToggleKey = v
}

let devID = Bundle.main.bundleIdentifier ?? "com.yabomishim.inputmethod.YabomishIM"

// ─── E1: pref=shift — Shift 快按切英文(回歸)───
do {
    setToggle("shift")
    let (c, m) = newController()
    let t0 = ProcessInfo.processInfo.systemUptime
    _ = c.handleWithNewEngine(flagsEvent(56, [.shift], ts: t0), client: m)
    _ = c.handleWithNewEngine(flagsEvent(56, [], ts: t0 + 0.1), client: m)
    check(c.engine.isEnglishMode == true, "E1a shift 快按 → 英文模式")

    _ = c.handleWithNewEngine(flagsEvent(56, [.shift], ts: t0 + 0.2), client: m)
    _ = c.handleWithNewEngine(flagsEvent(56, [], ts: t0 + 0.3), client: m)
    check(c.engine.isEnglishMode == false, "E1c shift 快按 → 回中文")
}

// ─── E1': shift 當修飾鍵用過後放開不觸發(回歸)───
do {
    setToggle("shift")
    let (c, m) = newController()
    let t0 = ProcessInfo.processInfo.systemUptime
    _ = c.handleWithNewEngine(flagsEvent(56, [.shift], ts: t0), client: m)
    _ = c.handleWithNewEngine(keyEvent(0, [.shift]), client: m)   // Shift 按住+a → 暫時英文 'a'
    _ = c.handleWithNewEngine(flagsEvent(56, [], ts: t0 + 0.1), client: m)
    check(c.engine.isEnglishMode == false, "E1' shift 當修飾鍵用 → 快按不觸發")
    check(m.inserted.last == "a", "E1' shift+a 暫時英文 → 'a'")
}

// ─── E2: pref=capslock — caps 按一下切、再按切回 ───
do {
    setToggle("capslock")
    let (c, m) = newController()
    _ = c.handleWithNewEngine(flagsEvent(57, [.capsLock]), client: m)   // →ON
    check(c.engine.isEnglishMode == true, "E2a caps →ON → 英文模式")

    _ = c.handleWithNewEngine(flagsEvent(57, [.capsLock]), client: m)   // 再次 →ON
    check(c.engine.isEnglishMode == false, "E2c caps 再按 → 回中文")

    // flag=false 事件(解鎖/回聲)不觸發
    _ = c.handleWithNewEngine(flagsEvent(57, [.capsLock]), client: m)
    check(c.engine.isEnglishMode == true, "E2d caps →ON → 英文")
    _ = c.handleWithNewEngine(flagsEvent(57, []), client: m)            // →OFF(回聲)
    check(c.engine.isEnglishMode == true, "E2e flag=false 事件不觸發")
}

// ─── E3: pref=capslock — Shift 快按不觸發 ───
do {
    setToggle("capslock")
    let (c, m) = newController()
    let t0 = ProcessInfo.processInfo.systemUptime
    _ = c.handleWithNewEngine(flagsEvent(56, [.shift], ts: t0), client: m)
    _ = c.handleWithNewEngine(flagsEvent(56, [], ts: t0 + 0.1), client: m)
    check(c.engine.isEnglishMode == false, "E3 shift 快按在 capslock 模式不觸發")
}

// ─── E4: pref=capslock — Shift 修飾鍵功能健在 ───
do {
    setToggle("capslock")
    let (c, m) = newController()
    _ = c.handleWithNewEngine(keyEvent(0, [.shift]), client: m)   // Shift 按住+a 暫時英文
    check(m.inserted.last == "a", "E4a capslock 模式 Shift+a → 'a'")
    // Shift+8 組字中萬用碼:進入組字再按
    _ = c.handleWithNewEngine(keyEvent(0), client: m)             // 'a' 進組字
    _ = c.handleWithNewEngine(keyEvent(28, [.shift]), client: m)  // Shift+8 萬用碼
    check(true, "E4b Shift+8 萬用碼路徑不當機")
}

// ─── E5: pref=both — 兩鍵各自切 ───
do {
    setToggle("both")
    let (c, m) = newController()
    let t0 = ProcessInfo.processInfo.systemUptime
    _ = c.handleWithNewEngine(flagsEvent(56, [.shift], ts: t0), client: m)
    _ = c.handleWithNewEngine(flagsEvent(56, [], ts: t0 + 0.1), client: m)
    check(c.engine.isEnglishMode == true, "E5a both: shift 快按切英文")
    _ = c.handleWithNewEngine(flagsEvent(57, [.capsLock]), client: m)
    check(c.engine.isEnglishMode == false, "E5b both: caps 切回中文")
}

// ─── E6: capsLock flag 遮罩 — latched 狀態不造成大寫 ───
do {
    setToggle("capslock")
    YabomishPrefs.englishSuggest = false  // 英文聯想開著時字母進組字不直放；此項驗 caps 遮罩
    let (c, m) = newController()
    // 模擬 flag 殘留 ON(例如 forceOff 失敗的環境):shift+a 應仍是大寫 A(shift 語意)
    // 而單純 .capsLock flag 不該把暫時英文字母變大寫 — 但暫時英文路徑本來就要 shift,
    // 所以這裡驗證英文模式內 wantShift 的遮罩:
    _ = c.handleWithNewEngine(flagsEvent(57, [.capsLock]), client: m)  // 進英文
    _ = c.handleWithNewEngine(keyEvent(0, [.capsLock]), client: m)     // 殘留 caps flag 的 'a'
    check(m.inserted.last == "a", "E6a 殘留 .capsLock flag 不產生大寫")
    _ = c.handleWithNewEngine(keyEvent(0, [.capsLock, .shift]), client: m)
    check(m.inserted.last == "A", "E6b caps flag + 實體 shift → 仍大寫(shift 決定)")

    setToggle("shift")
    let (c2, m2) = newController()
    // pref=shift:caps flag 保留原本大寫語意(回歸)
    _ = c2.handleWithNewEngine(flagsEvent(56, [.shift]), client: m2)
    _ = c2.handleWithNewEngine(flagsEvent(56, []), client: m2)
    _ = c2.handleWithNewEngine(keyEvent(0, [.capsLock]), client: m2)   // 英文模式 caps+a
    check(m2.inserted.last == "A", "E6c pref=shift 時 .capsLock 仍是大寫語意(回歸)")
    YabomishPrefs.englishSuggest = true
}

// ─── E7: pref=none — 兩鍵皆不切、.capsLock 恢復大寫語意 ───
do {
    setToggle("none")
    YabomishPrefs.englishSuggest = false  // 同上：此項驗大小寫語意，不走聯想組字
    let (c, m) = newController()
    let t0 = ProcessInfo.processInfo.systemUptime
    _ = c.handleWithNewEngine(flagsEvent(56, [.shift], ts: t0), client: m)
    _ = c.handleWithNewEngine(flagsEvent(56, [], ts: t0 + 0.1), client: m)
    check(c.engine.isEnglishMode == false, "E7a none: shift 快按不切")
    _ = c.handleWithNewEngine(flagsEvent(57, [.capsLock]), client: m)
    check(c.engine.isEnglishMode == false, "E7b none: caps 不切")
    // none 下 .capsLock flag 恢復大寫語意（需英文模式才看得到字母大小寫差異；
    // 用選單路徑進英文——不經切換鍵）
    c.engine.setEnglishMode(true)
    _ = c.handleWithNewEngine(keyEvent(0, [.capsLock]), client: m)
    check(m.inserted.last == "A", "E7c none: .capsLock flag 恢復大寫語意")
    _ = c.handleWithNewEngine(keyEvent(0), client: m)
    check(m.inserted.last == "a", "E7d none: 無 flag → 小寫")
    YabomishPrefs.englishSuggest = true
}

// ─── E8: secure-input 靜音旗標 ───
do {
    // freqTracker.suppressRecording：被擋的寫入不落庫
    let ft = FreqTracker()
    let before = ft.recentLookups(limit: 50).count
    ft.suppressRecording = true
    ft.record(code: "zz", char: "對")
    ft.recordBigram(prev: "我", char: "對")
    ft.recordLookup(mode: "x", query: "zzq", char: "對", code: "zz")
    ft.pin(code: "zz", chars: ["對"])
    ft.suppressRecording = false
    ft.recordLookup(mode: "x", query: "zzq", char: "對", code: "zz")
    let after = ft.recentLookups(limit: 50).count
    check(after == before + 1, "E8a suppressRecording 擋住全部寫入、放行後正常")

    // allowSecureInput pref 讀寫
    YabomishPrefs.allowSecureInput = true
    check(YabomishPrefs.allowSecureInput == true, "E8b allowSecureInput pref 寫入/讀回")
    YabomishPrefs.allowSecureInput = false
    check(YabomishPrefs.allowSecureInput == false, "E8c allowSecureInput 預設關")
}

// ─── E11: IOHID force-off 真的解鎖 ───
do {
    check(CapsLockControl.available, "E11a IOHID 連線可用")
    CapsLockControl.setLock(true)
    check(CapsLockControl.isLocked() == true, "E11b 設 ON 後 isLocked==true")
    CapsLockControl.forceOff()
    check(CapsLockControl.isLocked() == false, "E11c forceOff 後 isLocked==false")
}

// ─── E12: pref 異常值回落 shift ───
do {
    setToggle("bogus")
    check(YabomishPrefs.englishToggleKey == "shift", "E12 異常值回落 shift")
    setToggle("shift")
}

// ─── E13: HUD 個性化 prefs 讀寫與預設 ───
do {
    check(YabomishPrefs.toastFontStyle == "system", "E13a toastFontStyle 預設 system")
    check(YabomishPrefs.toastTextColor == "#FFFFFF", "E13b toastTextColor 預設白")
    check(YabomishPrefs.toastStroke == false, "E13c toastStroke 預設關")
    check(YabomishPrefs.toastStrokeColor == "#000000", "E13d toastStrokeColor 預設黑")
    for v in ["rounded", "serif", "system"] {
        YabomishPrefs.toastFontStyle = v
        check(YabomishPrefs.toastFontStyle == v, "E13e toastFontStyle=\(v) 寫入/讀回")
    }
    YabomishPrefs.toastTextColor = "#FF8800"
    check(YabomishPrefs.toastTextColor == "#FF8800", "E13f toastTextColor 寫入/讀回")
    YabomishPrefs.toastTextColor = "#FFFFFF"
    YabomishPrefs.toastStroke = true
    check(YabomishPrefs.toastStroke == true, "E13g toastStroke 開啟")
    YabomishPrefs.toastStroke = false
    YabomishPrefs.toastStrokeColor = "#112233"
    check(YabomishPrefs.toastStrokeColor == "#112233", "E13h toastStrokeColor 寫入/讀回")
    YabomishPrefs.toastStrokeColor = "#000000"
}

// ─── E14: 英文聯想（iOS 版移植）───
do {
    // 14a: Trie 前綴搜尋（rank 序）
    let trie = EnglishTrie(words: ["the", "they", "them", "there", "test", "testing"])
    check(trie.search(prefix: "th") == ["the", "they", "them", "there"], "E14a trie prefix 依 rank 序")
    check(trie.search(prefix: "tes") == ["test", "testing"], "E14a2 trie 兩結果")
    check(trie.search(prefix: "zzz").isEmpty, "E14a3 trie 無匹配→空")

    // 14b: UserEnglishDict 增刪查（tmp 目錄隔離）
    let tmpDir = NSTemporaryDirectory() + "e2e-engdict-\(UUID().uuidString.prefix(8))"
    try? FileManager.default.createDirectory(atPath: tmpDir, withIntermediateDirectories: true)
    let dict = UserEnglishDict(dir: tmpDir)
    dict.add("Xyzzy")
    dict.add("Foo")
    check(dict.contains("xyzzy") && dict.contains("foo"), "E14b1 dict add+contains（大小寫無關）")
    check(dict.search(prefix: "x") == ["xyzzy"], "E14b2 dict prefix 搜尋")
    let dict2 = UserEnglishDict(dir: tmpDir)
    check(dict2.contains("xyzzy"), "E14b3 dict 持久化（重建讀回）")
    dict2.remove("xyzzy")
    check(!dict2.contains("xyzzy"), "E14b4 dict remove")
    dict2.removeAll()
    check(dict2.count == 0, "E14b5 dict removeAll")
    try? FileManager.default.removeItem(atPath: tmpDir)

    // 14c: pref 讀寫（無鍵時 Prefs.swift 的 `as? Bool ?? true` 給預設開）
    YabomishPrefs.englishSuggest = false
    check(YabomishPrefs.englishSuggest == false, "E14c englishSuggest 寫關/讀回")
    YabomishPrefs.englishSuggest = true
    check(YabomishPrefs.englishSuggest == true, "E14c2 englishSuggest 寫開/讀回")

    // 14d: controller 全路徑 — 注入小詞表後走合成按鍵
    EnglishTrie.shared = EnglishTrie(words: ["the", "they", "them", "there"])
    setToggle("shift")
    let (c, m) = newController()
    let t0 = ProcessInfo.processInfo.systemUptime
    _ = c.handleWithNewEngine(flagsEvent(56, [.shift], ts: t0), client: m)
    _ = c.handleWithNewEngine(flagsEvent(56, [], ts: t0 + 0.1), client: m)
    check(c.engine.isEnglishMode, "E14d0 進英文模式")
    _ = c.handleWithNewEngine(keyEvent(17), client: m)  // t
    _ = c.handleWithNewEngine(keyEvent(4), client: m)   // h
    _ = c.handleWithNewEngine(keyEvent(14), client: m)  // e
    check(m.marked == "the", "E14d1 字母累積為 marked 組字")
    _ = c.handleWithNewEngine(keyEvent(18), client: m)  // '1' → 第一候選 "they"
    check(m.inserted.last == "they", "E14d2 數字鍵選候選送出 they")
    check(m.marked.isEmpty, "E14d3 選字後 marked 清空")

    // 14e: Backspace 編輯 + Escape 丟棄
    _ = c.handleWithNewEngine(keyEvent(17), client: m)  // t
    _ = c.handleWithNewEngine(keyEvent(4), client: m)   // h
    _ = c.handleWithNewEngine(keyEvent(51), client: m)  // Backspace → "t"
    check(m.marked == "t", "E14e1 Backspace 刪組字")
    _ = c.handleWithNewEngine(keyEvent(53), client: m)  // Escape 丟棄
    check(m.marked.isEmpty && m.inserted.last != "t", "E14e2 Escape 丟棄不落底")

    // 14f: 大寫跟隨 — 全大寫前綴 → 大寫補全
    _ = c.handleWithNewEngine(keyEvent(17, [.shift]), client: m)  // T
    _ = c.handleWithNewEngine(keyEvent(4, [.shift]), client: m)   // H
    _ = c.handleWithNewEngine(keyEvent(14, [.shift]), client: m)  // E
    check(m.marked == "THE", "E14f1 全大寫前綴")
    _ = c.handleWithNewEngine(keyEvent(18), client: m)            // 選第一候選
    check(m.inserted.last == "THEY", "E14f2 全大寫→大寫補全 THEY")

    // 14g: 首字母大寫 → Capitalized
    _ = c.handleWithNewEngine(keyEvent(17, [.shift]), client: m)  // T
    _ = c.handleWithNewEngine(keyEvent(4), client: m)             // h
    _ = c.handleWithNewEngine(keyEvent(14), client: m)            // e
    _ = c.handleWithNewEngine(keyEvent(18), client: m)
    check(m.inserted.last == "They", "E14g 首大寫→They")

    // 14h: 空白放行先落前綴
    _ = c.handleWithNewEngine(keyEvent(17), client: m)  // t
    _ = c.handleWithNewEngine(keyEvent(4), client: m)   // h
    let consumed = c.handleWithNewEngine(keyEvent(49), client: m) // Space
    check(!consumed && m.inserted.last == "th", "E14h Space 先落前綴再放行")
    check(m.marked.isEmpty, "E14h2 放行後組字清")

    // 14i: 無匹配 ≥3 字母 → "+前綴" 虛候選；選它入字典
    _ = c.handleWithNewEngine(keyEvent(7), client: m)   // x
    _ = c.handleWithNewEngine(keyEvent(16), client: m)  // y
    _ = c.handleWithNewEngine(keyEvent(6), client: m)   // z
    check(m.marked == "xyz", "E14i1 無匹配前綴組字")
    _ = c.handleWithNewEngine(keyEvent(18), client: m)  // '1' → "+xyz"
    check(m.inserted.last == "xyz", "E14i2 選 +xyz 送出")
    // +word 寫進真實使用者字典（AppConstants.sharedDir）——測完清掉不污染
    UserEnglishDict(dir: AppConstants.sharedDir).remove("xyz")

    // 14j: 聯想關閉 → 英文模式字母直放（不組字）
    YabomishPrefs.englishSuggest = false
    let (c2, m2) = newController()
    c2.engine.setEnglishMode(true)
    _ = c2.handleWithNewEngine(keyEvent(17), client: m2)
    check(m2.marked.isEmpty && m2.inserted.last == "t", "E14j 關閉時字母直放")
    YabomishPrefs.englishSuggest = true
}

// ─── E15: 候選窗個性化渲染（與 HUD 共用 toast* 偏好）───
// 實體化 CandidatePanel 走公開 show API,由視圖層級檢驗字型/字色/描邊/背景層。
do {
    let panel = CandidatePanel.shared
    // 存還原值——e2e binary 沒 bundle id,suite 落到 stable,必須全部復原
    let d = YabomishPrefs.defaults
    let savedColorObj = d.object(forKey: "toastTextColor")
    let savedStyle = YabomishPrefs.toastFontStyle
    let savedStroke = YabomishPrefs.toastStroke
    let savedStrokeColor = YabomishPrefs.toastStrokeColor
    let savedHC = YabomishPrefs.highContrast
    let savedPos = YabomishPrefs.panelPosition
    let savedAlpha = YabomishPrefs.fixedAlpha
    let savedVE = YabomishPrefs.visualEffects
    // E15 會把候選窗字色／字體／描邊／位置寫進 stable suite；測試中途失敗或
    // 被中斷時也不能把使用者實際偏好留在測試值（#FF8800／serif／fixed）。
    defer {
        panel.hide()
        if let saved = savedColorObj as? String {
            YabomishPrefs.toastTextColor = saved
        } else {
            d.removeObject(forKey: "toastTextColor")
            YabomishPrefs.postPrefsChanged()
        }
        YabomishPrefs.toastFontStyle = savedStyle
        YabomishPrefs.toastStroke = savedStroke
        YabomishPrefs.toastStrokeColor = savedStrokeColor
        YabomishPrefs.highContrast = savedHC
        YabomishPrefs.panelPosition = savedPos
        YabomishPrefs.fixedAlpha = savedAlpha
        YabomishPrefs.visualEffects = savedVE
        YabomishPrefs.postPrefsChanged()
    }

    func e15Labels() -> [NSTextField] {
        for v in panel.contentView?.subviews ?? [] {
            if let sv = v as? NSStackView {
                return sv.arrangedSubviews.compactMap { $0 as? NSTextField }
            }
        }
        return []
    }
    func e15Backdrop() -> NSView? { panel.contentView?.subviews.first }

    YabomishPrefs.panelPosition = "cursor"
    YabomishPrefs.highContrast = false
    YabomishPrefs.toastFontStyle = "serif"
    YabomishPrefs.toastStroke = false
    YabomishPrefs.toastTextColor = "#FF8800"

    panel.show(candidates: ["蝦", "米", "蟹"], selKeys: ["1", "2", "3"], at: NSPoint(x: 100, y: 500))
    var labs = e15Labels()
    check(labs.count >= 3, "E15a0 游標模式產出標籤列")
    if labs.count >= 3 {
        // 明體解析命中 Songti TC（一般列；labs[0] 為反白列）
        check((labs[1].font?.familyName ?? "").contains("Songti"), "E15a 明體→Songti TC 套用候選")
        // 自訂字色 #FF8800 套用一般列（無描邊時走 textColor）
        let g = labs[1].textColor?.usingColorSpace(.sRGB)?.greenComponent ?? -1
        check(abs(g - 0.533) < 0.02, "E15b 自訂字色套用一般列")
        // 反白列保留系統選取色，不吃自訂色
        check(labs[0].drawsBackground == true, "E15c1 反白列保留底色")
        let hg = labs[0].textColor?.usingColorSpace(.sRGB)?.greenComponent ?? -1
        check(abs(hg - 0.533) >= 0.02, "E15c2 反白列不吃自訂字色")
    }

    // 描邊開啟→屬性字串帶負 strokeWidth＋描邊色
    YabomishPrefs.toastStroke = true
    panel.show(candidates: ["蝦", "米", "蟹"], selKeys: ["1", "2", "3"], at: NSPoint(x: 100, y: 500))
    labs = e15Labels()
    if labs.count >= 3 {
        let attrs = labs[1].attributedStringValue.attributes(at: 0, effectiveRange: nil)
        let sw = (attrs[.strokeWidth] as? NSNumber)?.doubleValue ?? 0
        check(sw == -4.0 && attrs[.strokeColor] is NSColor, "E15d 描邊屬性（負 strokeWidth+描邊色）")
    }

    // 字色鍵未明確設定→走自適應 labelColor（不吃 HUD 白字預設）
    d.removeObject(forKey: "toastTextColor")
    YabomishPrefs.toastStroke = false
    panel.show(candidates: ["蝦", "米", "蟹"], selKeys: ["1", "2", "3"], at: NSPoint(x: 100, y: 500))
    labs = e15Labels()
    if labs.count >= 3 {
        let g = labs[1].textColor?.usingColorSpace(.sRGB)?.greenComponent ?? -1
        check(abs(g - 0.533) >= 0.02, "E15e 未設字色→自適應 labelColor")
    }
    if let saved = savedColorObj as? String {
        YabomishPrefs.toastTextColor = saved  // 走 setter 保持 snapshot 一致
    } else if let saved = savedColorObj {
        d.set(saved, forKey: "toastTextColor")
    }

    // 固定模式：窗體不透明、fixedAlpha 只作用於背景層
    YabomishPrefs.panelPosition = "fixed"
    YabomishPrefs.fixedAlpha = 0.5
    panel.show(candidates: ["蝦", "米", "蟹"], selKeys: ["1", "2", "3"], at: NSPoint(x: 100, y: 500))
    let bgA = e15Backdrop()?.alphaValue ?? -1
    check(abs(bgA - 0.5) < 0.01, "E15f 固定窗 fixedAlpha 只淡背景層")

    // prefsChanged 即時刷新：不重 show 直接改視覺效果→背景層換型。
    // observer 註冊在 .main queue——post 後要泵 runloop 才會執行。
    func e15Pump() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1)) }
    YabomishPrefs.visualEffects = "none"
    DistributedNotificationCenter.default().postNotificationName(
        .init("com.yabomish.prefsChanged"), object: nil, userInfo: nil, deliverImmediately: true)
    e15Pump()
    check(e15Backdrop() is FlatBackdropView, "E15g prefsChanged 即時刷新→純色背景層")

    if #available(macOS 26.0, *) {
        YabomishPrefs.visualEffects = "full"
        DistributedNotificationCenter.default().postNotificationName(
            .init("com.yabomish.prefsChanged"), object: nil, userInfo: nil, deliverImmediately: true)
        e15Pump()
        check(e15Backdrop() is NSGlassEffectView, "E15h full→NSGlassEffectView 背景層")
    }

    // TextStyle 具名字體的 weight 路徑：bold 要求要真的帶 .bold trait
    // （NSFont(name:) 只回常規體，需 symbolicTraits 補——高對比+明體/黑體用得到）
    let serifBold = TextStyle.font(style: "serif", size: 18, weight: .bold)
    check(serifBold.fontDescriptor.symbolicTraits.contains(.bold),
          "E15i1 明體 bold → .bold trait")
    let heitiBold = TextStyle.font(style: "heiti", size: 18, weight: .bold)
    check(heitiBold.fontDescriptor.symbolicTraits.contains(.bold),
          "E15i2 黑體 bold → .bold trait")
    let serifReg = TextStyle.font(style: "serif", size: 18, weight: .regular)
    check(!serifReg.fontDescriptor.symbolicTraits.contains(.bold),
          "E15i3 明體 regular 不帶 .bold")

}

// ─── E16: 組字字碼大小寫顯示（issue #49）───
do {
    let savedCase = YabomishPrefs.composingCodeCase
    let savedPos = YabomishPrefs.panelPosition
    defer {
        YabomishPrefs.composingCodeCase = savedCase
        YabomishPrefs.panelPosition = savedPos
        CandidatePanel.shared.hide()
    }
    // marked text 顯示大寫，engine.composing 仍小寫
    YabomishPrefs.composingCodeCase = "lower"
    let (cLower, mLower) = newController()
    _ = cLower.handleWithNewEngine(keyEvent(0), client: mLower)   // a
    _ = cLower.handleWithNewEngine(keyEvent(11), client: mLower)  // b
    check(mLower.marked == "ab", "E16a 小寫模式 marked text = ab (got \(mLower.marked))")
    check(cLower.engine.composing == "ab", "E16b 內部 composing 維持小寫")

    YabomishPrefs.composingCodeCase = "upper"
    let (cUpper, mUpper) = newController()
    _ = cUpper.handleWithNewEngine(keyEvent(0), client: mUpper)   // a
    _ = cUpper.handleWithNewEngine(keyEvent(11), client: mUpper)  // b
    check(mUpper.marked == "AB", "E16c 大寫模式 marked text = AB (got \(mUpper.marked))")
    check(cUpper.engine.composing == "ab", "E16d 大寫模式內部 composing 仍小寫")

    // 固定窗 [abc] / [ABC] 前綴；英文 engPrefix 不被強制轉大寫
    YabomishPrefs.panelPosition = "fixed"
    let panel = CandidatePanel.shared
    func fixedLabelText() -> String {
        let labels = panel.contentView?.subviews.compactMap { $0 as? NSTextField } ?? []
        return labels.map { $0.attributedStringValue.string.isEmpty ? $0.stringValue : $0.attributedStringValue.string }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }
    panel.setEnglishContent(false)
    YabomishPrefs.composingCodeCase = "lower"
    panel.show(candidates: ["蝦"], selKeys: ["1"], at: NSPoint(x: 100, y: 500),
               composing: "ab", preselectFirst: true, fixedOverride: true)
    check(fixedLabelText().contains("[ab]"), "E16e 固定窗小寫前綴 [ab]")
    YabomishPrefs.composingCodeCase = "upper"
    panel.show(candidates: ["蝦"], selKeys: ["1"], at: NSPoint(x: 100, y: 500),
               composing: "ab", preselectFirst: true, fixedOverride: true)
    check(fixedLabelText().contains("[AB]"), "E16f 固定窗大寫前綴 [AB]")
    panel.setEnglishContent(true)
    panel.show(candidates: ["They"], selKeys: ["1"], at: NSPoint(x: 100, y: 500),
               composing: "Ab", preselectFirst: true, fixedOverride: true)
    check(fixedLabelText().contains("[Ab]"), "E16g 英文 engPrefix 保留實際大小寫")
    panel.setEnglishContent(false)
}

// ─── E17: 英文 Caps Lock abc/ABC HUD 與模式提示開關 ───
do {
    let savedToggle = YabomishPrefs.englishToggleKey
    let savedToast = YabomishPrefs.showActivateToast
    let savedSuggest = YabomishPrefs.englishSuggest
    defer {
        YabomishPrefs.englishToggleKey = savedToggle
        YabomishPrefs.showActivateToast = savedToast
        YabomishPrefs.englishSuggest = savedSuggest
    }
    YabomishPrefs.englishToggleKey = "shift"
    YabomishPrefs.showActivateToast = true
    YabomishPrefs.englishSuggest = false
    let c = RecordingController(server: nil, delegate: nil, client: nil)!
    let m = MockClient()
    c.engine.setEnglishMode(true)
    check(c.hudTexts == ["A"], "E17a 進英文模式顯示 A (got \(c.hudTexts))")
    c.hudTexts.removeAll()

    _ = c.handleWithNewEngine(flagsEvent(57, [.capsLock]), client: m)
    check(c.hudTexts == ["ABC"], "E17b 英文 Caps Lock ON → ABC (got \(c.hudTexts))")
    _ = c.handleWithNewEngine(flagsEvent(57, [.capsLock]), client: m)
    check(c.hudTexts == ["ABC"], "E17c 重複同一狀態不再彈 ABC (got \(c.hudTexts))")
    _ = c.handleWithNewEngine(flagsEvent(57, []), client: m)
    check(c.hudTexts == ["ABC", "abc"], "E17d 英文 Caps Lock OFF → abc (got \(c.hudTexts))")

    c.hudTexts.removeAll()
    _ = c.handleWithNewEngine(flagsEvent(56, [.shift]), client: m)
    check(c.hudTexts.isEmpty, "E17e Shift 按下不彈大小寫提示")

    // Fresh controller：中文模式 Caps Lock 不彈大小寫提示（避免重用 Shift 按住狀態）
    let c2 = RecordingController(server: nil, delegate: nil, client: nil)!
    let m2 = MockClient()
    _ = c2.handleWithNewEngine(flagsEvent(57, [.capsLock]), client: m2)
    check(c2.hudTexts.isEmpty, "E17f 中文模式 Caps Lock 不彈 abc/ABC")

    // englishToggleKey=none：Caps Lock 仍是大寫鎖定，同樣顯示 abc/ABC
    YabomishPrefs.englishToggleKey = "none"
    let c3 = RecordingController(server: nil, delegate: nil, client: nil)!
    let m3 = MockClient()
    c3.engine.setEnglishMode(true)
    c3.hudTexts.removeAll()
    _ = c3.handleWithNewEngine(flagsEvent(57, [.capsLock]), client: m3)
    _ = c3.handleWithNewEngine(flagsEvent(57, []), client: m3)
    check(c3.hudTexts == ["ABC", "abc"], "E17f2 none 模式 Caps ON/OFF 顯示 ABC/abc (got \(c3.hudTexts))")

    // capslock 作為中英切換鍵：不顯示大小寫提示；forceOff 後快取校準（隨之改回 shift 仍會提示）
    YabomishPrefs.englishToggleKey = "capslock"
    let c4 = RecordingController(server: nil, delegate: nil, client: nil)!
    let m4 = MockClient()
    if CapsLockControl.available { CapsLockControl.setLock(true) }
    _ = c4.handleWithNewEngine(flagsEvent(57, [.capsLock]), client: m4)
    check(c4.engine.isEnglishMode, "E17f3 capslock 模式 Caps 切英文")
    check(!c4.hudTexts.contains("ABC") && !c4.hudTexts.contains("abc"),
          "E17f4 capslock 模式不彈大小寫提示 (got \(c4.hudTexts))")
    CapsLockControl.forceOff()
    YabomishPrefs.englishToggleKey = "shift"
    c4.hudTexts.removeAll()
    _ = c4.handleWithNewEngine(flagsEvent(57, [.capsLock]), client: m4)
    check(c4.hudTexts == ["ABC"], "E17f5 forceOff 後改回 shift，首次 Caps ON 顯示 ABC (got \(c4.hudTexts))")

    YabomishPrefs.showActivateToast = false
    c2.hudTexts.removeAll()
    c2.engine.setEnglishMode(true)
    check(c2.hudTexts.isEmpty, "E17g 模式提示關閉→切英文不彈 HUD")
    _ = c2.handleWithNewEngine(flagsEvent(57, []), client: m2)
    check(c2.hudTexts.isEmpty, "E17h 模式提示關閉→Caps 變化不彈 HUD")
    c2.engineDidShowToast("指令回饋")
    check(c2.hudTexts == ["指令回饋"], "E17i 指令回饋不受模式提示開關影響 (got \(c2.hudTexts))")

    // 模式提示關閉時 ,,TO 進入同音字模式也不彈 HUD（指令本身仍生效）
    let c5 = RecordingController(server: nil, delegate: nil, client: nil)!
    let m5 = MockClient()
    for code: UInt16 in [43, 43, 17, 31] {
        _ = c5.handleWithNewEngine(keyEvent(code), client: m5)
    }
    _ = c5.handleWithNewEngine(keyEvent(49), client: m5)
    check(c5.engine.isSameSoundMode, "E17k 模式提示關閉仍可執行 ,,TO")
    check(c5.hudTexts.isEmpty, "E17k2 ,,TO 進入提示受模式提示開關控制 (got \(c5.hudTexts))")

    check(!EnglishCaseHint.shouldEmit(previousCapsLockOn: false, capsLockOn: true,
                                      isEnglishMode: true, capsLockToggles: true),
          "E17j Caps 作為中英切換鍵時不彈大小寫提示")
    c2.engine.setEnglishMode(false)
}

// ─── E18: 中英模式切換緩衝交接（buffer handoff）───
do {
    let savedToggle = YabomishPrefs.englishToggleKey
    let savedSuggest = YabomishPrefs.englishSuggest
    let savedAuto = YabomishPrefs.autoCommit
    let savedToast = YabomishPrefs.showActivateToast
    let defaults = YabomishPrefs.defaults
    let savedAppModeMemory = defaults.object(forKey: "appModeMemory")
    let savedGlobalEnglish = defaults.object(forKey: "globalEnglishMode")
    defer {
        YabomishPrefs.englishToggleKey = savedToggle
        YabomishPrefs.englishSuggest = savedSuggest
        YabomishPrefs.autoCommit = savedAuto
        YabomishPrefs.showActivateToast = savedToast
        if let savedAppModeMemory { defaults.set(savedAppModeMemory, forKey: "appModeMemory") }
        else { defaults.removeObject(forKey: "appModeMemory") }
        if let savedGlobalEnglish { defaults.set(savedGlobalEnglish, forKey: "globalEnglishMode") }
        else { defaults.removeObject(forKey: "globalEnglishMode") }
        CandidatePanel.shared.hide()
    }
    YabomishPrefs.englishToggleKey = "shift"
    YabomishPrefs.englishSuggest = true
    YabomishPrefs.autoCommit = false
    YabomishPrefs.showActivateToast = true

    func quickShift(_ c: RecordingController, _ m: MockClient) {
        let t = ProcessInfo.processInfo.systemUptime
        _ = c.handleWithNewEngine(flagsEvent(56, [.shift], ts: t), client: m)
        _ = c.handleWithNewEngine(flagsEvent(56, [], ts: t + 0.1), client: m)
    }

    // E18a: 中文 CIN 字根 compose 中切英文 → 保留為英文字面，不丟字
    let c1 = RecordingController(server: nil, delegate: nil, client: nil)!
    let m1 = MockClient()
    _ = c1.handleWithNewEngine(keyEvent(0), client: m1)   // a
    _ = c1.handleWithNewEngine(keyEvent(11), client: m1)  // b
    check(m1.marked == "ab", "E18a0 中文組字 marked=ab")
    check(c1.engine.composing == "ab", "E18a0b 中文 engine.composing=ab")
    quickShift(c1, m1)
    check(c1.engine.isEnglishMode, "E18a 中文 compose 中切英文")
    check(m1.inserted.last == "ab", "E18a2 字根交接為英文字面 ab (got \(m1.inserted))")
    check(m1.marked.isEmpty, "E18a3 切換後 marked 清空")
    check(c1.engine.composing.isEmpty, "E18a4 切換後 engine composing 清空")

    // E18b: `,,` 指令 compose 中切英文 → 不把指令字串送進文件
    let c2 = RecordingController(server: nil, delegate: nil, client: nil)!
    let m2 = MockClient()
    for code: UInt16 in [43, 43, 1] { // , , s
        _ = c2.handleWithNewEngine(keyEvent(code), client: m2)
    }
    check(c2.engine.composing.hasPrefix(",,"), "E18b0 ,, 指令 compose")
    quickShift(c2, m2)
    check(c2.engine.isEnglishMode, "E18b 指令 compose 中可切英文")
    check(m2.inserted.isEmpty, "E18b2 不把 ,, 指令字串送進文件 (got \(m2.inserted))")
    check(c2.engine.composing.isEmpty, "E18b3 指令 compose 清空")

    // E18c: 英文聯想 marked prefix → 切中文回填 CIN compose，不直接送出
    // 直接注入 engPrefix/marked，避免螢幕鎖定時 IsSecureEventInputEnabled 讓英文聯想停用。
    let c3 = RecordingController(server: nil, delegate: nil, client: nil)!
    let m3 = MockClient()
    c3.engine.setEnglishMode(true)
    c3.engPrefix = "ab"
    m3.setMarkedText("ab", selectionRange: NSRange(location: 2, length: 0),
                     replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
    check(m3.marked == "ab", "E18c0 英文聯想 marked=ab")
    quickShift(c3, m3)
    check(!c3.engine.isEnglishMode, "E18c 英文 prefix 中切中文")
    check(c3.engine.composing == "ab", "E18c2 prefix 回填中文 compose")
    check(m3.marked == "ab", "E18c3 marked 仍顯示 ab（中文組字）")
    check(m3.inserted.isEmpty, "E18c4 回填不直接送出字面")
    check(c3.engPrefix.isEmpty, "E18c5 英文 prefix 清空")

    // E18d: 英文 prefix 超長 → 保留為英文字面，不默默消失
    let c4 = RecordingController(server: nil, delegate: nil, client: nil)!
    let m4 = MockClient()
    c4.engine.setEnglishMode(true)
    let tooLong = String(repeating: "a", count: max(8, YabomishInputController.cinTable.maxCodeLength + 1))
    c4.engPrefix = tooLong
    c4.transitionEnglishMode(to: false, client: m4)
    check(!c4.engine.isEnglishMode, "E18d 超長 prefix 仍可切中文")
    check(m4.inserted.last == tooLong, "E18d2 超長 prefix 保留為英文字面")
    check(c4.engine.composing.isEmpty, "E18d3 超長 prefix 不投入 composing")
    check(m4.marked.isEmpty, "E18d4 超長 prefix 切換後 marked 清空")

    // E18e: 輸入法選單 steady setValue 切英文也走同一交接
    let c5 = RecordingController(server: nil, delegate: nil, client: nil)!
    let m5 = MockClient()
    _ = c5.handleWithNewEngine(keyEvent(0), client: m5)   // a
    _ = c5.handleWithNewEngine(keyEvent(11), client: m5)  // b
    c5.setValue(devID + ".English", forTag: kTextServiceInputModePropertyTag, client: m5)
    check(c5.engine.isEnglishMode, "E18e 選單 steady setValue 切英文")
    check(m5.inserted.last == "ab", "E18e2 選單切換也交接英文字面")
    check(m5.marked.isEmpty, "E18e3 選單切換標記清空")
}

// ─── E19: Shift+Space 全型模式（空白／數字）───
do {
    let savedToggle = YabomishPrefs.englishToggleKey
    let savedSuggest = YabomishPrefs.englishSuggest
    defer {
        YabomishPrefs.englishToggleKey = savedToggle
        YabomishPrefs.englishSuggest = savedSuggest
        CandidatePanel.shared.hide()
    }
    YabomishPrefs.englishToggleKey = "shift"
    YabomishPrefs.englishSuggest = true
    let c = RecordingController(server: nil, delegate: nil, client: nil)!
    let m = MockClient()
    c.engine.setEnglishMode(false)
    c.fullWidthInputMode = false
    defer { c.fullWidthInputMode = false; c.engine.setEnglishMode(false) }

    _ = c.handleWithNewEngine(keyEvent(18), client: m)   // 1
    check(m.inserted.last == "1", "E19a 半形模式數字維持半形")

    let t = ProcessInfo.processInfo.systemUptime
    _ = c.handleWithNewEngine(flagsEvent(56, [.shift], ts: t), client: m)
    _ = c.handleWithNewEngine(keyEvent(49, [.shift]), client: m)   // Shift+Space
    _ = c.handleWithNewEngine(flagsEvent(56, [], ts: t + 0.1), client: m)
    check(c.fullWidthInputMode, "E19b Shift+Space 進入全型模式")
    check(!c.engine.isEnglishMode, "E19b2 全型切換不誤觸中英切換")

    _ = c.handleWithNewEngine(keyEvent(18), client: m)   // 1
    check(m.inserted.last == "１", "E19c 全型模式數字 → １ (got \(m.inserted.last ?? "nil"))")
    _ = c.handleWithNewEngine(keyEvent(49), client: m)   // Space
    check(m.inserted.last == "\u{3000}", "E19d 全型模式空白 → U+3000")

    _ = c.handleWithNewEngine(flagsEvent(56, [.shift], ts: t + 1), client: m)
    _ = c.handleWithNewEngine(keyEvent(49, [.shift]), client: m)
    _ = c.handleWithNewEngine(flagsEvent(56, [], ts: t + 1.1), client: m)
    check(!c.fullWidthInputMode, "E19e Shift+Space 再按回半形模式")
    _ = c.handleWithNewEngine(keyEvent(19), client: m)   // 2
    check(m.inserted.last == "2", "E19f 回半形後數字 → 2")

    c.engine.setEnglishMode(true)
    c.fullWidthInputMode = true
    _ = c.handleWithNewEngine(keyEvent(20), client: m)   // 3
    check(m.inserted.last == "３", "E19g 英文模式全型數字 → ３")
    _ = c.handleWithNewEngine(keyEvent(49), client: m)
    check(m.inserted.last == "\u{3000}", "E19h 英文模式全型空白 → U+3000")
    _ = c.handleWithNewEngine(keyEvent(0), client: m)   // a
    check(m.inserted.last == "ａ", "E19i 英文模式全型小寫字母 → ａ")
    _ = c.handleWithNewEngine(keyEvent(0, [.shift]), client: m)   // A
    check(m.inserted.last == "Ａ", "E19j 英文模式全型大寫字母 → Ａ")
}

print("\n=== \(passed) passed, \(failed) failed ===")
exit(failed == 0 ? 0 : 1)
