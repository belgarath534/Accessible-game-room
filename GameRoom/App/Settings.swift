import Foundation
import SwiftUI

/// Everything the player can change, saved on the phone.
final class GameSettings: ObservableObject {
    static let shared = GameSettings()

    enum Voice: String, CaseIterable, Identifiable {
        /// Read through VoiceOver when it is on, otherwise the iPhone voice.
        case automatic
        /// Always the iPhone voice, even with VoiceOver on.
        case iphone
        /// The Kokoro voice, made on the phone. Needs a one-time download.
        case kokoro
        /// Don't speak game events (the log and buttons still update).
        case off
        var id: String { rawValue }
        var label: String {
            switch self {
            case .automatic: return "VoiceOver when on, otherwise iPhone voice"
            case .iphone: return "Always iPhone voice"
            case .kokoro: return "Kokoro voice"
            case .off: return "Off"
            }
        }
    }

    enum BotSpeed: String, CaseIterable, Identifiable {
        case slow, normal, fast
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        /// Pause before each bot move, after speech has finished.
        var pause: Double {
            switch self {
            case .slow: return 1.2
            case .normal: return 0.6
            case .fast: return 0.2
            }
        }
    }

    @AppStorage("playerName") var playerName = "You"
    @AppStorage("voice") var voice: Voice = .automatic
    @AppStorage("speechRate") var speechRate = 0.5
    /// Which Kokoro voice speaks, for example Lewis.
    @AppStorage("kokoroVoice") var kokoroVoice = "bm_lewis"
    @AppStorage("effectsVolume") var effectsVolume = 0.8
    @AppStorage("musicVolume") var musicVolume = 0.35
    @AppStorage("voiceVolume") var voiceVolume = 1.0
    @AppStorage("musicOn") var musicOn = true
    /// Play the songs that come with the game at tables.
    @AppStorage("builtInMusic") var builtInMusic = true
    /// Play the player's own songs at tables.
    @AppStorage("mySongs") var mySongs = true
    /// Games with their own music (like Battleship) play it instead of the normal playlist.
    @AppStorage("gameSoundtracks") var gameSoundtracks = true
    /// The song that loops on the menus.
    @AppStorage("menuSong") var menuSong = "Coffee House Bump"
    /// Which set of win, lose and Farkle jingles plays.
    @AppStorage("soundTheme") var soundTheme: SoundTheme = .steel
    @AppStorage("shuffleMusic") var shuffleMusic = true
    /// Lets Spotify, Apple Music or a podcast keep playing under the game.
    @AppStorage("mixWithOtherApps") var mixWithOtherApps = true
    @AppStorage("botSpeed") var botSpeed: BotSpeed = .normal
    /// Speak every die a bot picks up, not only what it keeps.
    @AppStorage("verboseBots") var verboseBots = false
}
