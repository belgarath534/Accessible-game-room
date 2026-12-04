import Foundation

/// Connect Four. Drop pieces into 7 columns. The first to get four in a row, across, up or
/// diagonally, wins.
public final class ConnectFour: TableGame {
    public static let title = "Connect Four"
    public static let summary = "Drop pieces into columns and line up four in a row before your opponent."
    public static let rules = """
    The board has 7 columns and 6 rows. Row 1 is the bottom.
    Take turns dropping one piece into a column. It falls to the lowest empty spot.
    The first to get four of their pieces in a row wins. The row can go across, up and down, or diagonally.
    If the board fills up with no four in a row, it's a draw.
    Each column button says how full it is. Its hint reads the column from the bottom up.
    The game warns you when someone can win on their next move, since sighted players can spot that at a glance.
    Describe table reads the whole board, row by row.
    Before your first move you can turn on Easier opponent.
    With a keyboard: 1 to 7 drop into a column.
    """
    public static let minPlayers = 2
    public static let maxPlayers = 2
    public static let columns = 7
    public static let rows = 6

    public private(set) var seats: [Seat]
    /// Each column from the bottom up: who owns each piece.
    public private(set) var board: [[Int]] = Array(repeating: [], count: 7)
    public private(set) var currentSeat: Int?
    public private(set) var winner: Int?
    public private(set) var easyOpponent = false
    private var rng: SeededRandom

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count == 2)
        self.seats = seats
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
        currentSeat = 0
    }

    public var isOver: Bool { currentSeat == nil }
    public var winners: [Int] { winner.map { [$0] } ?? [] }
    private var moves: Int { board.reduce(0) { $0 + $1.count } }

    private func owner(_ c: Int, _ r: Int) -> Int? { r < board[c].count ? board[c][r] : nil }
    private func pieceName(_ seat: Int) -> String {
        seats[seat].isBot ? "\(seats[seat].name)'s" : "yours"
    }

    /// The four squares of a winning line through the last piece, if there is one.
    private static func line(on board: [[Int]], col c: Int) -> [(Int, Int)]? {
        let r = board[c].count - 1
        let who = board[c][r]
        func at(_ c: Int, _ r: Int) -> Int? {
            guard c >= 0, c < columns, r >= 0, r < board[c].count else { return nil }
            return board[c][r]
        }
        for (dc, dr) in [(1, 0), (0, 1), (1, 1), (1, -1)] {
            var cells = [(c, r)]
            var x = c + dc, y = r + dr
            while at(x, y) == who { cells.append((x, y)); x += dc; y += dr }
            x = c - dc; y = r - dr
            while at(x, y) == who { cells.insert((x, y), at: 0); x -= dc; y -= dr }
            if cells.count >= 4 { return Array(cells.prefix(4)) }
        }
        return nil
    }

    /// Columns where `seat` would win by dropping a piece now.
    private func winningColumns(for seat: Int) -> [Int] {
        (0..<Self.columns).filter { c in
            guard board[c].count < Self.rows else { return false }
            var b = board
            b[c].append(seat)
            return Self.line(on: b, col: c) != nil
        }
    }

    private func describeLine(_ cells: [(Int, Int)]) -> String {
        let a = cells.first!, b = cells.last!
        if a.1 == b.1 { return "across row \(a.1 + 1), from column \(a.0 + 1) to \(b.0 + 1)" }
        if a.0 == b.0 { return "up column \(a.0 + 1), rows \(a.1 + 1) to \(b.1 + 1)" }
        return "diagonally, from column \(a.0 + 1) row \(a.1 + 1) to column \(b.0 + 1) row \(b.1 + 1)"
    }

    private func columnWords(_ c: Int) -> String {
        if board[c].isEmpty { return "empty" }
        return "bottom to top: " + board[c].map(pieceName).joined(separator: ", ")
    }

    /// Warnings a sighted player would see at a glance.
    private func threats(for seat: Int) -> [String] {
        let other = 1 - seat
        var lines: [String] = []
        let mine = winningColumns(for: seat)
        let theirs = winningColumns(for: other)
        if !mine.isEmpty { lines.append("You can win in column \(spokenList(mine.map { String($0 + 1) })).") }
        if !theirs.isEmpty { lines.append("Watch out: \(seats[other].name) can win in column \(spokenList(theirs.map { String($0 + 1) })).") }
        return lines
    }

    // MARK: Words

    public var status: String {
        guard let seat = currentSeat else {
            if let w = winner { return "Game over. \(seats[w].name) \(verb(seats[w].name, "win", "wins"))." }
            return "Game over. It's a draw."
        }
        let name = seats[seat].name
        var parts = ["\(possessive(name)) turn."]
        if !seats[seat].isBot {
            parts.append("Pick a column.")
            parts += threats(for: seat)
        }
        parts.append("\(plural(moves, "piece", "pieces")) on the board.")
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        seats.indices.map { i in
            "\(seats[i].name): \(plural(board.reduce(0) { $0 + $1.filter { $0 == i }.count }, "piece", "pieces"))"
                + (i == currentSeat ? ", playing now" : "")
        }
    }

    public var tableDescription: String {
        var lines = ["Rows, from the bottom:"]
        for r in 0..<Self.rows {
            let cells = (0..<Self.columns).map { c -> String in
                guard let o = owner(c, r) else { return "empty" }
                return pieceName(o)
            }
            if cells.allSatisfy({ $0 == "empty" }) {
                lines.append("Row \(r + 1) and above: empty.")
                break
            }
            lines.append("Row \(r + 1): " + cells.joined(separator: ", ") + ".")
        }
        if let me = seats.firstIndex(where: { !$0.isBot }), currentSeat == me {
            lines += threats(for: me)
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Actions

    public func actions() -> [GameAction] {
        guard let seat = currentSeat else { return [] }
        var list = (0..<Self.columns).map { c in
            let n = board[c].count
            let full = n == Self.rows
            return GameAction(id: "col:\(c)",
                              label: "Column \(c + 1), " + (n == 0 ? "empty" : full ? "full" : plural(n, "piece", "pieces")),
                              hint: full ? "This column is full." : columnWords(c).capitalizedFirst + ". It would land in row \(n + 1).",
                              isEnabled: !full)
        }
        if moves == 0 && !seats[seat].isBot {
            list.append(GameAction(id: "easy", label: "Easier opponent", hint: "The other player looks fewer moves ahead.",
                                   kind: .toggle(isOn: easyOpponent)))
        }
        return list
    }

    @discardableResult
    public func perform(_ actionID: String) -> [GameEvent] {
        guard let seat = currentSeat else { return [GameEvent("The game is over.", sound: .error)] }
        if actionID == "easy", moves == 0 {
            easyOpponent.toggle()
            return [GameEvent(easyOpponent ? "Easier opponent on." : "Easier opponent off.", sound: easyOpponent ? .select : .deselect)]
        }
        guard actionID.hasPrefix("col:"), let c = Int(actionID.dropFirst(4)), (0..<Self.columns).contains(c) else {
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
        guard board[c].count < Self.rows else { return [GameEvent("Column \(c + 1) is full.", sound: .error)] }
        board[c].append(seat)
        let name = seats[seat].name
        var events = [GameEvent("\(name) \(verb(name, "drop", "drops")) a piece in column \(c + 1). It lands in row \(board[c].count).", sound: .chips)]
        if let cells = Self.line(on: board, col: c) {
            winner = seat
            currentSeat = nil
            events.append(GameEvent("Four in a row \(describeLine(cells))! \(name) \(verb(name, "win", "wins"))!",
                                    sound: seats[seat].isBot ? .lose : .win))
            return events
        }
        if moves == Self.columns * Self.rows {
            currentSeat = nil
            events.append(GameEvent("The board is full. It's a draw.", sound: .bust))
            return events
        }
        let next = 1 - seat
        currentSeat = next
        var line = "\(possessive(seats[next].name)) turn."
        if !seats[next].isBot { line += " " + threats(for: next).joined(separator: " ") }
        events.append(GameEvent(line.trimmingCharacters(in: .whitespaces), sound: .turn))
        return events
    }

    // MARK: Bot

    public func botChoice() -> String {
        guard let seat = currentSeat else { return "" }
        let open = (0..<Self.columns).filter { board[$0].count < Self.rows }
        // Always take a win, and always block one.
        if let win = winningColumns(for: seat).first { return "col:\(win)" }
        if let block = winningColumns(for: 1 - seat).first, !(easyOpponent && seats[seat].isBot && Int.random(in: 0..<10, using: &rng) < 3) {
            return "col:\(block)"
        }
        let easy = easyOpponent && seats[seat].isBot
        let depth = easy ? 2 : 6
        var best = Int.min, picks: [Int] = []
        for c in open {
            var b = board
            b[c].append(seat)
            let score = -Self.search(b, last: c, toMove: 1 - seat, depth: depth - 1, alpha: -1_000_000, beta: 1_000_000)
            if score > best { best = score; picks = [c] } else if score == best { picks.append(c) }
        }
        // Early on, vary the opening a little so games aren't all the same.
        if moves < 4, let alt = open.filter({ abs($0 - 3) <= 1 && !picks.contains($0) }).randomElement(using: &rng),
           Int.random(in: 0..<3, using: &rng) == 0 {
            return "col:\(alt)"
        }
        // Among equal moves, prefer the middle.
        let pick = picks.min { abs($0 - 3) < abs($1 - 3) || (abs($0 - 3) == abs($1 - 3) && Bool.random(using: &rng)) } ?? open[0]
        return "col:\(pick)"
    }

    /// Negamax with alpha-beta: how good the board is for `toMove`.
    private static func search(_ b: [[Int]], last: Int, toMove: Int, depth: Int, alpha: Int, beta: Int) -> Int {
        let filled = b.reduce(0) { $0 + $1.count }
        if line(on: b, col: last) != nil { return -100_000 - depth }  // the player who just moved won
        if filled == columns * rows { return 0 }
        if depth == 0 { return evaluate(b, for: toMove) }
        var alpha = alpha
        var best = -1_000_000
        for c in [3, 2, 4, 1, 5, 0, 6] where b[c].count < rows {
            var nb = b
            nb[c].append(toMove)
            let score = -search(nb, last: c, toMove: 1 - toMove, depth: depth - 1, alpha: -beta, beta: -alpha)
            best = max(best, score)
            alpha = max(alpha, score)
            if alpha >= beta { break }
        }
        return best
    }

    /// Counts open lines of two and three, and pieces in the middle column.
    private static func evaluate(_ b: [[Int]], for seat: Int) -> Int {
        func at(_ c: Int, _ r: Int) -> Int { r < b[c].count ? b[c][r] : -1 }
        var score = 0
        for r in 0..<rows where at(3, r) >= 0 { score += at(3, r) == seat ? 3 : -3 }
        for (dc, dr) in [(1, 0), (0, 1), (1, 1), (1, -1)] {
            for c in 0..<columns {
                for r in 0..<rows {
                    let ec = c + 3 * dc, er = r + 3 * dr
                    guard ec >= 0, ec < columns, er >= 0, er < rows else { continue }
                    var mine = 0, theirs = 0
                    for k in 0..<4 {
                        let v = at(c + k * dc, r + k * dr)
                        if v == seat { mine += 1 } else if v >= 0 { theirs += 1 }
                    }
                    if theirs == 0 { score += [0, 1, 5, 50, 0][mine] }
                    if mine == 0 { score -= [0, 1, 5, 60, 0][theirs] }
                }
            }
        }
        return score
    }
}
