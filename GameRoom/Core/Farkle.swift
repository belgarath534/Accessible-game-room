import Foundation

/// Farkle, the dice game. Roll six dice, keep the ones that score, then roll the rest
/// or bank your points. Roll nothing that scores and you lose the turn's points.
public final class Farkle: TableGame {
    public static let title = "Farkle"
    public static let summary = "Push your luck dice game. Keep scoring dice, roll again or bank. First to 10,000 wins."
    public static let rules = """
    Everyone takes turns. On your turn you roll six dice.
    After each roll, keep at least one scoring die. Then either roll the dice you did not keep, or bank your points and end your turn.
    If a roll has nothing that scores, that is a Farkle: you lose every point from this turn.
    If all six dice score, that is hot dice: you get to roll all six again.
    Scoring: a single 1 is 100. A single 5 is 50. Three of a kind is the number times 100, and three 1s are 1,000. \
    Four of a kind is 1,000, five of a kind 2,000 and six of a kind 3,000. \
    A straight from 1 to 6 is 1,500. Three pairs is 1,500, and four of a kind with a pair also counts as three pairs. Two sets of three is 2,500.
    Dice only score inside the roll they came from.
    When someone reaches 10,000, everyone else gets one last turn. The highest score wins.
    """
    public static let minPlayers = 2
    public static let maxPlayers = 6

    public let target: Int
    public private(set) var seats: [Seat]
    public private(set) var scores: [Int]
    public private(set) var currentSeat: Int?

    /// Dice on the table from the last roll (values 1 to 6). Empty before the first roll of a turn.
    public private(set) var roll: [Int] = []
    /// Positions in `roll` the player has chosen to keep.
    public private(set) var kept: Set<Int> = []
    /// Points set aside this turn from earlier rolls.
    public private(set) var turnScore = 0
    /// Dice that will be thrown on the next roll.
    public private(set) var diceToRoll = 6

    /// Set when someone reaches the target. Each other player then gets one more turn.
    private var finalRoundStarter: Int?
    private var rng: SeededRandom

    public init(seats: [Seat], target: Int = 10_000, seed: UInt64? = nil) {
        precondition(seats.count >= Self.minPlayers && seats.count <= Self.maxPlayers)
        self.seats = seats
        self.target = target
        scores = Array(repeating: 0, count: seats.count)
        currentSeat = 0
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
    }

    // MARK: State in words

    public var isOver: Bool { currentSeat == nil }

    public var winners: [Int] {
        guard isOver, let best = scores.max() else { return [] }
        return scores.indices.filter { scores[$0] == best }
    }

    private var keptValues: [Int] { kept.sorted().map { roll[$0] } }
    private var keptScore: Int? { kept.isEmpty ? nil : Farkle.score(keptValues) }

    public var status: String {
        guard let seat = currentSeat else {
            return "Game over. " + winnerLine
        }
        var parts = ["\(possessive(seats[seat].name)) turn."]
        if roll.isEmpty {
            parts.append("Ready to roll \(plural(diceToRoll, "die", "dice")).")
        } else {
            parts.append("Dice: \(diceList(roll)).")
            if let k = keptScore {
                parts.append("Keeping \(spokenList(keptValues.map(String.init))) for \(k).")
            } else if !kept.isEmpty {
                parts.append("The dice you picked do not all score.")
            }
        }
        if turnScore > 0 { parts.append("Turn score \(turnScore).") }
        parts.append("Total \(scores[seat]).")
        if finalRoundStarter != nil { parts.append("Final round.") }
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        seats.indices.map { i in
            var line = "\(seats[i].name): \(scores[i])"
            if i == currentSeat { line += ", playing now" }
            return line
        }
    }

    public var tableDescription: String {
        var lines = ["Farkle, playing to \(target)."]
        lines += scoreboard.map { $0 + "." }
        if let seat = currentSeat, !roll.isEmpty {
            lines.append("On the table for \(seats[seat].name):")
            for (i, v) in roll.enumerated() {
                lines.append("Die \(i + 1): \(v)\(kept.contains(i) ? ", kept" : "").")
            }
            let best = Farkle.bestKeep(roll)
            lines.append("Best you can keep: \(spokenList(best.map { String(roll[$0]) })) for \(Farkle.score(best.map { roll[$0] }) ?? 0).")
        }
        return lines.joined(separator: "\n")
    }

    private var winnerLine: String {
        let w = winners
        if w.count == 1 { return "\(seats[w[0]].name) \(seats[w[0]].name == "You" ? "win" : "wins") with \(scores[w[0]])." }
        return "Tie between \(spokenList(w.map { seats[$0].name })) with \(scores[w[0]])."
    }

    // MARK: Actions

