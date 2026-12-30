import AVFoundation
import Darwin
import Foundation

/// Micro-benchmark for the typing sound hot path.
///
/// It compiles against production `SoundEffectPlayer` / `SoundEffectPolicy` and only
/// injects the sound preference booleans so real preferences are never mutated.
///
/// Scope: the synchronous cost paid by `YabomishInputController.handle(_:client:)`
/// after `handleWithNewEngine` returns (i.e. `SoundEffectPlayer.playTypewriter`),
/// plus whole-process CPU while the preloaded `AVAudioEngine` is idle or receiving
/// key presses. It does not measure IMK/XPC/window-server latency.
///
/// Build/run from the repo root:
///   bash tools/bench-typing.sh
/// Options:
///   --keys N         latency samples per mode (default 5000)
///   --warmup N       warmup calls per mode (default 200)
///   --seconds S      CPU observation window per mode (default 2.0)
///   --interval-ms M  simulated key interval for CPU typing window (default 10)
///   --help

private struct Options {
    var keys = 5000
    var warmup = 200
    var seconds = 2.0
    var intervalMs = 10.0
}

private func usage() -> String {
    """
    Usage: bench-typing [--keys N] [--warmup N] [--seconds S] [--interval-ms M]
      --keys N         latency samples per mode (default 5000)
      --warmup N       warmup calls per mode (default 200)
      --seconds S      CPU observation window per mode (default 2.0; 0 skips CPU sections)
      --interval-ms M  simulated key interval for CPU typing window (default 10)
    """
}

private func parseOptions() -> Options {
    var out = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    func value() -> String {
        guard !args.isEmpty else { fatalError("missing option value") }
        return args.removeFirst()
    }
    while !args.isEmpty {
        switch args.removeFirst() {
        case "--help", "-h":
            print(usage())
            exit(0)
        case "--keys":
            guard let n = Int(value()), n > 0 else { fatalError("--keys must be > 0") }
            out.keys = n
        case "--warmup":
            guard let n = Int(value()), n >= 0 else { fatalError("--warmup must be >= 0") }
            out.warmup = n
        case "--seconds":
            guard let n = Double(value()), n >= 0 else { fatalError("--seconds must be >= 0") }
            out.seconds = n
        case "--interval-ms":
            guard let n = Double(value()), n > 0 else { fatalError("--interval-ms must be > 0") }
            out.intervalMs = n
        default:
            fputs("unknown option\n\(usage())\n", stderr)
            exit(2)
        }
    }
    return out
}

private let soundsDirectory: URL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appendingPathComponent("YabomishIM/Resources/Sounds")

/// A deterministic mix weighted toward letters, with punctuation/space/delete/return
/// interleaved so every sound category is exercised.
private let keySequence: [UInt16] = [
    0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35,
    12, 15, 1, 17, 32, 9, 13, 7, 16, 6,
    43, 49, 51, 36, 47, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29,
]

private func nowNs() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

private func cpuSeconds() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    let user = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000
    let sys = Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000
    return user + sys
}

private struct Distribution {
    let mean: Double
    let p50: Double
    let p95: Double
    let p99: Double
    let max: Double
    let count: Int

    init(samplesMs: [Double]) {
        count = samplesMs.count
        let sorted = samplesMs.sorted()
        mean = sorted.isEmpty ? 0 : sorted.reduce(0, +) / Double(sorted.count)
        func percentile(_ p: Double) -> Double {
            guard !sorted.isEmpty else { return 0 }
            let index = Swift.min(sorted.count - 1, Swift.max(0, Int((Double(sorted.count - 1) * p).rounded())))
            return sorted[index]
        }
        p50 = percentile(0.50)
        p95 = percentile(0.95)
        p99 = percentile(0.99)
        max = sorted.last ?? 0
    }

    var line: String {
        String(format: "mean=%.5f ms  p50=%.5f  p95=%.5f  p99=%.5f  max=%.5f  (n=%d)",
               mean, p50, p95, p99, max, count)
    }
}

private struct ModeResult {
    let name: String
    let latency: Distribution
    let idleCpuPercent: Double?
    let typingCpuPercent: Double?
    let keysScheduled: Int
    let typedWallSeconds: Double?
}

private func makePlayer(enabled: Bool, volume: Double = 0.7) -> SoundEffectPlayer {
    SoundEffectPlayer(
        resourceDirectory: soundsDirectory,
        secureInputEnabled: { false },
        typewriterEnabled: { enabled },
        typewriterVolume: { volume },
        errorEnabled: { false },
        errorVolume: { volume }
    )
}

