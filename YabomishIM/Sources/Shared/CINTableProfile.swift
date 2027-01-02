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
    static let commandLeaderFileName = "command_leaders.json"
    static let selectableCommandLeaders = ["[[", "]]", "~~", "||", "##"]

    static func supportsCommandLeaderOverride(_ profile: CINTableProfile) -> Bool {
        profile.id == "array30" || profile.id == "dayi"
    }

    static func availableCommandLeaders(for profile: CINTableProfile) -> [String] {
        var list = selectableCommandLeaders
        if !list.contains(profile.commandLeader) { list.insert(profile.commandLeader, at: 0) }
        return list
    }

    static func isValidCommandLeader(_ leader: String) -> Bool {
        let chars = Array(leader)
        guard chars.count == 2, chars[0] == chars[1], let c = chars.first else { return false }
        return c.isASCII && !c.isWhitespace && !c.isNewline && !c.isLetter && !c.isNumber
    }

    private static func commandLeaderPath(baseDir: String) -> String {
        baseDir + "/" + commandLeaderFileName
    }

    static func commandLeaderOverrides(baseDir: String) -> [String: String] {
        let path = commandLeaderPath(baseDir: baseDir)
        guard let data = FileManager.default.contents(atPath: path),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return dict.filter { $0.key == "array30" || $0.key == "dayi" }
            .filter { isValidCommandLeader($0.value) }
    }

    static func commandLeaderOverride(profileID: String, baseDir: String) -> String? {
        commandLeaderOverrides(baseDir: baseDir)[profileID]
    }

    /// Set/clear a per-profile command leader override (`,,` profiles rejected).
    /// Validates candidate form and scans an installed .cin for first-char conflicts.
    static func setCommandLeaderOverride(_ leader: String?, profileID: String,
                                         baseDir: String) throws {
        guard let profile = profile(id: profileID) else { return }
        guard supportsCommandLeaderOverride(profile) else {
            throw CINTableStorageError.leaderOverrideUnsupported(displayName: profile.displayName,
                                                                  leader: leader ?? "")
        }
        var overrides = commandLeaderOverrides(baseDir: baseDir)
        if let leader, leader != profile.commandLeader {
            guard isValidCommandLeader(leader) else {
                throw CINTableStorageError.leaderOverrideUnsupported(displayName: profile.displayName,
                                                                      leader: leader)
            }
            let cin = profile.cinPath(baseDir: baseDir)
            if FileManager.default.fileExists(atPath: cin) {
                let conflicts = try CINTableStorage.commandLeaderConflictCodes(
                    srcURL: URL(fileURLWithPath: cin), leader: leader)
                if !conflicts.isEmpty {
                    throw CINTableStorageError.commandLeaderConflict(
                        displayName: profile.displayName, leader: leader, codes: conflicts)
                }
            }
            overrides[profileID] = leader
        } else {
            overrides.removeValue(forKey: profileID)
        }
        let fm = FileManager.default
        try fm.createDirectory(atPath: baseDir, withIntermediateDirectories: true)
        let path = commandLeaderPath(baseDir: baseDir)
        let data = try JSONEncoder().encode(overrides)
        let tmp = path + ".tmp-" + UUID().uuidString.prefix(8)
        defer { try? fm.removeItem(atPath: tmp) }
        try data.write(to: URL(fileURLWithPath: tmp))
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp)
        if fm.fileExists(atPath: path) {
            _ = try fm.replaceItemAt(URL(fileURLWithPath: path), withItemAt: URL(fileURLWithPath: tmp))
        } else {
            try fm.moveItem(atPath: tmp, toPath: path)
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
    }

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
    case commandLeaderConflict(displayName: String, leader: String, codes: [String])
    case leaderOverrideUnsupported(displayName: String, leader: String)

    var errorDescription: String? {
        switch self {
        case .commandLeaderConflict(let displayName, let leader, let codes):
            let examples = codes.prefix(5).joined(separator: "、")
            let suffix = codes.count > 5 ? "…" : ""
            return "字表有 \(codes.count) 個字碼使用命令前綴字元「\(leader.prefix(1))」（例：\(examples)\(suffix)），與\(displayName)命令前綴「\(leader)」衝突；為避免無法輸入，未匯入此字表。"
        case .leaderOverrideUnsupported(let displayName, let leader):
            return "\(displayName)不支援變更命令前綴「\(leader)」；嘸蝦米／倉頡固定使用 ,,。"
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

    /// Scan `%chardef` codes using the command leader's first character.
    /// Returns unique offending codes in file order (bounded).
    static func commandLeaderConflictCodes(srcURL: URL, leader: String) throws -> [String] {
        guard leader != ",,", leader.count == 2, let first = leader.first else { return [] }
        guard let fh = FileHandle(forReadingAtPath: srcURL.path) else { return [] }
        defer { try? fh.close() }
        var leftover = Data()
        var inChardef = false
        var bytes = 0
        let maxBytes: UInt64 = 100_000_000
        var codes: [String] = []
        var seen = Set<String>()
        func checkLine(_ raw: Data) {
            let line = String(decoding: raw, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { return }
            if line == "%chardef begin" { inChardef = true; return }
            if line == "%chardef end" { inChardef = false; return }
            guard inChardef, codes.count < 64 else { return }
            let firstToken = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
            let code = firstToken.lowercased()
            if !code.isEmpty, code.contains(first), seen.insert(code).inserted {
                codes.append(code)
            }
        }
        while bytes < Int(maxBytes) && codes.count < 64 {
            let chunk = (try? fh.read(upToCount: 64 * 1024)) ?? Data()
            if chunk.isEmpty { break }
            bytes += chunk.count
            leftover.append(chunk)
            while let nl = leftover.firstIndex(of: 0x0A) {
                let lineData = leftover.subdata(in: leftover.startIndex..<nl)
                leftover.removeSubrange(leftover.startIndex...nl)
                checkLine(lineData)
            }
        }
        if !leftover.isEmpty { checkLine(leftover) }
        return codes
    }

    /// Reject tables whose `%chardef` uses the profile's command-leader first
    /// character (e.g. Dayi `~~` vs a code containing `~`). Legacy `,,` profiles
    /// are exempt to keep existing Boshiamy/Cangjie tables importable.
    static func validateCINForProfile(srcURL: URL, profile: CINTableProfile) throws {
        let conflicts = try commandLeaderConflictCodes(srcURL: srcURL, leader: profile.commandLeader)
        if let first = conflicts.first {
            throw CINTableStorageError.commandLeaderConflict(
                displayName: profile.displayName, leader: profile.commandLeader, codes: conflicts)
        }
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
