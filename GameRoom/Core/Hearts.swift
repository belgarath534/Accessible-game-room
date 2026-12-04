import Foundation

/// Hearts. Four players, each on their own. Avoid taking hearts and the queen of spades,
/// or take every one of them to shoot the moon. Lowest score wins.
public final class Hearts: TableGame {
    public static let title = "Hearts"
    public static let summary = "Dodge the hearts and the queen of spades. Lowest score wins."
    public static let rules = """
    Four players, each playing for themselves. Everyone gets 13 cards.
    Before each hand, you pass 3 cards: to the left, then to the right, then across, then no passing, and around again.
    Whoever has the 2 of clubs leads it. Everyone plays one card, and you must follow the suit led if you can. The highest card of the suit led takes the trick. There's no trump.
    Every heart you take is 1 point. The queen of spades is 13 points. Points are bad.
    No hearts or queen of spades on the first trick, unless you have nothing else.
    You can't lead a heart until a heart has been played on another suit, unless you only have hearts.
    Shoot the moon: take all 13 hearts and the queen of spades in one hand, and everyone else gets 26 points instead of you.
    When someone reaches 100 points, or 50 in a short game, the game ends. The lowest score wins.
    Describe table tells you the cards in this trick and everyone's points.
    """
    public static let minPlayers = 4
    public static let maxPlayers = 4

