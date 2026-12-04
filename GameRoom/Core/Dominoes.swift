import Foundation

/// Dominoes with a double-six set: the draw game, with All Fives scoring if you want it.
public final class Dominoes: TableGame {
    public static let title = "Dominoes"
    public static let summary = "Match the ends of the line. Go out first, or score on fives."
    public static let rules = """
    A set of 28 dominoes, from double blank to double six. Each domino has two ends with 0 to 6 dots.
    With 2 players, everyone takes 7 dominoes. With 3 or 4, everyone takes 5. The rest are the boneyard.
    The first hand starts with the highest double. After that, whoever won the last hand starts with any domino.
    The dominoes make a line with two open ends. On your turn, play one domino with an end that matches one of the line's ends. A double is played across the line.
    If you can't play, draw from the boneyard until you can. If the boneyard is empty, you pass.
    The hand ends when someone plays their last domino, or when nobody can play. Then the player with the fewest dots left wins the hand.
    The hand's winner scores the dots left in everyone else's hands.
    All Fives, if you choose it: whenever the two open ends add up to a multiple of 5, like 5, 10 or 15, you score that many points right away. A double on an end counts both halves. In All Fives, hand points are rounded to the nearest 5.
    The first to 100 points wins, or 50 in a short game.
    Each domino button says if it fits. Swipe up or down on it to choose which end. Describe table reads the whole line.
    """
    public static let minPlayers = 2
    public static let maxPlayers = 4

    public struct Tile: Equatable, Sendable {
        public let id: Int
        public let a: Int
        public let b: Int
        public var isDouble: Bool { a == b }
        public var pips: Int { a + b }
        public var name: String { isDouble ? "double \(Dominoes.numberWords[a])" : "\(Dominoes.numberWords[max(a, b)]) \(Dominoes.numberWords[min(a, b)])" }
    }

    static let numberWords = ["blank", "one", "two", "three", "four", "five", "six"]

