import Foundation

/// Battleship. Hide five ships on a 10 by 10 grid and sink the other fleet first.
/// Aiming is two steps so it's quick with VoiceOver: pick a row (A to J), then a column (1 to 10).
public final class Battleship: TableGame {
    public static let title = "Battleship"
    public static let summary = "Find and sink the enemy fleet before they sink yours. Pick a row, pick a column, fire."
    public static let rules = """
    Each side hides five ships on a grid of 10 rows, A to J, and 10 columns, 1 to 10.
    The ships are: Carrier, 5 squares. Battleship, 4. Cruiser, 3. Submarine, 3. Destroyer, 2.
    Before the battle, your ships are placed for you. Shuffle them until you like the spots, then start.
    Take turns firing one shot. Choose a row, then a column. Or, with VoiceOver, swipe up or down on a row to pick a square, and double tap to fire. You hear a splash for a miss, or an explosion for a hit.
    When every square of a ship is hit, it sinks, and its name is called out.
    Sink all five enemy ships to win.
    Describe table reads your fleet, where you've been hit, and every shot you've fired.
    With a keyboard: letters A to J pick a row, 1 to 9 and 0 pick a column, R fires at a random square.
    """
    public static let minPlayers = 2
    public static let maxPlayers = 2
    public static let size = 10
    public static let fleet: [(name: String, length: Int)] = [
        ("Carrier", 5), ("Battleship", 4), ("Cruiser", 3), ("Submarine", 3), ("Destroyer", 2),
    ]

    public struct Ship: Sendable {
        public let name: String
        public let cells: [Int]
    }

