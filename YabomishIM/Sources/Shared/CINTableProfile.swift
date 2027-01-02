import Foundation

/// One selectable CIN table. Only table metadata lives here; no table content is
/// bundled. Boshiamy keeps the legacy `liu.cin` path; new profiles use their own
/// filenames under the same Application Support directory.
struct CINTableProfile: Equatable {
    let id: String
    let displayName: String
    let detail: String
    let cinFileName: String
    let binFileName: String
    /// Characters that can be typed as CIN code keys (in addition to profile rules).
    var composeKeys: Set<Character> = Set("abcdefghijklmnopqrstuvwxyz")
    /// Two-character command prefix (e.g. `,,` Boshiamy/Cangjie, `[[` Array30).
    var commandLeader: String = ",,"
    /// Whether digits can extend a code when the table actually defines that extension (Array30 w+digit).
    var allowsDigitCompose: Bool = false
    /// Whether VRSF letters may select candidate #2–#5 instead of acting as table roots.
    var allowsVRSFSelection: Bool = true

    static let boshiamyID = "boshiamy"
    static let defaultID = boshiamyID

    static let boshiamy = CINTableProfile(
        id: boshiamyID,
        displayName: "嘸蝦米",
        detail: "官方 liu.cin（使用者自備）",
        cinFileName: "liu.cin",
        binFileName: "liu.bin"
    )

    static let cangjie3 = CINTableProfile(
        id: "cangjie3",
        displayName: "倉頡三代",
        detail: "三代／Cangjie3-Plus 規則字表（使用者自備）",
        cinFileName: "cangjie3.cin",
        binFileName: "cangjie3.bin"
    )

    static let cangjie5 = CINTableProfile(
        id: "cangjie5",
        displayName: "倉頡五代",
        detail: "五代／Cangjie5 規則字表（使用者自備）",
        cinFileName: "cangjie5.cin",
        binFileName: "cangjie5.bin"
    )

    static let cangjieQuick = CINTableProfile(
        id: "cangjieQuick",
        displayName: "倉頡速成",
        detail: "速成／簡易（首尾兩碼；使用者自備）",
        cinFileName: "cangjie-quick.cin",
        binFileName: "cangjie-quick.bin"
    )

    static let array30 = CINTableProfile(
        id: "array30",
        displayName: "行列30",
        detail: "行列30／gcin ar30 字表（使用者自備；30 字根鍵＋w+數字延伸碼）",
        cinFileName: "array30.cin",
        binFileName: "array30.bin",
        composeKeys: Set("abcdefghijklmnopqrstuvwxyz,.;/"),
        commandLeader: "[[",
        allowsDigitCompose: true,
        allowsVRSFSelection: false
    )

    static let dayi = CINTableProfile(
        id: "dayi",
        displayName: "大易",
        detail: "大易／gcin dayi 字表（使用者自備；40 組字根含 0–9 與標點、非數字選字鍵）",
        cinFileName: "dayi.cin",
        binFileName: "dayi.bin",
        composeKeys: Set("abcdefghijklmnopqrstuvwxyz0123456789;,./[]\\`-'="),
        commandLeader: "~~",
        allowsDigitCompose: false,
        allowsVRSFSelection: false
    )

    static let all: [CINTableProfile] = [.boshiamy, .cangjie3, .cangjie5, .cangjieQuick, .array30, .dayi]

    static let activeFileName = "active_cin_table.txt"

    static func profile(id: String) -> CINTableProfile? {
        all.first { $0.id == id }
    }

    static func activeID(baseDir: String) -> String {
        let path = baseDir + "/" + activeFileName
        guard let raw = try? String(contentsOfFile: path, encoding: .utf8) else { return defaultID }
        let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return profile(id: id) != nil ? id : defaultID
    }

    static func activeProfile(baseDir: String) -> CINTableProfile {
        profile(id: activeID(baseDir: baseDir)) ?? .boshiamy
    }

