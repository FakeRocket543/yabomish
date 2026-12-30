import Foundation

// MARK: - 音效 policy / assets

private struct SoundTestRNG: RandomNumberGenerator {
    var state: UInt64 = 0x9E3779B97F4A7C15
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

func testSoundEffectPolicy() {
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 0) == .key, "A key -> typewriter key")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 49) == .space, "Space -> typewriter space")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 51) == .backspace, "Delete -> typewriter backspace")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 36) == .enter, "Return -> typewriter enter")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 76) == .enter, "Keypad Enter -> typewriter enter")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 53) == nil, "Escape has no typing sound")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 123) == nil, "Arrow keys have no typing sound")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 48) == nil, "Tab has no typing sound")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 57) == nil, "Caps Lock has no typing sound")
    check(SoundTriggerPolicy.typewriterEvent(forKeyCode: 122) == nil, "Function key has no typing sound")

    checkEqual(SoundEffectEvent.key.assetNames.count, 8, "typewriter key has 8 takes")
    checkEqual(Set(SoundEffectEvent.allCases.flatMap(\.assetNames)).count,
               SoundEffectEvent.allCases.flatMap(\.assetNames).count,
               "sound asset names are unique")
    checkEqual(SoundEffectEvent.space.primaryAssetName, "space", "space asset name")
    checkEqual(SoundEffectEvent.enter.primaryAssetName, "return", "enter asset is return.m4a")
    checkEqual(SoundEffectEvent.error.primaryAssetName, "error", "error asset name")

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

    var roundRobin = TypewriterRoundRobin(count: 8)
    var rng = SoundTestRNG()
    var seen: [Int] = []
    var previous: Int?
    var noImmediateRepeat = true
    for _ in 0..<24 {
        guard let value = roundRobin.next(using: &rng) else { check(false, "round-robin returned nil"); return }
        if previous == value { noImmediateRepeat = false }
        if seen.count < 8 { seen.append(value) }
        previous = value
    }
    check(noImmediateRepeat, "round-robin never repeats the same take back-to-back")
    checkEqual(Set(seen).count, 8, "round-robin covers all 8 takes in first cycle")
    var emptyBag = TypewriterRoundRobin(count: 0)
    check(emptyBag.next(using: &rng) == nil, "empty round-robin returns nil")

    var line = TypewriterLineTracker(bellInterval: 4)
    check(line.register(.key) == nil, "line tracker key 1")
    check(line.register(.space) == nil, "line tracker space 2")
    check(line.register(.key) == nil, "line tracker key 3")
    check(line.register(.backspace) == nil, "line tracker backspace moves left")
    check(line.register(.key) == nil, "line tracker back to column 3")
    check(line.register(.key) == .bell, "line tracker rings bell at line end")
    checkEqual(line.column, 0, "line tracker resets after bell")
    _ = line.register(.key)
    _ = line.register(.enter)
    checkEqual(line.column, 0, "line tracker return resets column")
    check(line.register(.error) == nil, "error does not advance typewriter line")
}

func testSoundAssets() {
    // cwd = YabomishIM/(run_tests.sh)
    let directory = URL(fileURLWithPath: "Resources/Sounds")
    let names = SoundEffectEvent.allCases.flatMap(\.assetNames)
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
    check(player.preload(), "all sound AAC assets decode with AVAudioPlayer")
    let missing = SoundEffectPlayer(resourceDirectory: URL(fileURLWithPath: "/tmp/no-such-yabomish-sounds"),
                                    secureInputEnabled: { false })
    check(!missing.preload(), "missing sound directory fails preload without crashing")
}
