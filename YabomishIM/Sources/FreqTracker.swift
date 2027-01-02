import Foundation

/// 查字歷史：一筆「用反查模式選字送出」的記錄
///（注音 ,,ZH／同音 ,,TO／拼音 ,,PYS、,,PYT）
struct LookupEntry: Codable, Equatable {
    let mode: String   // "zh" | "to" | "pys" | "pyt"
    let query: String  // 注音（含調）｜同音基準字｜拼音+調
    let char: String
    let code: String   // 嘸蝦米碼，多碼以 / 相連
    let ts: Double
}

/// 字頻學習 façade：背景佇列與排程、記憶體讀取快取、排序與學習邏輯。
/// SQLite 持久化委派 FreqStore；JSON 遷移與 syncFolder／iCloud 同步委派 FreqSync。
final class FreqTracker {
    private let store: FreqStore
    private let sync: FreqSync
    private var recordCount = 0
    private let bgQueue = DispatchQueue(label: "com.yabomish.freq.bg")
    private var pendingFreq: [(String, String)] = []
    private var pendingBigram: [(String, String)] = []
    private let batchSize = 50

    /// In-memory read caches — keystroke queries never touch SQLite or bgQueue.
    /// Mutated on bgQueue only; all access guarded by cacheLock.
    private let cacheLock = NSLock()
    private var freqCache: [String: [String: Int]] = [:]
    private var bigramCache: [String: [String: Int]] = [:]
    private var pinnedCache: [String: [String]] = [:]

    private var prefsObserver: Any?
    private var reloadWorkItem: DispatchWorkItem?
    /// 個人管線閒置重建：送出後 30s 無新記錄才把 pending 批次落盤（解低頻詞卡 pending）。
    /// 單一自排程 work item：record 只 stamp lastRecordAt，item identity 不隨每次 record 重建；
    /// item 觸發時若未滿 30s，按剩餘時間重排自己（見 scheduleIdleRebuildItem）。
    private var idleRebuildWorkItem: DispatchWorkItem?
    private var lastRecordAt: Date?

    init(dir: String? = nil) {
        // SQLite DB always in local App Support (never in iCloud/sync folder —
        // WAL mode is incompatible with cloud sync). `dir` override for tests.
        let dir = dir ?? AppConstants.sharedDir
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let store = FreqStore(path: dir + "/freq.db")
        self.store = store
        self.sync = FreqSync(store: store)
        self.sync.migrateFromJSON(dir: dir, reloadCaches: { self.loadAllCaches() })
        // Also check syncFolder for legacy freq.json to migrate
        if let syncFolder = YabomishPrefs.syncFolder,
           syncFolder != dir,
           FileManager.default.fileExists(atPath: syncFolder + "/freq.json") {
            self.sync.migrateFromJSON(dir: syncFolder, reloadCaches: { self.loadAllCaches() })
        }
        #if os(macOS)
        prefsObserver = DistributedNotificationCenter.default().addObserver(
            forName: .init("com.yabomish.prefsChanged"), object: nil, queue: .main
        ) { [weak self] _ in self?.scheduleReloadPinned() }
        #endif
        bgQueue.sync { loadAllCaches() }
    }

    /// 去抖 0.5 秒：偏好連續變更（如拖曳字級滑桿）只觸發一次全量快取重載
    private func scheduleReloadPinned() {
        reloadWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.reloadPinned() }
        reloadWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    deinit {
        idleRebuildWorkItem?.cancel()
        #if os(macOS)
        if let prefsObserver {
            DistributedNotificationCenter.default().removeObserver(prefsObserver)
        }
        #endif
    }

    /// Load freq/bigram/pinned into memory caches. Must run on bgQueue (or during init before concurrent access).
    private func loadAllCaches() {
        let snapshot = store.loadCacheSnapshot()
        cacheLock.lock()
        freqCache = snapshot.freq
        bigramCache = snapshot.bigram
        pinnedCache = snapshot.pinned
        cacheLock.unlock()
    }

    /// Cached counts for a code/prev key — O(1) dict lookup, no SQLite, no queue hop.
    private func cachedFreq(_ key: String) -> [String: Int] {
        cacheLock.lock(); defer { cacheLock.unlock() }
        return freqCache[key] ?? [:]
    }

