import Foundation

/// Uno No Mercy: 168 cards, draw cards stack, 7 swaps hands, 0 passes everyone's hand,
/// you draw until you can play, and anyone holding 25 cards is out.
public final class UnoNoMercy: TableGame {
    public static let title = "Uno No Mercy"
    public static let summary = "The brutal Uno. Stack draw cards, swap hands, draw until you can play. Hit 25 cards and you're out."
    public static let rules = """
    Everyone starts with 7 cards. Play a card that matches the top card's color, number or symbol. Wild cards go on anything.
    No mercy: if you can't play, you keep drawing until you get a card you can play, and then you must play it.
    Stacking: when someone plays a draw card on you, you can pass it on with a draw card worth the same or more, and the total grows. Color doesn't matter when stacking. If you can't or won't, you take every card in the stack and lose your turn. Draw cards are worth: Draw 2 is 2, Draw 4 and Wild Reverse Draw 4 are 4, Wild Draw 6 is 6, Wild Draw 10 is 10.
    Skip: the next player loses their turn. Reverse: play changes direction. With two players, reverse works like skip.
    Skip Everyone: everyone else is skipped and you play again.
    Discard All: throw away every card of that color from your hand.
    Wild Reverse Draw 4: you choose the color, play changes direction, and the next player faces 4 cards.
    Wild Color Roulette: the next player names a color and turns over cards until they find that color. They keep every card they turned over and lose their turn.
    7: swap your whole hand with another player you choose. 0: everyone passes their hand to the next player in the direction of play.
    Mercy rule: anyone who reaches 25 cards is out of the game. Their cards go to the discard pile.
    Say Uno before playing your second to last card. If you're caught without saying it, you draw 2.
    The first player to get rid of every card wins. If everyone else is knocked out, the last player left wins.
    """
    public static let minPlayers = 2
    public static let maxPlayers = 6
    public static let mercyLimit = 25

    // MARK: Cards

    public typealias Color = Uno.Color

    public enum Face: Equatable, Sendable {
        case number(Int)
        case skip, reverse, drawTwo, drawFour, skipEveryone, discardAll
        case wildReverseDrawFour, wildDrawSix, wildDrawTen, wildRoulette

        var name: String {
            switch self {
            case .number(let n): return String(n)
            case .skip: return "skip"
            case .reverse: return "reverse"
            case .drawTwo: return "draw 2"
            case .drawFour: return "draw 4"
            case .skipEveryone: return "skip everyone"
            case .discardAll: return "discard all"
            case .wildReverseDrawFour: return "Wild reverse draw 4"
            case .wildDrawSix: return "Wild draw 6"
            case .wildDrawTen: return "Wild draw 10"
            case .wildRoulette: return "Wild color roulette"
            }
        }

        var isWild: Bool {
            switch self {
            case .wildReverseDrawFour, .wildDrawSix, .wildDrawTen, .wildRoulette: return true
            default: return false
            }
        }

        /// Cards added to the stack. 0 for cards that don't make anyone draw.
        var drawValue: Int {
            switch self {
            case .drawTwo: return 2
            case .drawFour, .wildReverseDrawFour: return 4
            case .wildDrawSix: return 6
            case .wildDrawTen: return 10
            default: return 0
            }
        }

        var isNumber: Bool { if case .number = self { return true } else { return false } }

        var order: Int {
            switch self {
            case .number(let n): return n
            case .skip: return 10
            case .reverse: return 11
            case .drawTwo: return 12
            case .drawFour: return 13
            case .skipEveryone: return 14
            case .discardAll: return 15
            case .wildReverseDrawFour: return 16
            case .wildDrawSix: return 17
            case .wildDrawTen: return 18
            case .wildRoulette: return 19
            }
        }
    }

    public struct Card: Equatable, Sendable {
        public let id: Int
        public let color: Color?
        public let face: Face

        public var name: String {
            guard let color else { return face.name }
            return "\(color.name.capitalized) \(face.name)"
        }

        var sortKey: Int { (color?.rawValue ?? 4) * 100 + face.order }
    }

