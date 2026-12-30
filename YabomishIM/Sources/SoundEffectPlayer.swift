import AVFoundation
import Carbon
import Foundation

/// 輸入法端音效播放器。素材為 `Contents/Resources/Sounds/*.m4a`（AAC）。
/// 以預載的 `AVAudioEngine` 播放：解碼與引擎啟動移到背景準備階段，
/// 按鍵路徑只做 `scheduleBuffer`（sub-millisecond），避免 `AVAudioPlayer.play()`
/// 每次按鍵在主執行緒阻塞約 20–25 ms；所有 playback 呼叫仍在主執行緒。
final class SoundEffectPlayer {
    static let shared = SoundEffectPlayer()

    private static let sampleRate = 44_100.0
    private static let voiceCount = 8

    private final class Voice {
        let node: AVAudioPlayerNode
        let varispeed: AVAudioUnitVarispeed

        init(node: AVAudioPlayerNode, varispeed: AVAudioUnitVarispeed) {
            self.node = node
            self.varispeed = varispeed
        }
    }

    private final class AudioGraph {
        let engine: AVAudioEngine
        let voices: [Voice]
        let buffers: [String: AVAudioPCMBuffer]
        var nextVoice = 0

        init(engine: AVAudioEngine, voices: [Voice], buffers: [String: AVAudioPCMBuffer]) {
            self.engine = engine
            self.voices = voices
            self.buffers = buffers
        }
    }

    private struct BuildResult {
        let graph: AudioGraph?
        let assetsOK: Bool
    }

    private let resourceDirectory: URL?
    private let secureInputEnabled: () -> Bool
    private let now: () -> TimeInterval
    private let typewriterEnabled: () -> Bool
    private let typewriterVolume: () -> Double
    private let errorEnabled: () -> Bool
    private let errorVolume: () -> Double
    private var graph: AudioGraph?
    private var preparing = false
    private var errorDebounce = ErrorSoundDebounce()

    init(resourceDirectory: URL? = nil,
         secureInputEnabled: @escaping () -> Bool = { IsSecureEventInputEnabled() },
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         typewriterEnabled: @escaping () -> Bool = { YabomishPrefs.typewriterSoundEnabled },
         typewriterVolume: @escaping () -> Double = { YabomishPrefs.typewriterSoundVolume },
         errorEnabled: @escaping () -> Bool = { YabomishPrefs.errorSoundEnabled },
         errorVolume: @escaping () -> Double = { YabomishPrefs.errorSoundVolume }) {
        self.resourceDirectory = resourceDirectory
            ?? Bundle.main.resourceURL?.appendingPathComponent("Sounds")
        self.secureInputEnabled = secureInputEnabled
        self.now = now
        self.typewriterEnabled = typewriterEnabled
        self.typewriterVolume = typewriterVolume
        self.errorEnabled = errorEnabled
        self.errorVolume = errorVolume
    }

    private var anySoundEnabled: Bool { typewriterEnabled() || errorEnabled() }

    // MARK: - Preparation

    /// 依偏好開關控制引擎：啟用時背景預載、停用時關閉引擎釋放 CPU／電源。
    func refreshEnabledState() {
        if anySoundEnabled {
            prepareIfEnabled()
        } else {
            shutdown()
        }
    }

