import AVFoundation
import Carbon
import Foundation

/// 輸入法端音效播放器。素材為 `Contents/Resources/Sounds/*.m4a`（AAC）。
/// 所有播放都在主執行緒（controller keyDown、HUD/coordinator 完成回呼）。
final class SoundEffectPlayer {
    static let shared = SoundEffectPlayer()

    private let resourceDirectory: URL?
    private let secureInputEnabled: () -> Bool
    private let now: () -> TimeInterval
    private var players: [String: AVAudioPlayer] = [:]
    private var unavailable: Set<String> = []
    private var keyRoundRobin = TypewriterRoundRobin(count: SoundEffectEvent.key.assetNames.count)
    private var lineTracker = TypewriterLineTracker()
    private var errorDebounce = ErrorSoundDebounce()
    private var rng = SystemRandomNumberGenerator()

    init(resourceDirectory: URL? = nil,
         secureInputEnabled: @escaping () -> Bool = { IsSecureEventInputEnabled() },
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.resourceDirectory = resourceDirectory
            ?? Bundle.main.resourceURL?.appendingPathComponent("Sounds")
        self.secureInputEnabled = secureInputEnabled
        self.now = now
    }

    // MARK: - Typewriter

    /// 由 controller 的 keyDown 呼叫。非文字鍵（方向鍵、Tab、Esc、修飾鍵）不發聲。
    func playTypewriter(keyCode: UInt16, isRepeat: Bool = false) {
        guard SoundEffectPolicy.shouldPlayTypewriter(
            enabled: YabomishPrefs.typewriterSoundEnabled,
            secureInput: secureInputEnabled(),
            isRepeat: isRepeat
        ), let event = SoundTriggerPolicy.typewriterEvent(forKeyCode: keyCode) else { return }
        playTypewriter(event: event)
    }

    /// 播放單一打字機事件；供打字鍵、行尾鈴與測試使用。
    func playTypewriter(event: SoundEffectEvent) {
        guard event != .error,
              YabomishPrefs.typewriterSoundEnabled,
              !secureInputEnabled() else { return }
        let volume = SoundEffectPolicy.normalizedVolume(YabomishPrefs.typewriterSoundVolume)
        guard volume > 0 else { return }

        if event == .key {
            guard let index = keyRoundRobin.next(using: &rng) else { return }
            play(asset: SoundEffectEvent.key.assetNames[index], volume: volume, vary: true)
        } else {
            play(asset: event.primaryAssetName, volume: volume, vary: false)
        }

        if let extra = lineTracker.register(event) {
            play(asset: extra.primaryAssetName, volume: volume, vary: false)
        }
    }

    func resetTypewriterLine() {
        lineTracker.reset()
    }

    // MARK: - Error

    /// 需要提醒的明確失敗時呼叫；debounce、安全輸入與關閉狀態都在此擋掉。
    func playError() {
        guard YabomishPrefs.errorSoundEnabled, !secureInputEnabled() else { return }
        let volume = SoundEffectPolicy.normalizedVolume(YabomishPrefs.errorSoundVolume)
        guard volume > 0 else { return }
        guard errorDebounce.shouldPlay(now: now(), enabled: true, secureInput: false) else { return }
        play(asset: SoundEffectEvent.error.primaryAssetName, volume: volume, vary: false)
    }

    // MARK: - Assets

    /// 解碼全部素材；回傳 false 代表 bundle 漏檔或 AAC 解碼失敗。正常播放仍走逐檔 lazy load。
    @discardableResult
    func preload() -> Bool {
        var ok = true
        for event in SoundEffectEvent.allCases {
            for name in event.assetNames {
                if player(named: name) == nil { ok = false }
            }
        }
        return ok
    }

    private func player(named name: String) -> AVAudioPlayer? {
        if let cached = players[name] { return cached }
        if unavailable.contains(name) { return nil }
        guard let directory = resourceDirectory else {
            unavailable.insert(name)
            return nil
        }
        let url = directory.appendingPathComponent("\(name).m4a")
        guard FileManager.default.fileExists(atPath: url.path),
              let player = try? AVAudioPlayer(contentsOf: url) else {
            unavailable.insert(name)
            return nil
        }
        // AVAudioPlayer 要求在 prepareToPlay 前啟用 rate，否則 rate 設定會被忽略。
        player.enableRate = name.hasPrefix("key-")
        player.prepareToPlay()
        players[name] = player
        return player
    }

    private func play(asset name: String, volume: Double, vary: Bool) {
        guard let player = player(named: name) else { return }
        var gain = volume
        var rate = 1.0
        if vary {
            // 同一 take 的音量與速度微隨機，降低機關槍感；幅度 ±3%。
            gain *= Double.random(in: 0.97...1.03, using: &rng)
            rate = Double.random(in: 0.97...1.03, using: &rng)
        }
        player.volume = Float(SoundEffectPolicy.normalizedVolume(gain))
        player.rate = vary ? Float(rate) : 1.0
        player.currentTime = 0
        player.play()
    }
}