    public static func fullDeck() -> [Card] {
        var cards: [Card] = []
        func add(_ color: Color?, _ face: Face, _ count: Int) {
            for _ in 0..<count { cards.append(Card(id: cards.count, color: color, face: face)) }
        }
        for color in Color.allCases {
            for n in 0...9 { add(color, .number(n), 2) }
            add(color, .skip, 3)
            add(color, .reverse, 3)
            add(color, .drawTwo, 3)
            add(color, .discardAll, 3)
            add(color, .drawFour, 2)
            add(color, .skipEveryone, 2)
        }
        add(nil, .wildReverseDrawFour, 8)
        add(nil, .wildRoulette, 8)
        add(nil, .wildDrawSix, 4)
        add(nil, .wildDrawTen, 4)
        return cards
    }

    // MARK: State

    public private(set) var seats: [Seat]
    public private(set) var hands: [[Card]]
    public private(set) var out: Set<Int> = []
    public private(set) var currentSeat: Int?
    public private(set) var activeColor: Color
    public private(set) var direction = 1
    /// Cards waiting for whoever can't stack. 0 when nothing is stacked.
    public private(set) var stack = 0
    /// Value of the last draw card on the stack; a stacked card must be worth at least this.
    private var stackFloor = 0

    private var discard: [Card]
    private var drawPile: [Card]
    private var rng: SeededRandom
    private var winner: Int?

    private enum Phase: Equatable {
        case play
        /// Drew until a playable card turned up; it must be played.
        case mustPlay(cardID: Int)
        /// Played a wild; pick the color.
        case chooseColor(cardID: Int)
        /// Played a 7; pick who to swap with.
        case chooseSwap
        /// Hit by Color Roulette; name a color to turn over cards for.
        case roulette
    }
    private var phase: Phase = .play
    private var unoCalled = false
    private var catchable: Int?

    public var top: Card { discard.last! }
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
        // Start on a number card.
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
    public var winners: [Int] { winner.map { [$0] } ?? [] }

    private var active: [Int] { seats.indices.filter { !out.contains($0) } }

    private func next(after seat: Int, steps: Int = 1) -> Int {
        var s = seat
        var left = steps
        let n = seats.count
        while left > 0 {
            s = ((s + direction) % n + n) % n
            if !out.contains(s) { left -= 1 }
        }
        return s
    }

    private func sortHand(_ s: Int) {
        hands[s].sort { $0.sortKey < $1.sortKey || ($0.sortKey == $1.sortKey && $0.id < $1.id) }
    }

    private func cards(_ n: Int) -> String { plural(n, "card", "cards") }

    private func canPlay(_ card: Card) -> Bool {
        if stack > 0 { return card.face.drawValue >= stackFloor }
        if card.face.isWild { return true }
        if card.color == activeColor { return true }
        if top.face.isWild { return false }
        return card.face == top.face
    }

    private var topDescription: String {
        top.face.isWild ? "\(top.name), color \(activeColor.name)" : top.name
    }

    /// Draws one card, reshuffling the discard pile when the draw pile is empty.
    private func drawOne(for seat: Int, events: inout [GameEvent]) -> Card? {
        if drawPile.isEmpty {
            guard discard.count > 1 else { return nil }
            let topCard = discard.removeLast()
            drawPile = discard.shuffled(using: &rng)
            discard = [topCard]
            events.append(GameEvent("The discard pile is shuffled into a new draw pile.", sound: .cardShuffle))
        }
        guard let c = drawPile.popLast() else { return nil }
        hands[seat].append(c)
        return c
    }

    /// Knocks a player out if they hold 25 or more cards. Returns true if they're out.
    private func mercyCheck(_ seat: Int, events: inout [GameEvent]) -> Bool {
        guard hands[seat].count >= Self.mercyLimit, !out.contains(seat) else { return false }
        let name = seats[seat].name
        events.append(GameEvent("Mercy! \(name) \(verb(name, "have", "has")) \(hands[seat].count) cards and \(verb(name, "are", "is")) out of the game.",
                                sound: seats[seat].isBot ? .bust : .lose))
        discard.insert(contentsOf: hands[seat], at: 0)
        hands[seat] = []
        out.insert(seat)
        if catchable == seat { catchable = nil }
        let left = active
        if left.count == 1 {
            winner = left[0]
            currentSeat = nil
            let w = seats[left[0]]
            events.append(GameEvent("\(w.name) \(verb(w.name, "are", "is")) the last one standing. \(w.name) \(verb(w.name, "win", "wins"))!",
                                    sound: w.isBot ? .lose : .win))
        }
        return true
    }

