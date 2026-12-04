import Foundation

/// Blackjack against the dealer. Everyone starts with 100 chips and plays 10 hands.
/// The chips are just for the game. Nothing is bought or sold.
public final class Blackjack: TableGame {
    public static let title = "Blackjack"
    public static let summary = "Get closer to 21 than the dealer without going over. Ten hands, most chips wins."
    public static let rules = """
    Everyone plays against the dealer. You start with 100 chips. They're only for this game, and nothing is ever bought.
    Each hand, first place a bet. Then everyone gets two cards, and the dealer gets two: one face up, one face down.
    Number cards count their number. Jacks, queens and kings count 10. Aces count 1 or 11, whichever helps you. A hand with an ace counted as 11 is called soft.
    On your turn: Hit takes another card. Stand keeps what you have. Double down doubles your bet, takes exactly one more card, and ends your turn.
    Go over 21 and you bust: you lose your bet right away.
    Then the dealer shows the hidden card, and takes cards until reaching 17 or more.
    Beat the dealer and you win your bet. Tie and you get your bet back.
    An ace and a 10, jack, queen or king as your first two cards is Blackjack. It pays 3 to 2, unless the dealer has Blackjack too.
    After 10 hands, the player with the most chips wins. If you run out of chips, the game ends.
    """
    public static let minPlayers = 1
    public static let maxPlayers = 5
    public static let handsPerGame = 10
    public static let startingChips = 100
    public static let betSizes = [5, 10, 25, 50]

