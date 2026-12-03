import Foundation

/// Yahtzee. Roll five dice up to three times a turn, then fill one box on your score card.
public final class Yahtzee: TableGame {
    public static let title = "Yahtzee"
    public static let summary = "Roll five dice up to three times and fill your score card. Thirteen rounds, highest total wins."
    public static let rules = """
    The game has 13 rounds. Each round, everyone gets one turn.
    On your turn, roll all five dice. Then you can hold any dice and roll the rest, up to three rolls in total.
    After any roll, choose one empty box on your score card to score the dice. You must fill a box every turn, even if it scores zero.
    Upper section: Ones to Sixes score the total of that number. If the upper section adds up to 63 or more, you get a 35 point bonus.
    Three of a kind and Four of a kind score the total of all five dice.
    Full house, three of one number and two of another, scores 25. Small straight, four in a row, scores 30. Large straight, five in a row, scores 40.
    Yahtzee, all five dice the same, scores 50. Chance scores the total of all five dice.
    Every extra Yahtzee after your first 50 is worth a 100 point bonus. It then works as a joker: score it in the matching upper box if that's empty, otherwise in any lower box, where full house and straights count in full.
    After 13 rounds, the highest total wins.
    """
    public static let minPlayers = 2
    public static let maxPlayers = 6

    public enum Box: Int, CaseIterable, Sendable {
        case ones, twos, threes, fours, fives, sixes
        case threeKind, fourKind, fullHouse, smallStraight, largeStraight, yahtzee, chance

        public var name: String {
            ["Ones", "Twos", "Threes", "Fours", "Fives", "Sixes", "Three of a kind", "Four of a kind",
             "Full house", "Small straight", "Large straight", "Yahtzee", "Chance"][rawValue]
        }

        var isUpper: Bool { rawValue < 6 }
    }

