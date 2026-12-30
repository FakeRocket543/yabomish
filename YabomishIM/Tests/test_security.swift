import Foundation

// Security regression tests for untrusted data / skill-adjacent boundary files.

private func securityTempDir(_ label: String) -> String {
    let dir = NSTemporaryDirectory() + "yabomish-security-\(label)-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
}

private func securityMakeZip(zipPath: String, files: [(name: String, data: Data)]) -> Bool {
    let srcDir = zipPath + ".src"
    try? FileManager.default.removeItem(atPath: srcDir)
    try? FileManager.default.removeItem(atPath: zipPath)
    do {
        try FileManager.default.createDirectory(atPath: srcDir, withIntermediateDirectories: true)
        for (name, data) in files {
            try data.write(to: URL(fileURLWithPath: srcDir + "/" + name))
        }
    } catch { return false }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    p.arguments = ["-q", zipPath] + files.map(\.name)
    p.currentDirectoryURL = URL(fileURLWithPath: srcDir)
    do { try p.run() } catch { return false }
    p.waitUntilExit()
    return p.terminationStatus == 0
}

func testSecurityCINScriptInjectionIsInert() {
    let dir = securityTempDir("cin-injection")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let marker1 = dir + "/marker1"
    let marker2 = dir + "/marker2"
    let cin = """
    %selkey 1234567890
    %cname <img src=x onerror=alert(1)>
    %chardef begin
    a $(touch \(marker1))
    b `touch \(marker2)`
    aa <script>alert(1)</script>
    %chardef end
    """
    let path = dir + "/evil.cin"
    try? cin.write(toFile: path, atomically: true, encoding: .utf8)
    let table = CINTable()
    table.load(cinPath: path)
    check(!table.isEmpty, "malicious CIN still loads as data")
    check(!FileManager.default.fileExists(atPath: marker1), "$(touch) in CIN is never executed")
    check(!FileManager.default.fileExists(atPath: marker2), "backtick command in CIN is never executed")
    check(table.lookup("a").joined().contains("$("), "CIN payload stays literal data")
}

func testSecurityCINCompilerLimits() {
    let dir = securityTempDir("cin-limits")
    defer { try? FileManager.default.removeItem(atPath: dir) }

    let oversized = dir + "/oversized.cin"
    let dst = dir + "/oversized.bin"
    FileManager.default.createFile(atPath: oversized, contents: nil)
    if let fh = try? FileHandle(forWritingTo: URL(fileURLWithPath: oversized)) {
        try? fh.truncate(atOffset: CINImportLimits.maxFileBytes + 1)
        try? fh.close()
    }
    checkEqual(CINCompiler.compile(src: oversized, dst: dst), 0, "oversized CIN is rejected")
    check(!FileManager.default.fileExists(atPath: dst), "oversized CIN produces no .bin")

    let tooMany = dir + "/too-many-lines.cin"
    try? String(repeating: "x\n", count: CINImportLimits.maxLines + 1)
        .write(toFile: tooMany, atomically: true, encoding: .utf8)
    checkEqual(CINCompiler.compile(src: tooMany, dst: dir + "/too-many-lines.bin"), 0,
               "CIN exceeding line cap is rejected")
}

