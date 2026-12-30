import AVFoundation
import Foundation

/// 設定程式的音效試聽播放器。與 IM 端分開，只讀 App 內嵌的 `Sounds/*.m4a`。
final class SoundPreviewPlayer {
    static let shared = SoundPreviewPlayer()

    private let resourceDirectory: URL?
    private var players: [String: AVAudioPlayer] = [:]
    private var generation = 0

    init() {
        resourceDirectory = Bundle.main.resourceURL?.appendingPathComponent("Sounds")
    }

    /// 依序示範：兩個一般文字敲擊、標點、空白、退格、換行。
    func previewTypewriter(volume: Double) {
        stopAll()
        let gain = SoundEffectPolicy.normalizedVolume(volume)
        guard gain > 0 else { return }
        let current = generation
        let sequence: [(event: SoundEffectEvent, delay: TimeInterval)] = [
            (.key, 0.00),
            (.key, 0.12),
            (.punctuation, 0.24),
            (.space, 0.38),
            (.backspace, 0.54),
            (.enter, 0.72),
        ]
        for (index, item) in sequence.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + item.delay) { [weak self] in
                guard let self, self.generation == current else { return }
                let name: String
                if item.event == .key {
                    let keys = SoundEffectEvent.key.assetNames
                    name = keys[min(index, keys.count - 1)]
                } else {
                    name = item.event.primaryAssetName
                }
                self.play(name: name, volume: gain)
            }
        }
    }

    func previewError(volume: Double) {
        stopAll()
        let gain = SoundEffectPolicy.normalizedVolume(volume)
        guard gain > 0 else { return }
        play(name: SoundEffectEvent.error.primaryAssetName, volume: gain)
    }

    private func stopAll() {
        generation += 1
        for player in players.values { player.stop() }
    }

    private func play(name: String, volume: Double) {
        guard let player = player(named: name) else { return }
        player.volume = Float(volume)
        player.currentTime = 0
        player.play()
    }

    private func player(named name: String) -> AVAudioPlayer? {
        if let cached = players[name] { return cached }
        guard let directory = resourceDirectory else { return nil }
        let url = directory.appendingPathComponent("\(name).m4a")
        guard let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
        player.prepareToPlay()
        players[name] = player
        return player
    }
}
