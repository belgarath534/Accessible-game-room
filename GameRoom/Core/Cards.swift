import Foundation

// A normal deck of 52 playing cards, shared by Crazy Eights, Go Fish and Blackjack.

public enum Suit: Int, CaseIterable, Sendable {
    case clubs, diamonds, hearts, spades
    public var name: String { ["clubs", "diamonds", "hearts", "spades"][rawValue] }
}

public struct PlayingCard: Equatable, Hashable, Sendable {
    /// Unique within a game (several decks get different ids).
    public let id: Int
    /// 1 is the ace, 11 jack, 12 queen, 13 king.
    public let rank: Int
    public let suit: Suit

    public init(id: Int, rank: Int, suit: Suit) {
        self.id = id
        self.rank = rank
        self.suit = suit
    }

    /// "Ace of spades", "7 of hearts".
    public var name: String { "\(Self.rankName(rank)) of \(suit.name)" }

    public static func rankName(_ rank: Int) -> String {
        switch rank {
        case 1: return "Ace"
        case 11: return "Jack"
        case 12: return "Queen"
        case 13: return "King"
        default: return String(rank)
        }
    }

    /// "aces", "sevens", "kings": what you ask for in Go Fish.
    public static func rankPlural(_ rank: Int) -> String {
        ["", "aces", "twos", "threes", "fours", "fives", "sixes", "sevens", "eights", "nines", "tens",
         "jacks", "queens", "kings"][rank]
    }

    /// One deck, or several shuffled together (Blackjack uses four).
    public static func decks(_ count: Int = 1) -> [PlayingCard] {
        var cards: [PlayingCard] = []
        for _ in 0..<count {
            for suit in Suit.allCases {
                for rank in 1...13 { cards.append(PlayingCard(id: cards.count, rank: rank, suit: suit)) }
            }
        }
        return cards
    }
}

extension Array where Element == PlayingCard {
    /// By suit, then rank, so VoiceOver reads a hand in a steady order.
    mutating func sortBySuit() {
        sort { ($0.suit.rawValue, $0.rank, $0.id) < ($1.suit.rawValue, $1.rank, $1.id) }
    }

    /// By rank, then suit (Go Fish groups cards by rank).
    mutating func sortByRank() {
        sort { ($0.rank, $0.suit.rawValue, $0.id) < ($1.rank, $1.suit.rawValue, $1.id) }
    }
}
