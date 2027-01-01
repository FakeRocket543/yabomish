import Cocoa
import InputMethodKit

// Session／模式網域（選單、偏好程式、輸入模式同步、啟停、CIN 匯入入口）。
// 狀態屬性留在主檔（extension 不能宣告 stored instance property），此處只放流程。
extension YabomishInputController {

    // MARK: - Session

    override func menu() -> NSMenu! {
        let menu = NSMenu()
        #if MINIMAL
        // nano 選單(variant-matrix im-menu:nano=custom):MINIMAL 設定程式+自給切換項
        // 編譯期分岔取代舊 runtime bundle-id 字串偵測——變體是編譯事實,不是字串猜測
        let prefsItem = NSMenuItem(title: "偏好設定⋯", action: #selector(openPrefs), keyEquivalent: "")
        prefsItem.target = self
        menu.addItem(prefsItem)
        menu.addItem(.separator())
        let importItem = NSMenuItem(title: "匯入字表⋯", action: #selector(importTableFromMenu), keyEquivalent: "")
        importItem.target = self
        menu.addItem(importItem)
        menu.addItem(.separator())
        let convItem = NSMenuItem(title: "輸出簡體中文", action: #selector(toggleOutputSimplified), keyEquivalent: "")
        convItem.target = self
        convItem.state = YabomishPrefs.outputSimplified ? .on : .off
        menu.addItem(convItem)
        let autoItem = NSMenuItem(title: "自動送字", action: #selector(toggleAutoCommit), keyEquivalent: "")
        autoItem.target = self
        autoItem.state = YabomishPrefs.autoCommit ? .on : .off
        menu.addItem(autoItem)
        menu.addItem(.separator())
        // 發現性提示:候選窗右鍵選單(字級/透明度/對齊/固定↔跟隨)雙模式通用但無任何
        // 可見入口——使用者回報「什麼都不能調」。灰階資訊項是零行為風險的導引。
        let hintItem = NSMenuItem(title: "右鍵點候選窗:字級·位置調整", action: nil, keyEquivalent: "")
        hintItem.isEnabled = false
        menu.addItem(hintItem)
        #else
        let prefsItem = NSMenuItem(title: "偏好設定⋯", action: #selector(openPrefs), keyEquivalent: "")
        prefsItem.target = self
        menu.addItem(prefsItem)
        #endif
        return menu
    }

    #if MINIMAL
    @objc private func importTableFromMenu() {
        Self.promptImportCIN()
    }

    @objc private func toggleOutputSimplified() {
        YabomishPrefs.outputSimplified = !YabomishPrefs.outputSimplified
        YabomishPrefs.postPrefsChanged()
        showModeToast(YabomishPrefs.outputSimplified ? "輸出：簡體" : "輸出：繁體")
    }

    @objc private func toggleAutoCommit() {
        YabomishPrefs.autoCommit = !YabomishPrefs.autoCommit
        YabomishPrefs.postPrefsChanged()
        showModeToast(YabomishPrefs.autoCommit ? "自動送字：開" : "自動送字：關")
    }
    #endif

    @objc private func openPrefs() {
        // 依 bundle ID 選偏好程式：dev 變體開 ~/Applications/YabomishDevPrefs.app
        //（寫 dev suite），stable 開 /Applications/YabomishPrefs.app。
        // 寫錯 suite 的話 IM 的偏好快照永遠看不到（這就是「調了沒反應」）。
        // 追查「設定程式不定時自行跳出」：每次觸發都記呼叫鏈——
        // 若是 ,,P 誤觸會看到引擎 dispatch 幀；若是選單則是 IMK 幀。
        let frames = Thread.callStackSymbols.suffix(14).joined(separator: " | ")
        DebugLog.log("YabomishIM: openPrefs triggered — \(frames)")
        #if MINIMAL
        // nano 設定程式:MINIMAL 編譯變體+wrapper 以 -prefsSuite 指向 nano suite。
        // 使用者層安裝(與 dev 同模式),不存在則提示先跑 yabomish.sh。
        let appPath = NSHomeDirectory() + "/Applications/YabomishNanoPrefs.app"
        #else
        // nano 必然是 MINIMAL 編譯——非 MINIMAL binary 不可能是 nano,無需 runtime 判斷
        let isDev = (Bundle.main.bundleIdentifier ?? "").contains("Dev")
        let appPath = isDev
            ? NSHomeDirectory() + "/Applications/YabomishDevPrefs.app"
            : "/Applications/YabomishPrefs.app"
        #endif
        guard FileManager.default.fileExists(atPath: appPath) else {
            let a = NSAlert()
            a.messageText = "找不到設定程式"
            a.informativeText = "請執行 yabomish.sh 安裝 \((appPath as NSString).lastPathComponent)。"
            a.runModal()
            return
        }
        // 從輸入法（背景 LSUIElement 行程）啟動 App，NSWorkspace.openApplication
        // 在某些 App（如 Ghostty）下無法前景化。改用 `open` 指令走
        // LaunchServices，可靠地觸發 applicationShouldHandleReopen →
        // NSApp.activate(ignoringOtherApps: true)。
        let proc = Process()
        proc.launchPath = "/usr/bin/open"
        proc.arguments = [appPath]
        try? proc.run()
    }

    /// engine `,,P` → 與選單「偏好設定⋯」共用 openPrefs() 的 dev/stable 判斷。
    func engineDidOpenPrefs() { openPrefs() }

    /// InputModeID（同時是該 mode 的 TISInputSourceID），與
    /// Info.plist 的 ComponentInputModeDict/tsInputModeListKey 對應；
    /// 切換透過 kTextServiceInputModePropertyTag 通知系統目前模式。
    /// 注意：menu bar 圖示代表整體 Input Source，不會因此切換（issue #50）。
    private static let inputModeIDChinese = Bundle.main.bundleIdentifier ?? "com.yabomishim.inputmethod.YabomishIM"
    private static let inputModeIDEnglish = (Bundle.main.bundleIdentifier ?? "com.yabomishim.inputmethod.YabomishIM") + ".English"

    /// 依引擎目前的中/英狀態設定系統 input mode（只同步系統輸入模式狀態，
    /// 不改變 menu bar 圖示；中英提示由中央 HUD 負責，issue #50）。
    /// engine 是 per-client（controller 實例），此 property 亦 per-client。
    func applyInputModeIcon(client: NSObjectProtocol & IMKTextInput) {
        let modeID = engine.isEnglishMode ? Self.inputModeIDEnglish : Self.inputModeIDChinese
        DebugLog.log("YabomishIM: applyInputModeIcon -> \(modeID) client=\(type(of: client))")
        lastPushedModeID = modeID
        super.setValue(modeID, forTag: kTextServiceInputModePropertyTag, client: client)
        DebugLog.log("YabomishIM: applyInputModeIcon done")
    }

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        _ = Self.inputSourceObserver
        SoundEffectPlayer.shared.refreshEnabledState()
        let targetLayout = "com.apple.keylayout.ABC"
        activationModeWindow = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.activationModeWindow = false
        }
        if let client = sender as? (NSObjectProtocol & IMKTextInput) {
            client.overrideKeyboard(withKeyboardNamed: targetLayout)
            resolveInputModeOnActivation(client: client)
            // 啟用當下呼叫 overrideKeyboard 經常被 IMK 忽略（尤其 Globe/Fn 切過來）；
            // 延遲重送一次，確保鍵盤佈局真的換成 ABC 而非沿用前一個來源（如 AZERTY）。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak client] in
                client?.overrideKeyboard(withKeyboardNamed: targetLayout)
            }
        }
        syncCapsLockCaseState()
        if Self.cinTable.isEmpty && !CINImportCoordinator.hasPromptedImport {
            CINImportCoordinator.hasPromptedImport = true
            #if MINIMAL
            panel.showGuide("尚未匯入字表 — 輸入法選單 → 匯入字表⋯")
            #else
            panel.showGuide("尚未匯入字表 — 右鍵狀態列圖示 → 偏好設定 → 匯入字表")
            #endif
            DispatchQueue.main.async { Self.promptImportCIN() }
        }
        let fromOtherIM = !Self.yabomishWasActive
        Self.yabomishWasActive = true
        if fromOtherIM {
            DispatchQueue.global(qos: .userInitiated).async {
                #if !MINIMAL
                // nano 無語料(離線承諾)——warmup 整組剔除,不付載入成本
                _ = WikiCorpus.shared
                _ = BigramSuggest.shared
                // variant-matrix zhuyin-input: nano 無注音/拼音/同音字,不付三份 JSON 解析成本。
                ZhuyinLookup.shared.preheat()
                #endif
                _ = Self.cinTable.shortestCodesTable
            }
        }
        Self.activeSession = self
        translationCoordinator.sessionChanged()
        ocrCoordinator.sessionChanged()
        // 新 session 啟用：bump 靜態 gen 作廢其他 session 的在途 AFM，並清本實例快取
        // （re-arm 建議不得跨 app 存活到下一個 session）。
        invalidateAFMSession()
        panel.onCandidateSelected = { [weak self] text in
            guard let self else { return }
            if self.engine.isEnglishMode, !self.engCandidates.isEmpty,
               let client = self.engineClient ?? self.client() {
                self.selectEnglishCandidate(text, client: client)
                return
            }
            let idx = self.candidateIndex(of: text)
            self.engine.selectCandidate(at: idx)
        }
        // 蝦米詞快拼（3–5 碼詞快拼，含補碼 HHHHT/HHHT）偏好／詞碼表可能剛在設定程式變更；共用簽章快取，未變不重讀。
        engine.reloadWordQuickFromPrefs()
        // Reset engine state for new session
        engine.handleEscape()
        engine.clearCandidates()
        resetEnglishSuggestState()
        // 語境列握手（Prefs app → IM）：ContextBar 套用語境時先寫暫態鍵
        // "pendingInputMode" 再廣播 prefsChanged，refreshSnapshot() 已把該鍵
        // 讀走（讀後即移除）；於此消費（讀後即清），比照 ,,X<code> 套用輸入模式。
        // 點語境 chip 必先使 Prefs app 取得焦點（本 session 已 deactivate），
        // 故暫態值的消費點即下次 activateServer。
        #if !MINIMAL
        // variant-matrix input-modes-7: 語境列握手消費點亦屬模式切換家族,nano 編譯期剔除。
        if let mode = YabomishPrefs.pendingInputMode {
            YabomishPrefs.pendingInputMode = nil
            engine.switchToMode(mode)
        }
        #endif
        ModeIndicatorController.shared.update(englishMode: engine.isEnglishMode,
                                              fullWidthMode: fullWidthInputMode, sourceSelected: true)
        if fromOtherIM {
            showModeHint(engine.currentModeLabel)
        }
        if CINImportCoordinator.showFirstUseTip {
            CINImportCoordinator.showFirstUseTip = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.showModeToast("空白鍵送字 ｜ \(self?.toggleKeyDisplay ?? "Shift") 切英文 ｜ ,,H 說明")
            }
        }
        #if !MINIMAL
        // 網路版（dl）安裝：首次啟用自動下載語料。完成後即時重載，不需重啟輸入法。
        // 失敗時靜默（僅記錄），下次啟用自動重試；離線時打字／查碼不受影響。
        if DataDownloader.needsDownload && !DataDownloader.isInBackoff && !DataDownloader.isDownloadInProgress {
            showModeToast("下載聯想語料中…")
            DataDownloader.ensureData { [weak self] ok in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    guard ok else {
                        DebugLog.log("YabomishIM: 語料尚未下載，聯想/重排功能停用")
                        return
                    }
                    self.engine.reloadSuggestionCorpus()
                    self.showModeToast("聯想語料就緒")
                }
            }
        }
        #endif
    }