    // MARK: Words

    public var status: String {
        guard let seat = currentSeat else {
            if let w = winner { return "Game over. \(seats[w].name) \(verb(seats[w].name, "win", "wins"))." }
            return "Game over."
        }
        let name = seats[seat].name
        var parts = ["\(possessive(name)) turn.", "Top card: \(topDescription)."]
        if stack > 0 { parts.append("Stack: \(stack) cards. Play a draw card worth \(stackFloor) or more, or take them.") }
        switch phase {
        case .play: break
        case .mustPlay(let id):
            if let c = hands[seat].first(where: { $0.id == id }) { parts.append("Drew \(c.name). You must play it.") }
        case .chooseColor: parts.append("Choose a color.")
        case .chooseSwap: parts.append("Choose who to swap hands with.")
        case .roulette: parts.append("Color roulette! Name a color.")
        }
        parts.append("\(name) \(verb(name, "have", "has")) \(cards(hands[seat].count)).")
        if !seats[seat].isBot, active.count > 1 {
            let n = next(after: seat)
            parts.append("Next is \(seats[n].name) with \(cards(hands[n].count)).")
        }
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        seats.indices.map { i in
            if out.contains(i) { return "\(seats[i].name): out" }
            var line = "\(seats[i].name): \(cards(hands[i].count))"
            if hands[i].count == 1 { line += ", Uno" }
            if hands[i].count >= 20 { line += ", close to mercy" }
            if i == currentSeat { line += ", playing now" }
            return line
        }
    }

