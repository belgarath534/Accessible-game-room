import Foundation

/// A game in progress, kept on the phone so it can be continued later.
/// It stores the players, the dice seed and every move made. Loading plays the moves again
/// from the start, which gives back exactly the same table. Some bots use the dice when they
/// choose, so moves a bot chose are marked and the bot chooses again while loading.
public struct SavedGame: Codable, Sendable {
    public var gameID: String
    public var seats: [Seat]
    public var seed: UInt64
    public var moves: [String]
    /// True for each move a bot chose (botChoice was asked before it was made).
    public var botMoves: [Bool]
    public var savedAt: Date

    public init(gameID: String, seats: [Seat], seed: UInt64, moves: [String], botMoves: [Bool], savedAt: Date = Date()) {
        self.gameID = gameID
        self.seats = seats
        self.seed = seed
        self.moves = moves
        self.botMoves = botMoves
        self.savedAt = savedAt
    }

    enum CodingKeys: String, CodingKey { case gameID, seats, seed, moves, botMoves, savedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gameID = try c.decode(String.self, forKey: .gameID)
        seats = try c.decode([Seat].self, forKey: .seats)
        seed = try c.decode(UInt64.self, forKey: .seed)
        moves = try c.decode([String].self, forKey: .moves)
        botMoves = try c.decodeIfPresent([Bool].self, forKey: .botMoves) ?? moves.map { _ in false }
        savedAt = try c.decode(Date.self, forKey: .savedAt)
    }

    /// Plays the saved moves again. Nil if the game is unknown or the moves don't fit any more.
    public func restore() -> TableGame? {
        guard let info = Catalog.games.first(where: { $0.id == gameID }) else { return nil }
        let game = info.start(seats: seats, seed: seed)
        for (i, move) in moves.enumerated() {
            guard !game.isOver else { return nil }
            if i < botMoves.count && botMoves[i] {
                // Let the bot choose again, so its use of the dice matches; it must pick the same move.
                guard game.botChoice() == move else { return nil }
            }
            game.perform(move)
        }
        return game.isOver ? nil : game
    }
}

/// Saved games on disk, one per game type.
public struct SaveStore: Sendable {
    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    /// The app's own folder for saved games.
    public static var standard: SaveStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return SaveStore(folder: base.appendingPathComponent("Saved games", isDirectory: true))
    }

    private func file(_ gameID: String) -> URL { folder.appendingPathComponent("\(gameID).json") }

    public func load(_ gameID: String) -> SavedGame? {
        guard let data = try? Data(contentsOf: file(gameID)) else { return nil }
        return try? JSONDecoder().decode(SavedGame.self, from: data)
    }

    public func save(_ game: SavedGame) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(game) else { return }
        try? data.write(to: file(game.gameID), options: .atomic)
    }

    public func delete(_ gameID: String) {
        try? FileManager.default.removeItem(at: file(gameID))
    }
}
