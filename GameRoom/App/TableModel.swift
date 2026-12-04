import Foundation
import SwiftUI

/// One game being played on this phone: runs the bots, plays sounds and speaks what happens.
@MainActor
final class TableModel: ObservableObject {
    let info: GameInfo
    let game: TableGame

    @Published private(set) var status = ""
    @Published private(set) var actions: [GameAction] = []
    @Published private(set) var log: [String] = []
    @Published private(set) var botIsPlaying = false

    private var botTask: Task<Void, Never>?
    /// For games that can be saved: the dice seed and every move so far.
    private let seed: UInt64
    private var moves: [String] = []
    private var botMoves: [Bool] = []
    private let resumed: Bool

    init(info: GameInfo, botCount: Int) {
        self.info = info
        let you = Seat(name: GameSettings.shared.playerName.isEmpty ? "You" : GameSettings.shared.playerName, isBot: false)
        let bots = Catalog.botNames.shuffled().prefix(min(max(botCount, info.botRange.lowerBound), info.botRange.upperBound)).map { Seat(name: $0, isBot: true) }
        seed = UInt64.random(in: 1...UInt64.max)
        game = info.start(seats: [you] + bots, seed: seed)
        resumed = false
        // A new game replaces the old saved one.
        if info.canSave { SaveStore.standard.delete(info.id) }
    }

    /// For the App Store screenshots: a set game at the player's turn. Never saved.
    init(screenshot id: String) {
        guard let t = StoreShots.table(for: id) else { fatalError("No screenshot plan for \(id)") }
        info = t.info
        game = t.game
        seed = 1
        resumed = false
        log = t.log
    }

    /// Continues a saved game. `game` is the saved game already played back.
    init(info: GameInfo, saved: SavedGame, game: TableGame) {
        self.info = info
        self.game = game
        seed = saved.seed
        moves = saved.moves
        botMoves = saved.botMoves
        resumed = true
    }

    /// Records a move and saves the game, or removes the save once the game is over.
    private func record(_ move: String, bot: Bool) {
        guard info.canSave else { return }
        moves.append(move)
        botMoves.append(bot)
        if game.isOver {
            SaveStore.standard.delete(info.id)
        } else {
            SaveStore.standard.save(SavedGame(gameID: info.id, seats: game.seats, seed: seed, moves: moves, botMoves: botMoves))
        }
    }

    var isMyTurn: Bool {
        guard let seat = game.currentSeat else { return false }
        return !game.seats[seat].isBot
    }

    func begin() {
        let names = spokenList(game.seats.map(\.name))
        let opening = resumed ? "Welcome back to \(info.title). Playing with \(names). \(game.status)"
                              : "\(info.title). Playing with \(names). \(game.status)"
        log.append(opening)
        Speaker.shared.say(opening, interrupt: true)
        Effects.shared.play(.cardShuffle)
        refresh()
        runBots()
    }

    func leave() {
        botTask?.cancel()
        botTask = nil
        Speaker.shared.stop()
    }

    /// The player pressed a button.
    func tap(_ action: GameAction) {
        guard isMyTurn else {
            Effects.shared.play(.error)
            Speaker.shared.say("Wait for your turn.", interrupt: true)
            return
        }
        let events = game.perform(action.id)
        record(action.id, bot: false)
        show(events, fromBot: false)
        refresh()
        runBots()
    }

    func sayStatus() { Speaker.shared.say(game.status, interrupt: true) }
    func sayScores() { Speaker.shared.say(game.scoreboard.joined(separator: ". "), interrupt: true) }
    func sayTable() { Speaker.shared.say(game.tableDescription, interrupt: true) }
    func repeatLast() { Speaker.shared.say(log.last ?? game.status, interrupt: true) }

    private func refresh() {
        status = game.status
        actions = isMyTurn ? game.actions() : []
    }

    private func show(_ events: [GameEvent], fromBot: Bool) {
        for (i, e) in events.enumerated() {
            if let cue = e.sound {
                // A shot lands a moment after the cannon fires.
                if [.hit, .splash, .sunk].contains(cue) {
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 900_000_000)
                        Effects.shared.play(cue)
                    }
                } else {
                    Effects.shared.play(cue)
                }
            }
            let pickingDice = e.sound == .select || e.sound == .deselect
            // Bots picking up dice one by one is a lot of talking, so only the result is spoken.
            if fromBot && pickingDice && !GameSettings.shared.verboseBots { continue }
            log.append(e.text)
            if log.count > 200 { log.removeFirst(log.count - 200) }
            Speaker.shared.say(e.text, interrupt: !fromBot && i == 0)
        }
        if game.isOver { Music.shared.setDucked(false) }
    }

    private func runBots() {
        guard botTask == nil else { return }
        botTask = Task { [weak self] in
            var quickMove = false
            while let self, !Task.isCancelled, let seat = self.game.currentSeat, self.game.seats[seat].isBot {
                self.botIsPlaying = true
                await Speaker.shared.waitUntilQuiet()
                // Picking up dice is quick; rolling and banking get a real pause.
                let pause = quickMove ? min(0.25, GameSettings.shared.botSpeed.pause) : GameSettings.shared.botSpeed.pause
                try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
                if Task.isCancelled { break }
                let choice = self.game.botChoice()
                let events = self.game.perform(choice)
                self.record(choice, bot: true)
                quickMove = events.allSatisfy { $0.sound == .select || $0.sound == .deselect }
                self.show(events, fromBot: true)
                self.refresh()
            }
            self?.botIsPlaying = false
            self?.botTask = nil
        }
    }
}