    public var tableDescription: String {
        var lines = ["Top card: \(topDescription).",
                     "Play is going \(direction == 1 ? "clockwise" : "counterclockwise").",
                     "Draw pile: \(cards(drawPile.count))."]
        if stack > 0 { lines.append("Stack waiting: \(stack) cards.") }
        lines += scoreboard.map { $0 + "." }
        if let me = seats.firstIndex(where: { !$0.isBot }), !out.contains(me) {
            lines.append("Your hand: \(spokenList(hands[me].map(\.name))).")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Actions

    public func actions() -> [GameAction] {
        guard let seat = currentSeat else { return [] }
        let hand = hands[seat]
        switch phase {
        case .chooseColor, .roulette:
            return Color.allCases.map { color in
                GameAction(id: "color:\(color.rawValue)", label: color.name.capitalized,
                           hint: "You have \(cards(hand.filter { $0.color == color }.count)) in \(color.name).")
            }
        case .chooseSwap:
            return active.filter { $0 != seat }.map { s in
                GameAction(id: "swap:\(s)", label: "Swap with \(seats[s].name), \(cards(hands[s].count))")
            }
        case .mustPlay(let id):
            let card = hand.first { $0.id == id }!
            var list = [GameAction(id: "play:\(id)", label: "Play \(card.name)")]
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
                let why = stack > 0 ? "Only a draw card worth \(stackFloor) or more can go on the stack." : "Doesn't match \(topDescription)."
                list.append(GameAction(id: "play:\(card.id)", label: card.name, hint: ok ? "Play this card." : why, isEnabled: ok))
            }
            if stack > 0 {
                list.append(GameAction(id: "take", label: "Take \(stack) cards", hint: "You draw the whole stack and lose your turn."))
            } else {
                list.append(GameAction(id: "draw", label: "Draw until you can play",
                                       hint: "No mercy: you keep drawing until a card can be played, then you must play it."))
            }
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
        let isBot = seats[seat].isBot

        if actionID == "uno" {
            unoCalled.toggle()
            return [GameEvent(unoCalled ? "Ready to say Uno." : "Not saying Uno.", sound: unoCalled ? .select : .deselect)]
        }

        if actionID == "catch", let c = catchable {
            catchable = nil
            var events: [GameEvent] = []
            for _ in 0..<2 { _ = drawOne(for: c, events: &events) }
            sortHand(c)
            events.append(GameEvent("\(name) \(verb(name, "catch", "catches")) \(seats[c].name) without saying Uno! \(seats[c].name) \(verb(seats[c].name, "draw", "draws")) 2 cards.", sound: .bust))
            _ = mercyCheck(c, events: &events)
            return events
        }

        if actionID == "take" {
            var events: [GameEvent] = []
            let n = stack
            var got = 0
            for _ in 0..<n {
                guard drawOne(for: seat, events: &events) != nil else { break }
                got += 1
            }
            sortHand(seat)
            stack = 0
            stackFloor = 0
            events.insert(GameEvent("\(name) \(verb(name, "take", "takes")) \(got) cards and \(verb(name, "lose", "loses")) a turn. \(name) \(verb(name, "have", "has")) \(cards(hands[seat].count)).", sound: .cardDeal), at: 0)
            if mercyCheck(seat, events: &events), isOver { return events }
            return events + endTurn(from: seat)
        }

        if actionID == "draw" {
            catchable = nil
            var events: [GameEvent] = []
            var drawn: [Card] = []
            while true {
                guard let c = drawOne(for: seat, events: &events) else { break }
                drawn.append(c)
                if hands[seat].count >= Self.mercyLimit { break }
                if canPlay(c) { break }
            }
            sortHand(seat)
            let count = drawn.count
            let line = isBot ? "\(name) draws \(cards(count))."
                : (count == 1 ? "You draw \(drawn[0].name)." : "You draw \(cards(count)). The last one is \(drawn.last!.name).")
            events.insert(GameEvent(line, sound: .cardDeal), at: 0)
            if mercyCheck(seat, events: &events) {
                return isOver ? events : events + endTurn(from: seat)
            }
            if let last = drawn.last, canPlay(last) {
                phase = .mustPlay(cardID: last.id)
                if !isBot { events.append(GameEvent("You must play it.")) }
                return events
            }
            return events + endTurn(from: seat)
        }

        if actionID.hasPrefix("play:"), let id = Int(actionID.dropFirst(5)) {
            catchable = nil
            return play(cardID: id, seat: seat)
        }

        if actionID.hasPrefix("swap:"), let other = Int(actionID.dropFirst(5)) {
            phase = .play
            hands.swapAt(seat, other)
            let o = seats[other].name
            var events = [GameEvent("\(name) \(verb(name, "swap", "swaps")) hands with \(o). \(name) now \(verb(name, "have", "has")) \(cards(hands[seat].count)), \(o) \(verb(o, "have", "has")) \(cards(hands[other].count)).", sound: .cardSlide)]
            if !seats[other].isBot || !isBot {
                let me = isBot ? other : seat
                events.append(GameEvent("Your new hand: \(spokenList(hands[me].map(\.name)))."))
            }
            return events + endTurn(from: seat)
        }

        if actionID.hasPrefix("color:"), let raw = Int(actionID.dropFirst(6)), let color = Color(rawValue: raw) {
            if phase == .roulette {
                return roulette(seat: seat, color: color)
            }
            guard case .chooseColor(let id) = phase else { return [] }
            phase = .play
            activeColor = color
            let card = discard.last { $0.id == id } ?? top
            let events = [GameEvent("\(name) \(verb(name, "choose", "chooses")) \(color.name).", sound: .select)]
            return events + effect(of: card, seat: seat)
        }

        return [GameEvent("You can't do that right now.", sound: .error)]
    }

    private func play(cardID: Int, seat: Int) -> [GameEvent] {
        guard let i = hands[seat].firstIndex(where: { $0.id == cardID }) else { return [] }
        let card = hands[seat].remove(at: i)
        discard.append(card)
        phase = .play
        let name = seats[seat].name
        var events = [GameEvent("\(name) \(verb(name, "play", "plays")) \(card.name).", sound: .cardPlace)]

        if card.face == .discardAll, let color = card.color {
            let thrown = hands[seat].filter { $0.color == color }
            hands[seat].removeAll { $0.color == color }
            discard.insert(contentsOf: thrown, at: discard.count - 1)
            events.append(GameEvent(thrown.isEmpty ? "No other \(color.name) cards to throw away."
                                    : "\(name) \(verb(name, "throw", "throws")) away \(cards(thrown.count)): \(spokenList(thrown.map(\.name))).",
                                    sound: .cardSlide))
        }

        if hands[seat].count == 1 {
            if unoCalled {
                events.append(GameEvent("\(name) \(verb(name, "say", "says")) Uno!", sound: .uno))
            } else {
                catchable = seat
            }
        }
        unoCalled = false

        if hands[seat].isEmpty {
            winner = seat
            currentSeat = nil
            events.append(GameEvent("\(name) \(verb(name, "play", "plays")) the last card. \(name) \(verb(name, "win", "wins"))!",
                                    sound: seats[seat].isBot ? .lose : .win))
            return events
        }

        if card.face == .wildRoulette {
            return events + startRoulette(from: seat)
        }
        if card.face.isWild {
            phase = .chooseColor(cardID: card.id)
            if !seats[seat].isBot { events.append(GameEvent("Choose a color.")) }
            return events
        }
        activeColor = card.color!
        return events + effect(of: card, seat: seat)
    }

    /// What a card does after it's on the pile (and its color is set).
    private func effect(of card: Card, seat: Int) -> [GameEvent] {
        var events: [GameEvent] = []
        // Bots notice a missing Uno right away, most of the time.
        if let c = catchable, !seats[c].isBot {
            if let catcher = active.first(where: { seats[$0].isBot && $0 != c }), Int.random(in: 0..<10, using: &rng) < 7 {
                catchable = nil
                for _ in 0..<2 { _ = drawOne(for: c, events: &events) }
                sortHand(c)
                events.append(GameEvent("\(seats[catcher].name) catches you without saying Uno! You draw 2 cards.", sound: .bust))
                if mercyCheck(c, events: &events), isOver { return events }
            }
        }
        let twoLeft = active.count == 2

        switch card.face {
        case .number(7) where active.count > 1:
            phase = .chooseSwap
            if !seats[seat].isBot { events.append(GameEvent("Choose who to swap hands with.")) }
            return events
        case .number(0):
            let order = rotationOrder(from: seat)
            let old = order.map { hands[$0] }
            for k in order.indices {
                hands[order[(k + 1) % order.count]] = old[k]
            }
            events.append(GameEvent("Everyone passes their hand \(direction == 1 ? "clockwise" : "counterclockwise").", sound: .cardSlide))
            if let me = seats.firstIndex(where: { !$0.isBot }), !out.contains(me) {
                events.append(GameEvent("Your new hand has \(cards(hands[me].count)): \(spokenList(hands[me].map(\.name)))."))
            }
            catchable = nil
            return events + endTurn(from: seat)
        case .skip:
            let victim = next(after: seat)
            events.append(GameEvent("\(seats[victim].name) \(verb(seats[victim].name, "are", "is")) skipped.", sound: .cardSlide))
            return events + endTurn(from: seat, skip: 1)
        case .reverse:
            direction = -direction
            if twoLeft {
                let victim = next(after: seat)
                events.append(GameEvent("Reverse. \(seats[victim].name) \(verb(seats[victim].name, "are", "is")) skipped.", sound: .cardSlide))
                return events + endTurn(from: seat, skip: 1)
            }
            events.append(GameEvent("Reverse. Play goes the other way.", sound: .cardSlide))
            return events + endTurn(from: seat)
        case .skipEveryone:
            let name = seats[seat].name
            events.append(GameEvent("Everyone is skipped. \(name) \(verb(name, "play", "plays")) again.", sound: .cardSlide))
            phase = .play
            unoCalled = false
            if !seats[seat].isBot { events.append(GameEvent("Your turn again. You have \(cards(hands[seat].count)).", sound: .turn)) }
            return events
        case .drawTwo, .drawFour, .wildDrawSix, .wildDrawTen, .wildReverseDrawFour:
            if card.face == .wildReverseDrawFour && !twoLeft {
                direction = -direction
                events.append(GameEvent("Play goes the other way.", sound: .cardSlide))
            }
            stack += card.face.drawValue
            stackFloor = card.face.drawValue
            let victim = next(after: seat)
            events.append(GameEvent("Stack is \(stack). \(seats[victim].name) must stack or take \(stack).", sound: .chips))
            return events + endTurn(from: seat)
        default:
            return events + endTurn(from: seat)
        }
    }

    /// Players still in, starting with `seat`, in the direction of play.
    private func rotationOrder(from seat: Int) -> [Int] {
        var order = [seat]
        var s = next(after: seat)
        while s != seat {
            order.append(s)
            s = next(after: s)
        }
        return order
    }

    private func startRoulette(from seat: Int) -> [GameEvent] {
        let victim = next(after: seat)
        currentSeat = victim
        phase = .roulette
        unoCalled = false
        let v = seats[victim].name
        var line = "Color roulette! \(v) \(verb(v, "name", "names")) a color."
        if !seats[victim].isBot { line += " Choose the color to turn over cards for." }
        return [GameEvent(line, sound: .cardShuffle)]
    }

    private func roulette(seat: Int, color: Color) -> [GameEvent] {
        let name = seats[seat].name
        var events = [GameEvent("\(name) \(verb(name, "choose", "chooses")) \(color.name).", sound: .select)]
        var drawn: [Card] = []
        while true {
            guard let c = drawOne(for: seat, events: &events) else { break }
            drawn.append(c)
            if c.color == color { break }
            if hands[seat].count >= Self.mercyLimit { break }
        }
        sortHand(seat)
        phase = .play
        activeColor = color
        events.append(GameEvent("\(name) \(verb(name, "turn", "turns")) over \(cards(drawn.count)) and \(verb(name, "keep", "keeps")) them all. \(name) \(verb(name, "have", "has")) \(cards(hands[seat].count)).",
                                sound: .cardDeal))
        if mercyCheck(seat, events: &events), isOver { return events }
        return events + endTurn(from: seat)
    }

    /// Moves to the next player. `skip` jumps over that many players.
    private func endTurn(from seat: Int, skip: Int = 0) -> [GameEvent] {
        guard !isOver else { return [] }
        phase = .play
        unoCalled = false
        let nextSeat = next(after: seat, steps: 1 + skip)
        currentSeat = nextSeat
        let name = seats[nextSeat].name
        var line = "\(possessive(name)) turn."
        if !seats[nextSeat].isBot {
            line += stack > 0 ? " \(stack) cards stacked on you." : " Top card: \(topDescription)."
            line += " You have \(cards(hands[nextSeat].count))."
        }
        return [GameEvent(line, sound: .turn)]
    }

    // MARK: Bot

    public func botChoice() -> String {
        guard let seat = currentSeat else { return "" }
        let hand = hands[seat]
        func favoriteColor() -> Color {
            Color.allCases.max { a, b in hand.filter { $0.color == a }.count < hand.filter { $0.color == b }.count }!
        }
        switch phase {
        case .chooseColor, .roulette:
            return "color:\(favoriteColor().rawValue)"
        case .chooseSwap:
            let others = active.filter { $0 != seat }
            let best = others.min { hands[$0].count < hands[$1].count }!
            return "swap:\(best)"
        case .mustPlay(let id):
            if hand.count == 2 && !unoCalled && Int.random(in: 0..<10, using: &rng) < 9 { return "uno" }
            return "play:\(id)"
        case .play:
            if let c = catchable, c != seat, hands[c].count == 1 { return "catch" }
            let playable = hand.filter(canPlay)
            if stack > 0 {
                // Pass the stack on with the cheapest card that works.
                if let pick = playable.min(by: { $0.face.drawValue < $1.face.drawValue }) { return "play:\(pick.id)" }
                return "take"
            }
            if playable.isEmpty { return "draw" }
            if hand.count == 2 && !unoCalled && Int.random(in: 0..<10, using: &rng) < 9 { return "uno" }
            let nextSeat = next(after: seat)
            let nextCards = hands[nextSeat].count
            let fewest = active.filter { $0 != seat }.map { hands[$0].count }.min() ?? hand.count
            func rank(_ c: Card) -> Int {
                switch c.face {
                case .wildDrawTen: return nextCards <= 3 ? 120 : -60
                case .wildDrawSix: return nextCards <= 3 ? 110 : -50
                case .wildReverseDrawFour: return nextCards <= 3 ? 100 : -40
                case .wildRoulette: return nextCards <= 3 ? 95 : -30
                case .drawFour: return nextCards <= 3 ? 90 : 25
                case .drawTwo: return nextCards <= 3 ? 85 : 22
                case .skipEveryone: return 30
                case .skip: return nextCards <= 3 ? 80 : 18
                case .reverse: return 15
                case .discardAll:
                    let same = hand.filter { $0.color == c.color }.count
                    return 10 + same * 8
                case .number(7): return fewest + 2 < hand.count ? 70 : -20
                case .number(0): return nextCards + 2 < hand.count ? 60 : -10
                case .number(let n): return n + (c.color == activeColor ? 5 : 0)
                }
            }
            let pick = playable.max { rank($0) < rank($1) }!
            return "play:\(pick.id)"
        }
    }
}
