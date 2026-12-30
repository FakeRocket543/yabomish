import Foundation
import CommonCrypto

/// 語料下載：從 GitHub Release 下載語料 zip 並解壓至 Application Support
///
/// 下載網址與預期 SHA-256 改由 Bundle 資源 `corpus_manifest.json` 驅動；
/// 更新語料時以 tools/make_corpus_manifest.py 重新產生清單即可，不必改 Swift。
/// 清單缺失或無法解析時，退回下列硬編碼後備常數。
enum DataDownloader {
    /// 後備常數：manifest 缺失或解析失敗時使用（對應 0.4.15 版語料；release 時隨 manifest 更新）
    static let fallbackURL = "https://github.com/FakeRocket543/yabomish/releases/download/v0.4.15/yabomish-corpus-lite-0.4.15.zip"
    /// 後備常數：Expected SHA-256 of the zip file — update when releasing new data
    static let fallbackSHA256 = "f08ccecad27f61308bc940ee5a41a35ca88ca94b9e78e4bd7c3f56fb94d0b9f1"
    /// 預留值：沿用舊版語意，設為此值時略過 SHA-256 驗證
    private static let shaPlaceholder = "UPDATE_THIS_HASH_ON_RELEASE"

    private struct CorpusManifest: Decodable {
        let version: String?
        let url: String?
        let sha256: String?
        let fileName: String?
        /// corpusVariant == "full" 時使用（全量語料＋專業詞典）；缺漏時退回 lite
        let full: FullEntry?

        struct FullEntry: Decodable {
            let url: String?
            let sha256: String?
        }
    }

    private static let manifest: CorpusManifest? = {
        guard let url = Bundle.main.url(forResource: "corpus_manifest", withExtension: "json") else {
            DebugLog.log("DataDownloader: 找不到 corpus_manifest.json，改用內建後備常數")
            return nil
        }
        guard let data = try? Data(contentsOf: url) else {
            DebugLog.log("DataDownloader: corpus_manifest.json 讀取失敗，改用內建後備常數")
            return nil
        }
        do {
            return try JSONDecoder().decode(CorpusManifest.self, from: data)
        } catch {
            DebugLog.log("DataDownloader: corpus_manifest.json 解析失敗（\(error.localizedDescription)），改用內建後備常數")
            return nil
        }
    }()

    /// 語料 zip 下載網址。url 與 sha256 視為一組：manifest 任一缺漏時整組
    /// 退回後備常數，避免「新網址配舊雜湊」造成下載永久失敗。
    /// corpusVariant == "full"（安裝時選「完整」）且 manifest 有 full 段時用全量語料；
    /// manifest 缺 full 段則退回 lite zip（優雅降級，避免 404 空手而回）。
    // computed 非 static-let:corpusVariant 可在精靈/設定運行時改,
    // static-let 會鎖死首次讀值,升級(lite→full)永遠拿不到全量網址
    static var dataURL: String {
        if YabomishPrefs.corpusVariant == "full",
           let u = manifest?.full?.url, let s = manifest?.full?.sha256, !s.isEmpty {
            return u
        }
        if let u = manifest?.url, let s = manifest?.sha256, !s.isEmpty { return u }
        return fallbackURL
    }
    /// 預期 SHA-256；空字串或預留值代表略過驗證（語意同舊版 UPDATE_THIS_HASH_ON_RELEASE）
    static var expectedSHA256: String {
        // url 僅作存在性檢查(兩者齊全才是有效條目),不用 let 綁定免得警告
        if YabomishPrefs.corpusVariant == "full",
           manifest?.full?.url != nil, let s = manifest?.full?.sha256, !s.isEmpty {
            return s
        }
        if manifest?.url != nil, let s = manifest?.sha256, !s.isEmpty { return s }
        return fallbackSHA256
    }
    /// 語料版本（僅供記錄用）
    static let manifestVersion = manifest?.version ?? "0.3.59"

