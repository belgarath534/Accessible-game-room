import Foundation

/// Sets up games for the App Store screenshots: a fixed deal, played by bots
/// until it is the player's turn. Only used when the app is started with `-shot <game id>`.
public enum StoreShots {
    /// Game id, then how many moves to play before the picture, and the seed for the deal.
    public static let plans: [String: (moves: Int, seed: UInt64)] = [
        "chess": (13, 7),
        "werewolf": (3, 11),
        "dominoes": (6, 5),
        "spades": (9, 3),
        "farkle": (4, 2),
    ]

    public static func table(for id: String) -> (info: GameInfo, game: TableGame, log: [String])? {
        guard let info = Catalog.games.first(where: { $0.id == id }), info.isReady else { return nil }
        let plan = plans[id] ?? (0, 1)
        let bots = Catalog.botNames.prefix(info.defaultBots).map { Seat(name: $0, isBot: true) }
        let game = info.start(seats: [Seat(name: "You", isBot: false)] + bots, seed: plan.seed)
        var log: [String] = []
        var played = 0
        while !game.isOver, played < 3000 {
            if played >= plan.moves, let seat = game.currentSeat, !game.seats[seat].isBot { break }
            log += game.perform(game.botChoice()).map(\.text)
            played += 1
        }
        return (info, game, log)
    }
}