    /// 偏好啟用時在背景預載全部 AAC 素材並啟動音訊引擎。
    /// 這一步可能耗數十毫秒，刻意不放在 keyDown 熱路徑；尚未完成時按鍵不播放。
    func prepareIfEnabled() {
        guard graph == nil, !preparing else { return }
        guard anySoundEnabled else { return }
        preparing = true
        let directory = resourceDirectory
        let voices = Self.voiceCount
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Self.build(resourceDirectory: directory, voiceCount: voices)
            DispatchQueue.main.async {
                guard let self else { return }
                self.preparing = false
                guard let built = result.graph else { return }
                let enabled = self.anySoundEnabled
                if enabled {
                    self.graph = built
                } else {
                    built.engine.stop()
                }
            }
        }
    }

    func shutdown() {
        graph?.engine.stop()
        graph = nil
    }

    /// 同步預載；回傳 false 代表 bundle 漏檔或 AAC 解碼失敗（引擎無法啟動時靜默不回傳聲音）。
    /// 正常播放仍走 `prepareIfEnabled()` 的背景路徑，不阻塞輸入。
    @discardableResult
    func preload() -> Bool {
        if graph != nil { return true }
        let result = Self.build(resourceDirectory: resourceDirectory, voiceCount: Self.voiceCount)
        if let built = result.graph {
            graph = built
        }
        return result.assetsOK
    }

    private static func loadBuffers(resourceDirectory: URL?) -> [String: AVAudioPCMBuffer]? {
        guard let directory = resourceDirectory,
              let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        var buffers: [String: AVAudioPCMBuffer] = [:]
        for event in SoundEffectEvent.allCases {
            for name in event.assetNames {
                let url = directory.appendingPathComponent("\(name).m4a")
                guard let file = try? AVAudioFile(forReading: url) else { return nil }
                let frameCount = AVAudioFrameCount(file.length)
                guard frameCount > 0,
                      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return nil }
                do {
                    try file.read(into: buffer)
                } catch {
                    return nil
                }
                buffers[name] = buffer
            }
        }
        return buffers
    }

    private static func build(resourceDirectory: URL?, voiceCount: Int) -> BuildResult {
        guard let buffers = loadBuffers(resourceDirectory: resourceDirectory) else {
            return BuildResult(graph: nil, assetsOK: false)
        }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              voiceCount > 0 else {
            return BuildResult(graph: nil, assetsOK: true)
        }

        let engine = AVAudioEngine()
        let mixer = engine.mainMixerNode
        var voices: [Voice] = []
        voices.reserveCapacity(voiceCount)
        for _ in 0..<voiceCount {
            let player = AVAudioPlayerNode()
            let varispeed = AVAudioUnitVarispeed()
            engine.attach(player)
            engine.attach(varispeed)
            engine.connect(player, to: varispeed, format: format)
            engine.connect(varispeed, to: mixer, format: format)
            voices.append(Voice(node: player, varispeed: varispeed))
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            return BuildResult(graph: nil, assetsOK: true)
        }
        // 先讓所有 voice 進入 playing 狀態，第一次按鍵不必再等 node.play() 的啟動成本。
        for voice in voices { voice.node.play() }
        return BuildResult(graph: AudioGraph(engine: engine, voices: voices, buffers: buffers),
                           assetsOK: true)
    }

    // MARK: - Typewriter

    /// 由 controller 的 keyDown 呼叫。非文字鍵（方向鍵、Tab、Esc、修飾鍵）不發聲。
    /// 同一個 keyCode 永遠播放同一個 take 與同一固定速度，不做隨機或輪播。
    func playTypewriter(keyCode: UInt16, isRepeat: Bool = false) {
        guard SoundEffectPolicy.shouldPlayTypewriter(
            enabled: typewriterEnabled(),
            secureInput: secureInputEnabled(),
            isRepeat: isRepeat
        ), let event = SoundTriggerPolicy.typewriterEvent(forKeyCode: keyCode) else { return }
        let volume = SoundEffectPolicy.normalizedVolume(typewriterVolume())
        guard volume > 0 else { return }

        switch event {
        case .key:
            let profile = SoundTriggerPolicy.typewriterKeyProfile(forKeyCode: keyCode)
            play(asset: profile.assetName, volume: volume, rate: profile.rate)
        case .punctuation, .space, .backspace, .enter:
            play(asset: event.primaryAssetName, volume: volume, rate: 1.0)
        case .error:
            return
        }
    }

    // MARK: - Error

    /// 需要提醒的明確失敗時呼叫；debounce、安全輸入與關閉狀態都在此擋掉。
    func playError() {
        guard errorEnabled(), !secureInputEnabled() else { return }
        let volume = SoundEffectPolicy.normalizedVolume(errorVolume())
        guard volume > 0 else { return }
        guard errorDebounce.shouldPlay(now: now(), enabled: true, secureInput: false) else { return }
        play(asset: SoundEffectEvent.error.primaryAssetName, volume: volume, rate: 1.0)
    }

    // MARK: - Playback

    private func play(asset name: String, volume: Double, rate: Double) {
        guard let graph, let buffer = graph.buffers[name] else { return }
        if !graph.engine.isRunning {
            self.graph = nil
            prepareIfEnabled()
            return
        }
        let index = graph.nextVoice
        graph.nextVoice = (index + 1) % graph.voices.count
        let voice = graph.voices[index]
        voice.varispeed.rate = Float(rate)
        voice.node.volume = Float(SoundEffectPolicy.normalizedVolume(volume))
        voice.node.scheduleBuffer(buffer, at: nil, options: [.interrupts], completionHandler: nil)
        if !voice.node.isPlaying { voice.node.play() }
    }
}
