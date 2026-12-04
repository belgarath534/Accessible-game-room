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
        .bank: ["handleCoins", "handleCoins2"],
        .uno: ["chimes"],
        .cannon: ["cannon-fire-1", "cannon-fire-2"],
        .hit: ["cannon-hit-1", "cannon-hit-2"],
        .splash: ["splash"],
        .sunk: ["ship-sunk"],
        .sonar: ["sonar"],
        .jail: ["jail-door"],
        .build: ["build-hammer"],
        .piece: ["piece-move-1", "piece-move-2", "piece-move-3"],
        .capture: ["piece-capture-1", "piece-capture-2", "piece-capture-3"],
        .night: ["night"],
        .howl: ["howl-1", "howl-2"],
        .morning: ["morning"],
        .reveal: ["reveal"],
        .domino: ["chips-collide-1", "chips-collide-2", "chips-collide-3", "chips-collide-4"],
    ]

    /// The file for a cue, using the player's jingle style for win, lose and bust.
    static func file(for cue: SoundCue) -> String? {
        let theme = GameSettings.shared.soundTheme
        switch cue {
        case .win: return theme.win
        case .lose: return theme.lose
        case .bust: return theme.bust
        default: return files[cue]?.randomElement()
        }
    }
}

/// Sets of jingles that go together. The player picks one in Settings and can hear each first.
/// Picked from GameRoom/Sounds/jingles: winning jingles rise in pitch, losing ones fall.
enum SoundTheme: String, CaseIterable, Identifiable {
    case steel, sax, retro, pizza, arcade
    var id: String { rawValue }

    var label: String {
        switch self {
        case .steel: return "Steel drums"
        case .sax: return "Saxophone"
        case .retro: return "Retro video game"
        case .pizza: return "Pizza parlor"
        case .arcade: return "Arcade"
        }
    }

    var win: String {
        switch self {
        case .steel: return "STEEL02"
        case .sax: return "SAX02"
        case .retro: return "NES12"
        case .pizza: return "PIZZA02"
        case .arcade: return "HIT15"
        }
    }

    var lose: String {
        switch self {
        case .steel: return "STEEL01"
        case .sax: return "SAX01"
        case .retro: return "NES11"
        case .pizza: return "PIZZA01"
        case .arcade: return "HIT09"
        }
    }

    /// Rolling nothing that scores, going bust, drawing a bad card.
    var bust: String {
        switch self {
        case .steel: return "STEEL04"
        case .sax: return "SAX05"
        case .retro: return "NES15"
        case .pizza: return "PIZZA05"
        case .arcade: return "HIT00"
        }
    }
}

/// Plays short sound effects. Several can overlap.
@MainActor
final class Effects {
    static let shared = Effects()
    private var players: [AVAudioPlayer] = []
    private var cache: [String: URL] = [:]

    func play(_ cue: SoundCue) {
        guard let name = SoundBank.file(for: cue) else { return }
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
