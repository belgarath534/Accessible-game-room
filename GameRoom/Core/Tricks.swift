import Foundation

// Shared pieces for trick-taking games (Spades and Hearts): aces high, following suit,
// who wins a trick, and saying a trick out loud.

extension PlayingCard {
    /// Strength in a trick: 2 is lowest, the ace (14) is highest.
    var power: Int { rank == 1 ? 14 : rank }
}

extension Array where Element == PlayingCard {
    /// By suit, then low to high with aces high: the order a hand is read in trick games.
    mutating func sortForTricks() {
        sort { ($0.suit.rawValue, $0.power) < ($1.suit.rawValue, $1.power) }
    }
}

/// One card played to a trick, and who played it.
struct TrickPlay: Sendable {
    var seat: Int
    var card: PlayingCard
}

enum Tricks {
    /// The seat whose card wins: the highest trump if any was played, otherwise the highest card of the suit led.
    static func winner(_ trick: [TrickPlay], trump: Suit?) -> TrickPlay {
        let led = trick[0].card.suit
        return trick.max { a, b in
            func strength(_ c: PlayingCard) -> Int {
                if let trump, c.suit == trump { return 100 + c.power }
                return c.suit == led ? c.power : 0
            }
            return strength(a.card) < strength(b.card)
        }!
    }

    /// Cards a player may play: must follow the suit led if they can.
    static func legal(_ hand: [PlayingCard], trick: [TrickPlay]) -> [PlayingCard] {
        guard let led = trick.first?.card.suit else { return hand }
        let follow = hand.filter { $0.suit == led }
        return follow.isEmpty ? hand : follow
    }

    /// "Ava played the 7 of hearts, then you played the king of hearts."
    static func describe(_ trick: [TrickPlay], names: [String]) -> String {
        guard !trick.isEmpty else { return "" }
        let parts = trick.map { "\(names[$0.seat]) \(verb(names[$0.seat], "played", "played")) the \($0.card.name)" }
        return parts.joined(separator: ", then ") + "."
    }
}
