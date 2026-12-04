import Foundation

/// Crazy Eights. Match the top card by suit or rank. Eights are wild. First to play every card wins.
public final class CrazyEights: TableGame {
    public static let title = "Crazy Eights"
    public static let summary = "Match the suit or the number. Eights are wild. First to empty their hand wins."
    public static let rules = """
    A normal deck of 52 cards, or two decks with 5 or 6 players. With 2 players, everyone gets 7 cards. With 3 or more, everyone gets 5.
    On your turn, play one card that matches the top card's suit or rank. For example, on the 7 of hearts you can play any heart, or any 7.
    Eights are wild. Play an 8 on anything, then choose the suit the next player must match.
    If you can't play, draw. You keep drawing until you get a card you can play, then you choose what to play.
    When the draw pile runs out, the played cards are shuffled into a new one. If there are none left at all, you pass.
    The first player with no cards left wins.
    If the cards run out and nobody can make progress for a few rounds, the game ends, and the player with the fewest cards wins.
    """
    public static let minPlayers = 2
    public static let maxPlayers = 6

    public private(set) var seats: [Seat]
    public private(set) var hands: [[PlayingCard]]
    public private(set) var currentSeat: Int?
    public private(set) var discard: [PlayingCard] = []
    /// The suit to match: the top card's suit, or the one chosen after an 8.
    public private(set) var activeSuit: Suit
    private var drawPile: [PlayingCard]
    private var rng: SeededRandom
    /// Played an 8; choosing the suit.
    private var choosingSuit = false
    /// The smallest hand anyone has had, and turns since someone got that close to winning.
    /// When nobody gets closer for many rounds with the cards used up, the game is stuck.
    private var smallestHand = Int.max
    private var turnsWithoutProgress = 0