    public func actions() -> [GameAction] {
        guard currentSeat != nil else { return [] }
        if roll.isEmpty {
            return [GameAction(id: "roll", label: "Roll \(plural(diceToRoll, "die", "dice"))")]
        }
        var list: [GameAction] = []
        for (i, v) in roll.enumerated() {
            let scoresAlone = v == 1 || v == 5
            list.append(GameAction(
                id: "keep\(i)",
                label: "Die \(i + 1): \(v)",
                hint: kept.contains(i) ? "Kept. Double tap to put it back." : (scoresAlone ? "Scores on its own. Double tap to keep." : "Double tap to keep."),
                kind: .toggle(isOn: kept.contains(i))))
        }
        list.append(GameAction(id: "best", label: "Keep best dice", hint: "Picks the dice that score the most."))
        let valid = keptScore != nil
        let left = diceToRoll - kept.count
        let next = left == 0 ? 6 : left
        let pending = turnScore + (keptScore ?? 0)
        list.append(GameAction(id: "reroll",
                               label: left == 0 ? "Hot dice! Roll all 6 again" : "Roll \(plural(next, "die", "dice"))",
                               hint: valid ? "Keeps \(pending) points this turn and rolls." : "Keep at least one scoring die first.",
                               isEnabled: valid))
        list.append(GameAction(id: "bank",
                               label: valid ? "Bank \(pending) points" : "Bank",
                               hint: valid ? "Adds \(pending) to your total and ends your turn." : "Keep at least one scoring die first.",
                               isEnabled: valid))
        return list
    }

