import Foundation

/// Monopoly, the classic board: buy streets, collect rent, build houses and hotels,
/// and bankrupt everyone else. Bots buy, bid, build, mortgage and answer trades.
public final class Monopoly: TableGame {
    public static let title = "Monopoly"
    public static let summary = "Buy streets, build houses and hotels, and bankrupt everyone else."
    public static let rules = """
    Everyone starts on Go with 1500 dollars. Roll two dice and move. Passing Go pays you 200 dollars.
    Land on a street, railroad or utility nobody owns, and you can buy it. If you don't, it's auctioned to everyone, you included.
    Land on someone else's property and you pay them rent. A street's rent doubles when one player owns its whole color set, and goes up a lot with houses.
    Railroads charge 25 dollars, doubling for each railroad the owner has. Utilities charge 4 times the dice, or 10 times with both.
    Chance and Community Chest give you a card: money, a move, or a trip to jail.
    Roll doubles and you roll again. Three doubles in a row sends you to jail.
    In jail, roll for doubles to get out. You get three tries, then you pay 50 dollars. You can also pay 50 dollars, or use a Get Out of Jail Free card, before rolling.
    Own a whole color set to build houses, one at a time and evenly across the set. Five houses becomes a hotel.
    Need money? Sell houses back for half price, or mortgage a property for half its price. Mortgaged properties collect no rent. Paying a mortgage off costs 10 percent extra.
    Trade with other players: offer properties and money, and they say yes or no.
    If you can't pay what you owe, you go bankrupt and you're out. The last player left wins.
    Before you start, choose a full game or a short game. A full game goes until one player is left. A short game ends after 20 rounds, and the richest player wins, counting cash, properties and buildings.
    Your game is saved after every move. Leave any time, and choose Continue saved game next time.
    With VoiceOver, swipe up or down on Manage properties to build, sell or mortgage right away.
    """
    public static let minPlayers = 2
    public static let maxPlayers = 6
    public static let shortGameRounds = 20

    // MARK: The board

    public enum Kind: Equatable, Sendable {
        case go, street, railroad, utility, chance, chest, tax(Int), jail, parking, goToJail
    }

    public struct Space: Sendable {
        public let name: String
        public let kind: Kind
        public let price: Int
        /// Street color set.
        public let group: String
        /// Street rent with 0 to 4 houses, then a hotel.
        public let rents: [Int]
        public let houseCost: Int
    }

    static func street(_ name: String, _ group: String, _ price: Int, _ house: Int, _ rents: [Int]) -> Space {
        Space(name: name, kind: .street, price: price, group: group, rents: rents, houseCost: house)
    }
    static func other(_ name: String, _ kind: Kind, price: Int = 0) -> Space {
        Space(name: name, kind: kind, price: price, group: "", rents: [], houseCost: 0)
    }

    public static let board: [Space] = [
        other("Go", .go),
        street("Mediterranean Avenue", "brown", 60, 50, [2, 10, 30, 90, 160, 250]),
        other("Community Chest", .chest),
        street("Baltic Avenue", "brown", 60, 50, [4, 20, 60, 180, 320, 450]),
        other("Income Tax", .tax(200)),
        other("Reading Railroad", .railroad, price: 200),
        street("Oriental Avenue", "light blue", 100, 50, [6, 30, 90, 270, 400, 550]),
        other("Chance", .chance),
        street("Vermont Avenue", "light blue", 100, 50, [6, 30, 90, 270, 400, 550]),
        street("Connecticut Avenue", "light blue", 120, 50, [8, 40, 100, 300, 450, 600]),
        other("Jail", .jail),
        street("St. Charles Place", "pink", 140, 100, [10, 50, 150, 450, 625, 750]),
        other("Electric Company", .utility, price: 150),
        street("States Avenue", "pink", 140, 100, [10, 50, 150, 450, 625, 750]),
        street("Virginia Avenue", "pink", 160, 100, [12, 60, 180, 500, 700, 900]),
        other("Pennsylvania Railroad", .railroad, price: 200),
        street("St. James Place", "orange", 180, 100, [14, 70, 200, 550, 750, 950]),
        other("Community Chest", .chest),
        street("Tennessee Avenue", "orange", 180, 100, [14, 70, 200, 550, 750, 950]),
        street("New York Avenue", "orange", 200, 100, [16, 80, 220, 600, 800, 1000]),
        other("Free Parking", .parking),
        street("Kentucky Avenue", "red", 220, 150, [18, 90, 250, 700, 875, 1050]),
        other("Chance", .chance),
        street("Indiana Avenue", "red", 220, 150, [18, 90, 250, 700, 875, 1050]),
        street("Illinois Avenue", "red", 240, 150, [20, 100, 300, 750, 925, 1100]),
        other("B and O Railroad", .railroad, price: 200),
        street("Atlantic Avenue", "yellow", 260, 150, [22, 110, 330, 800, 975, 1150]),
        street("Ventnor Avenue", "yellow", 260, 150, [22, 110, 330, 800, 975, 1150]),
        other("Water Works", .utility, price: 150),
        street("Marvin Gardens", "yellow", 280, 150, [24, 120, 360, 850, 1025, 1200]),
        other("Go To Jail", .goToJail),
        street("Pacific Avenue", "green", 300, 200, [26, 130, 390, 900, 1100, 1275]),
        street("North Carolina Avenue", "green", 300, 200, [26, 130, 390, 900, 1100, 1275]),
        other("Community Chest", .chest),
        street("Pennsylvania Avenue", "green", 320, 200, [28, 150, 450, 1000, 1200, 1400]),
        other("Short Line Railroad", .railroad, price: 200),
        other("Chance", .chance),
        street("Park Place", "dark blue", 350, 200, [35, 175, 500, 1100, 1300, 1500]),
        other("Luxury Tax", .tax(100)),
        street("Boardwalk", "dark blue", 400, 200, [50, 200, 600, 1400, 1700, 2000]),
    ]
    static let jailSpace = 10
    static let groups = ["brown", "light blue", "pink", "orange", "red", "yellow", "green", "dark blue"]

    static func isProperty(_ i: Int) -> Bool {
        switch board[i].kind {
        case .street, .railroad, .utility: return true
        default: return false
        }
    }
    static let properties = board.indices.filter(isProperty)
    static func members(of group: String) -> [Int] { board.indices.filter { board[$0].group == group } }

    // MARK: Cards

    enum Card {
        case advance(to: Int), advanceToGo, nearestRailroad, nearestUtility, back3, goToJail, jailFree
        case collect(Int), pay(Int), payEach(Int), collectEach(Int), repairs(house: Int, hotel: Int)
    }

    static let chanceCards: [(String, Card)] = [
        ("Advance to Boardwalk.", .advance(to: 39)),
        ("Advance to Go. Collect 200 dollars.", .advanceToGo),
        ("Advance to Illinois Avenue. If you pass Go, collect 200 dollars.", .advance(to: 24)),
        ("Advance to St. Charles Place. If you pass Go, collect 200 dollars.", .advance(to: 11)),
        ("Advance to the nearest railroad. If it's owned, pay the owner twice the rent.", .nearestRailroad),
        ("Advance to the nearest railroad. If it's owned, pay the owner twice the rent.", .nearestRailroad),
        ("Advance to the nearest utility. If it's owned, roll the dice and pay the owner 10 times the roll.", .nearestUtility),
        ("The bank pays you a dividend of 50 dollars.", .collect(50)),
        ("Get Out of Jail Free. Keep this card until you need it.", .jailFree),
        ("Go back 3 spaces.", .back3),
        ("Go to jail. Go directly to jail. Do not pass Go.", .goToJail),
        ("Make general repairs on all your property: 25 dollars for each house, 100 for each hotel.", .repairs(house: 25, hotel: 100)),
        ("Speeding fine: pay 15 dollars.", .pay(15)),
        ("Take a trip to Reading Railroad. If you pass Go, collect 200 dollars.", .advance(to: 5)),
        ("You have been elected chairman of the board. Pay each player 50 dollars.", .payEach(50)),
        ("Your building loan matures. Collect 150 dollars.", .collect(150)),
    ]

