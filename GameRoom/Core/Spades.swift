import Foundation

/// Spades. Four players in two teams. Everyone bids how many tricks they'll take; spades are trump.
/// The first team to the target score wins.
public final class Spades: TableGame {
    public static let title = "Spades"
    public static let summary = "Bid your tricks with your partner. Spades always win."
    public static let rules = """
    Four players in two teams. Your partner sits across from you. Partners are the 1st and 3rd players, and the 2nd and 4th.
    Everyone gets 13 cards. Before playing, everyone bids how many tricks they think they'll take. Your team's bid is your two bids added together.
    Bidding nil means you promise to take no tricks at all. Make it for 100 points, miss it and lose 100.
    The player after the dealer leads first. Everyone plays one card, and you must follow the suit that was led if you can.
    The highest card of the suit led wins the trick, unless someone plays a spade. Spades are trump: the highest spade wins.
    You can't lead a spade until a spade has been played on another suit, unless you only have spades.
    Scoring: make your team's bid and you get 10 points for each trick bid, plus 1 point for each extra trick. Extra tricks are called bags. Every 10 bags costs 100 points.
    Miss your bid and you lose 10 points for each trick bid.
    The first team to 500 points wins, or 250 in a short game. A team that falls to minus 200 loses.
    Describe table tells you the cards played so far in this trick, and how many tricks everyone has.
    """
    public static let minPlayers = 4
    public static let maxPlayers = 4

