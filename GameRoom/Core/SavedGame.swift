import Foundation

/// A game in progress, kept on the phone so it can be continued later.
/// It stores the players, the dice seed and every move made. Loading plays the moves again
/// from the start, which gives back exactly the same table.
public struct SavedGame: Codable, Sendable {
    public var gameID: String
    public var seats: [Seat]
    public var seed: UInt64
    public var moves: [String]
    public var savedAt: Date

    public init(gameID: String, seats: [Seat], seed: UInt64, moves: [String], savedAt: Date = Date()) {
        self.gameID = gameID
        self.seats = seats
        self.seed = seed
        self.moves = moves
        self.savedAt = savedAt
    }

    /// Plays the saved moves again. Nil if the game is unknown or the moves don't fit any more.
    public func restore() -> TableGame? {
        guard let info = Catalog.games.first(where: { $0.id == gameID }) else { return nil }
        let game = info.start(seats: seats, seed: seed)
        for move in moves {
            guard !game.isOver else { return nil }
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
