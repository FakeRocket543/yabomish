import Foundation

/// JSON migration plus syncFolder / iCloud import-export for FreqTracker.
/// All store access runs on `FreqTracker`'s background queue (or during init before
/// concurrent access); `reloadCaches` keeps the tracker's in-memory caches fresh after imports.
final class FreqSync {
    private struct JSONStorage: Codable {
        let freq: [String: [String: Int]]
        let bigram: [String: [String: Int]]?
        let lookups: [LookupEntry]?  // optional → 舊檔（無查字歷史）可解碼
    }

    private let store: FreqStore

    init(store: FreqStore) {
        self.store = store
    }

    // MARK: - Migration from JSON

    func migrateFromJSON(dir: String, reloadCaches: () -> Void) {
        let jsonPath = dir + "/freq.json"
        guard FileManager.default.fileExists(atPath: jsonPath) else { return }
        let data: Data
        do { data = try Data(contentsOf: URL(fileURLWithPath: jsonPath)) }
        catch { DebugLog.log("FreqTracker migrateFromJSON read: \(error.localizedDescription)"); return }
        // Backup first
        let backup = dir + "/freq.json.bak"
        if !FileManager.default.fileExists(atPath: backup) {
            // 保險副本失敗不中止遷移（解碼失敗時原檔照樣保留,雙重保險），但必須留痕。
            do { try FileManager.default.copyItem(atPath: jsonPath, toPath: backup) }
            catch { DebugLog.log("FreqTracker migrateFromJSON backup: \(error.localizedDescription)") }
        }
        do {
            let s = try JSONDecoder().decode(JSONStorage.self, from: data)
            importJSON(s, reloadCaches: reloadCaches)
            try? FileManager.default.removeItem(atPath: jsonPath)
        } catch {
            do {
                let legacyFreq = try JSONDecoder().decode([String: [String: Int]].self, from: data)
                importJSON(JSONStorage(freq: legacyFreq, bigram: nil, lookups: nil), reloadCaches: reloadCaches)
                try? FileManager.default.removeItem(atPath: jsonPath)
            } catch { DebugLog.log("FreqTracker migrateFromJSON decode: \(error.localizedDescription)") }
        }
    }

    /// Runs during init or on bgQueue; reloads caches so imports are visible.
    private func importJSON(_ s: JSONStorage, reloadCaches: () -> Void) {
        store.withTransaction {
            for (code, counts) in s.freq {
                for (char, n) in counts { store.upsertMaxFreq(code: code, char: char, n: n) }
            }
            if let bg = s.bigram {
                for (prev, counts) in bg {
                    for (char, n) in counts { store.upsertMaxBigram(prev: prev, char: char, n: n) }
                }
            }
            if let lookups = s.lookups, !lookups.isEmpty {
                // 單調合併：五元組去重後 append（同事件跨裝置不重複、不互刪）
                let local = Set(store.allLookups().map { "\($0.ts)|\($0.mode)|\($0.query)|\($0.char)|\($0.code)" })
                for e in lookups where !local.contains("\(e.ts)|\(e.mode)|\(e.query)|\(e.char)|\(e.code)") {
                    store.insertLookup(e)
                }
            }
        }
        reloadCaches()
    }

    // MARK: - macOS Sync via syncFolder

    #if os(macOS)
    func syncViaSyncFolder(reloadCaches: () -> Void) {
        guard let dir = YabomishPrefs.syncFolder,
              FileManager.default.fileExists(atPath: dir) else { return }
        let jsonPath = dir + "/freq.json"
        // Import remote changes
        if FileManager.default.fileExists(atPath: jsonPath) {
            do {
                let data = try Data(contentsOf: URL(fileURLWithPath: jsonPath))
                do {
                    let remote = try JSONDecoder().decode(JSONStorage.self, from: data)
                    importJSON(remote, reloadCaches: reloadCaches)
                } catch { DebugLog.log("FreqTracker syncViaSyncFolder decode: \(error.localizedDescription)") }
            } catch { DebugLog.log("FreqTracker syncViaSyncFolder read: \(error.localizedDescription)") }
        }
        // Export local state
        exportToJSON(path: jsonPath)
    }

    private func exportToJSON(path: String) {
        let counts = store.exportCounts()
        let storage = JSONStorage(freq: counts.freq, bigram: counts.bigram, lookups: store.allLookups())
        do {
            let data = try JSONEncoder().encode(storage)
            do { try data.write(to: URL(fileURLWithPath: path), options: .atomic) }
            catch { DebugLog.log("FreqTracker exportToJSON write: \(error.localizedDescription)") }
        } catch { DebugLog.log("FreqTracker exportToJSON encode: \(error.localizedDescription)") }
    }
    #endif

    // MARK: - iCloud Sync

    #if os(iOS)
    private static var iCloudFreqURL: URL? {
        FileManager.default.url(forUbiquityContainerIdentifier: nil)?
            .appendingPathComponent("Documents/freq.json")
    }

    func mergeFromiCloud(reloadCaches: () -> Void) {
        guard let url = Self.iCloudFreqURL else { return }
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { DebugLog.log("FreqTracker mergeFromiCloud read: \(error.localizedDescription)"); return }
        do {
            let remote = try JSONDecoder().decode(JSONStorage.self, from: data)
            importJSON(remote, reloadCaches: reloadCaches)
        } catch { DebugLog.log("FreqTracker mergeFromiCloud decode: \(error.localizedDescription)") }
    }
    #endif
}