    @discardableResult
    public func perform(_ actionID: String) -> [GameEvent] {
        guard let seat = currentSeat,
              let action = actions().first(where: { $0.id == actionID }) else {
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
        guard action.isEnabled else {
            return [GameEvent(action.hint ?? "Not yet.", sound: .error)]
        }
        let name = seats[seat].name

        switch actionID {
        case "roll":
            return throwDice()

        case "best":
            kept = Set(Farkle.bestKeep(roll))
            return [GameEvent("Keeping \(spokenList(keptValues.map(String.init))) for \(keptScore ?? 0).", sound: .select)]

        case "reroll":
            let gained = keptScore ?? 0
            let keptText = spokenList(keptValues.map(String.init))
            turnScore += gained
            let left = diceToRoll - kept.count
            var events: [GameEvent] = []
            if left == 0 {
                diceToRoll = 6
                events.append(GameEvent("\(name) \(verb(name, "keep", "keeps")) \(keptText). Hot dice! \(turnScore) so far, rolling all 6 again.", sound: .chips))
            } else {
                diceToRoll = left
                events.append(GameEvent("\(name) \(verb(name, "keep", "keeps")) \(keptText) for \(gained). \(turnScore) so far.", sound: .chips))
            }
            return events + throwDice()

        case "bank":
            let banked = turnScore + (keptScore ?? 0)
            scores[seat] += banked
            var events = [GameEvent("\(name) \(verb(name, "bank", "banks")) \(banked). Total \(scores[seat]).", sound: .bank)]
            if finalRoundStarter == nil, scores[seat] >= target {
                finalRoundStarter = seat
                events.append(GameEvent("\(name) \(verb(name, "reach", "reaches")) \(target)! Everyone else gets one last turn."))
            }
            return events + endTurn()

        default:
            if actionID.hasPrefix("keep"), let i = Int(actionID.dropFirst(4)), roll.indices.contains(i) {
                if kept.contains(i) {
                    kept.remove(i)
                    return [GameEvent("Put back \(roll[i]).", sound: .deselect)]
                }
                kept.insert(i)
                if let k = keptScore {
                    return [GameEvent("Keeping \(spokenList(keptValues.map(String.init))) for \(k).", sound: .select)]
                }
                return [GameEvent("Kept \(roll[i]). That doesn't score yet.", sound: .select)]
            }
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
    }

    private func throwDice() -> [GameEvent] {
        guard let seat = currentSeat else { return [] }
        roll = (0..<diceToRoll).map { _ in Int.random(in: 1...6, using: &rng) }
        kept = []
        let name = seats[seat].name
        var events = [GameEvent("\(name) \(verb(name, "roll", "rolls")) \(diceList(roll)).",
                                sound: diceToRoll == 1 ? .dieThrow : .diceThrow)]
        if Farkle.bestKeep(roll).isEmpty {
            let lost = turnScore
            events.append(GameEvent(lost > 0 ? "Farkle! \(name) \(verb(name, "lose", "loses")) \(lost) points." : "Farkle! Nothing scores.",
                                    sound: .bust))
            events += endTurn()
        }
        return events
    }

    private func endTurn() -> [GameEvent] {
        guard let seat = currentSeat else { return [] }
        roll = []
        kept = []
        turnScore = 0
        diceToRoll = 6
        let next = (seat + 1) % seats.count
        if let starter = finalRoundStarter, next == starter {
            currentSeat = nil
            let w = winners
            let mine = w.contains { !seats[$0].isBot }
            return [GameEvent("Game over. " + winnerLine, sound: mine ? .win : .lose)]
        }
        currentSeat = next
        return [GameEvent("\(possessive(seats[next].name)) turn. \(seats[next].name) \(verb(seats[next].name, "have", "has")) \(scores[next]).", sound: .turn)]
    }

    // MARK: Bot

    public func botChoice() -> String {
        guard let seat = currentSeat else { return "" }
        if roll.isEmpty { return "roll" }
        let best = Set(Farkle.bestKeep(roll, preferFewer: true))
        if kept != best {
            // Fix the selection one die at a time, the way a person would.
            if let wrong = kept.subtracting(best).first { return "keep\(wrong)" }
            if let missing = best.subtracting(kept).sorted().first { return "keep\(missing)" }
        }
        let pending = turnScore + (keptScore ?? 0)
        let left = diceToRoll - kept.count
        let next = left == 0 ? 6 : left
        if scores[seat] + pending >= target, finalRoundStarter == nil { return "bank" }
        if finalRoundStarter != nil {
            // Last turn: keep going until ahead of the leader.
            let lead = scores.enumerated().filter { $0.offset != seat }.map(\.element).max() ?? 0
            return scores[seat] + pending > lead ? "bank" : "reroll"
        }
        let bankAt: Int
        switch next {
        case 6: bankAt = 3_000
        case 5: bankAt = 2_000
        case 4: bankAt = 1_000
        case 3: bankAt = 400
        default: bankAt = 300
        }
        return pending >= bankAt ? "bank" : "reroll"
    }

    // MARK: Scoring

    /// Points for a set of dice when every die has to count. Nil if any die doesn't score.
    public static func score(_ dice: [Int]) -> Int? {
        guard !dice.isEmpty, dice.allSatisfy({ (1...6).contains($0) }) else { return nil }
        var counts = Array(repeating: 0, count: 7)
        for d in dice { counts[d] += 1 }
        return best(counts)
    }

    private static func best(_ counts: [Int]) -> Int? {
        let total = counts.reduce(0, +)
        if total == 0 { return 0 }
        var options: [Int] = []
        if total == 6 {
            let groups = counts[1...6].filter { $0 > 0 }.sorted()
            if groups == [1, 1, 1, 1, 1, 1] { options.append(1_500) }
            if groups == [2, 2, 2] || groups == [2, 4] { options.append(1_500) }
            if groups == [3, 3] { options.append(2_500) }
        }
        guard let face = (1...6).first(where: { counts[$0] > 0 }) else { return 0 }
        if face == 1 || face == 5 {
            var rest = counts
            rest[face] -= 1
            if let r = best(rest) { options.append((face == 1 ? 100 : 50) + r) }
        }
        if counts[face] >= 3 {
            for k in 3...counts[face] {
                var rest = counts
                rest[face] -= k
                let base: Int
                switch k {
                case 3: base = face == 1 ? 1_000 : face * 100
                case 4: base = 1_000
                case 5: base = 2_000
                default: base = 3_000
                }
                if let r = best(rest) { options.append(base + r) }
            }
        }
        return options.max()
    }

    /// The positions to keep for the most points. Empty when nothing scores (a Farkle).
    /// With `preferFewer`, a bot skips a lone 5 when it already has something better,
    /// so it has more dice to roll.
    public static func bestKeep(_ roll: [Int], preferFewer: Bool = false) -> [Int] {
        var bestSet: [Int] = []
        var bestValue = Int.min
        let n = roll.count
        guard n > 0 else { return [] }
        for mask in 1..<(1 << n) {
            let idx = (0..<n).filter { mask & (1 << $0) != 0 }
            guard let s = score(idx.map { roll[$0] }) else { continue }
            let hot = idx.count == n
            let value = preferFewer ? s + (hot ? 400 : (n - idx.count) * 60) : s * 10 - idx.count
            if value > bestValue {
                bestValue = value
                bestSet = idx
            }
        }
        return bestSet
    }

    // MARK: Words

    private func diceList(_ dice: [Int]) -> String { spokenList(dice.map(String.init)) }
}

/// "Your" for the player called You, otherwise "Sam's".
func possessive(_ name: String) -> String { name == "You" ? "Your" : "\(name)'s" }

/// "You roll" but "Sam rolls".
func verb(_ name: String, _ you: String, _ other: String) -> String { name == "You" ? you : other }
