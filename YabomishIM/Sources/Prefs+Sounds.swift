import Foundation

// 可選回饋音效：打字機按鍵音與需要提醒的失敗提示音。
// 兩者預設關閉；音量 0...1，實際播放仍受系統輸出音量／靜音影響。
extension YabomishPrefs {
    static var typewriterSoundEnabled: Bool {
        get { snapshotValue(\.typewriterSoundEnabled) }
        set {
            defaults.set(newValue, forKey: "typewriterSoundEnabled")
            refreshSnapshot()
        }
    }

    static var typewriterSoundVolume: Double {
        get { snapshotValue(\.typewriterSoundVolume) }
        set {
            defaults.set(SoundEffectPolicy.normalizedVolume(newValue), forKey: "typewriterSoundVolume")
            refreshSnapshot()
        }
    }

    static var errorSoundEnabled: Bool {
        get { snapshotValue(\.errorSoundEnabled) }
        set {
            defaults.set(newValue, forKey: "errorSoundEnabled")
            refreshSnapshot()
        }
    }

    static var errorSoundVolume: Double {
        get { snapshotValue(\.errorSoundVolume) }
        set {
            defaults.set(SoundEffectPolicy.normalizedVolume(newValue), forKey: "errorSoundVolume")
            refreshSnapshot()
        }
    }
}
