import Foundation

/// Uno. Match the top card by color, number or symbol. First to play every card wins.
public final class Uno: TableGame {
    public static let title = "Uno"
    public static let summary = "Match the color or number. Skip, reverse, draw two and wild draw four. First to empty their hand wins."
    public static let rules = """
    Everyone starts with 7 cards. On your turn, play one card that matches the top card's color, number or symbol.
    Wild cards can be played on anything. You choose the next color.
    If you can't play, or don't want to, draw a card. If the card you drew can be played, you may play it right away. Otherwise your turn ends.
    Skip: the next player loses their turn. Reverse: play changes direction. With two players, reverse works like skip.
    Draw Two: the next player draws 2 cards and loses their turn.
    Wild Draw Four: choose the color, and the next player draws 4 cards and loses their turn.
    When you play your second to last card, say Uno by turning on Say Uno before you play. If someone catches you without saying it, you draw 2 cards.
    You can catch other players too: when someone is down to one card without saying Uno, a Catch button appears on your turn.
    The first player with no cards left wins.
    """
    public static let minPlayers = 2
    public static let maxPlayers = 6

    // MARK: Cards

    public enum Color: Int, CaseIterable, Sendable {
        case red, yellow, green, blue
        public var name: String { ["red", "yellow", "green", "blue"][rawValue] }
    }

    public enum Face: Equatable, Sendable {
        case number(Int)
        case skip, reverse, drawTwo, wild, wildDrawFour

        var name: String {
            switch self {
            case .number(let n): return String(n)
            case .skip: return "skip"
            case .reverse: return "reverse"
            case .drawTwo: return "draw two"
            case .wild: return "wild"
            case .wildDrawFour: return "wild draw four"
            }
        }

        var isWild: Bool { self == .wild || self == .wildDrawFour }
        var isNumber: Bool { if case .number = self { return true } else { return false } }
    }

    public struct Card: Equatable, Sendable {
        public let id: Int
        /// Nil for wild cards.
        public let color: Color?
        public let face: Face

        public var name: String {
            guard let color else { return face == .wild ? "Wild" : "Wild draw four" }
            return "\(color.name.capitalized) \(face.name)"
        }

        /// For sorting a hand: by color, then numbers, then action cards. Wilds last.
        var sortKey: Int {
            let c = color?.rawValue ?? 4
            let f: Int
            switch face {
            case .number(let n): f = n
            case .skip: f = 10
            case .reverse: f = 11
            case .drawTwo: f = 12
            case .wild: f = 13
            case .wildDrawFour: f = 14
            }
            return c * 100 + f
        }
    }

    public static func fullDeck() -> [Card] {
        var cards: [Card] = []
        var id = 0
        func add(_ color: Color?, _ face: Face) {
            cards.append(Card(id: id, color: color, face: face))
            id += 1
        }
        for color in Color.allCases {
            add(color, .number(0))
            for _ in 0..<2 {
                for n in 1...9 { add(color, .number(n)) }
                add(color, .skip)
                add(color, .reverse)
                add(color, .drawTwo)
            }
        }
        for _ in 0..<4 {
            add(nil, .wild)
            add(nil, .wildDrawFour)
        }
        return cards
    }

    // MARK: State

    public private(set) var seats: [Seat]
    public private(set) var hands: [[Card]]
    public private(set) var currentSeat: Int?
    public private(set) var discard: [Card] = []
    /// The color that must be matched (the top card's color, or the color chosen for a wild).
    public private(set) var activeColor: Color
    /// 1 for clockwise, -1 after a reverse.
    public private(set) var direction = 1

    private var drawPile: [Card]
    private var rng: SeededRandom

    private enum Phase: Equatable {
        case play
        /// Drew a card that can be played; play it or keep it.
        case drewPlayable(cardID: Int)
        /// Played a wild; pick the color.
        case chooseColor(drawFour: Bool)
    }
    private var phase: Phase = .play
    /// The current player turned on "Say Uno".
    private var unoCalled = false
    /// Someone who went down to one card without saying Uno, and can still be caught.
    private var catchable: Int?

    public var top: Card { discard.last! }