    static let supportDir = AppConstants.sharedDir
    private static let marker = "bigram.bin"

    /// Exact top-level files shipped by `tools/build_corpus_zips.sh` (lite set).
    private static let allowedCorpusFiles: Set<String> = [
        "bigram.bin", "trigram.bin", "word_ngram.bin", "english_bigram.bin",
        "word_news.bin", "chengyu.bin", "phrases.bin", "ner_phrases.bin",
        "yoji.bin", "emoji_char_map.json", "region_tw.txt", "region_cn.txt",
    ]

    /// Corpus zip entries must be known flat data files. In particular, never let
    /// a downloaded archive overwrite `commands.json`, `ai-endpoints.json`, snippets,
    /// plugin files, or any other user/security configuration.
    static func isAllowedCorpusFile(_ name: String) -> Bool {
        if allowedCorpusFiles.contains(name) { return true }
        guard name.hasPrefix("terms_"), name.hasSuffix(".bin") else { return false }
        let mid = name.dropFirst("terms_".count).dropLast(".bin".count)
        guard !mid.isEmpty else { return false }
        return mid.allSatisfy { c in
            c.isASCII && (c.isLetter || c.isNumber || c == "_")
        }
    }

    /// 下載進行中旗標（含鎖）：activateServer 每次切換視窗都會觸發 ensureData
    private static let downloadLock = NSLock()
    private static var isDownloading = false

    /// 下載是否進行中（呼叫端判斷 toast 用：進行中就不再重複彈「下載中」）。
    static var isDownloadInProgress: Bool {
        downloadLock.lock(); defer { downloadLock.unlock() }
        return isDownloading
    }

    /// 失敗退避（在 downloadLock 內）：連續失敗次數與下次可重試時間（Date）。
    /// Release 尚未發佈等情境回 404 時，不再每切一次視窗就重下＋彈 toast；
    /// 退避 30s 起指數成長、上限 5 分鐘，成功後歸零。行程重啟歸零（可接受）。
    private static var consecutiveFailures = 0
    private static var nextRetryDate: Date? = nil

    /// 目前是否處於退避期（測試／呼叫端查詢用；now 可注入）。
    static var isInBackoff: Bool { backoffRemaining(now: Date()) > 0 }

    /// 距下次可重試的剩餘秒數（0 = 可立即重試）。測試注入用。
    static func backoffRemaining(now: Date) -> TimeInterval {
        downloadLock.lock(); defer { downloadLock.unlock() }
        guard let next = nextRetryDate else { return 0 }
        return max(0, next.timeIntervalSince(now))
    }

    /// 記錄一次失敗並設定下次重試時間（指數退避：30s × 2^(n-1)，上限 300s）。測試注入用。
    static func recordFailure(now: Date = Date()) {
        downloadLock.lock()
        recordFailureLocked(now: now)
        downloadLock.unlock()
    }

    /// 失敗計數＋退避排程（呼叫端須已持有 downloadLock）：30s × 2^(n-1)，上限 300s。
    /// 生產路徑（finish）與測試注入（recordFailure）共用同一份實作，避免兩份公式漂移。
    private static func recordFailureLocked(now: Date) {
        consecutiveFailures += 1
        let exp = min(consecutiveFailures - 1, 4)  // 30, 60, 120, 240, 300(封頂)
        let delay = min(30.0 * pow(2.0, Double(exp)), 300.0)
        nextRetryDate = now.addingTimeInterval(delay)
        DebugLog.log("YabomishIM: 語料下載失敗（第 \(consecutiveFailures) 次），\(Int(delay)) 秒後可重試")
    }

    /// 成功後清除退避狀態。測試注入用。
    static func resetBackoff() {
        downloadLock.lock(); defer { downloadLock.unlock() }
        consecutiveFailures = 0
        nextRetryDate = nil
    }

