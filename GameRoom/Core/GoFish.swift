import Foundation

/// Go Fish. Ask other players for a rank you hold, collect all four cards of a rank (a book).
/// Most books wins.
public final class GoFish: TableGame {
    public static let title = "Go Fish"
    public static let summary = "Ask for cards and collect sets of four. Most sets wins."
    public static let rules = """
    A normal deck of 52 cards. With 2 or 3 players, everyone gets 7 cards. With 4 or more, everyone gets 5.
    On your turn, ask one player for a rank you already hold, like sevens.
    If they have any, they give you all of them, and you ask again.
    If they don't, they say Go fish, and you draw a card. If you draw the rank you asked for, you ask again. Otherwise your turn ends.
    When you have all four cards of a rank, that's a book. It's laid down for you right away.
    If your hand is empty, you draw a card at the start of your turn. If the pile is empty too, you're out of cards and sit out.
    When all 13 books are made, the player with the most books wins.
    With VoiceOver, swipe up or down on a rank to ask a player for it right away.
    """
    public static let minPlayers = 2
    public static let maxPlayers = 6

    public private(set) var seats: [Seat]
    public private(set) var hands: [[PlayingCard]]
    /// The ranks each player has made books of.
    public private(set) var books: [[Int]]
    public private(set) var currentSeat: Int?
    private var pile: [PlayingCard]
    private var rng: SeededRandom
    /// Rank picked, waiting to choose who to ask (with 3 or more players).
    private var pickedRank: Int?
    /// What bots remember: ranks each player asked for (so they hold at least one).
    private var known: [Set<Int>]

