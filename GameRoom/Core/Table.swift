import Foundation

// The shared pieces every game in the room uses.
//
// A game never draws anything. It only says, in words, what can be done right now
// (actions), what just happened (events) and how things stand (status). The screen
// turns actions into buttons, events into speech and sounds, and status into text that
// VoiceOver can read. Because of that, every game is accessible in the same way, bots
// can play using the same actions as people, and online play only has to send action ids.

/// Someone sitting at the table.
public struct Seat: Equatable, Codable, Sendable {
    public var name: String
    public var isBot: Bool

    public init(name: String, isBot: Bool) {
        self.name = name
        self.isBot = isBot
    }
}

/// A sound the screen should play. The app decides which file each one uses (see SoundBank).
public enum SoundCue: String, Codable, Sendable, CaseIterable {
    case diceShake, diceThrow, dieThrow
    case cardShuffle, cardDeal, cardPlace, cardSlide
    case chips, coins, purchase
    case select, deselect, turn, error
    case bust, bank, win, lose, uno
    case cannon, hit, splash, sunk, sonar
    case jail, build
    case piece, capture, domino
    case night, howl, morning, reveal
}

/// Something that happened, said out loud and shown in the game log.
public struct GameEvent: Equatable, Sendable {
    public var text: String
    public var sound: SoundCue?

    public init(_ text: String, sound: SoundCue? = nil) {
        self.text = text
        self.sound = sound
    }
}

/// One thing a player can do right now. It becomes a button.
public struct GameAction: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A normal button.
        case button
        /// A switch that is on or off, such as keeping a die. VoiceOver says "selected" when on.
        case toggle(isOn: Bool)
    }

    /// Stable id, used by bots, tests and (later) online play.
    public var id: String
    /// What the button says.
    public var label: String
    /// Extra help VoiceOver reads after a pause.
    public var hint: String?
    public var kind: Kind
    /// Shown but cannot be pressed yet (for example Roll before keeping a die).
    public var isEnabled: Bool
    /// Shortcuts on this button: VoiceOver lists them when you swipe up or down
    /// (for example each open square of a Battleship row). Each one is performed like an action.
    public var subactions: [GameAction]

    public init(id: String, label: String, hint: String? = nil, kind: Kind = .button, isEnabled: Bool = true,
                subactions: [GameAction] = []) {
        self.id = id
        self.label = label
        self.hint = hint
        self.kind = kind
        self.isEnabled = isEnabled
        self.subactions = subactions
    }
}

/// What every game in the room has to provide.
public protocol TableGame: AnyObject {
    /// Name shown in the game list.
    static var title: String { get }
    /// One sentence about the game, read in the game list.
    static var summary: String { get }
    /// How to play, read from the Rules button.
    static var rules: String { get }
    static var minPlayers: Int { get }
    static var maxPlayers: Int { get }

    var seats: [Seat] { get }
    /// Whose turn it is, or nil when the game is over.
    var currentSeat: Int? { get }
    var isOver: Bool { get }
    var winners: [Int] { get }

    /// Short line about the current moment, for example "Your turn. 3 dice left. Turn score 450."
    var status: String { get }
    /// Everyone's score or cards left, one line each.
    var scoreboard: [String] { get }
    /// Longer description of the table, for the "Describe" button.
    var tableDescription: String { get }

    /// What the current player may do.
    func actions() -> [GameAction]
    /// Does one action for the current player and says what happened.
    @discardableResult
    func perform(_ actionID: String) -> [GameEvent]
    /// The action a bot in the current seat would take.
    func botChoice() -> String
}

/// A small, fast random number generator that can be repeated from a seed,
/// so tests and (later) online tables can replay exactly the same dice.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }
    public init() { state = UInt64.random(in: 1...UInt64.max) }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// "1 die", "2 dice"; "1 point", "300 points".
func plural(_ n: Int, _ one: String, _ many: String) -> String {
    "\(n) \(n == 1 ? one : many)"
}

/// "a, b and c".
func spokenList(_ items: [String]) -> String {
    switch items.count {
    case 0: return ""
    case 1: return items[0]
    default: return items.dropLast().joined(separator: ", ") + " and " + items.last!
    }
}