    /// 系統經此交付 input mode。來源有三,必須分級（log 實證 activation 推送後
    /// 系統還會再交付,三者行為不可混同）：
    /// 1. 推送回聲（值==lastPushedModeID）→ 純噪音,不採用不記憶。
    /// 2. 啟用窗口內的系統狀態交付 → 非使用者意圖:reset 政策無視(政策優先,
    ///    否則強制的模式會被交付翻回、政策形同虛設);remember 且記憶已命中
    ///    同樣無視(記憶優先);remember 無記憶時採用但不記憶。
    /// 3. 穩態下的變更 → 使用者選單明示:採用並寫入 per-app 記憶。
    override func setValue(_ value: Any!, forTag tag: Int, client sender: Any!) {
        if tag == kTextServiceInputModePropertyTag {
            DebugLog.log("YabomishIM: setValue inputMode <- \(String(describing: value))")
            if let modeID = value as? String {
                let isEcho = (modeID == lastPushedModeID)
                if isEcho {
                    DebugLog.log("YabomishIM: inputMode 交付為推送回聲,略過")
                } else if activationModeWindow {
                    let policy = YabomishPrefs.inputModePolicy
                    if policy != "remember" {
                        DebugLog.log("YabomishIM: 啟用交付 \(modeID) 被 \(policy) 政策覆蓋,不採用")
                    } else if activationMemoryHit {
                        DebugLog.log("YabomishIM: 啟用交付 \(modeID) 不敵 per-app 記憶,不採用")
                    } else {
                        resetEnglishSuggest(client: sender as? (NSObjectProtocol & IMKTextInput))
                        engine.setEnglishMode(modeID == Self.inputModeIDEnglish)
                    }
                } else {
                    let targetEnglish = modeID == Self.inputModeIDEnglish
                    transitionEnglishMode(to: targetEnglish,
                                          client: sender as? (NSObjectProtocol & IMKTextInput))
                    if let client = sender as? (NSObjectProtocol & IMKTextInput),
                       let bid = client.bundleIdentifier() {
                        YabomishPrefs.recordEnglishMode(bundleID: bid, english: targetEnglish)
                    }
                }
            }
            syncCapsLockCaseState()
            ModeIndicatorController.shared.update(englishMode: engine.isEnglishMode, fullWidthMode: fullWidthInputMode)
            }
            super.setValue(value, forTag: tag, client: sender)
    }