    private func cachedBigram(_ key: String) -> [String: Int] {
        cacheLock.lock(); defer { cacheLock.unlock() }
        return bigramCache[key] ?? [:]
    }

    // MARK: - Record

    /// 學習靜音：macOS Secure Event Input 啟用期間由 controller 設 true，
    /// 即使使用者放行密碼欄位輸入，字頻／n-gram／查字歷史也不落庫。
    var suppressRecording = false

    func record(code: String, char: String) {
        guard !suppressRecording else { return }
        scheduleIdleRebuild()
        // Cache updates synchronously (read-your-writes on the typing thread);
        // SQLite persistence stays batched on bgQueue.
        cacheLock.lock()
        freqCache[code, default: [:]][char, default: 0] += 1
        cacheLock.unlock()
        bgQueue.async { [weak self] in
            guard let self else { return }
            self.pendingFreq.append((code, char))
            self.recordCount += 1
            if self.pendingFreq.count >= self.batchSize { self.flushFreq() }
            if self.recordCount >= 500 { self.recordCount = 0; self.decayOnQueue(factor: 0.9) }
        }
    }

    func recordBigram(prev: String, char: String) {
        guard !suppressRecording, !prev.isEmpty else { return }
        scheduleIdleRebuild()
        cacheLock.lock()
        bigramCache[prev, default: [:]][char, default: 0] += 1
        cacheLock.unlock()
        bgQueue.async { [weak self] in
            guard let self else { return }
            self.pendingBigram.append((prev, char))
            if self.pendingBigram.count >= self.batchSize { self.flushBigram() }
        }
    }

    func recordTrigram(prev2: String, prev1: String, char: String) {
        guard !suppressRecording, !prev2.isEmpty, !prev1.isEmpty else { return }
        scheduleIdleRebuild()
        let key = prev2 + "|" + prev1
        cacheLock.lock()
        bigramCache[key, default: [:]][char, default: 0] += 1
        cacheLock.unlock()
        bgQueue.async { [weak self] in
            guard let self else { return }
            self.pendingBigram.append((key, char))
            if self.pendingBigram.count >= self.batchSize { self.flushBigram() }
        }
    }

    /// Must be called on bgQueue
    private func flushFreq() {
        guard !pendingFreq.isEmpty else { return }
        store.persistFreq(pendingFreq)
        pendingFreq.removeAll(keepingCapacity: true)
    }

    /// Must be called on bgQueue
    private func flushBigram() {
        guard !pendingBigram.isEmpty else { return }
        store.persistBigram(pendingBigram)
        pendingBigram.removeAll(keepingCapacity: true)
    }

    /// 閒置重建排程（30s debounce）：pending 超過批次門檻會在 record 時直接 flush；
    /// 此排程保證低頻個人詞（<50 筆）也在閒置後落盤。
    /// record 只 stamp 時間；已有排程中的 item 不取消、不重建。
    private func scheduleIdleRebuild() {
        lastRecordAt = Date()
        scheduleIdleRebuildItem(after: 30)
    }

    /// 建立（或沿用已排程的）閒置 item；item 自行判斷是否已閒置滿 30s，未滿則重排剩餘時間。
    private func scheduleIdleRebuildItem(after delay: TimeInterval) {
        guard idleRebuildWorkItem == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.idleRebuildWorkItem = nil
            guard let last = self.lastRecordAt else { return }
            let elapsed = Date().timeIntervalSince(last)
            if elapsed >= 30 {
                self.lastRecordAt = nil
                self.bgQueue.async { [weak self] in
                    guard let self else { return }
                    self.flushFreq(); self.flushBigram()
                }
            } else {
                self.scheduleIdleRebuildItem(after: 30 - elapsed)
            }
        }
        idleRebuildWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func flushAll() {
        idleRebuildWorkItem?.cancel(); idleRebuildWorkItem = nil; lastRecordAt = nil
        bgQueue.sync { flushFreq(); flushBigram() }
    }

    // MARK: - Query (pure in-memory; no SQLite, no queue hop)

