import AVFoundation

/// Which sound files play for each cue. Several files means one is picked at random,
/// so rolling dice doesn't sound the same every time.
/// To change a sound, change the file names here (files live in GameRoom/Sounds).
enum SoundBank {
    static let files: [SoundCue: [String]] = [
        .diceShake: ["dice-shake-1", "dice-shake-2", "dice-shake-3"],
        .diceThrow: ["dice-throw-1", "dice-throw-2", "dice-throw-3"],
        .dieThrow: ["die-throw-1", "die-throw-2", "die-throw-3", "die-throw-4"],
        .cardShuffle: ["card-shuffle"],
        .cardDeal: ["card-slide-1", "card-slide-2", "card-slide-3", "card-slide-4"],
        .cardPlace: ["card-place-1", "card-place-2", "card-place-3", "card-place-4"],
        .cardSlide: ["card-shove-1", "card-shove-2", "card-shove-3", "card-shove-4"],
        .chips: ["chips-stack-1", "chips-stack-2", "chips-stack-3", "chips-stack-4"],
        .coins: ["handleCoins", "handleCoins2"],
        .purchase: ["purchase"],
        .select: ["click1", "click2"],
        .deselect: ["click3"],
        .turn: ["ding"],
        .error: ["negative-sound"],
        .bust: ["negative-sound2"],
        .bank: ["handleCoins", "handleCoins2"],
        // Placeholders until the jingles are picked by ear.
        .win: ["NES00"],
        .lose: ["NES01"],
    ]
}

/// Plays short sound effects. Several can overlap.
@MainActor
final class Effects {
    static let shared = Effects()
    private var players: [AVAudioPlayer] = []
    private var cache: [String: URL] = [:]

    func play(_ cue: SoundCue) {
        guard let name = SoundBank.files[cue]?.randomElement() else { return }
        play(file: name)
    }

    func play(file name: String) {
        guard let url = url(for: name), let p = try? AVAudioPlayer(contentsOf: url) else { return }
        p.volume = Float(GameSettings.shared.effectsVolume)
        players.removeAll { !$0.isPlaying }
        players.append(p)
        p.play()
    }

    private func url(for name: String) -> URL? {
        if let u = cache[name] { return u }
        let u = Bundle.main.url(forResource: name, withExtension: "m4a")
        cache[name] = u
        return u
    }
}

/// Sets how the game's sound mixes with other apps.
enum AudioSession {
    static func configure() {
        let s = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = GameSettings.shared.mixWithOtherApps ? [.mixWithOthers] : []
        try? s.setCategory(.playback, mode: .default, options: options)
        try? s.setActive(true)
    }
}