    override func deactivateServer(_ sender: Any!) {
        isDeactivating = true
        defer { isDeactivating = false }
        guard Self.activeSession === self else {
            // 過期 session：共享面板與 activeSession 一概不碰（引擎狀態由
            // 下次 activateServer 重置），但仍要清掉自己 client 殘留的組字
            // 底線，否則原 app 畫面留著未確認的底線組字。
            if let client = sender as? (NSObjectProtocol & IMKTextInput),
               !engine.composing.isEmpty || !engPrefix.isEmpty {
                client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                     replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            }
            // 過期 session 同樣清本實例 AFM（不 bump gen：遲到的 deactivate 不得誤殺
            // 新 session 在途 completion；本 session 結果由 activeSession 守衛擋下）。
            invalidateAFMSession(bumpGen: false)
            resetEnglishSuggestState()
            super.deactivateServer(sender)
            return
        }
        if let client = sender as? (NSObjectProtocol & IMKTextInput) {
            if engine.isZhuyinMode || engine.isPinyinMode {
                if engine.isZhuyinMode { engine.exitZhuyinMode() }
                if engine.isPinyinMode { engine.exitPinyinMode() }
                client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                     replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            } else if !engine.composing.isEmpty || !engPrefix.isEmpty {
                // 切換視窗／輸入法時丟棄組字（多數 IM 慣例：未確認的字不代送）。
                // 舊行為有候選時以空白鍵代送第一候選，使用者切個視窗字就憑空落底文。
                engine.handleEscape()
                client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                     replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            }
        }
        invalidateAFMSession()  // AFM 跨 session 清理：bump gen 作廢在途工作、清本實例快取與會話語境（不落盤）
        #if !MINIMAL
        llmGeneration += 1   // 切 app → 丟棄進行中的 LLM 結果
        #endif
        translationCoordinator.sessionChanged()
        ocrCoordinator.sessionChanged()
        HUDToastPresenter.shared.dismissStatusToast()  // 進度 HUD 不跨 app session 殘留
        resetEnglishSuggestState()
        panel.avoidanceCaretRect = nil  // 插入點矩形是 session 物件——跨 session 留存會讓下次迴避拿他 app 的座標誤判
        cancelSuggestDismiss()
        panel.hide()
        Self.freqTracker.flushAll()
        Self.activeSession = nil
        ModeIndicatorController.shared.sessionEnded()
        super.deactivateServer(sender)
    }

