import Foundation

extension PrefsStore {
    var typewriterSoundEnabled: Bool {
        get { access(keyPath: \.typewriterSoundEnabled); return ud.object(forKey: "typewriterSoundEnabled") as? Bool ?? false }
        set { withMutation(keyPath: \.typewriterSoundEnabled) { ud.set(newValue, forKey: "typewriterSoundEnabled") }; postChange() }
    }

    var typewriterSoundVolume: Double {
        get {
            access(keyPath: \.typewriterSoundVolume)
            return min(1.0, max(0.0, ud.object(forKey: "typewriterSoundVolume") as? Double ?? 0.7))
        }
        set {
            withMutation(keyPath: \.typewriterSoundVolume) {
                ud.set(min(1.0, max(0.0, newValue)), forKey: "typewriterSoundVolume")
            }
            postChange()
        }
    }

    var errorSoundEnabled: Bool {
        get { access(keyPath: \.errorSoundEnabled); return ud.object(forKey: "errorSoundEnabled") as? Bool ?? false }
        set { withMutation(keyPath: \.errorSoundEnabled) { ud.set(newValue, forKey: "errorSoundEnabled") }; postChange() }
    }

    var errorSoundVolume: Double {
        get {
            access(keyPath: \.errorSoundVolume)
            return min(1.0, max(0.0, ud.object(forKey: "errorSoundVolume") as? Double ?? 0.7))
        }
        set {
            withMutation(keyPath: \.errorSoundVolume) {
                ud.set(min(1.0, max(0.0, newValue)), forKey: "errorSoundVolume")
            }
            postChange()
        }
    }
}
