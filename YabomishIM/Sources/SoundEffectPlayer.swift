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
    private var errorDebounce = ErrorSoundDebounce()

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
    /// 同一個 keyCode 永遠播放同一個 take 與同一固定速度，不做隨機或輪播。
    func playTypewriter(keyCode: UInt16, isRepeat: Bool = false) {
        guard SoundEffectPolicy.shouldPlayTypewriter(
            enabled: YabomishPrefs.typewriterSoundEnabled,
            secureInput: secureInputEnabled(),
            isRepeat: isRepeat
        ), let event = SoundTriggerPolicy.typewriterEvent(forKeyCode: keyCode) else { return }
        let volume = SoundEffectPolicy.normalizedVolume(YabomishPrefs.typewriterSoundVolume)
        guard volume > 0 else { return }

        switch event {
        case .key:
            let profile = SoundTriggerPolicy.typewriterKeyProfile(forKeyCode: keyCode)
            play(asset: profile.assetName, volume: volume, rate: profile.rate)
        case .space, .backspace, .enter:
            play(asset: event.primaryAssetName, volume: volume, rate: 1.0)
        case .error:
            return
        }
    }

    // MARK: - Error

    /// 需要提醒的明確失敗時呼叫；debounce、安全輸入與關閉狀態都在此擋掉。
    func playError() {
        guard YabomishPrefs.errorSoundEnabled, !secureInputEnabled() else { return }
        let volume = SoundEffectPolicy.normalizedVolume(YabomishPrefs.errorSoundVolume)
        guard volume > 0 else { return }
        guard errorDebounce.shouldPlay(now: now(), enabled: true, secureInput: false) else { return }
        play(asset: SoundEffectEvent.error.primaryAssetName, volume: volume, rate: 1.0)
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

    private func play(asset name: String, volume: Double, rate: Double) {
        guard let player = player(named: name) else { return }
        player.volume = Float(SoundEffectPolicy.normalizedVolume(volume))
        player.rate = name.hasPrefix("key-") ? Float(rate) : 1.0
        player.currentTime = 0
        player.play()
    }
}