    public private(set) var seats: [Seat]
    /// Each side's ships.
    public private(set) var ships: [[Ship]]
    /// Squares each side has fired at (on the other side's grid).
    public private(set) var shots: [Set<Int>] = [[], []]
    public private(set) var currentSeat: Int?
    public private(set) var started = false
    /// Row picked, waiting for a column.
    private var pickedRow: Int?
    /// The square a bot decided on, kept between picking the row and the column.
    private var botTarget: Int?
    private var rng: SeededRandom

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count == 2)
        self.seats = seats
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
        ships = [[], []]
        ships[0] = Self.randomFleet(using: &rng)
        ships[1] = Self.randomFleet(using: &rng)
        currentSeat = 0
        // Bots don't need to look at their ships.
        if seats[0].isBot { started = true }
    }

    // MARK: Grid

    public static func name(of cell: Int) -> String {
        let letters = Array("ABCDEFGHIJ")
        return "\(letters[cell / size])\(cell % size + 1)"
    }

    static func rowName(_ r: Int) -> String { String(Array("ABCDEFGHIJ")[r]) }

    static func randomFleet(using rng: inout SeededRandom) -> [Ship] {
        var taken = Set<Int>()
        var result: [Ship] = []
        for (name, length) in fleet {
            while true {
                let horizontal = Bool.random(using: &rng)
                let r = Int.random(in: 0..<(horizontal ? size : size - length + 1), using: &rng)
                let c = Int.random(in: 0..<(horizontal ? size - length + 1 : size), using: &rng)
                let cells = (0..<length).map { horizontal ? r * size + c + $0 : (r + $0) * size + c }
                if cells.allSatisfy({ !taken.contains($0) }) {
                    taken.formUnion(cells)
                    result.append(Ship(name: name, cells: cells))
                    break
                }
            }
        }
        return result
    }

    private func opponent(_ seat: Int) -> Int { 1 - seat }

    /// The ship on `seat`'s grid at a square, if any.
    private func ship(of seat: Int, at cell: Int) -> Ship? {
        ships[seat].first { $0.cells.contains(cell) }
    }

    /// True when every square of the ship has been hit by the other side.
    private func isSunk(_ ship: Ship, owner: Int) -> Bool {
        ship.cells.allSatisfy { shots[opponent(owner)].contains($0) }
    }

    private func sunkCount(owner: Int) -> Int { ships[owner].filter { isSunk($0, owner: owner) }.count }

    private func hits(by seat: Int) -> Int {
        shots[seat].filter { ship(of: opponent(seat), at: $0) != nil }.count
    }

    /// A row of `seat`'s shots, in words.
    private func rowSummary(_ r: Int, by seat: Int) -> String {
        let cells = (0..<Self.size).map { r * Self.size + $0 }
        let fired = cells.filter { shots[seat].contains($0) }
        let hitCols = fired.filter { ship(of: opponent(seat), at: $0) != nil }.map { String($0 % Self.size + 1) }
        let missCols = fired.filter { ship(of: opponent(seat), at: $0) == nil }.map { String($0 % Self.size + 1) }
        var parts: [String] = []
        if !hitCols.isEmpty { parts.append("hits at \(spokenList(hitCols))") }
        if !missCols.isEmpty { parts.append("misses at \(spokenList(missCols))") }
        return parts.isEmpty ? "no shots yet" : parts.joined(separator: ", ")
    }

    // MARK: Words

    public var isOver: Bool { currentSeat == nil }

    public var winners: [Int] {
        guard isOver else { return [] }
        return seats.indices.filter { sunkCount(owner: opponent($0)) == Self.fleet.count }
    }

    public var status: String {
        guard let seat = currentSeat else {
            if let w = winners.first { return "Game over. \(seats[w].name) \(verb(seats[w].name, "win", "wins"))." }
            return "Game over."
        }
        if !started { return "Place your fleet. Shuffle until you like where your ships are, then start the battle." }
        let name = seats[seat].name
        var parts = ["\(possessive(name)) turn."]
        if let r = pickedRow {
            parts.append("Row \(Self.rowName(r)): \(rowSummary(r, by: seat)). Pick a column.")
        } else if !seats[seat].isBot {
            parts.append("Pick a row to fire at.")
        }
        parts.append("\(name) \(verb(name, "have", "has")) sunk \(sunkCount(owner: opponent(seat))) of 5 ships, and lost \(sunkCount(owner: seat)).")
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        seats.indices.map { i in
            "\(seats[i].name): \(plural(sunkCount(owner: opponent(i)), "ship", "ships")) sunk, \(plural(shots[i].count, "shot", "shots")), \(plural(hits(by: i), "hit", "hits"))"
        }
    }

    public var tableDescription: String {
        let me = seats.firstIndex { !$0.isBot } ?? 0
        var lines = ["Your fleet:"]
        for s in ships[me] {
            let hitCells = s.cells.filter { shots[opponent(me)].contains($0) }
            var line = "\(s.name), \(Self.name(of: s.cells.first!)) to \(Self.name(of: s.cells.last!))"
            if isSunk(s, owner: me) { line += ", sunk" }
            else if !hitCells.isEmpty { line += ", hit at \(spokenList(hitCells.map(Self.name)))" }
            lines.append(line + ".")
        }
        let enemySunk = ships[opponent(me)].filter { isSunk($0, owner: opponent(me)) }.map(\.name)
        lines.append(enemySunk.isEmpty ? "No enemy ships sunk yet." : "Enemy ships sunk: \(spokenList(enemySunk)).")
        lines.append("Your shots:")
        for r in 0..<Self.size {
            let summary = rowSummary(r, by: me)
            if summary != "no shots yet" { lines.append("Row \(Self.rowName(r)): \(summary).") }
        }
        if shots[me].isEmpty { lines.append("None yet.") }
        return lines.joined(separator: "\n")
    }

    // MARK: Actions

    public func actions() -> [GameAction] {
        guard let seat = currentSeat else { return [] }
        if !started {
            return [GameAction(id: "start", label: "Start the battle"),
                    GameAction(id: "shuffle", label: "Shuffle my ships", hint: "Places your five ships somewhere new.")]
        }
        if let r = pickedRow {
            var list: [GameAction] = (0..<Self.size).map { c in
                let cell = r * Self.size + c
                let fired = shots[seat].contains(cell)
                var label = Self.name(of: cell)
                if fired { label += ship(of: opponent(seat), at: cell) != nil ? ", hit" : ", miss" }
                return GameAction(id: "col:\(c)", label: label,
                                  hint: fired ? "Already fired here." : "Fire at \(Self.name(of: cell)).",
                                  isEnabled: !fired)
            }
            list.append(GameAction(id: "back", label: "Back to rows"))
            return list
        }
        var list: [GameAction] = (0..<Self.size).map { r in
            let open = (0..<Self.size).filter { !shots[seat].contains(r * Self.size + $0) }.count
            let squares = (0..<Self.size).map { r * Self.size + $0 }.filter { !shots[seat].contains($0) }
            return GameAction(id: "row:\(r)", label: "Row \(Self.rowName(r)), \(open) open",
                              hint: rowSummary(r, by: seat).capitalizedFirst + ". Swipe up or down to fire at a square right away.",
                              isEnabled: open > 0,
                              subactions: squares.map { GameAction(id: "fire:\($0)", label: "Fire at \(Self.name(of: $0))") })
        }
        list.append(GameAction(id: "random", label: "Fire at a random square"))
        return list
    }

    @discardableResult
    public func perform(_ actionID: String) -> [GameEvent] {
        // A square fired at straight from a row's VoiceOver actions.
        if actionID.hasPrefix("fire:"), let seat = currentSeat, started, let cell = Int(actionID.dropFirst(5)),
           (0..<(Self.size * Self.size)).contains(cell) {
            if shots[seat].contains(cell) { return [GameEvent("Already fired at \(Self.name(of: cell)).", sound: .error)] }
            return fire(at: cell, seat: seat)
        }
        guard let seat = currentSeat,
              let action = actions().first(where: { $0.id == actionID }) else {
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
        guard action.isEnabled else { return [GameEvent(action.hint ?? "Not there.", sound: .error)] }

        switch actionID {
        case "shuffle":
            ships[seat] = Self.randomFleet(using: &rng)
            let line = ships[seat].map { "\($0.name) \(Self.name(of: $0.cells.first!)) to \(Self.name(of: $0.cells.last!))" }
            return [GameEvent("New spots. \(line.joined(separator: ". ")).", sound: .cardShuffle)]
        case "start":
            started = true
            return [GameEvent("Battle stations! Your turn. Pick a row to fire at.", sound: .sonar)]
        case "back":
            pickedRow = nil
            return [GameEvent("Pick a row.", sound: .deselect)]
        case "random":
            let open = (0..<(Self.size * Self.size)).filter { !shots[seat].contains($0) }
            return fire(at: open.randomElement(using: &rng)!, seat: seat)
        default:
            if actionID.hasPrefix("row:"), let r = Int(actionID.dropFirst(4)) {
                pickedRow = r
                return [GameEvent("Row \(Self.rowName(r)). \(rowSummary(r, by: seat).capitalizedFirst). Pick a column.", sound: .select)]
            }
            if actionID.hasPrefix("col:"), let c = Int(actionID.dropFirst(4)), let r = pickedRow {
                return fire(at: r * Self.size + c, seat: seat)
            }
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
    }

    private func fire(at cell: Int, seat: Int) -> [GameEvent] {
        pickedRow = nil
        shots[seat].insert(cell)
        let name = seats[seat].name
        let target = opponent(seat)
        var events = [GameEvent("\(name) \(verb(name, "fire", "fires")) at \(Self.name(of: cell)).", sound: .cannon)]
        if let hitShip = ship(of: target, at: cell) {
            if isSunk(hitShip, owner: target) {
                let whose = seats[target].isBot ? "their" : "your"
                events.append(GameEvent("Hit! \(name) sank \(whose) \(hitShip.name)!", sound: .sunk))
                if sunkCount(owner: target) == Self.fleet.count {
                    currentSeat = nil
                    events.append(GameEvent("\(seats[target].name)'s whole fleet is sunk. \(name) \(verb(name, "win", "wins"))!",
                                            sound: seats[seat].isBot ? .lose : .win))
                    return events
                }
            } else {
                events.append(GameEvent("Hit!", sound: .hit))
            }
        } else {
            events.append(GameEvent("Miss.", sound: .splash))
        }
        currentSeat = target
        let n = seats[target].name
        events.append(GameEvent(seats[target].isBot ? "\(possessive(n)) turn." : "Your turn. Pick a row to fire at.", sound: .turn))
        return events
    }

    // MARK: Bot

    /// Hunts in a checkerboard until it hits, then works along the ship until it sinks.
    public func botChoice() -> String {
        guard let seat = currentSeat else { return "" }
        if !started { return "start" }
        if botTarget == nil || shots[seat].contains(botTarget!) { botTarget = chooseTarget(seat: seat) }
        let target = botTarget!
        let r = target / Self.size
        if pickedRow != r { return pickedRow == nil ? "row:\(r)" : "back" }
        return "col:\(target % Self.size)"
    }

    private func chooseTarget(seat: Int) -> Int {
        let n = Self.size
        let mine = shots[seat]
        let enemy = opponent(seat)
        let open = (0..<(n * n)).filter { !mine.contains($0) }
        // Hits on ships that are still afloat.
        let liveHits = mine.filter { cell in
            guard let s = ship(of: enemy, at: cell) else { return false }
            return !isSunk(s, owner: enemy)
        }
        func neighbors(_ c: Int) -> [Int] {
            var list: [Int] = []
            if c % n > 0 { list.append(c - 1) }
            if c % n < n - 1 { list.append(c + 1) }
            if c >= n { list.append(c - n) }
            if c < n * (n - 1) { list.append(c + n) }
            return list
        }
        if !liveHits.isEmpty {
            // Two hits in a line: keep going along that line.
            for a in liveHits {
                for b in liveHits where b != a {
                    let step = b - a
                    guard step == 1 || step == n else { continue }
                    var ends: [Int] = []
                    var x = b
                    while liveHits.contains(x) { x += step }
                    if open.contains(x), step == n || x / n == b / n { ends.append(x) }
                    x = a
                    while liveHits.contains(x) { x -= step }
                    if x >= 0, open.contains(x), step == n || x / n == a / n { ends.append(x) }
                    if let e = ends.randomElement(using: &rng) { return e }
                }
            }
            let around = liveHits.flatMap(neighbors).filter { !mine.contains($0) }
            if let pick = around.randomElement(using: &rng) { return pick }
        }
        let checker = open.filter { ($0 / n + $0 % n) % 2 == 0 }
        return (checker.isEmpty ? open : checker).randomElement(using: &rng)!
    }
}

extension String {
    /// "hits at 4" becomes "Hits at 4".
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