    public private(set) var seats: [Seat]
    public private(set) var hands: [[PlayingCard]] = Array(repeating: [], count: 4)
    public private(set) var currentSeat: Int?
    /// Each player's bid this hand, nil until they bid. 0 is nil.
    public private(set) var bids: [Int?] = Array(repeating: nil, count: 4)
    public private(set) var tricksWon: [Int] = Array(repeating: 0, count: 4)
    /// Team 0 is seats 0 and 2, team 1 is seats 1 and 3.
    public private(set) var scores = [0, 0]
    public private(set) var bags = [0, 0]
    public private(set) var target = 500
    public private(set) var handNumber = 0
    private var dealer = 3
    private var trick: [TrickPlay] = []
    private var spadesBroken = false
    /// Every card played this hand, so bots know which cards are still out.
    private var played: Set<Int> = []
    private var choosingLength = true
    private var winnerTeam: Int?
    private var rng: SeededRandom

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count == 4)
        self.seats = seats
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
        currentSeat = 0
    }

    public var isOver: Bool { winnerTeam != nil }
    public var winners: [Int] { winnerTeam.map { [$0, $0 + 2] } ?? [] }
    private var bidding: Bool { bids.contains { $0 == nil } }

    private func name(_ s: Int) -> String { seats[s].name }
    private func team(_ s: Int) -> Int { s % 2 }
    private func partner(_ s: Int) -> Int { (s + 2) % 4 }
    private func teamName(_ t: Int) -> String {
        "\(name(t)) and \(seats[t + 2].name.lowercasedIfYou)"
    }
    private func tricks(_ n: Int) -> String { plural(n, "trick", "tricks") }
    private func bidWords(_ b: Int) -> String { b == 0 ? "nil" : "\(b)" }

    private func teamBid(_ t: Int) -> Int { [t, t + 2].reduce(0) { $0 + max(0, bids[$1] ?? 0) } }
    private func teamTricks(_ t: Int) -> Int { [t, t + 2].reduce(0) { $0 + tricksWon[$1] } }

    // MARK: Dealing

    private func deal() -> [GameEvent] {
        handNumber += 1
        dealer = (dealer + 1) % 4
        var deck = PlayingCard.decks(1).shuffled(using: &rng)
        for s in 0..<4 {
            hands[s] = Array(deck.prefix(13))
            deck.removeFirst(13)
            hands[s].sortForTricks()
        }
        bids = Array(repeating: nil, count: 4)
        tricksWon = Array(repeating: 0, count: 4)
        trick = []
        played = []
        spadesBroken = false
        currentSeat = (dealer + 1) % 4
        var events = [GameEvent("Hand \(handNumber). \(name(dealer)) \(verb(name(dealer), "deal", "deals")).", sound: .cardShuffle)]
        if let me = seats.firstIndex(where: { !$0.isBot }) {
            events.append(GameEvent("Your hand: \(handWords(me))"))
        }
        events += prompt()
        return events
    }

    /// "Spades: 2, 9, king. Hearts: ace, 4." Read suit by suit.
    private func handWords(_ s: Int) -> String {
        Suit.allCases.reversed().compactMap { suit -> String? in
            let cards = hands[s].filter { $0.suit == suit }
            guard !cards.isEmpty else { return nil }
            return "\(suit.name.capitalizedFirst), \(cards.count): " + cards.map { PlayingCard.rankName($0.rank).lowercased() }.joined(separator: ", ")
        }.joined(separator: ". ") + "."
    }

    /// Tells the person it's their turn, with what they need to know.
    private func prompt() -> [GameEvent] {
        guard let s = currentSeat, !seats[s].isBot else { return [] }
        if bidding { return [GameEvent("Your bid. I'd suggest \(bidWords(suggestedBid(s))).", sound: .turn)] }
        if trick.isEmpty { return [GameEvent("Your lead.", sound: .turn)] }
        return [GameEvent("Your turn. " + Tricks.describe(trick, names: seats.map(\.name)), sound: .turn)]
    }

    // MARK: Words

    public var status: String {
        guard let s = currentSeat else {
            guard let w = winnerTeam else { return "Game over." }
            return "Game over. \(teamName(w)) win, \(scores[w]) to \(scores[1 - w])."
        }
        if choosingLength {
            return "Spades with \(spokenList(seats.map(\.name))). Your partner is \(seats[2].name). Play to 500 points, or a short game to 250?"
        }
        var parts: [String] = []
        let n = name(s)
        if bidding {
            parts.append("Bidding. \(possessive(n)) bid.")
            let made = (0..<4).compactMap { i in bids[i].map { "\(name(i)) \(bidWords($0))" } }
            if !made.isEmpty { parts.append("Bids so far: \(spokenList(made)).") }
        } else {
            parts.append(trick.isEmpty ? "\(possessive(n)) lead." : "\(possessive(n)) turn. \(Tricks.describe(trick, names: seats.map(\.name)))")
            parts.append("Your team has \(teamTricks(0)) of \(teamBid(0)) bid. They have \(teamTricks(1)) of \(teamBid(1)).")
        }
        parts.append("Score: you \(scores[0]), them \(scores[1]).")
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        let teams = (0..<2).map { t in
            "\(teamName(t)): \(scores[t]) points, \(plural(bags[t], "bag", "bags"))"
        }
        let players = (0..<4).map { s -> String in
            var line = "\(name(s)): "
            if let b = bids[s] { line += "bid \(bidWords(b)), " }
            return line + "\(tricks(tricksWon[s])) taken" + (s == currentSeat ? ", playing now" : "")
        }
        return teams + players
    }

    public var tableDescription: String {
        var lines: [String] = []
        if !trick.isEmpty { lines.append("This trick: " + Tricks.describe(trick, names: seats.map(\.name))) }
        lines.append(spadesBroken ? "Spades have been broken." : "Spades have not been broken yet.")
        lines += scoreboard.map { $0 + "." }
        if let me = seats.firstIndex(where: { !$0.isBot }) {
            lines.append("Your hand: \(handWords(me))")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Actions

    private func legal(_ s: Int) -> [PlayingCard] {
        var cards = Tricks.legal(hands[s], trick: trick)
        if trick.isEmpty && !spadesBroken {
            let other = cards.filter { $0.suit != .spades }
            if !other.isEmpty { cards = other }
        }
        return cards
    }

    public func actions() -> [GameAction] {
        guard let s = currentSeat else { return [] }
        if choosingLength {
            return [GameAction(id: "full", label: "Play to 500"),
                    GameAction(id: "short", label: "Short game, play to 250")]
        }
        if bidding {
            let suggest = suggestedBid(s)
            return (0...13).map { b in
                GameAction(id: "bid:\(b)", label: (b == 0 ? "Nil" : "Bid \(b)") + (b == suggest ? ", suggested" : ""),
                           hint: b == 0 ? "You promise to take no tricks. 100 points if you make it." : nil)
            }
        }
        let ok = legal(s)
        return hands[s].map { card in
            let can = ok.contains(card)
            var hint: String?
            if !can {
                if let led = trick.first?.card.suit { hint = "You have to follow \(led.name)." }
                else { hint = "Spades aren't broken yet." }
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
            target = actionID == "short" ? 250 : 500
            choosingLength = false
            return [GameEvent("Playing to \(target). Your partner is \(seats[2].name).")] + deal()
        }
        if bidding {
            guard actionID.hasPrefix("bid:"), let b = Int(actionID.dropFirst(4)), (0...13).contains(b) else {
                return [GameEvent("Choose a bid first.", sound: .error)]
            }
            bids[s] = b
            var events = [GameEvent(b == 0 ? "\(n) \(verb(n, "bid", "bids")) nil!" : "\(n) \(verb(n, "bid", "bids")) \(b).", sound: .chips)]
            currentSeat = (s + 1) % 4
            if !bidding {
                currentSeat = (dealer + 1) % 4
                events.append(GameEvent("Bidding's done. Your team bid \(teamBid(0)), they bid \(teamBid(1)). \(possessive(name(currentSeat!))) lead."))
            }
            return events + prompt()
        }
        guard actionID.hasPrefix("play:"), let id = Int(actionID.dropFirst(5)),
              let card = hands[s].first(where: { $0.id == id }) else {
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
        guard legal(s).contains(card) else {
            return [GameEvent("You can't play the \(card.name) now.", sound: .error)]
        }
        hands[s].removeAll { $0.id == id }
        played.insert(card.id)
        trick.append(TrickPlay(seat: s, card: card))
        var events = [GameEvent("\(n) \(verb(n, "play", "plays")) the \(card.name).", sound: .cardPlace)]
        if card.suit == .spades && !spadesBroken && trick.count > 1 && trick[0].card.suit != .spades {
            spadesBroken = true
            events.append(GameEvent("Spades are broken!"))
        } else if card.suit == .spades { spadesBroken = true }
        if trick.count < 4 {
            currentSeat = (s + 1) % 4
            return events + prompt()
        }
        let win = Tricks.winner(trick, trump: .spades)
        tricksWon[win.seat] += 1
        let w = name(win.seat)
        events.append(GameEvent("\(w) \(verb(w, "win", "wins")) the trick with the \(win.card.name).", sound: .cardSlide))
        trick = []
        if hands[0].isEmpty { return events + scoreHand() }
        currentSeat = win.seat
        return events + prompt()
    }

    private func scoreHand() -> [GameEvent] {
        var events: [GameEvent] = []
        for t in 0..<2 {
            var points = 0
            var lines: [String] = []
            // Nil bids are scored on their own.
            for s in [t, t + 2] where bids[s] == 0 {
                if tricksWon[s] == 0 { points += 100; lines.append("\(name(s)) made nil, plus 100") }
                else { points -= 100; lines.append("\(name(s)) missed nil, minus 100") }
            }
            let bid = teamBid(t), took = teamTricks(t)
            var newBags = 0
            if bid > 0 {
                if took >= bid {
                    newBags = took - bid
                    points += bid * 10 + newBags
                    lines.append("bid \(bid), took \(took): made it, plus \(bid * 10 + newBags)")
                } else {
                    points -= bid * 10
                    lines.append("bid \(bid), took \(took): set, minus \(bid * 10)")
                }
            } else {
                newBags = took
                points += took
            }
            bags[t] += newBags
            if bags[t] >= 10 {
                bags[t] -= 10
                points -= 100
                lines.append("10 bags, minus 100")
            }
            scores[t] += points
            let who = t == 0 ? "Your team" : "\(name(1)) and \(name(3))"
            events.append(GameEvent("\(who): \(lines.joined(separator: "; ")). Score \(scores[t]).",
                                    sound: points >= 0 ? .coins : .bust))
        }
        // Game end: highest at or past the target, or a team at minus 200.
        let reached = (0..<2).filter { scores[$0] >= target }
        let sunk = (0..<2).filter { scores[$0] <= -200 }
        if !reached.isEmpty || !sunk.isEmpty {
            var w: Int
            if !reached.isEmpty {
                w = reached.count == 2 ? (scores[0] >= scores[1] ? 0 : 1) : reached[0]
                if reached.count == 2 && scores[0] == scores[1] { return events + deal() }  // tied: play on
            } else {
                w = 1 - sunk[0]
            }
            winnerTeam = w
            currentSeat = nil
            let human = seats.indices.contains { !seats[$0].isBot && team($0) == w }
            events.append(GameEvent("\(teamName(w)) win, \(scores[w]) to \(scores[1 - w])!", sound: human ? .win : .lose))
            return events
        }
        return events + deal()
    }

    // MARK: Bot

    /// A rough count of tricks this hand should take.
    func suggestedBid(_ s: Int) -> Int {
        let hand = hands[s]
        var count = 0.0
        let spades = hand.filter { $0.suit == .spades }
        for suit in Suit.allCases where suit != .spades {
            let cards = hand.filter { $0.suit == suit }
            let n = cards.count
            if cards.contains(where: { $0.rank == 1 }) { count += 1 }
            if cards.contains(where: { $0.rank == 13 }) && n >= 2 && n <= 5 { count += cards.contains { $0.rank == 1 } ? 1 : 0.6 }
            if cards.contains(where: { $0.rank == 12 }) && n >= 3 && n <= 4 { count += 0.3 }
            // Short suits let spades trump in.
            if n <= 1 && spades.count >= 3 { count += n == 0 ? 1 : 0.6 }
        }
        for c in spades {
            if c.power >= 12 { count += 1 }
            else if c.power == 11 && spades.count >= 3 { count += 0.7 }
        }
        count += Double(max(0, spades.count - 3)) * 0.8
        let bid = Int(count.rounded())
        if bid == 0 && !spades.contains(where: { $0.power >= 11 }) && spades.count <= 3 { return 0 }
        return max(1, min(13, bid))
    }

    /// Is this card the highest of its suit still out (not played and not in this hand)?
    private func isTop(_ card: PlayingCard, _ s: Int) -> Bool {
        !PlayingCard.decks(1).contains { $0.suit == card.suit && $0.power > card.power && !played.contains($0.id) && !hands[s].contains($0) }
    }

    public func botChoice() -> String {
        guard let s = currentSeat else { return "" }
        if choosingLength { return "full" }
        if bidding {
            var b = suggestedBid(s)
            // Don't bid nil if the partner already did.
            if b == 0, bids[partner(s)] == 0 { b = 1 }
            return "bid:\(b)"
        }
        return "play:\(botCard(s).id)"
    }

    private func botCard(_ s: Int) -> PlayingCard {
        let ok = legal(s)
        func low(_ cards: [PlayingCard]) -> PlayingCard { cards.min { ($0.suit == .spades ? 1 : 0, $0.power) < ($1.suit == .spades ? 1 : 0, $1.power) }! }
        let goingNil = bids[s] == 0 && tricksWon[s] == 0
        let partnerNil = bids[partner(s)] == 0 && tricksWon[partner(s)] == 0
        let need = teamBid(team(s)) - teamTricks(team(s))

        if trick.isEmpty {
            if goingNil { return low(ok) }
            // Cash sure winners, then lead low from the longest side suit.
            if need > 0, let ace = ok.filter({ $0.suit != .spades && isTop($0, s) }).max(by: { $0.power < $1.power }) { return ace }
            if need > 0, let topSpade = ok.filter({ $0.suit == .spades && isTop($0, s) }).first { return topSpade }
            let side = ok.filter { $0.suit != .spades }
            if !side.isEmpty {
                let longest = Suit.allCases.filter { $0 != .spades }.max { a, b in side.filter { $0.suit == a }.count < side.filter { $0.suit == b }.count }!
                let cards = side.filter { $0.suit == longest }
                if !cards.isEmpty { return low(cards) }
                return low(side)
            }
            return low(ok)
        }

        let current = Tricks.winner(trick, trump: .spades)
        let winners = ok.filter { Tricks.winner(trick + [TrickPlay(seat: s, card: $0)], trump: .spades).seat == s }
        let losers = ok.filter { !winners.contains($0) }
        if goingNil {
            // Play the highest card that still loses; if every card wins, the lowest.
            if !losers.isEmpty { return losers.max { ($0.suit == .spades ? 100 : 0) + $0.power < ($1.suit == .spades ? 100 : 0) + $1.power }! }
            return low(ok)
        }
        let partnerWinning = current.seat == partner(s)
        let lastToPlay = trick.count == 3
        // Protect a partner going nil by winning over them.
        if partnerNil && current.seat == partner(s), !winners.isEmpty { return winners.min { $0.power < $1.power }! }
        if partnerWinning && (lastToPlay || isTop(current.card, s) || current.card.power >= 13) {
            return low(losers.isEmpty ? ok : losers)
        }
        if !winners.isEmpty && (need > 0 || trick.count >= 2) {
            // Win as cheaply as possible.
            return winners.min { ($0.suit == .spades ? 100 : 0) + $0.power < ($1.suit == .spades ? 100 : 0) + $1.power }!
        }
        return low(losers.isEmpty ? ok : losers)
    }
}

extension String {
    /// "You" in the middle of a sentence reads better as "you".
    var lowercasedIfYou: String { self == "You" ? "you" : self }
}