    @discardableResult
    static func setActiveID(_ id: String, baseDir: String) -> Bool {
        guard profile(id: id) != nil else { return false }
        let fm = FileManager.default
        do {
            try fm.createDirectory(atPath: baseDir, withIntermediateDirectories: true)
            let path = baseDir + "/" + activeFileName
            try (id + "\n").write(toFile: path, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
            return true
        } catch {
            return false
        }
    }

    func cinPath(baseDir: String) -> String { baseDir + "/" + cinFileName }
    func binPath(baseDir: String) -> String { baseDir + "/" + binFileName }

    func isInstalled(baseDir: String) -> Bool {
        let fm = FileManager.default
        for p in [cinPath(baseDir: baseDir), binPath(baseDir: baseDir)] where fm.fileExists(atPath: p) {
            if let size = (try? fm.attributesOfItem(atPath: p)[.size] as? NSNumber)?.int64Value, size > 0 {
                return true
            }
        }
        return false
    }
}

enum CINTableStorageError: LocalizedError {
    case commandLeaderConflict(displayName: String, leader: String, code: String)

    var errorDescription: String? {
        switch self {
        case .commandLeaderConflict(let displayName, let leader, let code):
            return "字表有字碼「\(code)」使用命令前綴字元「\(leader.prefix(1))」，與\(displayName)命令前綴「\(leader)」衝突；為避免無法輸入，未匯入此字表。"
        }
    }
}

enum CINTableStorage {
    /// Path for the active table under `baseDir`. Legacy Boshiamy fallback
    /// (`~/Library/YabomishIM/liu.cin`) is handled by the IM target only.
    static func cinPath(for profile: CINTableProfile, baseDir: String) -> String {
        profile.cinPath(baseDir: baseDir)
    }

    static func binPath(for profile: CINTableProfile, baseDir: String) -> String {
        profile.binPath(baseDir: baseDir)
    }

    /// Reject tables whose `%chardef` uses the profile's command-leader first
    /// character (e.g. Dayi `~~` vs a code containing `~`). Legacy `,,` profiles
    /// are exempt to keep existing Boshiamy/Cangjie tables importable.
    static func validateCINForProfile(srcURL: URL, profile: CINTableProfile) throws {
        guard profile.commandLeader != ",,", let first = profile.commandLeader.first else { return }
        guard let fh = FileHandle(forReadingAtPath: srcURL.path) else { return }
        defer { try? fh.close() }
        var leftover = Data()
        var inChardef = false
        var bytes = 0
        let maxBytes: UInt64 = 100_000_000
        func checkLine(_ raw: Data) throws {
            let line = String(decoding: raw, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { return }
            if line == "%chardef begin" { inChardef = true; return }
            if line == "%chardef end" { inChardef = false; return }
            guard inChardef else { return }
            let firstToken = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
            guard !firstToken.isEmpty else { return }
            let code = firstToken.lowercased()
            if code.contains(first) {
                throw CINTableStorageError.commandLeaderConflict(displayName: profile.displayName,
                                                                 leader: profile.commandLeader,
                                                                 code: code)
            }
        }
        while bytes < Int(maxBytes) {
            let chunk = (try? fh.read(upToCount: 64 * 1024)) ?? Data()
            if chunk.isEmpty { break }
            bytes += chunk.count
            leftover.append(chunk)
            while let nl = leftover.firstIndex(of: 0x0A) {
                let lineData = leftover.subdata(in: leftover.startIndex..<nl)
                leftover.removeSubrange(leftover.startIndex...nl)
                try checkLine(lineData)
            }
        }
        if !leftover.isEmpty { try checkLine(leftover) }
    }

    /// Copy an imported .cin into the profile's own path and invalidate its
    /// compiled bin. Boshiamy goes to liu.cin; Cangjie profiles never overwrite it.
    static func importCIN(from src: URL, profile: CINTableProfile, baseDir: String) throws {
        try validateCINForProfile(srcURL: src, profile: profile)
        let fm = FileManager.default
        try fm.createDirectory(atPath: baseDir, withIntermediateDirectories: true)
        let dest = profile.cinPath(baseDir: baseDir)
        let tmp = dest + ".tmp-" + UUID().uuidString.prefix(8)
        defer { try? fm.removeItem(atPath: tmp) }
        try fm.copyItem(atPath: src.path, toPath: tmp)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp)
        if fm.fileExists(atPath: dest) {
            _ = try fm.replaceItemAt(URL(fileURLWithPath: dest), withItemAt: URL(fileURLWithPath: tmp))
        } else {
            try fm.moveItem(atPath: tmp, toPath: dest)
        }
        try? fm.removeItem(atPath: profile.binPath(baseDir: baseDir))
        try? fm.removeItem(atPath: dest + ".cache")
    }
}