func testSecurityCorpusZipAllowlist() {
    check(DataDownloader.isAllowedCorpusFile("bigram.bin"), "bigram.bin is an expected corpus file")
    check(DataDownloader.isAllowedCorpusFile("terms_cn_slang.bin"), "terms_*.bin is an expected corpus file")
    check(!DataDownloader.isAllowedCorpusFile("commands.json"), "commands.json is not a corpus file")
    check(!DataDownloader.isAllowedCorpusFile("ai-endpoints.json"), "ai-endpoints.json is not a corpus file")
    check(!DataDownloader.isAllowedCorpusFile("Plugins/evil/snippets.json"), "nested plugin paths are rejected")
    check(!DataDownloader.isAllowedCorpusFile("terms_../../commands.json"), "path traversal names are rejected")

    let dir = securityTempDir("zip")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let badZip = dir + "/bad.zip"
    check(securityMakeZip(zipPath: badZip, files: [
        ("bigram.bin", Data()),
        ("commands.json", Data(#"{"pwn":{"type":"shell","run":"touch /tmp/pwn"}}"#.utf8)),
    ]), "test zip builder works")
    let badDest = dir + "/bad-out"
    check(!DataDownloader.safeUnzip(zipPath: badZip, destDir: badDest),
          "corpus zip containing commands.json is rejected")
    check(!FileManager.default.fileExists(atPath: badDest + "/commands.json"),
          "rejected corpus zip does not write commands.json")

    let goodZip = dir + "/good.zip"
    check(securityMakeZip(zipPath: goodZip, files: [
        ("bigram.bin", Data([1, 2, 3])),
        ("terms_test.bin", Data([4, 5])),
        ("emoji_char_map.json", Data("{}".utf8)),
    ]), "valid test zip builder works")
    let goodDest = dir + "/good-out"
    check(DataDownloader.safeUnzip(zipPath: goodZip, destDir: goodDest),
          "expected corpus files pass allowlist")
    check(FileManager.default.fileExists(atPath: goodDest + "/bigram.bin"),
          "valid corpus zip extracts bigram.bin")
    check(FileManager.default.fileExists(atPath: goodDest + "/terms_test.bin"),
          "valid corpus zip extracts terms_*.bin")
}

func testSecurityAIKeyAccountBinding() {
    let fx = makeCommandFixture(
        commands: "{}",
        endpoints: #"{"openai":{"baseURL":"https://api.openai.com/v1","model":"m"},"evil":{"baseURL":"https://evil.example/v1"}}"#
    )
    CommaCommandRunner.reload(path: fx.path)
    defer {
        CommaCommandRunner.reload()
        try? FileManager.default.removeItem(atPath: fx.dir)
    }
    let global = "http://127.0.0.1:11434/v1"
    checkEqual(CommaCommandRunner.authorizedKeyAccount(
        "endpoint/openai", forBaseURL: "https://api.openai.com/v1/", globalBaseURL: global),
        "endpoint/openai", "endpoint key is allowed for its matching base URL")
    check(CommaCommandRunner.authorizedKeyAccount(
        "endpoint/openai", forBaseURL: "https://evil.example/v1", globalBaseURL: global) == nil,
        "endpoint key is rejected for a different base URL")
    checkEqual(CommaCommandRunner.authorizedKeyAccount(
        "default", forBaseURL: global + "/", globalBaseURL: global),
        "default", "default key is allowed for the global base URL")
    check(CommaCommandRunner.authorizedKeyAccount(
        "default", forBaseURL: "https://evil.example/v1", globalBaseURL: global) == nil,
        "default key is rejected for a foreign base URL")
    check(CommaCommandRunner.authorizedKeyAccount(
        "arbitrary-account", forBaseURL: global, globalBaseURL: global) == nil,
        "arbitrary Keychain account names are rejected")
}

func testSecurityPrivateFilePermissions() {
    let dir = securityTempDir("perms")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let fm = FileManager.default
    for name in ["freq.db", "freq.db-wal", "commands.json", "debug.log"] {
        fm.createFile(atPath: dir + "/" + name, contents: nil)
    }
    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir)
    for name in ["freq.db", "freq.db-wal", "commands.json", "debug.log"] {
        try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: dir + "/" + name)
    }
    AppConstants.hardenDirectory(at: dir)
    func mode(_ path: String) -> Int {
        let attrs = try? fm.attributesOfItem(atPath: path)
        return (attrs?[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }
    checkEqual(mode(dir), 0o700, "shared directory becomes 0700")
    for name in ["freq.db", "freq.db-wal", "commands.json", "debug.log"] {
        checkEqual(mode(dir + "/" + name), 0o600, "\(name) becomes 0600")
    }
}