    public private(set) var seats: [Seat]
    public private(set) var hands: [[Tile]]
    public private(set) var boneyard: [Tile] = []
    /// The line, left to right. Each tile is stored facing the way it lies: `a` on the left.
    public private(set) var line: [Tile] = []
    public private(set) var scores: [Int]
    public private(set) var currentSeat: Int?
    public private(set) var allFives = false
    public private(set) var target = 100
    public private(set) var handNumber = 0
    private var choosing = true
    private var passesInARow = 0
    private var lastWinner: Int?
    /// A tile picked that fits both ends: choose which end.
    private var picked: Int?
    private var winner: Int?
    private var rng: SeededRandom

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count >= 2 && seats.count <= 4)
        self.seats = seats
        hands = Array(repeating: [], count: seats.count)
        scores = Array(repeating: 0, count: seats.count)
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
        currentSeat = 0
    }

    public var isOver: Bool { winner != nil }
    public var winners: [Int] { winner.map { [$0] } ?? [] }
    /// Every tile is somewhere: in a hand, the boneyard or the line (used by the tests).
    public var totalTiles: Int { hands.reduce(0) { $0 + $1.count } + boneyard.count + line.count }

    private func name(_ s: Int) -> String { seats[s].name }
    private var leftEnd: Int? { line.first?.a }
    private var rightEnd: Int? { line.last?.b }
    private func dots(_ s: Int) -> Int { hands[s].reduce(0) { $0 + $1.pips } }

    /// The total of the two open ends, counting a double on an end twice.
    private var endTotal: Int {
        guard let first = line.first, let last = line.last else { return 0 }
        if line.count == 1 { return first.pips }
        return (first.isDouble ? first.pips : first.a) + (last.isDouble ? last.pips : last.b)
    }

    // MARK: Dealing

    private func deal() -> [GameEvent] {
        handNumber += 1
        var set: [Tile] = []
        for a in 0...6 { for b in a...6 { set.append(Tile(id: set.count, a: a, b: b)) } }
        set.shuffle(using: &rng)
        let count = seats.count == 2 ? 7 : 5
        for s in seats.indices {
            hands[s] = Array(set.prefix(count))
            set.removeFirst(count)
            sortHand(s)
        }
        boneyard = set
        line = []
        passesInARow = 0
        picked = nil
        var events = [GameEvent("Hand \(handNumber). Everyone takes \(count) dominoes. The boneyard has \(boneyard.count).", sound: .cardShuffle)]
        if let me = seats.firstIndex(where: { !$0.isBot }) {
            events.append(GameEvent("Your dominoes: \(spokenList(hands[me].map(\.name)))."))
        }
        if let w = lastWinner {
            currentSeat = w
            events.append(GameEvent("\(name(w)) won the last hand and \(verb(name(w), "start", "starts"))."))
        } else {
            // Highest double starts; with no doubles, the heaviest domino.
            var best: (seat: Int, tile: Tile)?
            for s in seats.indices {
                for t in hands[s] {
                    let rank = (t.isDouble ? 100 : 0) + t.pips * 2 + max(t.a, t.b)
                    let bestRank = best.map { ($0.tile.isDouble ? 100 : 0) + $0.tile.pips * 2 + max($0.tile.a, $0.tile.b) } ?? -1
                    if rank > bestRank { best = (s, t) }
                }
            }
            let (s, t) = best!
            currentSeat = s
            events.append(GameEvent("\(name(s)) \(verb(name(s), "have", "has")) the \(t.name) and \(verb(name(s), "start", "starts"))."))
            return events + place(t, seat: s, onLeft: false)
        }
        return events + prompt()
    }

    private func sortHand(_ s: Int) {
        hands[s].sort { (max($0.a, $0.b), min($0.a, $0.b)) > (max($1.a, $1.b), min($1.a, $1.b)) }
    }

    private func prompt() -> [GameEvent] {
        guard let s = currentSeat, !seats[s].isBot else { return [] }
        if line.isEmpty { return [GameEvent("Your turn. Play any domino.", sound: .turn)] }
        let fits = hands[s].filter { fitsLeft($0) || fitsRight($0) }.count
        var text = "Your turn. Ends: \(Self.numberWords[leftEnd!]) and \(Self.numberWords[rightEnd!])."
        if fits == 0 { text += boneyard.isEmpty ? " Nothing fits, and the boneyard is empty. Pass." : " Nothing fits. Draw." }
        return [GameEvent(text, sound: .turn)]
    }

    private func fitsLeft(_ t: Tile) -> Bool { line.isEmpty || t.a == leftEnd || t.b == leftEnd }
    private func fitsRight(_ t: Tile) -> Bool { line.isEmpty || t.a == rightEnd || t.b == rightEnd }

    // MARK: Words

    public var status: String {
        guard let s = currentSeat else {
            guard let w = winner else { return "Game over." }
            return "Game over. \(name(w)) \(verb(name(w), "win", "wins")) with \(scores[w]) points."
        }
        if choosing {
            return "Dominoes with \(spokenList(seats.map(\.name))). Choose the plain draw game or All Fives, and how long to play."
        }
        var parts = ["\(possessive(name(s))) turn."]
        if let l = leftEnd, let r = rightEnd {
            parts.append("Ends: \(Self.numberWords[l]) and \(Self.numberWords[r]).")
            if allFives { parts.append("They add up to \(endTotal).") }
        }
        if let p = picked, let t = hands[s].first(where: { $0.id == p }) { parts.append("Which end for the \(t.name)?") }
        parts.append("Boneyard: \(boneyard.count).")
        if !seats[s].isBot { parts.append("You have \(plural(hands[s].count, "domino", "dominoes")).") }
        parts.append("Score: " + seats.indices.map { "\(name($0)) \(scores[$0])" }.joined(separator: ", ") + ".")
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        seats.indices.map { s in
            "\(name(s)): \(plural(scores[s], "point", "points")), \(plural(hands[s].count, "domino", "dominoes")) in hand" + (s == currentSeat ? ", playing now" : "")
        }
    }

    public var tableDescription: String {
        var lines: [String] = []
        if line.isEmpty {
            lines.append("No dominoes played yet.")
        } else {
            let tiles = line.map { $0.isDouble ? "double \(Self.numberWords[$0.a])" : "\(Self.numberWords[$0.a])-\(Self.numberWords[$0.b])" }
            lines.append("The line, left to right: " + tiles.joined(separator: ", ") + ".")
            lines.append("Open ends: \(Self.numberWords[leftEnd!]) on the left, \(Self.numberWords[rightEnd!]) on the right.")
        }
        lines.append("Boneyard: \(boneyard.count).")
        lines += scoreboard.map { $0 + "." }
        if let me = seats.firstIndex(where: { !$0.isBot }) {
            lines.append("Your dominoes: \(spokenList(hands[me].map(\.name))), \(plural(dots(me), "dot", "dots")) in all.")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Actions

    private func endChoices(_ t: Tile) -> [GameAction] {
        guard let l = leftEnd, let r = rightEnd else { return [] }
        var list: [GameAction] = []
        if fitsLeft(t) { list.append(GameAction(id: "play:\(t.id):L", label: "Play the \(t.name) on the \(Self.numberWords[l]) end", hint: scoreHint(t, onLeft: true))) }
        if fitsRight(t) && !(l == r && fitsLeft(t)) {
            list.append(GameAction(id: "play:\(t.id):R", label: "Play the \(t.name) on the \(Self.numberWords[r]) end", hint: scoreHint(t, onLeft: false)))
        }
        return list
    }

    private func scoreHint(_ t: Tile, onLeft: Bool) -> String? {
        guard allFives else { return nil }
        let total = endsAfter(t, onLeft: onLeft)
        return total % 5 == 0 && total > 0 ? "Scores \(total)!" : "Ends would add up to \(total)."
    }

    public func actions() -> [GameAction] {
        guard let s = currentSeat else { return [] }
        if choosing {
            return [GameAction(id: "allfives", label: "All Fives scoring", hint: "Score points whenever the ends add up to a multiple of 5.", kind: .toggle(isOn: allFives)),
                    GameAction(id: "full", label: "Start, play to 100"),
                    GameAction(id: "short", label: "Start a short game, play to 50")]
        }
        if let p = picked, let t = hands[s].first(where: { $0.id == p }) {
            return endChoices(t) + [GameAction(id: "back", label: "Pick another domino")]
        }
        var list = hands[s].map { t -> GameAction in
            let ok = fitsLeft(t) || fitsRight(t)
            let ends = line.isEmpty ? [] : endChoices(t)
            var hint: String? = ok ? nil : "Doesn't fit."
            if ok && ends.count == 1 { hint = ends[0].label + "." + (ends[0].hint.map { " " + $0 } ?? "") }
            if ok && ends.count > 1 { hint = "Fits both ends. Swipe up or down to choose." }
            return GameAction(id: "tile:\(t.id)", label: t.name, hint: hint, isEnabled: ok, subactions: ends.count > 1 ? ends : [])
        }
        let anyFits = hands[s].contains { fitsLeft($0) || fitsRight($0) }
        if !anyFits {
            list.append(boneyard.isEmpty ? GameAction(id: "pass", label: "Pass", hint: "Nothing fits and the boneyard is empty.")
                                         : GameAction(id: "draw", label: "Draw from the boneyard", hint: "Draws until you get a domino that fits."))
        }
        return list
    }

    @discardableResult
    public func perform(_ actionID: String) -> [GameEvent] {
        guard let s = currentSeat else { return [GameEvent("The game is over.", sound: .error)] }
        let n = name(s)
        let parts = actionID.split(separator: ":")
        if choosing {
            switch actionID {
            case "allfives":
                allFives.toggle()
                return [GameEvent(allFives ? "All Fives scoring on." : "Plain draw game.", sound: allFives ? .select : .deselect)]
            case "full", "short":
                target = actionID == "short" ? 50 : 100
                choosing = false
                return [GameEvent("\(allFives ? "All Fives" : "Draw dominoes"), playing to \(target).")] + deal()
            default:
                return [GameEvent("Choose how to play first.", sound: .error)]
            }
        }
        if actionID == "back" { picked = nil; return [GameEvent("Pick a domino.", sound: .deselect)] }
        if actionID == "draw" {
            guard !hands[s].contains(where: { fitsLeft($0) || fitsRight($0) }), !boneyard.isEmpty else {
                return [GameEvent("You can't draw now.", sound: .error)]
            }
            var drawn: [Tile] = []
            while let t = boneyard.popLast() {
                hands[s].append(t)
                drawn.append(t)
                if fitsLeft(t) || fitsRight(t) { break }
            }
            sortHand(s)
            var events: [GameEvent] = []
            if seats[s].isBot {
                events.append(GameEvent("\(n) draws \(plural(drawn.count, "domino", "dominoes")).", sound: .cardDeal))
            } else {
                events.append(GameEvent("You draw \(spokenList(drawn.map(\.name))).", sound: .cardDeal))
            }
            if let last = drawn.last, fitsLeft(last) || fitsRight(last) {
                if !seats[s].isBot { events.append(GameEvent("The \(last.name) fits.")) }
                return events
            }
            return events + pass(s)
        }
        if actionID == "pass" {
            guard !hands[s].contains(where: { fitsLeft($0) || fitsRight($0) }), boneyard.isEmpty else {
                return [GameEvent("You can still play or draw.", sound: .error)]
            }
            return pass(s)
        }
        if parts.first == "tile", let id = Int(parts.last ?? ""), let t = hands[s].first(where: { $0.id == id }) {
            guard fitsLeft(t) || fitsRight(t) else { return [GameEvent("The \(t.name) doesn't fit.", sound: .error)] }
            if line.isEmpty { return place(t, seat: s, onLeft: false) }
            let ends = endChoices(t)
            if ends.count == 1 { return place(t, seat: s, onLeft: ends[0].id.hasSuffix(":L")) }
            picked = id
            return [GameEvent("The \(t.name) fits both ends. Which one?", sound: .select)]
        }
        if parts.first == "play", parts.count == 3, let id = Int(parts[1]), let t = hands[s].first(where: { $0.id == id }) {
            let left = parts[2] == "L"
            guard left ? fitsLeft(t) : fitsRight(t) else { return [GameEvent("It doesn't fit there.", sound: .error)] }
            return place(t, seat: s, onLeft: left)
        }
        return [GameEvent("You can't do that right now.", sound: .error)]
    }

    /// The ends' total if `t` were played there.
    private func endsAfter(_ t: Tile, onLeft: Bool) -> Int {
        let saved = line
        defer { line = saved }
        line = placed(t, onLeft: onLeft)
        return endTotal
    }

    private func placed(_ t: Tile, onLeft: Bool) -> [Tile] {
        var l = line
        if l.isEmpty { return [t] }
        if onLeft {
            let end = l.first!.a
            l.insert(t.b == end ? t : Tile(id: t.id, a: t.b, b: t.a), at: 0)
        } else {
            let end = l.last!.b
            l.append(t.a == end ? t : Tile(id: t.id, a: t.b, b: t.a))
        }
        return l
    }

    private func place(_ t: Tile, seat s: Int, onLeft: Bool) -> [GameEvent] {
        let n = name(s)
        let first = line.isEmpty
        line = placed(t, onLeft: onLeft)
        hands[s].removeAll { $0.id == t.id }
        picked = nil
        passesInARow = 0
        var text = "\(n) \(verb(n, "play", "plays")) the \(t.name)"
        if !first { text += onLeft ? " on the left" : " on the right" }
        text += ". Ends: \(Self.numberWords[leftEnd!]) and \(Self.numberWords[rightEnd!])."
        var events = [GameEvent(text, sound: .domino)]
        if allFives && endTotal > 0 && endTotal % 5 == 0 {
            scores[s] += endTotal
            events.append(GameEvent("That's \(endTotal)! \(n) \(verb(n, "score", "scores")) \(endTotal), for \(scores[s]).", sound: .coins))
            if scores[s] >= target { return events + finish(s) }
        }
        if hands[s].isEmpty {
            events.append(GameEvent("Domino! \(n) \(verb(n, "play", "plays")) the last one.", sound: .chips))
            return events + endHand(winner: s)
        }
        if hands[s].count == 1 { events.append(GameEvent("\(n) \(verb(n, "have", "has")) one domino left!")) }
        return events + nextTurn(after: s)
    }

    private func pass(_ s: Int) -> [GameEvent] {
        let n = name(s)
        passesInARow += 1
        var events = [GameEvent("\(n) can't play and \(verb(n, "pass", "passes")).", sound: .deselect)]
        if passesInARow >= seats.count {
            // Blocked: fewest dots wins the hand. A tie scores nothing.
            let least = seats.indices.map(dots).min()!
            let low = seats.indices.filter { dots($0) == least }
            events.append(GameEvent("Nobody can play. The game is blocked. Dots left: " +
                                    seats.indices.map { "\(name($0)) \(dots($0))" }.joined(separator: ", ") + "."))
            if low.count > 1 {
                events.append(GameEvent("A tie for fewest dots, so nobody scores this hand."))
                lastWinner = low[0]
                return events + deal()
            }
            return events + endHand(winner: low[0])
        }
        return events + nextTurn(after: s)
    }

    private func nextTurn(after s: Int) -> [GameEvent] {
        currentSeat = (s + 1) % seats.count
        return prompt()
    }

    private func endHand(winner w: Int) -> [GameEvent] {
        var points = seats.indices.filter { $0 != w }.reduce(0) { $0 + dots($1) }
        if allFives { points = (points + 2) / 5 * 5 }
        scores[w] += points
        lastWinner = w
        let n = name(w)
        var events = [GameEvent("\(n) \(verb(n, "win", "wins")) the hand and \(verb(n, "score", "scores")) \(points). " +
                                "Score: " + seats.indices.map { "\(name($0)) \(scores[$0])" }.joined(separator: ", ") + ".",
                                sound: .coins)]
        if scores[w] >= target { return events + finish(w) }
        events += deal()
        return events
    }

    private func finish(_ w: Int) -> [GameEvent] {
        winner = w
        currentSeat = nil
        let n = name(w)
        return [GameEvent("\(n) \(verb(n, "reach", "reaches")) \(scores[w]) and \(verb(n, "win", "wins")) the game!", sound: seats[w].isBot ? .lose : .win)]
    }

    // MARK: Bot

    public func botChoice() -> String {
        guard let s = currentSeat else { return "" }
        if choosing { return "full" }
        if picked != nil { return "back" }
        var best: (id: String, score: Int)?
        for t in hands[s] {
            for left in [true, false] where line.isEmpty ? !left : (left ? fitsLeft(t) : fitsRight(t)) {
                var score = t.pips * 2 + (t.isDouble ? 6 : 0)
                if allFives {
                    let total = endsAfter(t, onLeft: left)
                    if total % 5 == 0 && total > 0 { score += total * 4 }
                }
                // Keep variety: playing leaves numbers you still hold.
                let other = left ? (t.b == leftEnd ? t.a : t.b) : (t.a == rightEnd ? t.b : t.a)
                score += hands[s].filter { $0.id != t.id && ($0.a == other || $0.b == other) }.count * 3
                let id = line.isEmpty || endChoices(t).count == 1 ? "tile:\(t.id)" : "play:\(t.id):\(left ? "L" : "R")"
                if best == nil || score > best!.score { best = (id, score) }
            }
        }
        if let best { return best.id }
        return boneyard.isEmpty ? "pass" : "draw"
    }
}