    public private(set) var seats: [Seat]
    public private(set) var chips: [Int]
    public private(set) var currentSeat: Int?
    public private(set) var handNumber = 1
    public private(set) var hands: [[PlayingCard]]
    public private(set) var bets: [Int]
    public private(set) var dealer: [PlayingCard] = []
    private var finished: [Bool]
    private var shoe: [PlayingCard] = []
    private var rng: SeededRandom
    private var betting = true
    private var over = false

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count >= Self.minPlayers && seats.count <= Self.maxPlayers)
        self.seats = seats
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
        chips = Array(repeating: Self.startingChips, count: seats.count)
        hands = Array(repeating: [], count: seats.count)
        bets = Array(repeating: 0, count: seats.count)
        finished = Array(repeating: false, count: seats.count)
        shoe = PlayingCard.decks(4).shuffled(using: &rng)
        currentSeat = 0
    }

    public var isOver: Bool { over }
    public var winners: [Int] {
        guard over else { return [] }
        let most = chips.max() ?? 0
        return seats.indices.filter { chips[$0] == most }
    }

    // MARK: Cards

    /// Best total, and whether an ace is counted as 11.
    public static func value(_ cards: [PlayingCard]) -> (total: Int, soft: Bool) {
        var total = cards.reduce(0) { $0 + min($1.rank, 10) }
        let hasAce = cards.contains { $0.rank == 1 }
        if hasAce && total + 10 <= 21 {
            total += 10
            return (total, true)
        }
        return (total, false)
    }

    private static func isBlackjack(_ cards: [PlayingCard]) -> Bool { cards.count == 2 && value(cards).total == 21 }

    private func deal() -> PlayingCard {
        if shoe.isEmpty { shoe = PlayingCard.decks(4).shuffled(using: &rng) }
        return shoe.removeLast()
    }

    private func totalWords(_ cards: [PlayingCard]) -> String {
        let v = Self.value(cards)
        if Self.isBlackjack(cards) { return "Blackjack" }
        return v.soft ? "soft \(v.total)" : "\(v.total)"
    }

    private func cardList(_ cards: [PlayingCard]) -> String { spokenList(cards.map(\.name)) }
    private var dealerUp: PlayingCard? { dealer.first }
    private var playing: [Int] { seats.indices.filter { chips[$0] > 0 || bets[$0] > 0 } }
    private func chipWords(_ n: Int) -> String { plural(n, "chip", "chips") }

    // MARK: Words

    public var status: String {
        guard let seat = currentSeat else {
            let w = winners
            if w.count == 1 { return "Game over. \(seats[w[0]].name) \(verb(seats[w[0]].name, "win", "wins")) with \(chipWords(chips[w[0]]))." }
            return "Game over. A tie at \(chipWords(chips[w.first ?? 0]))."
        }
        let name = seats[seat].name
        if betting {
            return "Hand \(handNumber) of \(Self.handsPerGame). \(possessive(name)) bet. \(name) \(verb(name, "have", "has")) \(chipWords(chips[seat]))."
        }
        var parts = ["\(possessive(name)) turn. \(name) \(verb(name, "have", "has")) \(totalWords(hands[seat])): \(cardList(hands[seat]))."]
        if let up = dealerUp { parts.append("Dealer shows the \(up.name).") }
        parts.append("Bet \(bets[seat]).")
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        seats.indices.map { i in
            var line = "\(seats[i].name): \(chipWords(chips[i]))"
            if bets[i] > 0 { line += ", betting \(bets[i])" }
            if chips[i] == 0 && bets[i] == 0 { line += ", out" }
            return line
        } + ["Hand \(handNumber) of \(Self.handsPerGame)"]
    }

    public var tableDescription: String {
        var lines: [String] = []
        if let up = dealerUp {
            lines.append(dealerRevealed ? "Dealer has \(totalWords(dealer)): \(cardList(dealer))." : "Dealer shows the \(up.name), and one card face down.")
        } else {
            lines.append("No cards dealt yet.")
        }
        for i in seats.indices where !hands[i].isEmpty {
            lines.append("\(seats[i].name): \(totalWords(hands[i])), \(cardList(hands[i])). Bet \(bets[i]).")
        }
        lines += scoreboard.map { $0 + "." }
        return lines.joined(separator: "\n")
    }

    private var dealerRevealed = false

    // MARK: Actions

    public func actions() -> [GameAction] {
        guard let seat = currentSeat else { return [] }
        if betting {
            var list = Self.betSizes.map { size in
                GameAction(id: "bet:\(size)", label: "Bet \(size)",
                           hint: chips[seat] >= size ? nil : "You only have \(chipWords(chips[seat])).",
                           isEnabled: chips[seat] >= size)
            }
            if !Self.betSizes.contains(chips[seat]) {
                list.append(GameAction(id: "bet:\(chips[seat])", label: "Bet everything, \(chips[seat])",
                                       hint: "All your chips on this hand."))
            }
            return list
        }
        let v = Self.value(hands[seat])
        let canDouble = hands[seat].count == 2 && chips[seat] >= bets[seat]
        return [
            GameAction(id: "hit", label: "Hit", hint: "Take another card. You have \(totalWords(hands[seat]))."),
            GameAction(id: "stand", label: "Stand", hint: "Keep \(v.total) and end your turn."),
            GameAction(id: "double", label: "Double down",
                       hint: canDouble ? "Bet \(bets[seat]) more, take one card, and stand." : "Only on your first two cards, with enough chips.",
                       isEnabled: canDouble),
        ]
    }

    @discardableResult
    public func perform(_ actionID: String) -> [GameEvent] {
        guard let seat = currentSeat,
              let action = actions().first(where: { $0.id == actionID }) else {
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
        guard action.isEnabled else { return [GameEvent(action.hint ?? "Not now.", sound: .error)] }
        let name = seats[seat].name

        if actionID.hasPrefix("bet:"), let size = Int(actionID.dropFirst(4)) {
            chips[seat] -= size
            bets[seat] = size
            var events = [GameEvent("\(name) \(verb(name, "bet", "bets")) \(size).", sound: .chips)]
            if let n = playing.first(where: { $0 > seat && bets[$0] == 0 }) {
                currentSeat = n
                if !seats[n].isBot { events.append(GameEvent("Your bet. You have \(chipWords(chips[n])).", sound: .turn)) }
                return events
            }
            return events + dealHand()
        }

        switch actionID {
        case "hit":
            let card = deal()
            hands[seat].append(card)
            var events = [GameEvent("\(name) \(verb(name, "draw", "draws")) the \(card.name).", sound: .cardDeal)]
            let total = Self.value(hands[seat]).total
            if total > 21 {
                events.append(GameEvent("\(name) \(verb(name, "bust", "busts")) with \(total), and \(verb(name, "lose", "loses")) \(bets[seat]).", sound: .bust))
                finished[seat] = true
                return events + nextPlayer(after: seat)
            }
            if total == 21 {
                events.append(GameEvent("\(name) \(verb(name, "have", "has")) 21."))
                finished[seat] = true
                return events + nextPlayer(after: seat)
            }
            if !seats[seat].isBot { events.append(GameEvent("You have \(totalWords(hands[seat])).")) }
            return events
        case "stand":
            finished[seat] = true
            return [GameEvent("\(name) \(verb(name, "stand", "stands")) on \(Self.value(hands[seat]).total).", sound: .select)]
                + nextPlayer(after: seat)
        case "double":
            chips[seat] -= bets[seat]
            bets[seat] *= 2
            let card = deal()
            hands[seat].append(card)
            finished[seat] = true
            let total = Self.value(hands[seat]).total
            var events = [GameEvent("\(name) \(verb(name, "double", "doubles")) down to \(bets[seat]), and \(verb(name, "draw", "draws")) the \(card.name).", sound: .chips)]
            events.append(total > 21
                ? GameEvent("\(name) \(verb(name, "bust", "busts")) with \(total).", sound: .bust)
                : GameEvent("\(name) \(verb(name, "have", "has")) \(total)."))
            return events + nextPlayer(after: seat)
        default:
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
    }

    /// Everyone has bet: deal two cards each, and the dealer two.
    private func dealHand() -> [GameEvent] {
        betting = false
        dealerRevealed = false
        if shoe.count < 60 { shoe = PlayingCard.decks(4).shuffled(using: &rng) }
        for i in seats.indices { hands[i] = []; finished[i] = bets[i] == 0 }
        dealer = []
        for _ in 0..<2 {
            for i in playing where bets[i] > 0 { hands[i].append(deal()) }
            dealer.append(deal())
        }
        var events = [GameEvent("Cards are dealt. Dealer shows the \(dealer[0].name).", sound: .cardShuffle)]
        for i in playing where bets[i] > 0 {
            let n = seats[i].name
            if seats[i].isBot {
                events.append(GameEvent("\(n) has \(totalWords(hands[i]))."))
            } else {
                events.append(GameEvent("\(n == "You" ? "You have" : "\(n) has") \(totalWords(hands[i])): \(cardList(hands[i]))."))
            }
            if Self.isBlackjack(hands[i]) { finished[i] = true }
        }
        // The dealer checks for Blackjack when showing an ace or a ten.
        if Self.isBlackjack(dealer) {
            dealerRevealed = true
            events.append(GameEvent("The dealer checks, and has Blackjack: the \(dealer[1].name) was face down.", sound: .bust))
            for i in seats.indices { finished[i] = true }
            return events + settle()
        }
        return events + nextPlayer(after: -1)
    }

    /// The next player who still has to play, or the dealer.
    private func nextPlayer(after seat: Int) -> [GameEvent] {
        if let n = seats.indices.first(where: { $0 > seat && bets[$0] > 0 && !finished[$0] }) {
            currentSeat = n
            let name = seats[n].name
            if seats[n].isBot { return [GameEvent("\(possessive(name)) turn.", sound: .turn)] }
            return [GameEvent("Your turn. You have \(totalWords(hands[n])). Dealer shows the \(dealer[0].name).", sound: .turn)]
        }
        return dealerPlays()
    }

    private func dealerPlays() -> [GameEvent] {
        dealerRevealed = true
        var events = [GameEvent("Dealer turns over the \(dealer[1].name), and has \(totalWords(dealer)).", sound: .cardSlide)]
        // Only draw if someone is still in the hand.
        let waiting = seats.indices.contains { bets[$0] > 0 && Self.value(hands[$0]).total <= 21 && !Self.isBlackjack(hands[$0]) }
        if waiting {
            while Self.value(dealer).total < 17 {
                let card = deal()
                dealer.append(card)
                events.append(GameEvent("Dealer draws the \(card.name), and has \(Self.value(dealer).total).", sound: .cardDeal))
            }
        }
        let total = Self.value(dealer).total
        if total > 21 { events.append(GameEvent("Dealer busts with \(total)!", sound: .bust)) }
        else if waiting { events.append(GameEvent("Dealer stands on \(total).")) }
        return events + settle()
    }

    /// Pays out every bet, then starts the next hand or ends the game.
    private func settle() -> [GameEvent] {
        var events: [GameEvent] = []
        let d = Self.value(dealer).total
        let dealerBJ = Self.isBlackjack(dealer)
        for i in seats.indices where bets[i] > 0 {
            let n = seats[i].name
            let p = Self.value(hands[i]).total
            let bet = bets[i]
            if Self.isBlackjack(hands[i]) && !dealerBJ {
                let win = bet * 3 / 2
                chips[i] += bet + win
                events.append(GameEvent("\(n) \(verb(n, "win", "wins")) \(win) with Blackjack!", sound: .coins))
            } else if p > 21 || (dealerBJ && !Self.isBlackjack(hands[i])) || (d <= 21 && d > p) {
                if p <= 21 { events.append(GameEvent("\(n) \(verb(n, "lose", "loses")) \(bet).")) }
            } else if p == d || (dealerBJ && Self.isBlackjack(hands[i])) {
                chips[i] += bet
                events.append(GameEvent("\(n) \(verb(n, "tie", "ties")) the dealer and \(verb(n, "get", "gets")) \(bet) back."))
            } else {
                chips[i] += bet * 2
                events.append(GameEvent("\(n) \(verb(n, "win", "wins")) \(bet)!", sound: .coins))
            }
            bets[i] = 0
        }
        let humanOut = seats.indices.contains { !seats[$0].isBot && chips[$0] == 0 }
        if handNumber >= Self.handsPerGame || humanOut || playing.isEmpty {
            over = true
            currentSeat = nil
            let w = winners
            let human = w.contains { !seats[$0].isBot }
            var line = humanOut ? "You're out of chips. " : "That was the last hand. "
            if w.count == 1 {
                let n = seats[w[0]].name
                line += "\(n) \(verb(n, "win", "wins")) with \(chipWords(chips[w[0]]))."
            } else {
                line += "A tie between \(spokenList(w.map { seats[$0].name })), with \(chipWords(chips[w[0]])) each."
            }
            if seats.count == 1 { line = humanOut ? "You're out of chips. Game over." : "That was the last hand. You finish with \(chipWords(chips[0]))." }
            events.append(GameEvent(line, sound: human && !humanOut && (seats.count > 1 || chips[0] >= Self.startingChips) ? .win : .lose))
            return events
        }
        handNumber += 1
        betting = true
        let first = playing.first!
        currentSeat = first
        var line = "Hand \(handNumber) of \(Self.handsPerGame)."
        if !seats[first].isBot { line += " Your bet. You have \(chipWords(chips[first]))." }
        events.append(GameEvent(line, sound: .turn))
        return events
    }

    // MARK: Bot

    /// Close to the usual basic strategy, without splitting.
    public func botChoice() -> String {
        guard let seat = currentSeat else { return "" }
        if betting {
            let options = Self.betSizes.filter { $0 <= chips[seat] && $0 <= 25 }
            return "bet:\(options.randomElement(using: &rng) ?? chips[seat])"
        }
        let v = Self.value(hands[seat])
        let r = dealer[0].rank
        let up = r == 1 ? 11 : min(r, 10)
        if hands[seat].count == 2 && chips[seat] >= bets[seat] && !v.soft && (v.total == 11 || (v.total == 10 && up <= 9)) {
            return "double"
        }
        if v.soft { return v.total <= 17 || (v.total == 18 && up >= 9) ? "hit" : "stand" }
        if v.total <= 11 { return "hit" }
        if v.total == 12 { return (4...6).contains(up) ? "stand" : "hit" }
        if v.total <= 16 { return up >= 7 ? "hit" : "stand" }
        return "stand"
    }
}