    func sorted(_ candidates: [String], forCode code: String,
                applyPins: Bool = true) -> [String] {
        if code.hasPrefix(",") { return candidates }
        let pinned = applyPins ? cachedPinnedCharTexts(code) : nil
        let counts = cachedFreq(code)
        var result: [String]
        if !counts.isEmpty {
            result = candidates.sorted { (counts[$0] ?? 0) > (counts[$1] ?? 0) }
        } else {
            result = candidates
        }
        guard let pinned, !pinned.isEmpty else { return result }
        let pinSet = Set(pinned)
        let rest = result.filter { !pinSet.contains($0) }
        let front = pinned.filter { result.contains($0) }
        return front + rest
    }

    func sortedWithContext(_ candidates: [String], forCode code: String, prev: String,
                           applyPins: Bool = true) -> [String] {
        if code.hasPrefix(",") { return candidates }
        guard !prev.isEmpty else {
            return sorted(candidates, forCode: code, applyPins: applyPins)
        }
        let pinned = applyPins ? cachedPinnedCharTexts(code) : nil
        let uni = cachedFreq(code)
        let bi = cachedBigram(prev)
        var result: [String]
        if uni.isEmpty && bi.isEmpty {
            result = candidates
        } else {
            let uniT = max(1.0, Double(uni.values.reduce(0, +)))
            let biT = max(1.0, Double(bi.values.reduce(0, +)))
            let biCount = bi.count
            let total = biCount + candidates.count
            let alpha: Double = total < 100 ? 0.4 : Double(candidates.count) / Double(total)
            var scores: [String: Double] = [:]
            for c in candidates {
                if let b = bi[c] {
                    scores[c] = Double(b) / biT
                } else {
                    scores[c] = alpha * Double(uni[c] ?? 0) / uniT
                }
            }
            result = candidates.sorted { (scores[$0] ?? 0) > (scores[$1] ?? 0) }
        }
        guard let pinned, !pinned.isEmpty else { return result }
        let pinSet = Set(pinned)
        let rest = result.filter { !pinSet.contains($0) }
        let front = pinned.filter { result.contains($0) }
        return front + rest
    }

    /// Top N learned bigram suggestions for a given prev char
    func topBigrams(prev: String, limit: Int = 3) -> [String] {
        guard !prev.isEmpty else { return [] }
        let counts = cachedBigram(prev)
        guard !counts.isEmpty else { return [] }
        return counts.sorted { $0.value > $1.value }.prefix(limit).map { $0.key }
    }

    /// Reorder suggestion candidates by bigram frequency (learned from user selections)
    /// Stable: only moves candidates with recorded bigram to front; rest keep original order.
    func bigramBoost(prev: String, candidates: [String]) -> [String] {
        guard !prev.isEmpty else { return candidates }
        let counts = cachedBigram(prev)
        guard !counts.isEmpty else { return candidates }
        var boosted = candidates.filter { counts[$0] != nil }.sorted { (counts[$0] ?? 0) > (counts[$1] ?? 0) }
        let rest = candidates.filter { counts[$0] == nil }
        boosted.append(contentsOf: rest)
        return boosted
    }

    // MARK: - Pinned order

    /// Reload pinned cache from DB (called when prefs change from external app).
    /// 以非同步重載，prefs 變更永不阻塞打字執行緒（短暫讀到舊快取可接受）。
    func reloadPinned() {
        bgQueue.async { [weak self] in self?.loadAllCaches() }
    }

    private func cachedPinned(_ code: String) -> [String]? {
        cacheLock.lock(); defer { cacheLock.unlock() }
        return pinnedCache[code]
    }

    /// Pinned entries normalized as typed candidate keys (`char:字`, `word:詞`).
    /// Legacy `freq.db` rows stored bare chars; those migrate to `.char` keys here.
    func pinnedKeys(forCode code: String) -> [String]? {
        guard let raw = cachedPinned(code), !raw.isEmpty else { return nil }
        return raw.map { CandidateKey.normalizePin($0) }
    }