    public private(set) var seats: [Seat]
    public private(set) var hands: [[PlayingCard]] = Array(repeating: [], count: 4)
    public private(set) var currentSeat: Int?
    public private(set) var scores = [0, 0, 0, 0]
    /// Points taken in this hand.
    public private(set) var handPoints = [0, 0, 0, 0]
    public private(set) var target = 100
    public private(set) var handNumber = 0
    private var trick: [TrickPlay] = []
    private var heartsBroken = false
    private var firstTrick = true
    private var played: Set<Int> = []
    private var choosingLength = true
    /// Cards picked to pass, per player, while passing.
    private var passing: [[Int]]? = nil
    private var over = false
    private var rng: SeededRandom

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count == 4)
        self.seats = seats
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
        currentSeat = 0
    }

    public var isOver: Bool { over }
    public var winners: [Int] {
        guard over else { return [] }
        let best = scores.min()!
        return (0..<4).filter { scores[$0] == best }
    }

    private func name(_ s: Int) -> String { seats[s].name }
    private func points(_ c: PlayingCard) -> Int { c.suit == .hearts ? 1 : (c.suit == .spades && c.rank == 12 ? 13 : 0) }
    private func isQueen(_ c: PlayingCard) -> Bool { c.suit == .spades && c.rank == 12 }

    /// 0 left, 1 right, 2 across, 3 no pass.
    private var passDirection: Int { (handNumber - 1) % 4 }
    private func passTarget(_ s: Int) -> Int {
        switch passDirection {
        case 0: return (s + 1) % 4
        case 1: return (s + 3) % 4
        default: return (s + 2) % 4
        }
    }
    private var passWords: String { ["to the left", "to the right", "across"][min(passDirection, 2)] }

    // MARK: Dealing

    private func deal() -> [GameEvent] {
        handNumber += 1
        var deck = PlayingCard.decks(1).shuffled(using: &rng)
        for s in 0..<4 {
            hands[s] = Array(deck.prefix(13))
            deck.removeFirst(13)
            hands[s].sortForTricks()
        }
        handPoints = [0, 0, 0, 0]
        trick = []
        played = []
        heartsBroken = false
        firstTrick = true
        var events = [GameEvent("Hand \(handNumber).", sound: .cardShuffle)]
        if let me = seats.firstIndex(where: { !$0.isBot }) {
            events.append(GameEvent("Your hand: \(handWords(me))"))
        }
        if passDirection == 3 {
            events.append(GameEvent("No passing this hand."))
            return events + startPlay()
        }
        passing = [[], [], [], []]
        // Bots pick their cards right away; the person picks theirs.
        for s in 0..<4 where seats[s].isBot { passing![s] = botPass(s) }
        currentSeat = seats.firstIndex { !$0.isBot } ?? 0
        if seats[currentSeat!].isBot { return events + finishPass() }
        events.append(GameEvent("Pick 3 cards to pass \(passWords), to \(name(passTarget(currentSeat!))).", sound: .turn))
        return events
    }

    private func finishPass() -> [GameEvent] {
        guard let picks = passing else { return [] }
        var given: [[PlayingCard]] = Array(repeating: [], count: 4)
        for s in 0..<4 {
            given[s] = hands[s].filter { picks[s].contains($0.id) }
            hands[s].removeAll { picks[s].contains($0.id) }
        }
        for s in 0..<4 {
            hands[passTarget(s)] += given[s]
        }
        for s in 0..<4 { hands[s].sortForTricks() }
        passing = nil
        var events: [GameEvent] = [GameEvent("Cards are passed \(passWords).", sound: .cardSlide)]
        if let me = seats.firstIndex(where: { !$0.isBot }) {
            let from = (0..<4).first { passTarget($0) == me }!
            events.append(GameEvent("\(name(from)) passed you \(spokenList(given[from].map(\.name))). Your hand: \(handWords(me))"))
        }
        return events + startPlay()
    }

    private func startPlay() -> [GameEvent] {
        let first = (0..<4).first { s in hands[s].contains { $0.suit == .clubs && $0.rank == 2 } }!
        currentSeat = first
        return [GameEvent("\(name(first)) \(verb(name(first), "have", "has")) the 2 of clubs and \(verb(name(first), "lead", "leads")).")] + prompt()
    }

    private func handWords(_ s: Int) -> String {
        Suit.allCases.reversed().compactMap { suit -> String? in
            let cards = hands[s].filter { $0.suit == suit }
            guard !cards.isEmpty else { return nil }
            return "\(suit.name.capitalizedFirst), \(cards.count): " + cards.map { PlayingCard.rankName($0.rank).lowercased() }.joined(separator: ", ")
        }.joined(separator: ". ") + "."
    }

    private func prompt() -> [GameEvent] {
        guard let s = currentSeat, !seats[s].isBot, passing == nil else { return [] }
        if trick.isEmpty { return [GameEvent("Your lead.", sound: .turn)] }
        var line = "Your turn. " + Tricks.describe(trick, names: seats.map(\.name))
        let pts = trick.reduce(0) { $0 + points($1.card) }
        if pts > 0 { line += " \(plural(pts, "point", "points")) in this trick." }
        return [GameEvent(line, sound: .turn)]
    }

    // MARK: Words

    public var status: String {
        guard let s = currentSeat else {
            let w = winners
            if w.count == 1 { return "Game over. \(name(w[0])) \(verb(name(w[0]), "win", "wins")) with \(scores[w[0]]) points." }
            return "Game over. A tie between \(spokenList(w.map(name)))."
        }
        if choosingLength {
            return "Hearts with \(spokenList(seats.map(\.name))). Play to 100 points, or a short game to 50?"
        }
        var parts: [String] = []
        if let picks = passing {
            parts.append("Pick 3 cards to pass \(passWords), to \(name(passTarget(s))). \(picks[s].count) picked.")
        } else if trick.isEmpty {
            parts.append("\(possessive(name(s))) lead.")
        } else {
            parts.append("\(possessive(name(s))) turn. " + Tricks.describe(trick, names: seats.map(\.name)))
        }
        if !heartsBroken && passing == nil { parts.append("Hearts aren't broken yet.") }
        parts.append("Points: " + (0..<4).map { "\(name($0)) \(scores[$0])" }.joined(separator: ", ") + ".")
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        (0..<4).map { s in
            "\(name(s)): \(plural(scores[s], "point", "points")), \(handPoints[s]) this hand" + (s == currentSeat ? ", playing now" : "")
        }
    }

    public var tableDescription: String {
        var lines: [String] = []
        if !trick.isEmpty { lines.append("This trick: " + Tricks.describe(trick, names: seats.map(\.name))) }
        lines.append(heartsBroken ? "Hearts are broken." : "Hearts aren't broken yet.")
        let queenOut = !played.contains { id in PlayingCard.decks(1)[id].suit == .spades && PlayingCard.decks(1)[id].rank == 12 }
        lines.append(queenOut ? "The queen of spades hasn't been played." : "The queen of spades has been played.")
        lines += scoreboard.map { $0 + "." }
        if let me = seats.firstIndex(where: { !$0.isBot }) { lines.append("Your hand: \(handWords(me))") }
        return lines.joined(separator: "\n")
    }

    // MARK: Actions

    private func legal(_ s: Int) -> [PlayingCard] {
        let hand = hands[s]
        if firstTrick && trick.isEmpty {
            return hand.filter { $0.suit == .clubs && $0.rank == 2 }
        }
        var cards = Tricks.legal(hand, trick: trick)
        if trick.isEmpty && !heartsBroken {
            let other = cards.filter { $0.suit != .hearts }
            if !other.isEmpty { cards = other }
        }
        if firstTrick {
            let safe = cards.filter { points($0) == 0 }
            if !safe.isEmpty { cards = safe }
        }
        return cards
    }

    public func actions() -> [GameAction] {
        guard let s = currentSeat else { return [] }
        if choosingLength {
            return [GameAction(id: "full", label: "Play to 100"),
                    GameAction(id: "short", label: "Short game, play to 50")]
        }
        if let picks = passing {
            var list = hands[s].map { card in
                GameAction(id: "pick:\(card.id)", label: card.name, kind: .toggle(isOn: picks[s].contains(card.id)))
            }
            list.append(GameAction(id: "pass", label: "Pass these 3 cards \(passWords)",
                                   hint: picks[s].count == 3 ? nil : "Pick \(3 - picks[s].count) more.",
                                   isEnabled: picks[s].count == 3))
            return list
        }
        let ok = legal(s)
        return hands[s].map { card in
            let can = ok.contains(card)
            var hint: String?
            if !can {
                if firstTrick && trick.isEmpty { hint = "The 2 of clubs leads first." }
                else if let led = trick.first?.card.suit, hands[s].contains(where: { $0.suit == led }) { hint = "You have to follow \(led.name)." }
                else if firstTrick { hint = "No points on the first trick." }
                else { hint = "Hearts aren't broken yet." }
            } else if points(card) > 0 {
                hint = "Worth \(plural(points(card), "point", "points"))."
            }
            return GameAction(id: "play:\(card.id)", label: card.name, hint: hint, isEnabled: can)
        }
    }

    @discardableResult
    public func perform(_ actionID: String) -> [GameEvent] {
        guard let s = currentSeat else { return [GameEvent("The game is over.", sound: .error)] }
        let n = name(s)
        if choosingLength {
            guard actionID == "full" || actionID == "short" else { return [GameEvent("Choose how long to play.", sound: .error)] }
            target = actionID == "short" ? 50 : 100
            choosingLength = false
            return [GameEvent("Playing to \(target). Lowest score wins.")] + deal()
        }
        if var picks = passing {
            if actionID == "pass" {
                guard picks[s].count == 3 else { return [GameEvent("Pick 3 cards first.", sound: .error)] }
                return finishPass()
            }
            guard actionID.hasPrefix("pick:"), let id = Int(actionID.dropFirst(5)), hands[s].contains(where: { $0.id == id }) else {
                return [GameEvent("Pick 3 cards to pass.", sound: .error)]
            }
            let card = hands[s].first { $0.id == id }!
            if let i = picks[s].firstIndex(of: id) {
                picks[s].remove(at: i)
                passing = picks
                return [GameEvent("\(card.name) won't be passed. \(picks[s].count) picked.", sound: .deselect)]
            }
            guard picks[s].count < 3 else { return [GameEvent("You already picked 3. Unpick one first.", sound: .error)] }
            picks[s].append(id)
            passing = picks
            return [GameEvent("\(card.name) picked. \(picks[s].count) of 3." + (picks[s].count == 3 ? " Now press Pass." : ""), sound: .select)]
        }
        guard actionID.hasPrefix("play:"), let id = Int(actionID.dropFirst(5)),
              let card = hands[s].first(where: { $0.id == id }) else {
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
        guard legal(s).contains(card) else { return [GameEvent("You can't play the \(card.name) now.", sound: .error)] }
        hands[s].removeAll { $0.id == id }
        played.insert(card.id)
        trick.append(TrickPlay(seat: s, card: card))
        var events = [GameEvent("\(n) \(verb(n, "play", "plays")) the \(card.name)" + (isQueen(card) ? "!" : "."), sound: .cardPlace)]
        if card.suit == .hearts && !heartsBroken {
            heartsBroken = true
            if trick.count > 1 { events.append(GameEvent("Hearts are broken!")) }
        }
        if trick.count < 4 {
            currentSeat = (s + 1) % 4
            return events + prompt()
        }
        let win = Tricks.winner(trick, trump: nil)
        let pts = trick.reduce(0) { $0 + points($1.card) }
        handPoints[win.seat] += pts
        let w = name(win.seat)
        let took = trick.contains { isQueen($0.card) } ? " and the queen of spades" : ""
        events.append(GameEvent("\(w) \(verb(w, "take", "takes")) the trick with the \(win.card.name)" +
                                (pts > 0 ? ", \(plural(pts, "point", "points"))\(took)." : ", no points."),
                                sound: pts >= 13 ? .bust : .cardSlide))
        trick = []
        firstTrick = false
        if hands[0].isEmpty { return events + scoreHand() }
        currentSeat = win.seat
        return events + prompt()
    }

    private func scoreHand() -> [GameEvent] {
        var events: [GameEvent] = []
        if let shooter = (0..<4).first(where: { handPoints[$0] == 26 }) {
            let n = name(shooter)
            for s in 0..<4 where s != shooter { scores[s] += 26 }
            events.append(GameEvent("\(n) shot the moon! Everyone else gets 26 points.", sound: seats[shooter].isBot ? .bust : .win))
        } else {
            for s in 0..<4 { scores[s] += handPoints[s] }
            let got = (0..<4).filter { handPoints[$0] > 0 }.map { "\(name($0)) \(handPoints[$0])" }
            events.append(GameEvent("End of hand. Points taken: \(got.isEmpty ? "none" : spokenList(got)).", sound: .coins))
        }
        events.append(GameEvent("Scores: " + (0..<4).map { "\(name($0)) \(scores[$0])" }.joined(separator: ", ") + "."))
        if scores.contains(where: { $0 >= target }) {
            let best = scores.min()!
            // A tie for lowest plays another hand.
            if scores.filter({ $0 == best }).count == 1 {
                over = true
                currentSeat = nil
                let w = (0..<4).first { scores[$0] == best }!
                events.append(GameEvent("\(name(w)) \(verb(name(w), "win", "wins")) with the lowest score, \(best)!",
                                        sound: seats[w].isBot ? .lose : .win))
                return events
            }
        }
        return events + deal()
    }

    // MARK: Bot

    private func botPass(_ s: Int) -> [Int] {
        let hand = hands[s]
        let spades = hand.filter { $0.suit == .spades }
        func danger(_ c: PlayingCard) -> Int {
            if isQueen(c) { return spades.count >= 5 ? 0 : 100 }
            if c.suit == .spades && c.power > 12 { return spades.count >= 5 ? 0 : 90 }
            let suitCount = hand.filter { $0.suit == c.suit }.count
            // High cards are risky, more so in short suits (empty a suit to dump points later).
            return c.power * 3 + (c.suit == .hearts ? 8 : 0) + (13 - suitCount) * 2
        }
        return hand.sorted { danger($0) > danger($1) }.prefix(3).map(\.id)
    }

    public func botChoice() -> String {
        guard let s = currentSeat else { return "" }
        if choosingLength { return "full" }
        if let picks = passing {
            if picks[s].count < 3 {
                let pick = botPass(s).first { !picks[s].contains($0) }!
                return "pick:\(pick)"
            }
            return "pass"
        }
        return "play:\(botCard(s).id)"
    }

    private func botCard(_ s: Int) -> PlayingCard {
        let ok = legal(s)
        if ok.count == 1 { return ok[0] }
        let queenOut = !played.contains { PlayingCard.decks(1)[$0].suit == .spades && PlayingCard.decks(1)[$0].rank == 12 }
        let holdsQueen = hands[s].contains(where: isQueen)
        if trick.isEmpty {
            // Lead low. Lead spades to flush the queen out when that's safe.
            if queenOut && !holdsQueen {
                let lowSpades = ok.filter { $0.suit == .spades && $0.power < 12 }
                if !lowSpades.isEmpty { return lowSpades.min { $0.power < $1.power }! }
            }
            let nonHearts = ok.filter { $0.suit != .hearts && !(holdsQueen && $0.suit == .spades) }
            let pool = nonHearts.isEmpty ? ok : nonHearts
            return pool.min { $0.power < $1.power }!
        }
        let led = trick[0].card.suit
        let following = ok.first?.suit == led
        let best = trick.filter { $0.card.suit == led }.map(\.card.power).max()!
        let pts = trick.reduce(0) { $0 + points($1.card) }
        if following {
            // Dump the queen if someone else is taking a higher spade.
            if led == .spades, let q = ok.first(where: isQueen), best > 12 { return q }
            let under = ok.filter { $0.power < best && !isQueen($0) }
            if !under.isEmpty { return under.max { $0.power < $1.power }! }
            // Can't duck. Last to play with no points: take it with the highest card.
            let safe = ok.filter { !isQueen($0) }
            if trick.count == 3 && pts == 0 { return (safe.isEmpty ? ok : safe).max { $0.power < $1.power }! }
            return (safe.isEmpty ? ok : safe).min { $0.power < $1.power }!
        }
        // Can't follow: dump the worst card.
        if let q = ok.first(where: isQueen) { return q }
        if let bigSpade = ok.filter({ $0.suit == .spades && $0.power > 12 && queenOut }).first { return bigSpade }
        let hearts = ok.filter { $0.suit == .hearts }
        if !hearts.isEmpty { return hearts.max { $0.power < $1.power }! }
        return ok.max { $0.power < $1.power }!
    }
}