    // MARK: - 啟用時模式解析（inputModePolicy 四檔）

    /// 啟用時依 inputModePolicy 決定目標模式再推送；取代舊版無條件盲推
    /// （fresh controller 引擎初始中文,盲推會在系統交付前洗掉使用者的選單 English 選擇）。
    /// remember：per-app 記憶表是唯一事實來源,【每次】啟用都按 bundle-id 重查——
    /// 不依賴 controller 實例留存（macOS 對實例生命週期無保證：重建/共用皆可能,
    /// 舊版「引擎態即記憶」在實例未留存時永遠讀不到回程中文記憶,英文持續侵權）。
    /// 無記憶時：系統現行 mode(valueForTag 可讀時) → 回落中文。
    /// reset 兩檔：強制。global(#31)：全域鍵最後切換者贏,無記錄落中文。
    private func resolveInputModeOnActivation(client: NSObjectProtocol & IMKTextInput) {
        let policy = YabomishPrefs.inputModePolicy
        let targetEnglish: Bool
        activationMemoryHit = false
        switch policy {
        case "resetEnglish":
            targetEnglish = true
        case "resetChinese":
            targetEnglish = false
        case "global":
            // 全域共用(issue #31):最後切換者贏。鍵無記錄時落中文,與新機行為一致。
            targetEnglish = YabomishPrefs.readGlobalEnglishMode()
        default: // remember
            if let bid = client.bundleIdentifier(),
               let remembered = YabomishPrefs.rememberedEnglishMode(bundleID: bid) {
                targetEnglish = remembered
                activationMemoryHit = true
                DebugLog.log("YabomishIM: 模式記憶命中 \(bid) english=\(remembered)")
            } else if let systemEnglish = readSystemInputModeEnglish(client: client) {
                targetEnglish = systemEnglish
            } else {
                targetEnglish = false
            }
        }
        if engine.isEnglishMode != targetEnglish {
            engine.setEnglishMode(targetEnglish)
        }
        applyInputModeIcon(client: client)
    }

    /// 讀系統現行 input mode（valueForTag 是 setValue 的對稱讀取器;可讀性未文件化,
    /// 讀到非預期型別或 nil 一律回 nil 走回落,不影響主線）。
    private func readSystemInputModeEnglish(client: NSObjectProtocol & IMKTextInput) -> Bool? {
        guard let modeID = value(forTag: kTextServiceInputModePropertyTag, client: client) as? String else {
            return nil
        }
        return modeID == Self.inputModeIDEnglish
    }

    // MARK: - CIN Import (delegates to CINImportCoordinator)

    static func promptImportCIN() { CINImportCoordinator.promptImportCIN() }
    static func reloadTable() {
        CINImportCoordinator.reloadTable()
        activeSession?.engine.reloadWordQuickFromPrefs()
    }
    static func reloadWordQuickSettings() {
        activeSession?.engine.reloadWordQuickFromPrefs()
    }
    static func importCIN(from url: URL, attachedTo window: NSWindow?) {
        CINImportCoordinator.importCIN(from: url, attachedTo: window)
    }
    static func importCIN(attachedTo window: NSWindow? = nil) {
        CINImportCoordinator.importCIN(attachedTo: window)
    }
}