private func measureLatency(player: SoundEffectPlayer, options: Options) -> Distribution {
    if options.warmup > 0 {
        for i in 0..<options.warmup {
            player.playTypewriter(keyCode: keySequence[i % keySequence.count])
        }
    }
    var samples: [Double] = []
    samples.reserveCapacity(options.keys)
    for i in 0..<options.keys {
        let key = keySequence[i % keySequence.count]
        let start = nowNs()
        player.playTypewriter(keyCode: key)
        let end = nowNs()
        samples.append(Double(end &- start) / 1_000_000.0)
    }
    return Distribution(samplesMs: samples)
}

private func measureCpu(player: SoundEffectPlayer, options: Options, typing: Bool) -> (percent: Double, keys: Int, wall: Double) {
    guard options.seconds > 0 else { return (0, 0, 0) }
    let cpuStart = cpuSeconds()
    let start = nowNs()
    var keys = 0
    if typing {
        let intervalNs = UInt64(options.intervalMs * 1_000_000.0)
        var next = start
        while true {
            let current = nowNs()
            if Double(current &- start) / 1_000_000_000.0 >= options.seconds { break }
            player.playTypewriter(keyCode: keySequence[keys % keySequence.count])
            keys += 1
            next &+= intervalNs
            if next > current {
                let sleepNs = next - current
                usleep(useconds_t(min(sleepNs / 1_000, UInt64(UInt32.max))))
            }
        }
    } else {
        let end = start &+ UInt64(options.seconds * 1_000_000_000.0)
        while nowNs() < end {
            let remaining = Double(end &- nowNs()) / 1_000_000_000.0
            if remaining > 0 { usleep(useconds_t(min(remaining * 1_000_000.0, 50_000))) }
        }
    }
    let wall = Double(nowNs() &- start) / 1_000_000_000.0
    let cpu = cpuSeconds() - cpuStart
    return (wall > 0 ? cpu / wall * 100.0 : 0, keys, wall)
}

private func runMode(name: String, enabled: Bool, options: Options) -> ModeResult {
    let player = makePlayer(enabled: enabled)
    if enabled {
        let preloadStart = nowNs()
        let ok = player.preload()
        let preloadMs = Double(nowNs() &- preloadStart) / 1_000_000.0
        if !ok {
            fputs("ERROR: cannot preload AAC assets from \(soundsDirectory.path)\n", stderr)
            exit(1)
        }
        print(String(format: "  preload once: %.1f ms", preloadMs))
        // Let the audio graph settle before watching idle CPU.
        Thread.sleep(forTimeInterval: 0.25)
    }

    let idle = measureCpu(player: player, options: options, typing: false)
    let typing = measureCpu(player: player, options: options, typing: true)
    let latency = measureLatency(player: player, options: options)
    if enabled {
        player.shutdown()
    }
    return ModeResult(
        name: name,
        latency: latency,
        idleCpuPercent: options.seconds > 0 ? idle.percent : nil,
        typingCpuPercent: options.seconds > 0 ? typing.percent : nil,
        keysScheduled: typing.keys,
        typedWallSeconds: options.seconds > 0 ? typing.wall : nil
    )
}

@main
struct BenchTyping {
    static func main() {
        let options = parseOptions()
        print("Yabomish typing sound benchmark")
        print("sounds: \(soundsDirectory.path)")
        print(String(format: "samples=%d warmup=%d cpu_window=%.2fs interval=%.2fms",
                     options.keys, options.warmup, options.seconds, options.intervalMs))
        print("NOTE: measures SoundEffectPlayer hot path + process CPU; not IMK/XPC/window-server latency.\n")

        let off = runMode(name: "sound OFF", enabled: false, options: options)
        let on = runMode(name: "sound ON", enabled: true, options: options)
        let results = [off, on]

        for result in results {
            print(result.name)
            print("  playTypewriter latency: \(result.latency.line)")
            if let idle = result.idleCpuPercent {
                print(String(format: "  idle engine CPU: %.3f%% of one core", idle))
            }
            if let typing = result.typingCpuPercent {
                let wall = result.typedWallSeconds ?? 0
                print(String(format: "  simulated typing CPU: %.3f%% of one core (%d keys / %.2fs)",
                             typing, result.keysScheduled, wall))
            }
            print("")
        }

        let deltaMean = on.latency.mean - off.latency.mean
        let deltaP99 = on.latency.p99 - off.latency.p99
        print(String(format: "delta ON-OFF: mean=%+.5f ms  p99=%+.5f ms", deltaMean, deltaP99))
        if let onIdle = on.idleCpuPercent, let onTyping = on.typingCpuPercent,
           let offIdle = off.idleCpuPercent, let offTyping = off.typingCpuPercent {
            print(String(format: "CPU delta ON-OFF: idle=%+.3f%%  typing=%+.3f%% of one core",
                         onIdle - offIdle, onTyping - offTyping))
        }
    }
}