    static let chestCards: [(String, Card)] = [
        ("Advance to Go. Collect 200 dollars.", .advanceToGo),
        ("Bank error in your favor. Collect 200 dollars.", .collect(200)),
        ("Doctor's fee. Pay 50 dollars.", .pay(50)),
        ("From sale of stock you get 50 dollars.", .collect(50)),
        ("Get Out of Jail Free. Keep this card until you need it.", .jailFree),
        ("Go to jail. Go directly to jail. Do not pass Go.", .goToJail),
        ("Holiday fund matures. Collect 100 dollars.", .collect(100)),
        ("Income tax refund. Collect 20 dollars.", .collect(20)),
        ("It's your birthday. Collect 10 dollars from every player.", .collectEach(10)),
        ("Life insurance matures. Collect 100 dollars.", .collect(100)),
        ("Pay hospital fees of 100 dollars.", .pay(100)),
        ("Pay school fees of 50 dollars.", .pay(50)),
        ("Receive a 25 dollar consultancy fee.", .collect(25)),
        ("You are assessed for street repairs: 40 dollars per house, 115 per hotel.", .repairs(house: 40, hotel: 115)),
        ("You have won second prize in a beauty contest. Collect 10 dollars.", .collect(10)),
        ("You inherit 100 dollars.", .collect(100)),
    ]

    // MARK: State

    public private(set) var seats: [Seat]
    public private(set) var cash: [Int]
    public private(set) var position: [Int]
    /// Owner of each board space, if any.
    public private(set) var owner: [Int?] = Array(repeating: nil, count: 40)
    /// 0 to 4 houses, 5 is a hotel.
    public private(set) var houses: [Int] = Array(repeating: 0, count: 40)
    public private(set) var mortgaged: [Bool] = Array(repeating: false, count: 40)
    public private(set) var bankrupt: [Bool]
    public private(set) var inJail: [Bool]
    public private(set) var jailTries: [Int]
    public private(set) var jailCards: [Int]
    public private(set) var currentSeat: Int?
    public private(set) var round = 1
    public private(set) var shortGame = false
    public var housesLeft: Int { 32 - houses.filter { $0 < 5 }.reduce(0, +) }
    public var hotelsLeft: Int { 12 - houses.filter { $0 == 5 }.count }

    /// Whose turn it is (during an auction, `currentSeat` is the bidder).
    private var turnOwner = 0
    private var doublesInARow = 0
    private var lastRoll = (0, 0)
    private var rng: SeededRandom
    private var chanceDeck: [Int] = []
    private var chestDeck: [Int] = []

    struct Auction {
        var space: Int
        var bid = 0
        var leader: Int?
        var bidders: [Int]
    }

    struct Trade {
        var partner: Int?
        var give: Set<Int> = []
        var get: Set<Int> = []
        /// Money you pay them; negative means they pay you.
        var money = 0
    }

    enum Phase {
        case setup
        case beforeRoll
        case buy(Int)
        case auction(Auction)
        case afterRoll(again: Bool)
        /// Owes money it doesn't have. `then` is where play continues once it's paid.
        case owe(amount: Int, to: Int?, then: After)
        case over
    }

    enum After { case afterRoll, endTurn }

    /// What the person is looking at: the main buttons, their properties, or a trade.
    enum Screen { case main, manage, property(Int), trade(Trade) }

