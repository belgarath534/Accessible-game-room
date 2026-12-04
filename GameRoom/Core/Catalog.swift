import Foundation

/// Every game in the room, in the order the game list shows them.
/// To add a game: write a class that follows TableGame, then add it here.
public struct GameInfo: Identifiable, Sendable {
    public var id: String
    public var title: String
    public var summary: String
    public var rules: String
    public var minPlayers: Int
    public var maxPlayers: Int
    /// False while the game is still being built. It is listed as "coming soon".
    public var isReady: Bool
    /// Folder in GameRoom/Music with this game's own songs, or nil to use the normal playlist.
    public var soundtrack: String? = nil
    /// Saved after every move, so it can be continued later.
    public var canSave = true
    let make: @Sendable ([Seat], UInt64?) -> TableGame

    public func start(seats: [Seat], seed: UInt64? = nil) -> TableGame { make(seats, seed) }

    /// The fewest and most bots that can sit with you.
    public var botRange: ClosedRange<Int> { max(0, minPlayers - 1)...(maxPlayers - 1) }

    /// How many bots the Start screen offers first: 3, or 6 for Werewolf-sized games, kept inside the allowed range.
    public var defaultBots: Int {
        let wanted = minPlayers >= 5 ? 6 : 3
        return min(max(wanted, botRange.lowerBound, 1), botRange.upperBound)
    }
}

public enum Catalog {
    public static let games: [GameInfo] = [
        GameInfo(id: "farkle", title: Farkle.title, summary: Farkle.summary, rules: Farkle.rules,
                 minPlayers: Farkle.minPlayers, maxPlayers: Farkle.maxPlayers, isReady: true,
                 make: { Farkle(seats: $0, seed: $1) }),
        GameInfo(id: "yahtzee", title: Yahtzee.title, summary: Yahtzee.summary, rules: Yahtzee.rules,
                 minPlayers: Yahtzee.minPlayers, maxPlayers: Yahtzee.maxPlayers, isReady: true,
                 make: { Yahtzee(seats: $0, seed: $1) }),
        GameInfo(id: "uno", title: Uno.title, summary: Uno.summary, rules: Uno.rules,
                 minPlayers: Uno.minPlayers, maxPlayers: Uno.maxPlayers, isReady: true,
                 make: { Uno(seats: $0, seed: $1) }),
        GameInfo(id: "unonomercy", title: UnoNoMercy.title, summary: UnoNoMercy.summary, rules: UnoNoMercy.rules,
                 minPlayers: UnoNoMercy.minPlayers, maxPlayers: UnoNoMercy.maxPlayers, isReady: true,
                 make: { UnoNoMercy(seats: $0, seed: $1) }),
        GameInfo(id: "crazy8", title: CrazyEights.title, summary: CrazyEights.summary, rules: CrazyEights.rules,
                 minPlayers: CrazyEights.minPlayers, maxPlayers: CrazyEights.maxPlayers, isReady: true,
                 make: { CrazyEights(seats: $0, seed: $1) }),
        GameInfo(id: "gofish", title: GoFish.title, summary: GoFish.summary, rules: GoFish.rules,
                 minPlayers: GoFish.minPlayers, maxPlayers: GoFish.maxPlayers, isReady: true,
                 make: { GoFish(seats: $0, seed: $1) }),
        GameInfo(id: "blackjack", title: Blackjack.title, summary: Blackjack.summary, rules: Blackjack.rules,
                 minPlayers: Blackjack.minPlayers, maxPlayers: Blackjack.maxPlayers, isReady: true,
                 make: { Blackjack(seats: $0, seed: $1) }),
        GameInfo(id: "connect4", title: ConnectFour.title, summary: ConnectFour.summary, rules: ConnectFour.rules,
                 minPlayers: ConnectFour.minPlayers, maxPlayers: ConnectFour.maxPlayers, isReady: true,
                 make: { ConnectFour(seats: $0, seed: $1) }),
        GameInfo(id: "spades", title: Spades.title, summary: Spades.summary, rules: Spades.rules,
                 minPlayers: Spades.minPlayers, maxPlayers: Spades.maxPlayers, isReady: true,
                 make: { Spades(seats: $0, seed: $1) }),
        GameInfo(id: "hearts", title: Hearts.title, summary: Hearts.summary, rules: Hearts.rules,
                 minPlayers: Hearts.minPlayers, maxPlayers: Hearts.maxPlayers, isReady: true,
                 make: { Hearts(seats: $0, seed: $1) }),
        GameInfo(id: "dominoes", title: Dominoes.title, summary: Dominoes.summary, rules: Dominoes.rules,
                 minPlayers: Dominoes.minPlayers, maxPlayers: Dominoes.maxPlayers, isReady: true,
                 make: { Dominoes(seats: $0, seed: $1) }),
        GameInfo(id: "chess", title: Chess.title, summary: Chess.summary, rules: Chess.rules,
                 minPlayers: Chess.minPlayers, maxPlayers: Chess.maxPlayers, isReady: true,
                 make: { Chess(seats: $0, seed: $1) }),
        GameInfo(id: "werewolf", title: Werewolf.title, summary: Werewolf.summary, rules: Werewolf.rules,
                 minPlayers: Werewolf.minPlayers, maxPlayers: Werewolf.maxPlayers, isReady: true,
                 soundtrack: "Werewolf",
                 make: { Werewolf(seats: $0, seed: $1) }),
        GameInfo(id: "monopoly", title: Monopoly.title, summary: Monopoly.summary, rules: Monopoly.rules,
                 minPlayers: Monopoly.minPlayers, maxPlayers: Monopoly.maxPlayers, isReady: true,
                 soundtrack: "Monopoly",
                 make: { Monopoly(seats: $0, seed: $1) }),
        GameInfo(id: "battleship", title: Battleship.title, summary: Battleship.summary, rules: Battleship.rules,
                 minPlayers: Battleship.minPlayers, maxPlayers: Battleship.maxPlayers, isReady: true,
                 soundtrack: "Battleship",
                 make: { Battleship(seats: $0, seed: $1) }),
    ]

    private static func soon(_ id: String, _ title: String, _ summary: String) -> GameInfo {
        GameInfo(id: id, title: title, summary: summary, rules: "Coming soon.", minPlayers: 2, maxPlayers: 4,
                 isReady: false, make: { seats, seed in Farkle(seats: seats, seed: seed) })
    }

    /// Names for bot players.
    public static let botNames = ["Ava", "Marcus", "Lily", "Diego", "Nora", "Theo", "Maya", "Sam", "Zoe", "Leo"]
}
