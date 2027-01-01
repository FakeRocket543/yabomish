// ACP host handshake POC for issue #103.
// Usage: xcrun swiftc -parse-as-library -target arm64-apple-macos14.0 tools/acp_host_poc.swift -o /tmp/acp_poc && /tmp/acp_poc [agent --mode acp]
// Default agent: /Users/fl/.local/bin/omp --mode acp. Sends only initialize and exits; no prompt/session/auth is executed.
import Foundation
import LocalAuthentication

@main
struct ACPProbe {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        let exe = args.first ?? "/Users/fl/.local/bin/omp"
        let agentArgs = args.count > 1 ? Array(args.dropFirst()) : ["--mode", "acp"]
        guard FileManager.default.isExecutableFile(atPath: exe) else {
            print("agent executable not found: \(exe)")
            return
        }
        let ctx = LAContext()
        var err: NSError?
        let bio = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
        let bioType = ctx.biometryType.rawValue
        let deviceAuth = ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err)
        print("LocalAuthentication biometric=\(bio) type=\(bioType) deviceOwnerAuthentication=\(deviceAuth)")

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: exe)
        proc.arguments = agentArgs
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        proc.standardInput = stdin
        proc.standardOutput = stdout
        proc.standardError = stderr
        do { try proc.run() } catch { print("spawn failed: \(error)"); return }
        defer { if proc.isRunning { proc.terminate() } }

        let request: [String: Any] = [
            "jsonrpc": "2.0", "id": 1, "method": "initialize",
            "params": [
                "protocolVersion": 1,
                "clientCapabilities": [:] as [String: Any],
                "clientInfo": ["name": "yabomish-acp-poc", "version": "0.0.1"],
            ],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: request),
              var line = String(data: data, encoding: .utf8) else { print("encode failed"); return }
        line += "\n"
        stdin.fileHandleForWriting.write(line.data(using: .utf8)!)

        // Read one response line with a bounded wait (poll up to 8s via select).
        let fd = stdout.fileHandleForReading.fileDescriptor
        var reply = Data()
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let r = poll(&pfd, 1, 200)
            if r > 0 {
                let chunk = stdout.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                reply.append(chunk)
                if reply.contains(0x0A) { break }
            }
        }
        if let text = String(data: reply, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           let first = text.split(separator: "\n").first,
           let obj = try? JSONSerialization.jsonObject(with: Data(first.utf8)) as? [String: Any],
           let result = obj["result"] as? [String: Any] {
            let version = result["protocolVersion"] ?? "?"
            let info = result["agentInfo"] as? [String: Any] ?? [:]
            let methods = (result["authMethods"] as? [[String: Any]] ?? []).map { ($0["id"] as? String) ?? "?" }
            let caps = (result["agentCapabilities"] as? [String: Any])?.keys.sorted() ?? []
            print("ACP initialize OK: protocolVersion=\(version) agent=\(info["name"] ?? "?") version=\(info["version"] ?? "?") authMethods=\(methods) capabilities=\(caps)")
        } else {
            print("ACP initialize FAILED reply=\(String(data: reply, encoding: .utf8) ?? "<none>")")
        }
        if proc.isRunning { proc.terminate() }
    }
}