    public var top: PlayingCard { discard.last! }
    /// Always 52, or 104 with two decks; used by the tests.
    public var totalCards: Int { hands.reduce(0) { $0 + $1.count } + discard.count + drawPile.count }

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count >= Self.minPlayers && seats.count <= Self.maxPlayers)
        self.seats = seats
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
        // Five or more players use two decks, so the cards don't run out.
        drawPile = PlayingCard.decks(seats.count >= 5 ? 2 : 1).shuffled(using: &rng)
        hands = Array(repeating: [], count: seats.count)
        let deal = seats.count == 2 ? 7 : 5
        for _ in 0..<deal {
            for s in seats.indices { hands[s].append(drawPile.removeLast()) }
        }
        // Don't start on an 8.
        while drawPile.last!.rank == 8 {
            drawPile.insert(drawPile.removeLast(), at: Int.random(in: 0..<drawPile.count, using: &rng))
        }
        let first = drawPile.removeLast()
        discard = [first]
        activeSuit = first.suit
        currentSeat = 0
        for s in seats.indices { hands[s].sortBySuit() }
    }

    public var isOver: Bool { currentSeat == nil }
    public var winners: [Int] {
        guard isOver else { return [] }
        let fewest = hands.map(\.count).min() ?? 0
        return hands.indices.filter { hands[$0].count == fewest }
    }

    private func canPlay(_ card: PlayingCard) -> Bool {
        card.rank == 8 || card.suit == activeSuit || card.rank == top.rank
    }

    private func next(after seat: Int) -> Int { (seat + 1) % seats.count }
    private func cards(_ n: Int) -> String { plural(n, "card", "cards") }

    private var topDescription: String {
        top.rank == 8 ? "\(top.name), suit \(activeSuit.name)" : top.name
    }

    /// Nothing left to draw anywhere.
    private var nothingToDraw: Bool { drawPile.isEmpty && discard.count <= 1 }

    private func drawOne(for seat: Int, events: inout [GameEvent]) -> PlayingCard? {
        if drawPile.isEmpty {
            guard discard.count > 1 else { return nil }
            let keep = discard.removeLast()
            drawPile = discard.shuffled(using: &rng)
            discard = [keep]
            events.append(GameEvent("The played cards are shuffled into a new draw pile.", sound: .cardShuffle))
        }
        guard let card = drawPile.popLast() else { return nil }
        hands[seat].append(card)
        return card
    }

    // MARK: Words

    public var status: String {
        guard let seat = currentSeat else {
            let w = winners
            if w.count == 1 { return "Game over. \(seats[w[0]].name) \(verb(seats[w[0]].name, "win", "wins"))." }
            return "Game over. A tie between \(spokenList(w.map { seats[$0].name }))."
        }
        let name = seats[seat].name
        var parts = ["\(possessive(name)) turn.", "Top card: \(topDescription)."]
        if choosingSuit { parts.append("Choose a suit.") }
        parts.append("\(name) \(verb(name, "have", "has")) \(cards(hands[seat].count)).")
        if !seats[seat].isBot {
            let n = next(after: seat)
            parts.append("Next is \(seats[n].name) with \(cards(hands[n].count)).")
        }
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        seats.indices.map { i in
            "\(seats[i].name): \(cards(hands[i].count))" + (i == currentSeat ? ", playing now" : "")
        }
    }

    public var tableDescription: String {
        var lines = ["Top card: \(topDescription).", "Draw pile: \(cards(drawPile.count))."]
        lines += scoreboard.map { $0 + "." }
        if let me = seats.firstIndex(where: { !$0.isBot }) {
            lines.append("Your hand: \(spokenList(hands[me].map(\.name))).")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Actions

    public func actions() -> [GameAction] {
        guard let seat = currentSeat else { return [] }
        let hand = hands[seat]
        if choosingSuit {
            return Suit.allCases.map { suit in
                let have = hand.filter { $0.suit == suit }.count
                return GameAction(id: "suit:\(suit.rawValue)", label: suit.name.capitalized,
                                  hint: "You have \(cards(have)) in \(suit.name).")
            }
        }
        var list = hand.map { card in
            let ok = canPlay(card)
            return GameAction(id: "play:\(card.id)", label: card.name,
                              hint: ok ? (card.rank == 8 ? "Wild. Play it, then choose a suit." : "Play this card.")
                                       : "Doesn't match \(topDescription).",
                              isEnabled: ok)
        }
        if nothingToDraw {
            list.append(GameAction(id: "pass", label: "Pass", hint: "No cards are left to draw."))
        } else {
            list.append(GameAction(id: "draw", label: "Draw", hint: "Draws until you get a card you can play."))
        }
        return list
    }

    @discardableResult
    public func perform(_ actionID: String) -> [GameEvent] {
        guard let seat = currentSeat,
              let action = actions().first(where: { $0.id == actionID }) else {
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
        guard action.isEnabled else {
            return [GameEvent("\(action.label) can't be played. \(action.hint ?? "")", sound: .error)]
        }
        let name = seats[seat].name

        switch actionID {
        case "draw":
            var events: [GameEvent] = []
            var drawn: [PlayingCard] = []
            while let card = drawOne(for: seat, events: &events) {
                drawn.append(card)
                if canPlay(card) { break }
            }
            hands[seat].sortBySuit()
            if seats[seat].isBot {
                events.append(GameEvent("\(name) draws \(cards(drawn.count)).", sound: .cardDeal))
            } else if !drawn.isEmpty {
                events.append(GameEvent("You draw \(spokenList(drawn.map(\.name))).", sound: .cardDeal))
            }
            if let last = drawn.last, canPlay(last) {
                if !seats[seat].isBot { events.append(GameEvent("You can play the \(last.name).")) }
                return events
            }
            events.append(GameEvent("Nothing left to draw."))
            return events + endTurn(from: seat)

        case "pass":
            return [GameEvent("\(name) \(verb(name, "pass", "passes")).")] + endTurn(from: seat)

        default:
            if actionID.hasPrefix("suit:"), let raw = Int(actionID.dropFirst(5)), let suit = Suit(rawValue: raw) {
                activeSuit = suit
                choosingSuit = false
                return [GameEvent("\(name) \(verb(name, "choose", "chooses")) \(suit.name).", sound: .select)] + endTurn(from: seat)
            }
            if actionID.hasPrefix("play:"), let id = Int(actionID.dropFirst(5)),
               let i = hands[seat].firstIndex(where: { $0.id == id }) {
                let card = hands[seat].remove(at: i)
                discard.append(card)
                var events = [GameEvent("\(name) \(verb(name, "play", "plays")) the \(card.name).", sound: .cardPlace)]
                if hands[seat].isEmpty {
                    currentSeat = nil
                    events.append(GameEvent("\(name) \(verb(name, "play", "plays")) the last card. \(name) \(verb(name, "win", "wins"))!",
                                            sound: seats[seat].isBot ? .lose : .win))
                    return events
                }
                if hands[seat].count == 1 { events.append(GameEvent("\(name) \(verb(name, "have", "has")) one card left!")) }
                if card.rank == 8 {
                    choosingSuit = true
                    if !seats[seat].isBot { events.append(GameEvent("Choose a suit.")) }
                    return events
                }
                activeSuit = card.suit
                return events + endTurn(from: seat)
            }
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
    }

    /// Nobody can play and nothing is left to draw: fewest cards wins.
    private func endBlocked() -> [GameEvent] {
        currentSeat = nil
        let w = winners
        let names = spokenList(w.map { seats[$0].name })
        let human = w.contains { !seats[$0].isBot }
        let line = w.count == 1
            ? "\(names) \(verb(names, "win", "wins")) with the fewest cards."
            : "A tie between \(names), with \(cards(hands[w[0]].count)) each."
        return [GameEvent("Nobody can make progress, and the cards have run out. " + line, sound: human ? .win : .lose)]
    }

    private func endTurn(from seat: Int) -> [GameEvent] {
        let smallest = hands.map(\.count).min() ?? 0
        if smallest < smallestHand || !drawPile.isEmpty {
            smallestHand = min(smallestHand, smallest)
            turnsWithoutProgress = 0
        } else {
            turnsWithoutProgress += 1
            if turnsWithoutProgress >= seats.count * 10 { return endBlocked() }
        }
        let n = next(after: seat)
        currentSeat = n
        var line = "\(possessive(seats[n].name)) turn."
        if !seats[n].isBot { line += " Top card: \(topDescription). You have \(cards(hands[n].count))." }
        return [GameEvent(line, sound: .turn)]
    }

    // MARK: Bot

    public func botChoice() -> String {
        guard let seat = currentSeat else { return "" }
        let hand = hands[seat]
        if choosingSuit {
            let best = Suit.allCases.max { a, b in
                hand.filter { $0.suit == a }.count < hand.filter { $0.suit == b }.count
            }!
            return "suit:\(best.rawValue)"
        }
        let playable = hand.filter(canPlay)
        guard !playable.isEmpty else { return nothingToDraw ? "pass" : "draw" }
        // Save eights for when nothing else works. Otherwise play into the suit it holds most of.
        let plain = playable.filter { $0.rank != 8 }
        if plain.isEmpty { return "play:\(playable[0].id)" }
        func score(_ c: PlayingCard) -> Int { hand.filter { $0.suit == c.suit }.count * 20 + c.rank }
        return "play:\(plain.max { score($0) < score($1) }!.id)"
    }
}