    /// Every card in hands and piles. Always 108; used by the tests.
    public var totalCards: Int { hands.reduce(0) { $0 + $1.count } + discard.count + drawPile.count }

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count >= Self.minPlayers && seats.count <= Self.maxPlayers)
        self.seats = seats
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
        drawPile = Self.fullDeck().shuffled(using: &rng)
        hands = Array(repeating: [], count: seats.count)
        for _ in 0..<7 {
            for s in seats.indices { hands[s].append(drawPile.removeLast()) }
        }
        // Start on a number card so nobody is hit by an action before the game begins.
        while !drawPile.last!.face.isNumber {
            drawPile.insert(drawPile.removeLast(), at: Int.random(in: 0..<drawPile.count, using: &rng))
        }
        let first = drawPile.removeLast()
        discard = [first]
        activeColor = first.color!
        currentSeat = 0
        for s in seats.indices { sortHand(s) }
    }

    // MARK: Helpers

    public var isOver: Bool { currentSeat == nil }

    public var winners: [Int] {
        guard isOver else { return [] }
        return hands.indices.filter { hands[$0].isEmpty }
    }

    private func canPlay(_ card: Card) -> Bool {
        if card.face.isWild { return true }
        return card.color == activeColor || card.face == top.face
    }

    private func next(after seat: Int, steps: Int = 1) -> Int {
        let n = seats.count
        return ((seat + direction * steps) % n + n) % n
    }

    private func sortHand(_ s: Int) {
        hands[s].sort { $0.sortKey < $1.sortKey || ($0.sortKey == $1.sortKey && $0.id < $1.id) }
    }

    private func cards(_ n: Int) -> String { plural(n, "card", "cards") }

    /// Takes cards from the draw pile, shuffling the discard pile back in when it runs out.
    private func draw(_ count: Int, for seat: Int) -> (cards: [Card], events: [GameEvent]) {
        var drawn: [Card] = []
        var events: [GameEvent] = []
        for _ in 0..<count {
            if drawPile.isEmpty {
                guard discard.count > 1 else { break }
                let topCard = discard.removeLast()
                drawPile = discard.shuffled(using: &rng)
                discard = [topCard]
                events.append(GameEvent("The discard pile is shuffled into a new draw pile.", sound: .cardShuffle))
            }
            if let c = drawPile.popLast() { drawn.append(c) }
        }
        hands[seat] += drawn
        sortHand(seat)
        return (drawn, events)
    }

    private var topDescription: String {
        if top.face.isWild { return "\(top.name), color \(activeColor.name)" }
        return top.name
    }

    // MARK: Words

    public var status: String {
        guard let seat = currentSeat else {
            if let w = winners.first { return "Game over. \(seats[w].name) \(verb(seats[w].name, "win", "wins"))." }
            return "Game over."
        }
        let name = seats[seat].name
        var parts = ["\(possessive(name)) turn.", "Top card: \(topDescription)."]
        switch phase {
        case .play: break
        case .drewPlayable(let id):
            if let c = hands[seat].first(where: { $0.id == id }) { parts.append("Drew \(c.name). Play it or keep it.") }
        case .chooseColor: parts.append("Choose a color.")
        }
        parts.append("\(name) \(verb(name, "have", "has")) \(cards(hands[seat].count)).")
        if !seats[seat].isBot { parts.append("Next is \(seats[next(after: seat)].name) with \(cards(hands[next(after: seat)].count)).") }
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        seats.indices.map { i in
            var line = "\(seats[i].name): \(cards(hands[i].count))"
            if hands[i].count == 1 { line += ", Uno" }
            if i == currentSeat { line += ", playing now" }
            return line
        }
    }

    public var tableDescription: String {
        var lines = ["Top card: \(topDescription).",
                     "Play is going \(direction == 1 ? "clockwise" : "counterclockwise").",
                     "Draw pile: \(cards(drawPile.count))."]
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
        switch phase {
        case .chooseColor:
            return Color.allCases.map { color in
                let have = hand.filter { $0.color == color }.count
                return GameAction(id: "color:\(color.rawValue)", label: color.name.capitalized,
                                  hint: "You have \(cards(have)) in \(color.name).")
            }

        case .drewPlayable(let id):
            let card = hand.first { $0.id == id }!
            var list = [GameAction(id: "playDrawn", label: "Play \(card.name)"),
                        GameAction(id: "keep", label: "Keep it and end turn")]
            if hand.count == 2 { list.insert(unoToggle, at: 0) }
            return list

        case .play:
            var list: [GameAction] = []
            if let c = catchable, c != seat, hands[c].count == 1 {
                list.append(GameAction(id: "catch", label: "Catch \(seats[c].name)!",
                                       hint: "\(seats[c].name) has one card and didn't say Uno. They draw 2."))
            }
            if hand.count == 2 { list.append(unoToggle) }
            for card in hand {
                let ok = canPlay(card)
                list.append(GameAction(id: "play:\(card.id)", label: card.name,
                                       hint: ok ? "Play this card." : "Doesn't match \(topDescription).",
                                       isEnabled: ok))
            }
            list.append(GameAction(id: "draw", label: "Draw a card"))
            return list
        }
    }

    private var unoToggle: GameAction {
        GameAction(id: "uno", label: "Say Uno", hint: "Turn on before playing your second to last card.",
                   kind: .toggle(isOn: unoCalled))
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
        case "uno":
            unoCalled.toggle()
            return [GameEvent(unoCalled ? "Ready to say Uno." : "Not saying Uno.", sound: unoCalled ? .select : .deselect)]

        case "catch":
            guard let c = catchable else { return [] }
            catchable = nil
            let (_, extra) = draw(2, for: c)
            return extra + [GameEvent("\(name) \(verb(name, "catch", "catches")) \(seats[c].name) without saying Uno! \(seats[c].name) \(verb(seats[c].name, "draw", "draws")) 2 cards.", sound: .bust)]

        case "draw":
            catchable = nil
            let (drawn, extra) = draw(1, for: seat)
            guard let card = drawn.first else {
                return extra + [GameEvent("No cards left to draw.")] + endTurn(from: seat, skipNext: false)
            }
            let drewText = seats[seat].isBot ? "\(name) draws a card." : "You draw \(card.name)."
            var events = extra + [GameEvent(drewText, sound: .cardDeal)]
            if canPlay(card) {
                phase = .drewPlayable(cardID: card.id)
                if !seats[seat].isBot { events.append(GameEvent("You can play it.")) }
            } else {
                events += endTurn(from: seat, skipNext: false)
            }
            return events

        case "keep":
            phase = .play
            return [GameEvent("\(name) \(verb(name, "keep", "keeps")) the card.")] + endTurn(from: seat, skipNext: false)

        case "playDrawn":
            guard case .drewPlayable(let id) = phase else { return [] }
            return play(cardID: id, seat: seat)

        default:
            if actionID.hasPrefix("play:"), let id = Int(actionID.dropFirst(5)) {
                catchable = nil
                return play(cardID: id, seat: seat)
            }
            if actionID.hasPrefix("color:"), let raw = Int(actionID.dropFirst(6)), let color = Color(rawValue: raw),
               case .chooseColor(let drawFour) = phase {
                activeColor = color
                phase = .play
                let events = [GameEvent("\(name) \(verb(name, "choose", "chooses")) \(color.name).", sound: .select)]
                _ = drawFour
                return events + afterPlay(seat: seat, card: top)
            }
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
    }

    private func play(cardID: Int, seat: Int) -> [GameEvent] {
        guard let i = hands[seat].firstIndex(where: { $0.id == cardID }) else { return [] }
        let card = hands[seat].remove(at: i)
        discard.append(card)
        phase = .play
        let name = seats[seat].name
        var events = [GameEvent("\(name) \(verb(name, "play", "plays")) \(card.name).", sound: .cardPlace)]

        if hands[seat].count == 1 {
            if unoCalled {
                events.append(GameEvent("\(name) \(verb(name, "say", "says")) Uno!", sound: .uno))
            } else {
                catchable = seat
            }
        }
        unoCalled = false

        if hands[seat].isEmpty {
            currentSeat = nil
            let human = !seats[seat].isBot
            events.append(GameEvent("\(name) \(verb(name, "play", "plays")) the last card. \(name) \(verb(name, "win", "wins"))!",
                                    sound: human ? .win : .lose))
            return events
        }

        if card.face.isWild {
            phase = .chooseColor(drawFour: card.face == .wildDrawFour)
            if !seats[seat].isBot { events.append(GameEvent("Choose a color.")) }
            return events
        }
        activeColor = card.color!
        return events + afterPlay(seat: seat, card: card)
    }

    /// Applies a played card's effect and moves to the next player.
    private func afterPlay(seat: Int, card: Card) -> [GameEvent] {
        var events: [GameEvent] = []
        // Bots notice a missing Uno right away, most of the time.
        if let c = catchable, !seats[c].isBot {
            let catcher = (1..<seats.count).map { next(after: c, steps: $0) }.first { seats[$0].isBot }
            if let catcher, Int.random(in: 0..<10, using: &rng) < 7 {
                catchable = nil
                let (_, extra) = draw(2, for: c)
                events += extra + [GameEvent("\(seats[catcher].name) catches you without saying Uno! You draw 2 cards.", sound: .bust)]
            }
        }
        switch card.face {
        case .skip:
            let victim = next(after: seat)
            events.append(GameEvent("\(seats[victim].name) \(verb(seats[victim].name, "are", "is")) skipped.", sound: .cardSlide))
            return events + endTurn(from: seat, skipNext: true)
        case .reverse:
            direction = -direction
            if seats.count == 2 {
                let victim = next(after: seat)
                events.append(GameEvent("Reverse. \(seats[victim].name) \(verb(seats[victim].name, "are", "is")) skipped.", sound: .cardSlide))
                return events + endTurn(from: seat, skipNext: true)
            }
            events.append(GameEvent("Reverse. Play goes the other way.", sound: .cardSlide))
            return events + endTurn(from: seat, skipNext: false)
        case .drawTwo, .wildDrawFour:
            let n = card.face == .drawTwo ? 2 : 4
            let victim = next(after: seat)
            let (_, extra) = draw(n, for: victim)
            events += extra + [GameEvent("\(seats[victim].name) \(verb(seats[victim].name, "draw", "draws")) \(n) cards and \(verb(seats[victim].name, "lose", "loses")) a turn.", sound: .cardDeal)]
            return events + endTurn(from: seat, skipNext: true)
        default:
            return events + endTurn(from: seat, skipNext: false)
        }
    }

    private func endTurn(from seat: Int, skipNext: Bool) -> [GameEvent] {
        phase = .play
        unoCalled = false
        let nextSeat = next(after: seat, steps: skipNext ? 2 : 1)
        currentSeat = nextSeat
        let name = seats[nextSeat].name
        var line = "\(possessive(name)) turn."
        if !seats[nextSeat].isBot { line += " Top card: \(topDescription). You have \(cards(hands[nextSeat].count))." }
        return [GameEvent(line, sound: .turn)]
    }

    // MARK: Bot

    public func botChoice() -> String {
        guard let seat = currentSeat else { return "" }
        let hand = hands[seat]
        switch phase {
        case .chooseColor:
            let counts = Color.allCases.map { c in (c, hand.filter { $0.color == c }.count) }
            let best = counts.max { $0.1 < $1.1 }!.0
            return "color:\(best.rawValue)"
        case .drewPlayable:
            if hand.count == 2 && !unoCalled && Int.random(in: 0..<10, using: &rng) < 9 { return "uno" }
            return "playDrawn"
        case .play:
            if let c = catchable, c != seat, hands[c].count == 1 { return "catch" }
            let playable = hand.filter(canPlay)
            if playable.isEmpty { return "draw" }
            if hand.count == 2 && !unoCalled && Int.random(in: 0..<10, using: &rng) < 9 { return "uno" }
            let nextCards = hands[next(after: seat)].count
            func rank(_ c: Card) -> Int {
                switch c.face {
                case .wildDrawFour: return nextCards <= 2 ? 100 : -50
                case .wild: return -40
                case .drawTwo, .skip: return nextCards <= 2 ? 90 : 20
                case .reverse: return 15
                case .number(let n): return n + (c.color == activeColor ? 5 : 0)
                }
            }
            let pick = playable.max { rank($0) < rank($1) }!
            return "play:\(pick.id)"
        }
    }
}