    public private(set) var seats: [Seat]
    /// Each player's score card. Nil means the box is still empty.
    public private(set) var cards: [[Box: Int]]
    public private(set) var yahtzeeBonus: [Int]
    public private(set) var currentSeat: Int?
    public private(set) var round = 1
    public private(set) var dice: [Int] = []
    public private(set) var held: Set<Int> = []
    public private(set) var rollsUsed = 0
    private var rng: SeededRandom

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count >= Self.minPlayers && seats.count <= Self.maxPlayers)
        self.seats = seats
        cards = Array(repeating: [:], count: seats.count)
        yahtzeeBonus = Array(repeating: 0, count: seats.count)
        currentSeat = 0
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
    }

    // MARK: Scoring

    /// What the dice would score in a box, with the joker rule applied when it's an extra Yahtzee.
    public func score(_ box: Box, dice: [Int], card: [Box: Int]) -> Int {
        var counts = Array(repeating: 0, count: 7)
        for d in dice { counts[d] += 1 }
        let total = dice.reduce(0, +)
        let isYahtzee = counts.contains(5)
        let joker = isYahtzee && card[.yahtzee] != nil
        switch box {
        case .ones, .twos, .threes, .fours, .fives, .sixes:
            let face = box.rawValue + 1
            return counts[face] * face
        case .threeKind: return counts.contains { $0 >= 3 } ? total : 0
        case .fourKind: return counts.contains { $0 >= 4 } ? total : 0
        case .fullHouse: return (counts.contains(3) && counts.contains(2)) || joker ? 25 : 0
        case .smallStraight:
            let runs = [[1, 2, 3, 4], [2, 3, 4, 5], [3, 4, 5, 6]]
            return runs.contains { $0.allSatisfy { counts[$0] > 0 } } || joker ? 30 : 0
        case .largeStraight:
            return (1...5).allSatisfy { counts[$0] == 1 } || (2...6).allSatisfy { counts[$0] == 1 } || joker ? 40 : 0
        case .yahtzee: return isYahtzee ? 50 : 0
        case .chance: return total
        }
    }

    /// Boxes the current dice may go in. With an extra Yahtzee the joker rule narrows the choice.
    func allowedBoxes(seat: Int) -> [Box] {
        let card = cards[seat]
        let open = Box.allCases.filter { card[$0] == nil }
        let isYahtzee = dice.count == 5 && Set(dice).count == 1
        guard isYahtzee, card[.yahtzee] != nil else { return open }
        let upper = Box(rawValue: dice[0] - 1)!
        if card[upper] == nil { return [upper] }
        let lower = open.filter { !$0.isUpper }
        return lower.isEmpty ? open : lower
    }

    public func upperTotal(_ seat: Int) -> Int {
        Box.allCases.filter(\.isUpper).compactMap { cards[seat][$0] }.reduce(0, +)
    }

    public func total(_ seat: Int) -> Int {
        let all = cards[seat].values.reduce(0, +)
        return all + (upperTotal(seat) >= 63 ? 35 : 0) + yahtzeeBonus[seat]
    }

    // MARK: Words

    public var isOver: Bool { currentSeat == nil }

    public var winners: [Int] {
        guard isOver else { return [] }
        let best = seats.indices.map(total).max() ?? 0
        return seats.indices.filter { total($0) == best }
    }

    private func diceList(_ d: [Int]) -> String { spokenList(d.map(String.init)) }

    public var status: String {
        guard let seat = currentSeat else { return "Game over. " + winnerLine }
        let name = seats[seat].name
        var parts = ["Round \(round) of 13. \(possessive(name)) turn."]
        if dice.isEmpty {
            parts.append("Ready to roll.")
        } else {
            parts.append("Dice: \(diceList(dice)).")
            if !held.isEmpty { parts.append("Holding \(diceList(held.sorted().map { dice[$0] })).") }
            let left = 3 - rollsUsed
            parts.append(left > 0 ? "\(plural(left, "roll", "rolls")) left." : "No rolls left. Pick a box.")
        }
        parts.append("Total \(total(seat)).")
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        seats.indices.map { i in
            var line = "\(seats[i].name): \(total(i))"
            if i == currentSeat { line += ", playing now" }
            return line
        }
    }

    public var tableDescription: String {
        // Your own card first; with only bots, whoever is playing.
        guard let seat = seats.indices.first(where: { !seats[$0].isBot }) ?? currentSeat ?? seats.indices.first else { return "" }
        let card = cards[seat]
        var lines = ["\(possessive(seats[seat].name)) score card:"]
        for box in Box.allCases {
            if let v = card[box] { lines.append("\(box.name): \(v).") } else { lines.append("\(box.name): empty.") }
        }
        let upper = upperTotal(seat)
        lines.append(upper >= 63 ? "Upper bonus: 35, earned." : "Upper section: \(upper) of 63 for the bonus.")
        if yahtzeeBonus[seat] > 0 { lines.append("Yahtzee bonus: \(yahtzeeBonus[seat]).") }
        lines.append("Total: \(total(seat)).")
        lines += ["Scores:"] + scoreboard.map { $0 + "." }
        return lines.joined(separator: "\n")
    }

    private var winnerLine: String {
        let w = winners
        if w.count == 1 { return "\(seats[w[0]].name) \(verb(seats[w[0]].name, "win", "wins")) with \(total(w[0]))." }
        return "Tie between \(spokenList(w.map { seats[$0].name })) with \(total(w[0]))."
    }

    // MARK: Actions

    public func actions() -> [GameAction] {
        guard let seat = currentSeat else { return [] }
        if dice.isEmpty { return [GameAction(id: "roll", label: "Roll 5 dice")] }
        var list: [GameAction] = []
        if rollsUsed < 3 {
            for (i, v) in dice.enumerated() {
                list.append(GameAction(id: "keep\(i)", label: "Die \(i + 1): \(v)",
                                       hint: held.contains(i) ? "Held. Double tap to let it roll." : "Double tap to hold it.",
                                       kind: .toggle(isOn: held.contains(i))))
            }
            let left = 3 - rollsUsed
            list.append(GameAction(id: "reroll",
                                   label: held.count == 5 ? "Roll again" : "Roll \(plural(5 - held.count, "die", "dice")), \(plural(left, "roll", "rolls")) left",
                                   hint: held.count == 5 ? "Let at least one die go first." : nil,
                                   isEnabled: held.count < 5))
        }
        for box in allowedBoxes(seat: seat) {
            let s = score(box, dice: dice, card: cards[seat])
            list.append(GameAction(id: "box\(box.rawValue)", label: "Score \(box.name): \(s)"))
        }
        return list
    }

    @discardableResult
    public func perform(_ actionID: String) -> [GameEvent] {
        guard let seat = currentSeat,
              let action = actions().first(where: { $0.id == actionID }) else {
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
        guard action.isEnabled else { return [GameEvent(action.hint ?? "Not yet.", sound: .error)] }
        let name = seats[seat].name

        if actionID == "roll" || actionID == "reroll" {
            if dice.isEmpty { dice = Array(repeating: 1, count: 5) }
            for i in 0..<5 where !held.contains(i) { dice[i] = Int.random(in: 1...6, using: &rng) }
            rollsUsed += 1
            let line = "\(name) \(verb(name, "roll", "rolls")): \(diceList(dice))."
            var events = [GameEvent(line, sound: 5 - held.count == 1 ? .dieThrow : .diceThrow)]
            if Set(dice).count == 1 { events.append(GameEvent("Yahtzee!", sound: .uno)) }
            return events
        }

        if actionID.hasPrefix("keep"), let i = Int(actionID.dropFirst(4)), dice.indices.contains(i) {
            if held.contains(i) {
                held.remove(i)
                return [GameEvent("Let go of \(dice[i]).", sound: .deselect)]
            }
            held.insert(i)
            return [GameEvent("Holding \(diceList(held.sorted().map { dice[$0] })).", sound: .select)]
        }

        if actionID.hasPrefix("box"), let raw = Int(actionID.dropFirst(3)), let box = Box(rawValue: raw) {
            var events: [GameEvent] = []
            let isYahtzee = Set(dice).count == 1
            if isYahtzee, cards[seat][.yahtzee] == 50 {
                yahtzeeBonus[seat] += 100
                events.append(GameEvent("Yahtzee bonus! 100 points.", sound: .coins))
            }
            let s = score(box, dice: dice, card: cards[seat])
            let upperBefore = upperTotal(seat)
            cards[seat][box] = s
            events.append(GameEvent("\(name) \(verb(name, "score", "scores")) \(s) in \(box.name). Total \(total(seat)).",
                                    sound: s > 0 ? .chips : .bust))
            if upperBefore < 63, upperTotal(seat) >= 63 {
                events.append(GameEvent("\(name) \(verb(name, "earn", "earns")) the 35 point upper bonus!", sound: .coins))
            }
            return events + endTurn(from: seat)
        }
        return [GameEvent("You can't do that right now.", sound: .error)]
    }

    private func endTurn(from seat: Int) -> [GameEvent] {
        dice = []
        held = []
        rollsUsed = 0
        var next = seat + 1
        if next == seats.count {
            next = 0
            round += 1
        }
        if round > 13 {
            currentSeat = nil
            round = 13
            let human = winners.contains { !seats[$0].isBot }
            return [GameEvent("Game over. " + winnerLine, sound: human ? .win : .lose)]
        }
        currentSeat = next
        let n = seats[next].name
        let roundText = next == 0 ? "Round \(round). " : ""
        return [GameEvent("\(roundText)\(possessive(n)) turn. \(n) \(verb(n, "have", "has")) \(total(next)).", sound: .turn)]
    }

    // MARK: Bot

    public func botChoice() -> String {
        guard let seat = currentSeat else { return "" }
        if dice.isEmpty { return "roll" }
        let card = cards[seat]
        let boxes = allowedBoxes(seat: seat)

        // Score right away when the roll is already great.
        let great: [Box] = [.yahtzee, .largeStraight, .fullHouse]
        if let g = boxes.first(where: { great.contains($0) && score($0, dice: dice, card: card) > 0 }) {
            if rollsUsed == 3 || g != .fullHouse || card[.yahtzee] != nil || !boxes.contains(.yahtzee) {
                return "box\(g.rawValue)"
            }
        }

        if rollsUsed < 3 {
            let want = wantedHolds(card: card)
            if want != held {
                if let wrong = held.subtracting(want).sorted().first { return "keep\(wrong)" }
                if let missing = want.subtracting(held).sorted().first { return "keep\(missing)" }
            }
            if held.count < 5 { return "reroll" }
        }
        return "box\(bestBox(seat: seat, boxes: boxes).rawValue)"
    }

    /// Which dice a bot keeps: a straight in progress, or the most common number.
    private func wantedHolds(card: [Box: Int]) -> Set<Int> {
        var counts = Array(repeating: 0, count: 7)
        for d in dice { counts[d] += 1 }
        let needStraight = card[.smallStraight] == nil || card[.largeStraight] == nil
        if needStraight {
            for run in [[2, 3, 4, 5], [1, 2, 3, 4], [3, 4, 5, 6]] where run.allSatisfy({ counts[$0] > 0 }) {
                var picked = Set<Int>()
                for v in run { if let i = dice.indices.first(where: { dice[$0] == v && !picked.contains($0) }) { picked.insert(i) } }
                if card[.largeStraight] == nil || card[.smallStraight] == nil { return picked }
            }
        }
        let maxCount = counts.max() ?? 0
        if maxCount >= 2 {
            // Among the most common numbers, chase one whose upper box is still empty.
            let faces = (1...6).reversed().filter { counts[$0] == maxCount }
            let face = faces.first { card[Box(rawValue: $0 - 1)!] == nil } ?? faces[0]
            return Set(dice.indices.filter { dice[$0] == face })
        }
        // Nothing yet: keep a high die.
        if let i = dice.indices.max(by: { dice[$0] < dice[$1] }), dice[i] >= 5 { return [i] }
        return []
    }

    private func bestBox(seat: Int, boxes: [Box]) -> Box {
        let card = cards[seat]
        func value(_ b: Box) -> Double {
            let s = Double(score(b, dice: dice, card: card))
            switch b {
            case .ones, .twos, .threes, .fours, .fives, .sixes:
                let face = Double(b.rawValue + 1)
                // Three or more of a number keeps the 35 point upper bonus on track.
                let count = s / face
                return count >= 3 ? s - face * 3 + 8 + face : s - face * 3 - 2
            case .chance: return s - 23
            case .threeKind: return s - 19
            case .fourKind: return s - 13
            case .yahtzee: return s > 0 ? 80 : -25
            case .largeStraight: return s > 0 ? 45 : -14
            case .smallStraight: return s > 0 ? 32 : -10
            case .fullHouse: return s > 0 ? 27 : -9
            }
        }
        return boxes.max { value($0) < value($1) }!
    }
}