    /// 測試注入：直接設定退避狀態（模擬退避期）。
    static func setBackoffForTesting(failures: Int, nextRetry: Date?) {
        downloadLock.lock(); defer { downloadLock.unlock() }
        consecutiveFailures = failures
        nextRetryDate = nextRetry
    }

    static var isDataAvailable: Bool {
        // Check App Support first, then bundle Resources
        if FileManager.default.fileExists(atPath: supportDir + "/" + marker) { return true }
        if Bundle.main.path(forResource: "bigram", ofType: "bin") != nil { return true }
        return false
    }

    /// 是否需要(補)下載——純函數版,真值表可測:
    /// none 永假;無語料時 lite/full 皆真;已裝語料僅「期望 full 而已裝非 full」
    /// 為真(升級補差量);full→lite 不動(full superset,多餘檔案無害)。
    static func needsDownload(variant: String, dataAvailable: Bool, downloadedVariant: String) -> Bool {
        if variant == "none" { return false }
        if !dataAvailable { return true }
        return variant == "full" && downloadedVariant != "full"
    }

    /// 讀真實狀態的便捷屬性;controller 呼叫閘的唯一判據——
    /// 不可只用 !isDataAvailable:已裝 lite 時 ensureData 永不觸發,升級成死碼。
    static var needsDownload: Bool {
        needsDownload(
            variant: YabomishPrefs.corpusVariant,
            dataAvailable: isDataAvailable,
            downloadedVariant: inferredDownloadedVariant)
    }

    /// 已裝變體推斷:0.5.4 起下載完成會寫 downloadedCorpusVariant;
    /// 缺鍵(舊版用戶)以 terms_*.bin 存在與否後備推斷——專業詞典僅 full zip 含,
    /// 既有 full 用戶免因缺鍵預設 lite 白重下 100MB。
    private static var inferredDownloadedVariant: String {
        if let v = YabomishPrefs.defaults.string(forKey: "downloadedCorpusVariant") { return v }
        if let files = try? FileManager.default.contentsOfDirectory(atPath: supportDir),
           files.contains(where: { $0.hasPrefix("terms_") && $0.hasSuffix(".bin") }) {
            return "full"
        }
        return "lite"
    }

