import Foundation

// MARK: - 音效 policy / assets

func testSoundEffectPolicy() {
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 0) == .key, "A key -> typewriter key")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 18) == .key, "Digit 1 -> typewriter key")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 43) == .punctuation, "Comma -> typewriter punctuation")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 24) == .punctuation, "Equals -> typewriter punctuation")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 65) == .punctuation, "Keypad period -> typewriter punctuation")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 49) == .space, "Space -> typewriter space")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 51) == .backspace, "Delete -> typewriter backspace")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 36) == .enter, "Return -> typewriter enter")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 76) == .enter, "Keypad Enter -> typewriter enter")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 53) == nil, "Escape has no typing sound")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 123) == nil, "Arrow keys have no typing sound")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 48) == nil, "Tab has no typing sound")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 57) == nil, "Caps Lock has no typing sound")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 122) == nil, "Function key has no typing sound")

    checkEqual(SoundEffectEvent.key.assetNames.count, 8, "typewriter key has 8 fixed samples")
    checkEqual(Set(SoundEffectEvent.allCases.flatMap(\.assetNames)).count,
               SoundEffectEvent.allCases.flatMap(\.assetNames).count,
               "sound asset names are unique")
    checkEqual(SoundEffectEvent.punctuation.primaryAssetName, "punctuation", "punctuation asset name")
    checkEqual(SoundEffectEvent.space.primaryAssetName, "space", "space asset name")
    checkEqual(SoundEffectEvent.enter.primaryAssetName, "return", "enter asset is return.m4a")
    checkEqual(SoundEffectEvent.error.primaryAssetName, "error", "error asset name")

    // Deterministic per-key profile: same key always identical, different keys differ.
    let a1 = SoundTriggerPolicy.typewriterKeyProfile(forKeyCode: 0)
    let a2 = SoundTriggerPolicy.typewriterKeyProfile(forKeyCode: 0)
    checkEqual(a1, a2, "same keyCode always produces the same key profile")
    checkEqual(a1.assetName, "key-01", "A uses fixed sample key-01")
    checkEqual(a1.rate, 0.97, "A uses fixed rate 0.97")

    let s = SoundTriggerPolicy.typewriterKeyProfile(forKeyCode: 1)
    checkEqual(s.assetName, "key-02", "S uses fixed sample key-02")
    checkEqual(s.rate, 0.975, "S uses fixed rate 0.975")

    // 26 English letter keyCodes yield 26 distinct fixed (sample, rate) profiles.
    let letterKeyCodes: [UInt16] = [
        0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46,
        45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6,
    ]
    var profiles: Set<String> = []
    for code in letterKeyCodes {
        let profile = SoundTriggerPolicy.typewriterKeyProfile(forKeyCode: code)
        profiles.insert("\(profile.assetName)@\(profile.rate)")
    }
    checkEqual(profiles.count, 26, "A-Z have 26 distinct fixed key profiles")

    checkEqual(SoundEffectPolicy.normalizedVolume(-0.5), 0.0, "volume clamps low")
    checkEqual(SoundEffectPolicy.normalizedVolume(1.5), 1.0, "volume clamps high")
    checkEqual(SoundEffectPolicy.normalizedVolume(0.7), 0.7, "volume passes through")
    check(SoundEffectPolicy.shouldPlayTypewriter(enabled: true, secureInput: false, isRepeat: false),
          "typewriter plays when enabled")
    check(!SoundEffectPolicy.shouldPlayTypewriter(enabled: false, secureInput: false, isRepeat: false),
          "typewriter disabled is silent")
    check(!SoundEffectPolicy.shouldPlayTypewriter(enabled: true, secureInput: true, isRepeat: false),
          "typewriter is silent during secure input")
    check(!SoundEffectPolicy.shouldPlayTypewriter(enabled: true, secureInput: false, isRepeat: true),
          "typewriter is silent on key repeat")

    var gate = ErrorSoundDebounce(interval: 0.9)
    check(!gate.shouldPlay(now: 1, enabled: false, secureInput: false), "error sound disabled is silent")
    check(!gate.shouldPlay(now: 1, enabled: true, secureInput: true), "error sound is silent in secure input")
    check(gate.shouldPlay(now: 10, enabled: true, secureInput: false), "first error sound plays")
    check(!gate.shouldPlay(now: 10.4, enabled: true, secureInput: false), "error sound debounced 0.9s")
    check(!gate.shouldPlay(now: 10.89, enabled: true, secureInput: false), "error sound still debounced at 0.89s")
    check(gate.shouldPlay(now: 10.9, enabled: true, secureInput: false), "error sound plays after debounce")
    gate.reset()
    check(gate.shouldPlay(now: 10.91, enabled: true, secureInput: false), "reset clears error debounce")
}

func testSoundAssets() {
    // cwd = YabomishIM/(run_tests.sh)
    let directory = URL(fileURLWithPath: "Resources/Sounds")
    let names = SoundEffectEvent.allCases.flatMap(\.assetNames)
    checkEqual(names.count, 13, "13 AAC sound assets are declared")
    var allPresent = true
    var allAAC = true
    for name in names {
        let url = directory.appendingPathComponent("\(name).m4a")
        if !FileManager.default.fileExists(atPath: url.path) {
            allPresent = false
            check(false, "missing sound asset \(name).m4a")
        }
        if url.pathExtension != "m4a" { allAAC = false }
    }
    check(allPresent, "all \(names.count) sound AAC assets exist")
    check(allAAC, "all sound assets use AAC m4a extension")

    let player = SoundEffectPlayer(resourceDirectory: directory, secureInputEnabled: { false })
    check(player.preload(), "all sound AAC assets decode for the audio engine")
    let missing = SoundEffectPlayer(resourceDirectory: URL(fileURLWithPath: "/tmp/no-such-yabomish-sounds"),
                                    secureInputEnabled: { false })
    check(!missing.preload(), "missing sound directory fails preload without crashing")
}