    /// Character-only projection of pinned entries for legacy callers.
    private func cachedPinnedCharTexts(_ code: String) -> [String]? {
        guard let keys = pinnedKeys(forCode: code) else { return nil }
        let chars = keys.compactMap { key -> String? in
            guard let parsed = CandidateKey.parse(key), parsed.kind == .char else { return nil }
            return parsed.text
        }
        return chars.isEmpty ? nil : chars
    }

    /// Set pinned order for a code using typed candidate keys (kind+text).
    /// Order is explicit user intent and may mix `.char` and `.word` targets.
    func pin(code: String, keys: [String]) {
        guard !suppressRecording else { return }
        let normalized = keys.map { CandidateKey.normalizePin($0) }
        bgQueue.sync {
            guard store.setPinned(code: code, chars: normalized) else { return }
            cacheLock.lock()
            pinnedCache[code] = normalized
            cacheLock.unlock()
        }
    }

    /// Legacy API: pin CIN characters. Stored as `.char` keys for migration.
    func pin(code: String, chars: [String]) {
        pin(code: code, keys: chars.map { CandidateKey.char($0) })
    }

    /// Remove pinned order for a code.
    func unpin(code: String) {
        bgQueue.sync {
            guard store.removePinned(code: code) else { return }
            cacheLock.lock()
            pinnedCache.removeValue(forKey: code)
            cacheLock.unlock()
        }
    }

    /// Get pinned target texts for a code (from cache). Kept for legacy callers:
    /// bare char pins return their chars; typed pins return their target text.
    func pinnedChars(forCode code: String) -> [String]? {
        guard let raw = cachedPinned(code) else { return nil }
        return raw.map { CandidateKey.text($0) }
    }

    // MARK: - Lookup history（查字歷史）

    /// Record one reverse-lookup selection. Lookups are rare (a few per day):
    /// no pending batch, direct insert on bgQueue + prune to cap.
    func recordLookup(mode: String, query: String, char: String, code: String) {
        guard !suppressRecording else { return }
        let entry = LookupEntry(mode: mode, query: query, char: char, code: code,
                                ts: Date().timeIntervalSince1970)
        bgQueue.async { [weak self] in
            self?.store.insertLookup(entry)
        }
    }

    /// Most recent lookups, newest first.
    func recentLookups(limit: Int = 20) -> [LookupEntry] {
        bgQueue.sync { store.recentLookups(limit: limit) }
    }

    /// Clear all lookup history (`,,RH`). Independent from `reset()` (`,,RS` 只清字頻).
    func clearLookups() {
        bgQueue.sync { store.clearLookups() }
    }

    // MARK: - Maintenance (all run on bgQueue; flush first so cache reload sees final DB state)

    /// Thread-safe entry: runs the decay on bgQueue.
    func decay(factor: Double = 0.9) {
        bgQueue.sync { decayOnQueue(factor: factor) }
    }

    /// Must run on bgQueue (record's 500-count trigger calls this directly,
    /// avoiding the queue.sync deadlock of calling decay() from inside the queue).
    private func decayOnQueue(factor: Double) {
        flushFreq(); flushBigram()
        store.decay(factor: factor)
        loadAllCaches()
    }

    func reset() {
        idleRebuildWorkItem?.cancel(); idleRebuildWorkItem = nil; lastRecordAt = nil
        bgQueue.sync {
            pendingFreq.removeAll(keepingCapacity: true)
            pendingBigram.removeAll(keepingCapacity: true)
            store.resetLearning()
            recordCount = 0
            cacheLock.lock()
            freqCache.removeAll(keepingCapacity: true)
            bigramCache.removeAll(keepingCapacity: true)
            cacheLock.unlock()
        }
    }

    func saveIfNeeded() {
        // SQLite WAL auto-flushes; kept for API compat
    }

    func deferredMerge() {
        bgQueue.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            self.flushFreq(); self.flushBigram() // persist pending before export/import
            #if os(iOS)
            guard MemoryBudget.canAfford(5) else { return }
            self.sync.mergeFromiCloud(reloadCaches: { self.loadAllCaches() })
            #else
            self.sync.syncViaSyncFolder(reloadCaches: { self.loadAllCaches() })
            #endif
        }
    }
}