    private var phase: Phase = .setup
    private var screen: Screen = .main

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count >= Self.minPlayers && seats.count <= Self.maxPlayers)
        self.seats = seats
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
        cash = Array(repeating: 1500, count: seats.count)
        position = Array(repeating: 0, count: seats.count)
        bankrupt = Array(repeating: false, count: seats.count)
        inJail = Array(repeating: false, count: seats.count)
        jailTries = Array(repeating: 0, count: seats.count)
        jailCards = Array(repeating: 0, count: seats.count)
        chanceDeck = Array(0..<16).shuffled(using: &rng)
        chestDeck = Array(0..<16).shuffled(using: &rng)
        currentSeat = 0
    }

    // MARK: Helpers

    public var isOver: Bool { if case .over = phase { return true } else { return false } }

    public var winners: [Int] {
        guard isOver else { return [] }
        let alive = seats.indices.filter { !bankrupt[$0] }
        if alive.count == 1 { return alive }
        let best = alive.map(netWorth).max() ?? 0
        return alive.filter { netWorth($0) == best }
    }

    private func money(_ n: Int) -> String { n == 1 ? "1 dollar" : "\(n) dollars" }
    private func name(_ s: Int) -> String { seats[s].name }
    private func spaceName(_ i: Int) -> String { Self.board[i].name }

    private func owned(by s: Int) -> [Int] { Self.properties.filter { owner[$0] == s } }

    private func ownsSet(_ s: Int, _ group: String) -> Bool {
        !group.isEmpty && Self.members(of: group).allSatisfy { owner[$0] == s }
    }

    public func netWorth(_ s: Int) -> Int {
        owned(by: s).reduce(cash[s]) { total, i in
            let sp = Self.board[i]
            return total + (mortgaged[i] ? sp.price / 2 : sp.price) + houses[i] * sp.houseCost
        }
    }

    /// The most a player could raise by selling every building and mortgaging everything.
    private func canRaise(_ s: Int) -> Int {
        owned(by: s).reduce(cash[s]) { total, i in
            total + houses[i] * Self.board[i].houseCost / 2 + (mortgaged[i] ? 0 : Self.board[i].price / 2)
        }
    }

    private func rent(of i: Int, dice: Int, cardDouble: Bool = false, cardUtility: Bool = false) -> Int {
        guard let o = owner[i], !mortgaged[i] else { return 0 }
        let sp = Self.board[i]
        switch sp.kind {
        case .street:
            if houses[i] > 0 { return sp.rents[houses[i]] }
            return ownsSet(o, sp.group) ? sp.rents[0] * 2 : sp.rents[0]
        case .railroad:
            let n = owned(by: o).filter { Self.board[$0].kind == .railroad }.count
            return (25 << (n - 1)) * (cardDouble ? 2 : 1)
        case .utility:
            let n = owned(by: o).filter { Self.board[$0].kind == .utility }.count
            return dice * (cardUtility || n == 2 ? 10 : 4)
        default:
            return 0
        }
    }

    private func buildingWords(_ i: Int) -> String {
        switch houses[i] {
        case 0: return ""
        case 5: return ", with a hotel"
        default: return ", with \(plural(houses[i], "house", "houses"))"
        }
    }

    /// "Vermont Avenue, light blue, 100 dollars".
    private func propertyWords(_ i: Int) -> String {
        let sp = Self.board[i]
        var text = sp.name
        if sp.kind == .street { text += ", \(sp.group)" }
        text += buildingWords(i)
        if mortgaged[i] { text += ", mortgaged" }
        return text
    }

    private func canBuild(_ i: Int, _ s: Int) -> Bool {
        let sp = Self.board[i]
        guard sp.kind == .street, owner[i] == s, ownsSet(s, sp.group), houses[i] < 5,
              cash[s] >= sp.houseCost else { return false }
        let set = Self.members(of: sp.group)
        guard set.allSatisfy({ !mortgaged[$0] }), houses[i] <= set.map({ houses[$0] }).min()! else { return false }
        return houses[i] == 4 ? hotelsLeft > 0 : housesLeft > 0
    }

    private func canSell(_ i: Int, _ s: Int) -> Bool {
        let sp = Self.board[i]
        guard owner[i] == s, houses[i] > 0 else { return false }
        return houses[i] >= Self.members(of: sp.group).map { houses[$0] }.max()!
    }

    /// Sells one building back for half price. A hotel turns back into 4 houses, unless the bank
    /// is short of houses: then the whole set comes down to what the bank can supply.
    private func sellBuilding(_ i: Int, _ s: Int) {
        let cost = Self.board[i].houseCost
        if houses[i] == 5 && housesLeft < 4 {
            let set = Self.members(of: Self.board[i].group)
            // Take the whole set down, then rebuild it evenly with the houses the bank has.
            var sold = 0
            for j in set { sold += houses[j]; houses[j] = 0 }
            let level = min(4, housesLeft / set.count)
            for j in set { houses[j] = level }
            sold -= level * set.count
            cash[s] += sold * cost / 2
            return
        }
        cash[s] += cost / 2
        houses[i] -= 1
    }

    private func canMortgage(_ i: Int, _ s: Int) -> Bool {
        guard owner[i] == s, !mortgaged[i] else { return false }
        let g = Self.board[i].group
        return g.isEmpty ? true : Self.members(of: g).allSatisfy { houses[$0] == 0 }
    }

    private func unmortgageCost(_ i: Int) -> Int { Self.board[i].price / 2 * 11 / 10 }

    private func canUnmortgage(_ i: Int, _ s: Int) -> Bool {
        owner[i] == s && mortgaged[i] && cash[s] >= unmortgageCost(i)
    }

    private var managing: Bool {
        switch phase {
        case .beforeRoll, .afterRoll, .owe, .buy: return true
        default: return false
        }
    }

    private var active: [Int] { seats.indices.filter { !bankrupt[$0] } }

    // MARK: Words

    public var status: String {
        guard let seat = currentSeat else {
            let w = winners
            if w.count == 1 { return "Game over. \(name(w[0])) \(verb(name(w[0]), "win", "wins"))." }
            return "Game over. A tie between \(spokenList(w.map(name)))."
        }
        let n = name(seat)
        var parts: [String] = []
        switch phase {
        case .setup:
            return "Monopoly with \(spokenList(seats.map(\.name))). Do you want a full game or a short game? A full game goes until one player is left. A short game ends after \(Self.shortGameRounds) rounds, and the richest player wins."
        case .auction(let a):
            parts.append("Auction for \(spaceName(a.space)), worth \(money(Self.board[a.space].price)).")
            parts.append(a.leader.map { "Top bid \(money(a.bid)) by \(name($0))." } ?? "No bids yet.")
            parts.append("\(possessive(n)) bid. \(n) \(verb(n, "have", "has")) \(money(cash[seat])).")
            return parts.joined(separator: " ")
        case .owe(let amount, let to, _):
            parts.append("\(n) \(verb(n, "owe", "owes")) \(money(amount))" + (to.map { " to \(name($0))" } ?? "") + ", but \(verb(n, "have", "has")) \(money(cash[seat])).")
            parts.append("Sell houses or mortgage properties to raise the money, or declare bankruptcy.")
            return parts.joined(separator: " ")
        default:
            break
        }
        parts.append("\(possessive(n)) turn. \(n == "You" ? "You're" : "\(n) is") \(inJail[seat] ? "in jail" : "on \(spaceName(position[seat]))"). \(n) \(verb(n, "have", "has")) \(money(cash[seat])).")
        if case .buy(let i) = phase {
            parts.append("\(spaceName(i)) costs \(money(Self.board[i].price)). Buy it, or put it up for auction.")
        }
        if shortGame { parts.append("Round \(round) of \(Self.shortGameRounds).") }
        switch screen {
        case .manage: parts.append("Managing properties.")
        case .property(let i): parts.append("Looking at \(propertyWords(i)).")
        case .trade(let t): parts.append(t.partner.map { "Trading with \(name($0)). \(offerWords(t))" } ?? "Trading. Pick a player.")
        case .main: break
        }
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        seats.indices.map { s in
            if bankrupt[s] { return "\(name(s)): bankrupt" }
            var line = "\(name(s)): \(money(cash[s])), \(inJail[s] ? "in jail" : "on \(spaceName(position[s]))"), \(plural(owned(by: s).count, "property", "properties"))"
            if jailCards[s] > 0 { line += ", \(plural(jailCards[s], "Get Out of Jail Free card", "Get Out of Jail Free cards"))" }
            return line
        }
    }

    public var tableDescription: String {
        var lines = scoreboard.map { $0 + "." }
        for s in active {
            let props = owned(by: s)
            guard !props.isEmpty else { continue }
            var parts: [String] = []
            for g in Self.groups {
                let mine = props.filter { Self.board[$0].group == g }
                guard !mine.isEmpty else { continue }
                let full = ownsSet(s, g) ? " (full set)" : ""
                parts.append("\(g)\(full): " + spokenList(mine.map { spaceName($0) + buildingWords($0) + (mortgaged[$0] ? ", mortgaged" : "") }))
            }
            let others = props.filter { Self.board[$0].group.isEmpty }
            if !others.isEmpty { parts.append(spokenList(others.map { spaceName($0) + (mortgaged[$0] ? ", mortgaged" : "") })) }
            lines.append("\(possessive(name(s))) properties: " + parts.joined(separator: ". ") + ".")
        }
        let free = Self.properties.filter { owner[$0] == nil }
        lines.append("\(plural(free.count, "property is", "properties are")) still for sale.")
        lines.append("The bank has \(plural(housesLeft, "house", "houses")) and \(plural(hotelsLeft, "hotel", "hotels")) left.")
        return lines.joined(separator: "\n")
    }

    /// What a space is, who owns it and what it charges, for the person landing on it.
    private func landingInfo(_ i: Int) -> String {
        let sp = Self.board[i]
        guard Self.isProperty(i) else { return "" }
        if let o = owner[i] {
            return "\(name(o)) \(verb(name(o), "own", "owns")) it."
        }
        var text = "Nobody owns it. It costs \(money(sp.price))."
        if sp.kind == .street {
            let set = Self.members(of: sp.group)
            let others = set.filter { $0 != i && owner[$0] != nil }
            if !others.isEmpty {
                text += " In \(sp.group): " + spokenList(others.map { "\(name(owner[$0]!)) \(verb(name(owner[$0]!), "own", "owns")) \(spaceName($0))" }) + "."
            }
            text += " Rent \(money(sp.rents[0])), \(set.count) in this color."
        }
        return text
    }

    private func offerWords(_ t: Trade) -> String {
        var give = t.give.sorted().map(spaceName)
        var get = t.get.sorted().map(spaceName)
        if t.money > 0 { give.append(money(t.money)) }
        if t.money < 0 { get.append(money(-t.money)) }
        return "You give: \(give.isEmpty ? "nothing" : spokenList(give)). You get: \(get.isEmpty ? "nothing" : spokenList(get))."
    }

    // MARK: Actions

    public func actions() -> [GameAction] {
        guard let seat = currentSeat else { return [] }
        switch screen {
        case .manage: return manageActions(seat)
        case .property(let i): return propertyActions(i, seat)
        case .trade(let t): return tradeActions(t, seat)
        case .main: break
        }
        var list: [GameAction] = []
        switch phase {
        case .setup:
            return [GameAction(id: "full", label: "Full game", hint: "Play until one player is left. It can take a while, but your game is saved as you play."),
                    GameAction(id: "short", label: "Short game, \(Self.shortGameRounds) rounds",
                               hint: "The game ends after \(Self.shortGameRounds) rounds, and the richest player wins.")]
        case .over:
            return []
        case .auction(let a):
            let steps = [10, 50, 100]
            list = steps.map { step in
                let bid = a.bid + step
                return GameAction(id: "bid:\(bid)", label: "Bid \(money(bid))",
                                  hint: cash[seat] >= bid ? nil : "You only have \(money(cash[seat])).",
                                  isEnabled: cash[seat] >= bid)
            }
            list.append(GameAction(id: "pass", label: "Pass", hint: "Stop bidding on \(spaceName(a.space))."))
            return list
        case .beforeRoll:
            if inJail[seat] {
                list.append(GameAction(id: "roll", label: "Roll for doubles", hint: "Try \(jailTries[seat] + 1) of 3."))
                list.append(GameAction(id: "fine", label: "Pay 50 dollars to get out", isEnabled: cash[seat] >= 50))
                if jailCards[seat] > 0 { list.append(GameAction(id: "card", label: "Use Get Out of Jail Free card")) }
            } else {
                list.append(GameAction(id: "roll", label: "Roll the dice"))
            }
        case .buy(let i):
            let price = Self.board[i].price
            list.append(GameAction(id: "buy", label: "Buy \(spaceName(i)) for \(money(price))",
                                   hint: cash[seat] >= price ? "You'll have \(money(cash[seat] - price)) left." : "You only have \(money(cash[seat])). Mortgage something first, or auction it.",
                                   isEnabled: cash[seat] >= price))
            list.append(GameAction(id: "auction", label: "Don't buy, auction it", hint: "Everyone can bid, you too."))
        case .afterRoll(let again):
            list.append(again ? GameAction(id: "roll", label: "Doubles! Roll again") : GameAction(id: "end", label: "End turn"))
        case .owe(let amount, _, _):
            list.append(GameAction(id: "pay", label: "Pay \(money(amount))", hint: "You have \(money(cash[seat])).",
                                   isEnabled: cash[seat] >= amount))
            list.append(GameAction(id: "bankrupt", label: "Declare bankruptcy", hint: "You leave the game."))
        }
        if managing {
            list.append(GameAction(id: "manage", label: "Manage properties",
                                   hint: "Build, sell, mortgage. Swipe up or down to do it right away.",
                                   subactions: quickManage(seat)))
            if case .owe = phase {} else if active.count > 1 {
                list.append(GameAction(id: "trade", label: "Trade"))
            }
        }
        return list
    }

    /// Every build, sell and mortgage move possible right now, as VoiceOver actions.
    private func quickManage(_ s: Int) -> [GameAction] {
        var list: [GameAction] = []
        for i in owned(by: s) {
            let sp = Self.board[i]
            if canBuild(i, s) {
                list.append(GameAction(id: "build:\(i)", label: "Build \(houses[i] == 4 ? "a hotel" : "a house") on \(sp.name), \(money(sp.houseCost))"))
            }
            if canSell(i, s) {
                list.append(GameAction(id: "sell:\(i)", label: "Sell \(houses[i] == 5 ? "the hotel" : "a house") on \(sp.name), get \(money(sp.houseCost / 2))"))
            }
            if canMortgage(i, s) {
                list.append(GameAction(id: "mortgage:\(i)", label: "Mortgage \(sp.name), get \(money(sp.price / 2))"))
            }
            if canUnmortgage(i, s) {
                list.append(GameAction(id: "unmortgage:\(i)", label: "Pay off \(sp.name)'s mortgage, \(money(unmortgageCost(i)))"))
            }
        }
        return list
    }

    private func manageActions(_ s: Int) -> [GameAction] {
        var list = owned(by: s).map { i -> GameAction in
            let sp = Self.board[i]
            let rentNow = rent(of: i, dice: 7)
            var hint = sp.kind == .utility ? "Rent is \(ownsBothUtilities(s) ? 10 : 4) times the dice." : "Rent now \(money(rentNow))."
            if sp.kind == .street && !ownsSet(s, sp.group) { hint += " You need the whole \(sp.group) set to build." }
            let quick = quickManage(s).filter { $0.id.hasSuffix(":\(i)") }
            return GameAction(id: "prop:\(i)", label: propertyWords(i), hint: hint, subactions: quick)
        }
        if list.isEmpty { list.append(GameAction(id: "none", label: "You don't own anything yet", isEnabled: false)) }
        list.append(GameAction(id: "back", label: "Done"))
        return list
    }

    private func ownsBothUtilities(_ s: Int) -> Bool { owner[12] == s && owner[28] == s }

    private func propertyActions(_ i: Int, _ s: Int) -> [GameAction] {
        let sp = Self.board[i]
        var list: [GameAction] = []
        if sp.kind == .street {
            list.append(GameAction(id: "build:\(i)", label: houses[i] == 4 ? "Build a hotel, \(money(sp.houseCost))" : "Build a house, \(money(sp.houseCost))",
                                   hint: canBuild(i, s) ? "Rent becomes \(money(sp.rents[min(5, houses[i] + 1)]))." : buildBlocker(i, s),
                                   isEnabled: canBuild(i, s)))
            list.append(GameAction(id: "sell:\(i)", label: "Sell \(houses[i] == 5 ? "the hotel" : "a house"), get \(money(sp.houseCost / 2))",
                                   hint: houses[i] == 0 ? "No buildings here." : "Sell evenly: the most built streets first.",
                                   isEnabled: canSell(i, s)))
        }
        if mortgaged[i] {
            list.append(GameAction(id: "unmortgage:\(i)", label: "Pay off the mortgage, \(money(unmortgageCost(i)))", isEnabled: canUnmortgage(i, s)))
        } else {
            list.append(GameAction(id: "mortgage:\(i)", label: "Mortgage it, get \(money(sp.price / 2))",
                                   hint: canMortgage(i, s) ? "It collects no rent while mortgaged." : "Sell the buildings in this color first.",
                                   isEnabled: canMortgage(i, s)))
        }
        list.append(GameAction(id: "back", label: "Back to properties"))
        return list
    }

    private func buildBlocker(_ i: Int, _ s: Int) -> String {
        let sp = Self.board[i]
        if !ownsSet(s, sp.group) { return "You need the whole \(sp.group) set." }
        if houses[i] == 5 { return "It already has a hotel." }
        if Self.members(of: sp.group).contains(where: { mortgaged[$0] }) { return "Pay off the mortgages in this color first." }
        if cash[s] < sp.houseCost { return "You only have \(money(cash[s]))." }
        if houses[i] > Self.members(of: sp.group).map({ houses[$0] }).min()! { return "Build evenly: the other streets in this color need a house first." }
        return "The bank has no \(houses[i] == 4 ? "hotels" : "houses") left."
    }

    private func tradeActions(_ t: Trade, _ s: Int) -> [GameAction] {
        guard let p = t.partner else {
            var list = active.filter { $0 != s }.map { p in
                GameAction(id: "partner:\(p)", label: "Trade with \(name(p))",
                           hint: "\(name(p)) has \(money(cash[p])) and \(plural(owned(by: p).count, "property", "properties")).")
            }
            list.append(GameAction(id: "back", label: "Cancel trade"))
            return list
        }
        var list: [GameAction] = []
        list.append(GameAction(id: "propose", label: "Propose this trade", hint: offerWords(t),
                               isEnabled: !(t.give.isEmpty && t.get.isEmpty && t.money == 0)))
        for i in owned(by: s) where houses[i] == 0 {
            list.append(GameAction(id: "give:\(i)", label: "Give \(propertyWords(i))", kind: .toggle(isOn: t.give.contains(i))))
        }
        for i in owned(by: p) where Self.members(of: Self.board[i].group).allSatisfy({ houses[$0] == 0 }) {
            list.append(GameAction(id: "get:\(i)", label: "Ask for \(propertyWords(i))", kind: .toggle(isOn: t.get.contains(i))))
        }
        let pay = max(0, t.money), ask = max(0, -t.money)
        list.append(GameAction(id: "money:50", label: "Offer 50 dollars more", hint: pay > 0 ? "You're offering \(money(pay))." : ask > 0 ? "You're asking for \(money(ask))." : nil,
                               isEnabled: t.money + 50 <= cash[s]))
        list.append(GameAction(id: "money:-50", label: "Ask for 50 dollars more", hint: "\(name(p)) has \(money(cash[p])).",
                               isEnabled: -(t.money - 50) <= cash[p]))
        list.append(GameAction(id: "back", label: "Cancel trade"))
        return list
    }

    // MARK: Doing things

    @discardableResult
    public func perform(_ actionID: String) -> [GameEvent] {
        guard let seat = currentSeat else { return [GameEvent("The game is over.", sound: .error)] }
        let n = name(seat)
        let parts = actionID.split(separator: ":")
        let arg = parts.count > 1 ? Int(parts[1]) : nil

        // Building, selling and mortgaging work from any list while managing is allowed.
        if managing, let i = arg, (0..<40).contains(i) {
            switch parts[0] {
            case "build" where canBuild(i, seat):
                cash[seat] -= Self.board[i].houseCost
                houses[i] += 1
                return [GameEvent("\(n) \(verb(n, "build", "builds")) \(houses[i] == 5 ? "a hotel" : "a house") on \(spaceName(i)). Rent is now \(money(rent(of: i, dice: 7))).", sound: .build)] + paidOffIfPossible()
            case "sell" where canSell(i, seat):
                let wasHotel = houses[i] == 5
                sellBuilding(i, seat)
                return [GameEvent("\(n) \(verb(n, "sell", "sells")) \(wasHotel ? "the hotel" : "a house") on \(spaceName(i)). \(n) \(verb(n, "have", "has")) \(money(cash[seat])).", sound: .coins)] + paidOffIfPossible()
            case "mortgage" where canMortgage(i, seat):
                mortgaged[i] = true
                cash[seat] += Self.board[i].price / 2
                return [GameEvent("\(n) \(verb(n, "mortgage", "mortgages")) \(spaceName(i)) for \(money(Self.board[i].price / 2)).", sound: .coins)] + paidOffIfPossible()
            case "unmortgage" where canUnmortgage(i, seat):
                cash[seat] -= unmortgageCost(i)
                mortgaged[i] = false
                return [GameEvent("\(n) \(verb(n, "pay", "pays")) off the mortgage on \(spaceName(i)).", sound: .coins)]
            case "prop" where owner[i] == seat:
                screen = .property(i)
                return [GameEvent("\(propertyWords(i)).", sound: .select)]
            default:
                break
            }
        }

        if actionID == "back" {
            switch screen {
            case .property: screen = .manage
            default: screen = .main
            }
            return [GameEvent("Back.", sound: .deselect)]
        }
        if actionID == "manage", managing {
            screen = .manage
            return [GameEvent(owned(by: seat).isEmpty ? "You don't own anything yet." : "Your properties.", sound: .select)]
        }
        if actionID == "trade", managing {
            screen = .trade(Trade())
            return [GameEvent("Trade. Pick a player.", sound: .select)]
        }
        if case .trade(var t) = screen {
            switch parts[0] {
            case "partner":
                if let p = arg { t.partner = p; screen = .trade(t)
                    return [GameEvent("Trading with \(name(p)). Choose what to give and what to ask for, then propose.", sound: .select)] }
            case "give":
                if let i = arg, owner[i] == seat { if t.give.contains(i) { t.give.remove(i) } else { t.give.insert(i) }
                    screen = .trade(t); return [GameEvent(t.give.contains(i) ? "Giving \(spaceName(i))." : "Not giving \(spaceName(i)).", sound: t.give.contains(i) ? .select : .deselect)] }
            case "get":
                if let i = arg, owner[i] == t.partner { if t.get.contains(i) { t.get.remove(i) } else { t.get.insert(i) }
                    screen = .trade(t); return [GameEvent(t.get.contains(i) ? "Asking for \(spaceName(i))." : "Not asking for \(spaceName(i)).", sound: t.get.contains(i) ? .select : .deselect)] }
            case "money":
                if let m = Int(parts.last ?? ""), let p = t.partner {
                    let next = t.money + m
                    if next <= cash[seat] && -next <= cash[p] { t.money = next; screen = .trade(t) }
                    return [GameEvent(offerWords(t), sound: .chips)]
                }
            case "propose":
                return propose(t, from: seat)
            default:
                break
            }
        }

        switch (phase, actionID) {
        case (.setup, "full"), (.setup, "short"):
            shortGame = actionID == "short"
            phase = .beforeRoll
            let mode = shortGame ? "Short game: \(Self.shortGameRounds) rounds, and the richest player wins." : "Full game: play until one player is left."
            return [GameEvent("\(mode) Everyone starts on Go with 1500 dollars. \(possessive(n)) turn. Roll the dice.", sound: .cardShuffle)]
        case (.beforeRoll, "roll"), (.afterRoll(again: true), "roll"):
            screen = .main
            if seats[seat].isBot, case .beforeRoll = phase { return botDeals(seat) + roll(seat) }
            return roll(seat)
        case (.beforeRoll, "fine") where inJail[seat] && cash[seat] >= 50:
            cash[seat] -= 50
            inJail[seat] = false
            jailTries[seat] = 0
            return [GameEvent("\(n) \(verb(n, "pay", "pays")) 50 dollars and \(verb(n, "leave", "leaves")) jail. Now roll.", sound: .coins)]
        case (.beforeRoll, "card") where inJail[seat] && jailCards[seat] > 0:
            jailCards[seat] -= 1
            inJail[seat] = false
            jailTries[seat] = 0
            return [GameEvent("\(n) \(verb(n, "use", "uses")) a Get Out of Jail Free card. Now roll.", sound: .cardSlide)]
        case (.buy(let i), "buy") where cash[seat] >= Self.board[i].price:
            screen = .main
            cash[seat] -= Self.board[i].price
            owner[i] = seat
            var events = [GameEvent("\(n) \(verb(n, "buy", "buys")) \(spaceName(i)) for \(money(Self.board[i].price)).", sound: .purchase)]
            if ownsSet(seat, Self.board[i].group) {
                events.append(GameEvent("That's the whole \(Self.board[i].group) set! Rent doubles, and \(n == "You" ? "you" : n) can build houses."))
            }
            phase = .afterRoll(again: rolledDoubles)
            return events + afterRollPrompt(seat)
        case (.buy(let i), "auction"):
            screen = .main
            return startAuction(i, decliner: seat)
        case (.auction(var a), _) where actionID.hasPrefix("bid:") || actionID == "pass":
            if actionID == "pass" {
                a.bidders.removeAll { $0 == seat }
                return [GameEvent("\(n) \(verb(n, "pass", "passes")).", sound: .deselect)] + nextBidder(a, after: seat)
            }
            guard let bid = arg, bid > a.bid, bid <= cash[seat] else { break }
            a.bid = bid
            a.leader = seat
            return [GameEvent("\(n) \(verb(n, "bid", "bids")) \(money(bid)).", sound: .chips)] + nextBidder(a, after: seat)
        case (.afterRoll(again: false), "end"):
            screen = .main
            return endTurn()
        case (.owe(let amount, let to, let then), "pay") where cash[seat] >= amount:
            screen = .main
            cash[seat] -= amount
            if let to { cash[to] += amount }
            var events = [GameEvent("\(n) \(verb(n, "pay", "pays")) \(money(amount))" + (to.map { " to \(name($0))" } ?? "") + ".", sound: .coins)]
            events += resume(then, seat)
            return events
        case (.owe(_, let to, _), "bankrupt"):
            screen = .main
            var events = goBankrupt(seat, to: to)
            if !isOver { events += endTurn() }
            return events
        default:
            break
        }
        return [GameEvent("You can't do that right now.", sound: .error)]
    }

    private var rolledDoubles: Bool { lastRoll.0 == lastRoll.1 && doublesInARow > 0 }

    /// After a debt is paid: show the after-roll buttons, or end the turn.
    private func resume(_ then: After, _ seat: Int) -> [GameEvent] {
        switch then {
        case .afterRoll:
            phase = .afterRoll(again: rolledDoubles && !inJail[seat])
            return afterRollPrompt(seat)
        case .endTurn:
            phase = .afterRoll(again: false)
            return endTurn()
        }
    }

    /// When raising money pays off a debt, say so (the Pay button is now on).
    private func paidOffIfPossible() -> [GameEvent] {
        if case .owe(let amount, _, _) = phase, let s = currentSeat, cash[s] >= amount {
            return [GameEvent("You have enough now. Pay \(money(amount)).")]
        }
        return []
    }

    private func afterRollPrompt(_ seat: Int) -> [GameEvent] {
        guard !seats[seat].isBot, case .afterRoll(let again) = phase else { return [] }
        return [GameEvent(again ? "You rolled doubles. Roll again when you're ready." : "End your turn when you're ready.")]
    }

    private func roll(_ seat: Int) -> [GameEvent] {
        let a = Int.random(in: 1...6, using: &rng), b = Int.random(in: 1...6, using: &rng)
        lastRoll = (a, b)
        let n = name(seat)
        let doubles = a == b
        var events = [GameEvent("\(n) \(verb(n, "roll", "rolls")) \(a) and \(b)" + (doubles ? ", doubles!" : "."), sound: .diceThrow)]

        if inJail[seat] {
            if doubles {
                inJail[seat] = false
                jailTries[seat] = 0
                doublesInARow = 0
                events.append(GameEvent("\(n) \(verb(n, "are", "is")) out of jail!"))
                // Leaving jail on doubles doesn't earn another roll (doublesInARow is 0).
                return events + move(seat, by: a + b, dice: a + b)
            }
            jailTries[seat] += 1
            if jailTries[seat] < 3 {
                phase = .afterRoll(again: false)
                return events + [GameEvent("No doubles. \(n) \(verb(n, "stay", "stays")) in jail.")] + afterRollPrompt(seat)
            }
            inJail[seat] = false
            jailTries[seat] = 0
            events.append(GameEvent("Third try without doubles. \(n) must pay 50 dollars to leave jail."))
            doublesInARow = 0
            if cash[seat] >= 50 {
                cash[seat] -= 50
                events.append(GameEvent("\(n) \(verb(n, "pay", "pays")) 50 dollars.", sound: .coins))
                return events + move(seat, by: a + b, dice: a + b)
            }
            // Not enough: owe it, then move.
            phase = .owe(amount: 50, to: nil, then: .endTurn)
            return events + [GameEvent("\(n) \(verb(n, "need", "needs")) to raise money first.", sound: .error)] + botAutoPay(seat)
        }

        if doubles {
            doublesInARow += 1
            if doublesInARow == 3 {
                events.append(GameEvent("Three doubles in a row! \(n) \(verb(n, "go", "goes")) to jail.", sound: .jail))
                sendToJail(seat)
                phase = .afterRoll(again: false)
                return events + afterRollPrompt(seat)
            }
        } else {
            doublesInARow = 0
        }
        return events + move(seat, by: a + b, dice: a + b)
    }

    private func sendToJail(_ s: Int) {
        position[s] = Self.jailSpace
        inJail[s] = true
        jailTries[s] = 0
        doublesInARow = 0
    }

    private func move(_ seat: Int, by steps: Int, dice: Int) -> [GameEvent] {
        let from = position[seat]
        let to = (from + steps) % 40
        var events: [GameEvent] = []
        if to < from {
            cash[seat] += 200
            events.append(GameEvent("\(name(seat)) \(verb(name(seat), "pass", "passes")) Go and \(verb(name(seat), "collect", "collects")) 200 dollars.", sound: .coins))
        }
        position[seat] = to
        return events + land(seat, dice: dice)
    }

    private func moveTo(_ seat: Int, _ to: Int, collectGo: Bool = true) -> [GameEvent] {
        var events: [GameEvent] = []
        if collectGo && to < position[seat] {
            cash[seat] += 200
            events.append(GameEvent("\(name(seat)) \(verb(name(seat), "pass", "passes")) Go and \(verb(name(seat), "collect", "collects")) 200 dollars.", sound: .coins))
        }
        position[seat] = to
        return events
    }

    /// Whatever happens on the space a player lands on. Sets the next phase.
    private func land(_ seat: Int, dice: Int, cardDouble: Bool = false, cardUtility: Bool = false) -> [GameEvent] {
        let i = position[seat]
        let sp = Self.board[i]
        let n = name(seat)
        var events = [GameEvent("\(n) \(verb(n, "land", "lands")) on \(sp.name). \(landingInfo(i))".trimmingCharacters(in: .whitespaces))]
        phase = .afterRoll(again: rolledDoubles)

        switch sp.kind {
        case .street, .railroad, .utility:
            guard let o = owner[i] else {
                phase = .buy(i)
                return events
            }
            if o == seat { events.append(GameEvent("\(n) \(verb(n, "own", "owns")) it.")) ; break }
            if mortgaged[i] { events.append(GameEvent("It's mortgaged, so no rent.")); break }
            var d = dice
            if cardUtility {
                let x = Int.random(in: 1...6, using: &rng), y = Int.random(in: 1...6, using: &rng)
                d = x + y
                events.append(GameEvent("\(n) \(verb(n, "roll", "rolls")) \(x) and \(y) for the utility.", sound: .diceThrow))
            }
            let due = rent(of: i, dice: d, cardDouble: cardDouble, cardUtility: cardUtility)
            events.append(GameEvent("Rent is \(money(due)), paid to \(name(o))."))
            events += charge(seat, due, to: o, then: .afterRoll)
        case .tax(let amount):
            events += charge(seat, amount, to: nil, then: .afterRoll)
        case .chance, .chest:
            events += drawCard(seat, chance: sp.kind == .chance, dice: dice)
        case .goToJail:
            events.append(GameEvent("\(n) \(verb(n, "go", "goes")) to jail!", sound: .jail))
            sendToJail(seat)
            phase = .afterRoll(again: false)
        case .jail:
            events.append(GameEvent("Just visiting."))
        case .go, .parking:
            break
        }
        if case .afterRoll = phase { events += afterRollPrompt(seat) }
        return events
    }

    /// Takes money from a player. If they don't have it, they must raise it (bots do this at once).
    private func charge(_ seat: Int, _ amount: Int, to: Int?, then: After) -> [GameEvent] {
        let n = name(seat)
        if cash[seat] >= amount {
            cash[seat] -= amount
            if let to { cash[to] += amount }
            return [GameEvent("\(n) \(verb(n, "pay", "pays")) \(money(amount))" + (to.map { " to \(name($0))" } ?? "") + ". \(n) \(verb(n, "have", "has")) \(money(cash[seat])) left.", sound: .coins)]
        }
        phase = .owe(amount: amount, to: to, then: then)
        var events = [GameEvent("\(n) \(verb(n, "owe", "owes")) \(money(amount)) but only \(verb(n, "have", "has")) \(money(cash[seat])).", sound: .error)]
        if seats[seat].isBot {
            events += botAutoPay(seat)
        } else if canRaise(seat) < amount {
            events.append(GameEvent("Even selling everything won't cover it. You can only declare bankruptcy."))
        } else {
            events.append(GameEvent("Sell houses or mortgage properties under Manage properties, then pay."))
        }
        return events
    }

    /// A bot that owes money sells and mortgages until it can pay, or goes bankrupt.
    private func botAutoPay(_ seat: Int) -> [GameEvent] {
        guard seats[seat].isBot, case .owe(let amount, let to, let then) = phase else { return [] }
        var events = raise(seat, amount)
        if cash[seat] >= amount {
            cash[seat] -= amount
            if let to { cash[to] += amount }
            events.append(GameEvent("\(name(seat)) pays \(money(amount))" + (to.map { " to \(name($0))" } ?? "") + ".", sound: .coins))
            return events + resume(then, seat)
        }
        events += goBankrupt(seat, to: to)
        if !isOver { events += endTurn() }
        return events
    }

    /// Sells buildings, then mortgages, until a player has `amount` or nothing is left.
    private func raise(_ s: Int, _ amount: Int) -> [GameEvent] {
        var events: [GameEvent] = []
        while cash[s] < amount {
            if let i = owned(by: s).filter({ canSell($0, s) }).max(by: { Self.board[$0].houseCost < Self.board[$1].houseCost }) {
                sellBuilding(i, s)
                events.append(GameEvent("\(name(s)) sells a building on \(spaceName(i)).", sound: .coins))
            } else if let i = owned(by: s).filter({ canMortgage($0, s) }).min(by: { mortgageOrder($0, s) < mortgageOrder($1, s) }) {
                mortgaged[i] = true
                cash[s] += Self.board[i].price / 2
                events.append(GameEvent("\(name(s)) mortgages \(spaceName(i)).", sound: .coins))
            } else {
                break
            }
        }
        return events
    }

    /// Mortgage singles before full sets, cheap before expensive.
    private func mortgageOrder(_ i: Int, _ s: Int) -> Int {
        (ownsSet(s, Self.board[i].group) ? 1000 : 0) + Self.board[i].price
    }

    private func goBankrupt(_ s: Int, to creditor: Int?) -> [GameEvent] {
        let n = name(s)
        let events = [GameEvent("\(n) \(verb(n, "are", "is")) bankrupt" + (creditor.map { ". Everything goes to \(name($0))" } ?? "") + ".", sound: .bust)]
        for i in owned(by: s) {
            // Buildings go back to the bank for half price, paid to whoever is owed.
            cash[s] += houses[i] * Self.board[i].houseCost / 2
            houses[i] = 0
            if let c = creditor {
                owner[i] = c
            } else {
                owner[i] = nil
                mortgaged[i] = false
            }
        }
        if let c = creditor {
            cash[c] += cash[s]
            jailCards[c] += jailCards[s]
        }
        cash[s] = 0
        jailCards[s] = 0
        bankrupt[s] = true
        inJail[s] = false
        if active.count == 1 {
            return events + finish(reason: "")
        }
        return events
    }

    private func finish(reason: String) -> [GameEvent] {
        phase = .over
        screen = .main
        currentSeat = nil
        let w = winners
        let human = w.contains { !seats[$0].isBot }
        let line: String
        if w.count == 1 {
            let n = name(w[0])
            line = active.count == 1 ? "\(n) \(verb(n, "are", "is")) the last player standing. \(n) \(verb(n, "win", "wins"))!"
                                     : "\(n) \(verb(n, "win", "wins")), worth \(money(netWorth(w[0])))!"
        } else {
            line = "A tie between \(spokenList(w.map(name)))!"
        }
        return [GameEvent(reason + line, sound: human ? .win : .lose)]
    }

    private func drawCard(_ seat: Int, chance: Bool, dice: Int) -> [GameEvent] {
        let pile = chance ? Self.chanceCards : Self.chestCards
        var index: Int
        if chance {
            index = chanceDeck.removeFirst()
            chanceDeck.append(index)
        } else {
            index = chestDeck.removeFirst()
            chestDeck.append(index)
        }
        let (text, card) = pile[index]
        let n = name(seat)
        var events = [GameEvent("\(chance ? "Chance" : "Community Chest"): \(text)", sound: .cardSlide)]
        switch card {
        case .advance(let to):
            events += moveTo(seat, to)
            events += land(seat, dice: dice)
            return events
        case .advanceToGo:
            position[seat] = 0
            cash[seat] += 200
            events.append(GameEvent("\(n) \(verb(n, "collect", "collects")) 200 dollars.", sound: .coins))
        case .nearestRailroad:
            let to = [5, 15, 25, 35].first { $0 > position[seat] } ?? 5
            events += moveTo(seat, to)
            return events + land(seat, dice: dice, cardDouble: true)
        case .nearestUtility:
            let to = [12, 28].first { $0 > position[seat] } ?? 12
            events += moveTo(seat, to)
            return events + land(seat, dice: dice, cardUtility: true)
        case .back3:
            position[seat] = (position[seat] + 37) % 40
            return events + land(seat, dice: dice)
        case .goToJail:
            sendToJail(seat)
            phase = .afterRoll(again: false)
            events.append(GameEvent("\(n) \(verb(n, "go", "goes")) to jail.", sound: .jail))
            return events + afterRollPrompt(seat)
        case .jailFree:
            jailCards[seat] += 1
        case .collect(let m):
            cash[seat] += m
            events.append(GameEvent("\(n) \(verb(n, "have", "has")) \(money(cash[seat])).", sound: .coins))
        case .pay(let m):
            return events + charge(seat, m, to: nil, then: .afterRoll)
        case .payEach(let m):
            let others = active.filter { $0 != seat }
            let total = m * others.count
            if cash[seat] >= total {
                for o in others { cash[o] += m }
                cash[seat] -= total
                events.append(GameEvent("\(n) \(verb(n, "pay", "pays")) \(money(total)) in all.", sound: .coins))
            } else {
                // Pays the bank instead of splitting a debt between players; same total.
                return events + charge(seat, total, to: nil, then: .afterRoll)
            }
        case .collectEach(let m):
            for o in active where o != seat {
                if cash[o] < m { events += raise(o, m) }
                if cash[o] >= m {
                    cash[o] -= m
                    cash[seat] += m
                } else {
                    events += goBankrupt(o, to: seat)
                    if isOver { return events }
                }
            }
            events.append(GameEvent("\(n) \(verb(n, "collect", "collects")) from everyone, and \(verb(n, "have", "has")) \(money(cash[seat])).", sound: .coins))
        case .repairs(let house, let hotel):
            let mine = owned(by: seat)
            let h = mine.reduce(0) { $0 + (houses[$1] < 5 ? houses[$1] : 0) }
            let t = mine.filter { houses[$0] == 5 }.count
            let cost = h * house + t * hotel
            if cost == 0 {
                events.append(GameEvent("\(n) \(verb(n, "have", "has")) no buildings, so it costs nothing."))
            } else {
                return events + charge(seat, cost, to: nil, then: .afterRoll)
            }
        }
        return events
    }

    // MARK: Auctions

    private func startAuction(_ i: Int, decliner: Int) -> [GameEvent] {
        // Everyone still in the game bids, starting with the player after the one who passed on it.
        let order = (1...seats.count).map { (decliner + $0) % seats.count }.filter { !bankrupt[$0] }
        let a = Auction(space: i, bidders: order)
        var events = [GameEvent("\(spaceName(i)) goes up for auction. Bidding starts at 10 dollars.", sound: .chips)]
        phase = .auction(a)
        currentSeat = order[0]
        if !seats[order[0]].isBot { events.append(GameEvent("Your bid. You have \(money(cash[order[0]])).")) }
        return events
    }

    private func nextBidder(_ a: Auction, after seat: Int) -> [GameEvent] {
        var a = a
        // Players who can't top the bid drop out.
        a.bidders.removeAll { $0 != a.leader && cash[$0] < a.bid + 10 }
        let others = a.bidders.filter { $0 != a.leader }
        if others.isEmpty {
            return endAuction(a)
        }
        // Next bidder in order after this one, skipping the leader.
        let order = (1...seats.count).map { (seat + $0) % seats.count }
        let next = order.first { others.contains($0) }!
        phase = .auction(a)
        currentSeat = next
        var events: [GameEvent] = []
        if !seats[next].isBot {
            events.append(GameEvent("Your bid. " + (a.leader.map { "Top bid \(money(a.bid)) by \(name($0))." } ?? "No bids yet."), sound: .turn))
        }
        return events
    }

    private func endAuction(_ a: Auction) -> [GameEvent] {
        var events: [GameEvent] = []
        if let w = a.leader {
            cash[w] -= a.bid
            owner[a.space] = w
            events.append(GameEvent("Sold! \(name(w)) \(verb(name(w), "win", "wins")) \(spaceName(a.space)) for \(money(a.bid)).", sound: .purchase))
        } else {
            events.append(GameEvent("Nobody bid. \(spaceName(a.space)) stays with the bank."))
        }
        currentSeat = turnOwner
        phase = .afterRoll(again: rolledDoubles)
        return events + afterRollPrompt(turnOwner)
    }

    // MARK: Trading

    private func propose(_ t: Trade, from seat: Int) -> [GameEvent] {
        guard let p = t.partner else { return [] }
        screen = .main
        var events = [GameEvent("You offer \(name(p)) a trade. \(offerWords(t))", sound: .select)]
        if tradeValue(for: p, gets: t.give, gives: t.get, money: t.money) >= 0 {
            for i in t.give { owner[i] = p }
            for i in t.get { owner[i] = seat }
            cash[seat] -= t.money
            cash[p] += t.money
            events.append(GameEvent("\(name(p)) accepts! The trade is done.", sound: .purchase))
            for g in Self.groups where ownsSet(seat, g) && t.get.contains(where: { Self.board[$0].group == g }) {
                events.append(GameEvent("You now own the whole \(g) set!"))
            }
        } else {
            events.append(GameEvent("\(name(p)) says no thanks.", sound: .deselect))
        }
        return events
    }

    /// How good a trade is for a bot: positive means it says yes.
    private func tradeValue(for bot: Int, gets: Set<Int>, gives: Set<Int>, money: Int) -> Int {
        guard let other = currentSeat else { return -1 }
        func worth(_ i: Int, to s: Int, adding: Set<Int>) -> Int {
            let sp = Self.board[i]
            var v = mortgaged[i] ? sp.price / 2 : sp.price
            let g = sp.group
            if !g.isEmpty {
                let set = Self.members(of: g)
                if set.allSatisfy({ owner[$0] == s || adding.contains($0) }) { v *= 3 }
            } else {
                v = v * 12 / 10
            }
            return v
        }
        let gain = gets.reduce(0) { $0 + worth($1, to: bot, adding: gets) } + money
        let loss = gives.reduce(0) { $0 + worth($1, to: bot, adding: []) }
        // Giving the other player a full set is worth a lot to them.
        let theirGain = gives.reduce(0) { $0 + worth($1, to: other, adding: gives) } - gives.reduce(0) { $0 + Self.board[$1].price }
        return gain - loss - theirGain / 2 - 20
    }

    // MARK: Turns

    private func endTurn() -> [GameEvent] {
        screen = .main
        doublesInARow = 0
        var n = turnOwner
        repeat { n = (n + 1) % seats.count } while bankrupt[n]
        if n <= turnOwner {
            round += 1
            if shortGame && round > Self.shortGameRounds {
                return finish(reason: "That was the last round. ")
            }
        }
        turnOwner = n
        currentSeat = n
        phase = .beforeRoll
        var line = "\(possessive(name(n))) turn."
        if !seats[n].isBot {
            line += inJail[n] ? " You're in jail. You have \(money(cash[n]))." : " You're on \(spaceName(position[n])), with \(money(cash[n]))."
        }
        if shortGame && round == Self.shortGameRounds && n == active.first { line = "Last round! " + line }
        return [GameEvent(line, sound: .turn)]
    }

    // MARK: Bot

    public func botChoice() -> String {
        guard let seat = currentSeat else { return "" }
        if case .trade = screen { return "back" }
        if case .property = screen { return "back" }
        if case .manage = screen { return "back" }
        switch phase {
        case .setup:
            return "full"
        case .auction(let a):
            let limit = min(cash[seat] - 50, botValue(a.space, for: seat))
            if a.bid + 10 <= limit { return "bid:\(a.bid + 10)" }
            return "pass"
        case .buy(let i):
            let price = Self.board[i].price
            let completes = !Self.board[i].group.isEmpty &&
                Self.members(of: Self.board[i].group).allSatisfy { $0 == i || owner[$0] == seat }
            if cash[seat] >= price && (cash[seat] - price >= 150 || completes) { return "buy" }
            return "auction"
        case .owe(let amount, _, _):
            return cash[seat] >= amount ? "pay" : "bankrupt"
        case .beforeRoll:
            if let m = botManage(seat) { return m }
            if inJail[seat] {
                let unowned = Self.properties.filter { owner[$0] == nil }.count
                if jailCards[seat] > 0 && unowned > 6 { return "card" }
                if cash[seat] >= 300 && unowned > 10 { return "fine" }
            }
            return "roll"
        case .afterRoll(let again):
            if let m = botManage(seat) { return m }
            return again ? "roll" : "end"
        case .over:
            return ""
        }
    }

    /// Before rolling, a bot tries to buy the last street it needs for a set from another bot.
    /// (People are never asked mid-turn; they trade on their own turn.)
    private func botDeals(_ s: Int) -> [GameEvent] {
        var events: [GameEvent] = []
        for g in Self.groups {
            let set = Self.members(of: g)
            let missing = set.filter { owner[$0] != s }
            guard missing.count == 1, let i = missing.first, let p = owner[i], seats[p].isBot,
                  !bankrupt[p], houses[i] == 0 else { continue }
            // Find the smallest offer the other bot says yes to.
            var offer = Self.board[i].price
            while offer <= cash[s] - 150 && tradeValue(for: p, gets: [], gives: [i], money: offer) < 0 { offer += 10 }
            guard offer <= cash[s] - 150 else { continue }
            cash[s] -= offer
            cash[p] += offer
            owner[i] = s
            events.append(GameEvent("\(name(s)) buys \(spaceName(i)) from \(name(p)) for \(money(offer)), and now owns the whole \(g) set.", sound: .purchase))
        }
        return events
    }

    /// How much a bot will pay for a property at auction.
    private func botValue(_ i: Int, for s: Int) -> Int {
        let sp = Self.board[i]
        var v = sp.price
        if !sp.group.isEmpty {
            let set = Self.members(of: sp.group)
            if set.allSatisfy({ $0 == i || owner[$0] == s }) { v = v * 2 }
            // Block another player from finishing a set.
            else if active.contains(where: { o in o != s && set.allSatisfy { $0 == i || owner[$0] == o } }) { v = v * 3 / 2 }
        }
        return v
    }

    /// One build or unmortgage step if the bot can afford it, keeping some cash back.
    private func botManage(_ s: Int) -> String? {
        let reserve = 200
        if let i = owned(by: s).filter({ canBuild($0, s) && cash[s] - Self.board[$0].houseCost >= reserve })
            .min(by: { houses[$0] < houses[$1] }) {
            return "build:\(i)"
        }
        if let i = owned(by: s).filter({ mortgaged[$0] && cash[s] - unmortgageCost($0) >= reserve * 2 }).first {
            return "unmortgage:\(i)"
        }
        return nil
    }
}