    /// 串流計算 SHA-256：FileHandle 分段讀取，避免整檔載入記憶體，
    /// 也不受 CC_LONG（32-bit 長度）對超大檔的截斷影響
    private static func sha256(of url: URL) -> String? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        var ctx = CC_SHA256_CTX()
        CC_SHA256_Init(&ctx)
        let chunkSize = 1 << 20
        while true {
            let chunk = fh.readData(ofLength: chunkSize)
            if chunk.isEmpty { break }
            let ok = chunk.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int32 in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return CC_SHA256_Update(&ctx, base, CC_LONG(chunk.count))
            }
            guard ok == 1 else { return nil }
            if chunk.count < chunkSize { break }
        }
        var hash = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CC_SHA256_Final(&hash, &ctx)
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    /// Compare a file's SHA-256 against the pinned manifest value.
    /// Exposed to tests so the rejection path is covered without network I/O.
    static func hashMatches(fileURL: URL, expectedSHA256: String) -> Bool {
        guard let actual = sha256(of: fileURL) else { return false }
        return actual == expectedSHA256
    }

    /// Validate that no zip entry escapes the target directory via path traversal
    static func safeUnzip(zipPath: String, destDir: String) -> Bool {
        // `zipinfo -l` prints an attributes column: "-rwxr-xr-x" for files,
        // "drwxr-xr-x" for dirs, "lrwxr-xr-x" for symlinks. Reject symlinks —
        // classic zip-slip variant: an "l" entry pointing at /etc/... followed
        // by a file entry of the same name makes unzip -o write through it.
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
        proc.arguments = ["-l", zipPath]
        let pipe = Pipe()
        proc.standardOutput = pipe
        do { try proc.run() } catch { return false }
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            DebugLog.log("DataDownloader: zipinfo failed (exit \(proc.terminationStatus))")
            return false
        }
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        // zipinfo -l row: perms ver OS size type-method cmp-size method date time name
        // name = everything after the 9th column (names may contain spaces).
        // Footer rows ("N files, ...") lack a perms-looking first column — skipped.
        for line in output.split(separator: "\n").dropFirst(2) {
            let cols = line.split(separator: " ", omittingEmptySubsequences: true)
            guard cols.count >= 10 else { continue } // header/footer lines
            let perms = cols[0]
            guard perms.count == 10 else { continue }
            let first = perms[perms.startIndex]
            guard first == "-" || first == "l" || first == "d" else { continue }
            let name = cols.dropFirst(9).joined(separator: " ")
            if perms.hasPrefix("l") {
                DebugLog.log("DataDownloader: rejected symlink entry: \(name)")
                return false
            }
            if name.contains("..") || name.hasPrefix("/") || name.contains("\\") {
                DebugLog.log("DataDownloader: rejected unsafe zip entry: \(name)")
                return false
            }
            guard isAllowedCorpusFile(name) else {
                DebugLog.log("DataDownloader: rejected unexpected corpus entry: \(name)")
                return false
            }
        }
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-o", zipPath, "-d", destDir]
        do { try unzip.run() } catch { return false }
        unzip.waitUntilExit()
        return unzip.terminationStatus == 0
    }

    static func ensureData(completion: @escaping (Bool) -> Void) {
        // 單一真值源:與 controller 呼叫閘同款 needsDownload——
        // none 早退;已裝且無升級需求即返;已裝 lite 而期望 full 放行補差量
        if !needsDownload(variant: YabomishPrefs.corpusVariant,
                          dataAvailable: isDataAvailable,
                          downloadedVariant: inferredDownloadedVariant) {
            completion(isDataAvailable); return
        }

        // 防重複下載：activateServer 每次切換視窗都會觸發，下載期間的重入
        // 直接略過（由進行中的下載負責回報）
        downloadLock.lock()
        if isDownloading {
            downloadLock.unlock()
            DebugLog.log("YabomishIM: 語料下載進行中，略過重複觸發")
            completion(false); return
        }
        // 退避期：略過重試（僅記 log，不彈 toast——呼叫端以 isInBackoff 判斷）。
        // isDownloading 尚未設定（上方重入檢查已通過），此為正常路徑，僅回 false。
        if let next = nextRetryDate, next > Date() {
            let remain = Int(next.timeIntervalSince(Date()))
            downloadLock.unlock()  // 必須先解鎖：NSLock 非遞迴，漏解會讓下次 isInBackoff/ensureData 永遠卡住主執行緒
            DebugLog.log("YabomishIM: 語料下載退避中（尚餘 \(remain) 秒），略過重試")
            completion(false); return
        }
        isDownloading = true
        downloadLock.unlock()
        let finish: (Bool) -> Void = { ok in
            downloadLock.lock(); isDownloading = false
            if ok {
                consecutiveFailures = 0; nextRetryDate = nil
            } else {
                recordFailureLocked(now: Date())
            }
            downloadLock.unlock()
            completion(ok)
        }

        DebugLog.log("YabomishIM: 語料不存在（v\(manifestVersion)），開始下載 \(dataURL)")
        guard let url = URL(string: dataURL) else { finish(false); return }

        let task = URLSession.shared.downloadTask(with: url) { tmpURL, response, error in
            guard let tmpURL = tmpURL, error == nil else {
                DebugLog.log("YabomishIM: 下載失敗 — \(error?.localizedDescription ?? "unknown")")
                finish(false)
                return
            }
            // HTTP 檢查：404（Release 未發佈／manifest 指向不存在的資產）等
            // 不可當 zip 繼續驗 SHA——先以 status 排除，訊息不再誤導為「雜湊不符」。
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                DebugLog.log("YabomishIM: 下載 HTTP \(http.statusCode)（\(url.absoluteString)）")
                finish(false)
                return
            }
            let fm = FileManager.default
            do {
                try fm.createDirectory(atPath: supportDir, withIntermediateDirectories: true)
                let zipPath = supportDir + "/data.zip"
                if fm.fileExists(atPath: zipPath) { try fm.removeItem(atPath: zipPath) }
                try fm.moveItem(atPath: tmpURL.path, toPath: zipPath)

                // Integrity check — manifest 的 sha256 為空（或為預留值）時略過，
                // 語意同舊版 UPDATE_THIS_HASH_ON_RELEASE 分支
                if expectedSHA256.isEmpty || expectedSHA256 == shaPlaceholder {
                    DebugLog.log("YabomishIM: 未設定預期 SHA-256，略過完整性驗證")
                } else {
                    guard hashMatches(fileURL: URL(fileURLWithPath: zipPath),
                                      expectedSHA256: expectedSHA256) else {
                        DebugLog.log("YabomishIM: SHA-256 不符或無法計算 expected=\(expectedSHA256)")
                        try? fm.removeItem(atPath: zipPath)
                        finish(false); return
                    }
                }

                // 解壓至同目錄 staging（.staging-<uuid>）：驗證檔案齊全後才逐檔
                // rename 進 supportDir、marker 最後移入。解壓中途死掉只留 staging
                // 殘骸（重試會清掉），不會出現「永久殘缺且無修復路徑」的語料。
                let staging = supportDir + "/.staging-\(UUID().uuidString)"
                try fm.createDirectory(atPath: staging, withIntermediateDirectories: true)
                guard safeUnzip(zipPath: zipPath, destDir: staging) else {
                    DebugLog.log("YabomishIM: 解壓失敗或偵測到不安全路徑")
                    try? fm.removeItem(atPath: zipPath)
                    try? fm.removeItem(atPath: staging)
                    finish(false); return
                }
                guard fm.fileExists(atPath: staging + "/" + marker) else {
                    DebugLog.log("YabomishIM: 語料 zip 缺少 \(marker)")
                    try? fm.removeItem(atPath: zipPath)
                    try? fm.removeItem(atPath: staging)
                    finish(false); return
                }
                // marker 排最後移入：全部就位前 isDataAvailable 維持 false
                let files = ((try? fm.contentsOfDirectory(atPath: staging)) ?? [])
                    .sorted { a, b in
                        if a == marker { return false }
                        if b == marker { return true }
                        return a < b
                    }
                let unexpected = files.filter { !isAllowedCorpusFile($0) }
                guard unexpected.isEmpty else {
                    DebugLog.log("DataDownloader: staging contains unexpected files: \(unexpected.joined(separator: ", "))")
                    try? fm.removeItem(atPath: zipPath)
                    try? fm.removeItem(atPath: staging)
                    finish(false); return
                }
                for f in files {
                    let dst = supportDir + "/" + f
                    if fm.fileExists(atPath: dst) { try fm.removeItem(atPath: dst) }
                    try fm.moveItem(atPath: staging + "/" + f, toPath: dst)
                }
                try? fm.removeItem(atPath: staging)

                try? fm.removeItem(atPath: zipPath)
                // 記錄本次下載的變體:升級偵測(lite→full 補下)的唯一依據;
                // suite 與 YabomishPrefs 同源,直接 standard 即可
                YabomishPrefs.defaults.set(YabomishPrefs.corpusVariant, forKey: "downloadedCorpusVariant")
                DebugLog.log("YabomishIM: 語料下載完成")
                finish(true)
            } catch {
                DebugLog.log("YabomishIM: 語料安裝失敗 — \(error.localizedDescription)")
                // 清掉可能殘留的 staging 目錄
                if let leftovers = try? fm.contentsOfDirectory(atPath: supportDir) {
                    for f in leftovers where f.hasPrefix(".staging-") {
                        try? fm.removeItem(atPath: supportDir + "/" + f)
                    }
                }
                finish(false)
            }
        }
        task.resume()
    }
}