    /// Always 52; used by the tests.
    public var totalCards: Int { hands.reduce(0) { $0 + $1.count } + books.reduce(0) { $0 + $1.count * 4 } + pile.count }

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count >= Self.minPlayers && seats.count <= Self.maxPlayers)
        self.seats = seats
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
        pile = PlayingCard.decks().shuffled(using: &rng)
        hands = Array(repeating: [], count: seats.count)
        books = Array(repeating: [], count: seats.count)
        known = Array(repeating: [], count: seats.count)
        let deal = seats.count <= 3 ? 7 : 5
        for _ in 0..<deal {
            for s in seats.indices { hands[s].append(pile.removeLast()) }
        }
        for s in seats.indices {
            hands[s].sortByRank()
            _ = layDownBooks(s)
        }
        currentSeat = 0
        _ = refillIfEmpty(0)
    }

    public var isOver: Bool { currentSeat == nil }
    public var winners: [Int] {
        guard isOver else { return [] }
        let most = books.map(\.count).max() ?? 0
        return seats.indices.filter { books[$0].count == most }
    }

    private func cards(_ n: Int) -> String { plural(n, "card", "cards") }
    private func bookCount(_ n: Int) -> String { plural(n, "book", "books") }
    private func ranksHeld(_ seat: Int) -> [Int] { Array(Set(hands[seat].map(\.rank))).sorted() }
    private func count(_ rank: Int, in seat: Int) -> Int { hands[seat].filter { $0.rank == rank }.count }

    /// Players who can be asked: everyone else with cards.
    private func targets(for seat: Int) -> [Int] {
        seats.indices.filter { $0 != seat && !hands[$0].isEmpty }
    }

    private var allBooksMade: Bool { books.reduce(0) { $0 + $1.count } == 13 }

    /// Lays down any set of four. Returns what was said.
    private func layDownBooks(_ seat: Int) -> [GameEvent] {
        var events: [GameEvent] = []
        for rank in ranksHeld(seat) where count(rank, in: seat) == 4 {
            hands[seat].removeAll { $0.rank == rank }
            books[seat].append(rank)
            for s in seats.indices { known[s].remove(rank) }
            let name = seats[seat].name
            events.append(GameEvent("\(name) \(verb(name, "make", "makes")) a book of \(PlayingCard.rankPlural(rank))!", sound: .coins))
        }
        return events
    }

    /// An empty hand draws a card at the start of a turn.
    private func refillIfEmpty(_ seat: Int) -> [GameEvent] {
        guard hands[seat].isEmpty, let card = pile.popLast() else { return [] }
        hands[seat].append(card)
        let name = seats[seat].name
        let text = seats[seat].isBot ? "\(name) has no cards and draws one." : "You have no cards, so you draw the \(card.name)."
        return [GameEvent(text, sound: .cardDeal)] + layDownBooks(seat)
    }

    // MARK: Words

    public var status: String {
        guard let seat = currentSeat else {
            let w = winners
            if w.count == 1 { return "Game over. \(seats[w[0]].name) \(verb(seats[w[0]].name, "win", "wins")) with \(bookCount(books[w[0]].count))." }
            return "Game over. A tie between \(spokenList(w.map { seats[$0].name }))."
        }
        let name = seats[seat].name
        var parts = ["\(possessive(name)) turn."]
        if let r = pickedRank {
            parts.append("Who do you ask for \(PlayingCard.rankPlural(r))?")
        } else if !seats[seat].isBot {
            parts.append("Pick a rank to ask for. You have \(cards(hands[seat].count)) and \(bookCount(books[seat].count)).")
        }
        parts.append("Pile: \(cards(pile.count)).")
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        seats.indices.map { i in
            var line = "\(seats[i].name): \(bookCount(books[i].count)), \(cards(hands[i].count)) in hand"
            if !books[i].isEmpty { line += ". Books: \(spokenList(books[i].sorted().map(PlayingCard.rankPlural)))" }
            return line
        }
    }

    public var tableDescription: String {
        var lines = ["Pile: \(cards(pile.count))."]
        lines += scoreboard.map { $0 + "." }
        if let me = seats.firstIndex(where: { !$0.isBot }) {
            lines.append("Your hand: \(handWords(me)).")
        }
        return lines.joined(separator: "\n")
    }

    /// "two sevens, one king".
    private func handWords(_ seat: Int) -> String {
        if hands[seat].isEmpty { return "empty" }
        return spokenList(ranksHeld(seat).map { r in
            let n = count(r, in: seat)
            return n == 1 ? "one \(PlayingCard.rankName(r).lowercased())" : "\(n) \(PlayingCard.rankPlural(r))"
        })
    }

    // MARK: Actions

    public func actions() -> [GameAction] {
        guard let seat = currentSeat else { return [] }
        let others = targets(for: seat)
        if let r = pickedRank {
            var list = others.map { t in
                GameAction(id: "ask:\(t):\(r)", label: "Ask \(seats[t].name)",
                           hint: "\(seats[t].name) has \(cards(hands[t].count)) and \(bookCount(books[t].count)).")
            }
            list.append(GameAction(id: "back", label: "Back to ranks"))
            return list
        }
        return ranksHeld(seat).map { r in
            let n = count(r, in: seat)
            let label = "\(PlayingCard.rankPlural(r).capitalized), you have \(n)"
            let subs = others.map { t in
                GameAction(id: "ask:\(t):\(r)", label: "Ask \(seats[t].name) for \(PlayingCard.rankPlural(r))")
            }
            return GameAction(id: "rank:\(r)", label: label,
                              hint: others.count == 1 ? "Ask \(seats[others[0]].name) for \(PlayingCard.rankPlural(r))."
                                                      : "Then pick who to ask. Or swipe up or down to ask right away.",
                              subactions: others.count > 1 ? subs : [])
        }
    }

    @discardableResult
    public func perform(_ actionID: String) -> [GameEvent] {
        guard let seat = currentSeat else { return [GameEvent("The game is over.", sound: .error)] }
        let others = targets(for: seat)

        if actionID == "back", pickedRank != nil {
            pickedRank = nil
            return [GameEvent("Pick a rank.", sound: .deselect)]
        }
        if actionID.hasPrefix("rank:"), let r = Int(actionID.dropFirst(5)), count(r, in: seat) > 0 {
            if others.count == 1 { return ask(others[0], for: r, seat: seat) }
            pickedRank = r
            return [GameEvent("Who do you ask for \(PlayingCard.rankPlural(r))?", sound: .select)]
        }
        if actionID.hasPrefix("ask:") {
            let parts = actionID.split(separator: ":").compactMap { Int($0) }
            if parts.count == 2, others.contains(parts[0]), count(parts[1], in: seat) > 0 {
                return ask(parts[0], for: parts[1], seat: seat)
            }
        }
        return [GameEvent("You can't do that right now.", sound: .error)]
    }

    private func ask(_ target: Int, for rank: Int, seat: Int) -> [GameEvent] {
        pickedRank = nil
        let name = seats[seat].name, other = seats[target].name
        let ranks = PlayingCard.rankPlural(rank)
        var events = [GameEvent("\(name) \(verb(name, "ask", "asks")) \(other) for \(ranks).")]
        known[seat].insert(rank)
        let given = hands[target].filter { $0.rank == rank }
        if !given.isEmpty {
            hands[target].removeAll { $0.rank == rank }
            known[target].remove(rank)
            hands[seat] += given
            hands[seat].sortByRank()
            let what = given.count == 1 ? "one \(PlayingCard.rankName(rank).lowercased())" : "\(given.count) \(ranks)"
            events.append(GameEvent("\(other) \(verb(other, "give", "gives")) \(name == "You" ? "you" : name) \(what).", sound: .cardSlide))
            events += layDownBooks(seat)
            return events + continueTurn(seat, again: true)
        }
        events.append(GameEvent("\(other) \(verb(other, "say", "says")): Go fish!", sound: .splash))
        guard let card = pile.popLast() else {
            events.append(GameEvent("The pile is empty."))
            return events + endTurn(from: seat)
        }
        hands[seat].append(card)
        hands[seat].sortByRank()
        let lucky = card.rank == rank
        if seats[seat].isBot {
            events.append(GameEvent(lucky ? "Lucky! \(name) draws \(rank == 1 || rank == 8 ? "an" : "a") \(PlayingCard.rankName(rank).lowercased())." : "\(name) draws a card.",
                                    sound: .cardDeal))
        } else {
            events.append(GameEvent("You draw the \(card.name)." + (lucky ? " That's what you asked for!" : ""), sound: .cardDeal))
        }
        events += layDownBooks(seat)
        return events + continueTurn(seat, again: lucky)
    }

    /// After an ask: go again, or pass the turn on. Ends the game when every book is made.
    private func continueTurn(_ seat: Int, again: Bool) -> [GameEvent] {
        if allBooksMade { return finish() }
        if again {
            var events = refillIfEmpty(seat)
            if allBooksMade { return events + finish() }
            if !hands[seat].isEmpty, !targets(for: seat).isEmpty {
                let name = seats[seat].name
                events.append(GameEvent(seats[seat].isBot ? "\(name) asks again." : "Ask again.", sound: .turn))
                return events
            }
        }
        return endTurn(from: seat)
    }

    private func endTurn(from seat: Int) -> [GameEvent] {
        var events: [GameEvent] = []
        var n = seat
        for _ in seats.indices {
            n = (n + 1) % seats.count
            events += refillIfEmpty(n)
            if allBooksMade { return events + finish() }
            if !hands[n].isEmpty && !targets(for: n).isEmpty {
                currentSeat = n
                var line = "\(possessive(seats[n].name)) turn."
                if !seats[n].isBot { line += " You have \(handWords(n))." }
                return events + [GameEvent(line, sound: .turn)]
            }
        }
        return events + finish()
    }

    private func finish() -> [GameEvent] {
        currentSeat = nil
        pickedRank = nil
        let w = winners
        let humanWon = w.contains { !seats[$0].isBot }
        let line: String
        if w.count == 1 {
            let n = seats[w[0]].name
            line = "\(n) \(verb(n, "win", "wins")) with \(bookCount(books[w[0]].count))!"
        } else {
            line = "It's a tie between \(spokenList(w.map { seats[$0].name })), with \(bookCount(books[w[0]].count)) each."
        }
        return [GameEvent("All 13 books are made. " + line, sound: humanWon ? .win : .lose)]
    }

    // MARK: Bot

    public func botChoice() -> String {
        guard let seat = currentSeat else { return "" }
        let others = targets(for: seat)
        let held = ranksHeld(seat)
        guard !held.isEmpty, !others.isEmpty else { return "" }
        // Ask someone who is known to hold a rank we have.
        for t in others.shuffled(using: &rng) {
            if let r = held.first(where: { known[t].contains($0) }) { return "ask:\(t):\(r)" }
        }
        // Otherwise ask for the rank we hold most of, from someone with lots of cards.
        let r = held.max { count($0, in: seat) < count($1, in: seat) || (count($0, in: seat) == count($1, in: seat) && Bool.random(using: &rng)) }!
        let t = others.max { hands[$0].count < hands[$1].count || (hands[$0].count == hands[$1].count && Bool.random(using: &rng)) }!
        return "ask:\(t):\(r)"
    }
}
