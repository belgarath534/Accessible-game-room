import Foundation

/// Chess against a bot, made for learning: every move says what it captures, whether it gives
/// check, and whether your piece could be taken there. Suggest a move tells you a good move.
public final class Chess: TableGame {
    public static let title = "Chess"
    public static let summary = "Checkmate the other king. Made for learning: it suggests moves and warns you about danger."
    public static let rules = """
    The board has 8 columns, called files, named a to h, and 8 rows, called ranks, numbered 1 to 8. White starts on ranks 1 and 2, black on ranks 7 and 8. White moves first.
    Each side has 16 pieces. The king moves one square any way. The queen moves any distance in a straight line or diagonally. Rooks move any distance in straight lines. Bishops move any distance diagonally. Knights jump in an L shape: two squares one way, then one square to the side. They can jump over pieces.
    Pawns move one square forward, or two on their first move. They capture one square diagonally forward. A pawn that reaches the far side becomes a queen, or another piece if you choose.
    Move onto an enemy piece to capture it. Piece values, roughly: pawn 1, knight 3, bishop 3, rook 5, queen 9.
    When a king is attacked, that's check, and it must get out of check right away. If it can't, that's checkmate, and the game is over.
    If the player to move has no legal move but isn't in check, it's stalemate, a draw. The game is also a draw when the same position comes up 3 times, after 50 moves each with no capture or pawn move, or when nobody has enough pieces left to checkmate.
    Castling: once per game, if the king and a rook haven't moved and the squares between are empty, the king moves two squares toward the rook and the rook jumps to the other side of it. The king can't castle out of, through or into check.
    En passant: if a pawn moves two squares and lands beside your pawn, your pawn can capture it as if it had moved one, but only right away.
    How to play here: your pieces that can move are listed. Swipe up or down on a piece to pick a move right away, or double tap it to hear where it can go. Each move tells you what it captures, if it gives check, and if your piece could be taken there.
    Suggest a move tells you what the computer would play. Describe table reads where every piece is.
    """
    public static let minPlayers = 2
    public static let maxPlayers = 2

    public private(set) var seats: [Seat]
    public private(set) var position = ChessPosition.start
    /// Seat 0 plays white unless they chose black.
    public private(set) var seatZeroWhite = true
    /// 0 easy, 1 medium, 2 hard.
    public private(set) var level = 1
    public private(set) var result: String?
    public private(set) var winner: Int?
    public private(set) var moveCount = 0
    private var started = false
    private var picked: Int?
    private var history: [String: Int] = [:]
    private var lastMove: String?
    private var rng: SeededRandom

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count == 2)
        self.seats = seats
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
    }

    public var isOver: Bool { result != nil }
    public var winners: [Int] { winner.map { [$0] } ?? [] }
    public var currentSeat: Int? {
        if isOver { return nil }
        if !started { return 0 }
        return position.whiteToMove == seatZeroWhite ? 0 : 1
    }

    private func seatIsWhite(_ s: Int) -> Bool { (s == 0) == seatZeroWhite }
    private func name(_ s: Int) -> String { seats[s].name }

    static let pieceNames = ["", "pawn", "knight", "bishop", "rook", "queen", "king"]
    static let piecePlurals = ["", "pawns", "knights", "bishops", "rooks", "queens", "king"]
    private func pieceName(_ v: Int) -> String { Self.pieceNames[abs(v)] }
    private func sq(_ i: Int) -> String { ChessPosition.name(i) }

    // MARK: Describing moves

    /// "Knight to f3, takes the pawn, check", for the player about to move.
    private func moveWords(_ m: ChessMove, from p: ChessPosition, warn: Bool) -> String {
        let v = p.board[m.from]
        var text: String
        if abs(v) == 6 && abs(m.to - m.from) == 2 {
            text = m.to > m.from ? "Castle king side" : "Castle queen side"
        } else {
            text = "\(pieceName(v).capitalizedFirst) to \(sq(m.to))"
            let victim = p.board[m.to]
            if victim != 0 { text += ", takes the \(pieceName(victim))" }
            else if abs(v) == 1 && m.to == p.enPassant { text += ", takes the pawn en passant" }
            if m.promotion != 0 { text += ", becomes a \(Self.pieceNames[m.promotion])" }
        }
        let n = ChessRules.make(p, m)
        if ChessRules.legalMoves(n).isEmpty {
            text += ChessRules.inCheck(n, white: n.whiteToMove) ? ", checkmate!" : ", stalemate"
            return text
        }
        if ChessRules.inCheck(n, white: n.whiteToMove) { text += ", check" }
        if warn {
            let white = p.whiteToMove
            if ChessRules.attacked(n, m.to, byWhite: !white) {
                let mover = n.board[m.to]
                let defended = ChessRules.attacked(defenderView(n, m.to), m.to, byWhite: white)
                if !defended || abs(mover) >= 4 || (abs(mover) >= 2 && cheapestAttacker(n, m.to, byWhite: !white) < ChessRules.values[abs(mover)]) {
                    text += ", but it can be taken there"
                }
            }
            // A piece that was safe and is left hanging by this move.
            if let left = hanging(after: n, white: white), left != m.to {
                text += ", leaves your \(pieceName(n.board[left])) on \(sq(left)) open"
            }
        }
        return text
    }

    /// The same position with the piece on `sq` removed, so we can ask whether its own side guards that square.
    private func defenderView(_ p: ChessPosition, _ square: Int) -> ChessPosition {
        var c = p
        c.board[square] = 0
        return c
    }

    private func cheapestAttacker(_ p: ChessPosition, _ square: Int, byWhite: Bool) -> Int {
        var c = p
        c.whiteToMove = byWhite
        let attackers = ChessRules.pseudoMoves(c).filter { $0.to == square }.map { ChessRules.values[abs(c.board[$0.from])] }
        return attackers.min() ?? 10_000
    }

    /// A valuable piece (knight or better) of `white` that is attacked and not defended.
    private func hanging(after p: ChessPosition, white: Bool) -> Int? {
        let s = white ? 1 : -1
        return (0..<64).first { i in
            let v = p.board[i]
            return v * s >= 2 && v * s <= 5 && ChessRules.attacked(p, i, byWhite: !white) &&
                !ChessRules.attacked(defenderView(p, i), i, byWhite: white)
        }
    }

    /// What happened, said for everyone: "Ava moves knight from g8 to f6."
    private func playedWords(_ m: ChessMove, by s: Int, in p: ChessPosition) -> String {
        let n = name(s)
        let v = p.board[m.from]
        if abs(v) == 6 && abs(m.to - m.from) == 2 {
            return "\(n) \(verb(n, "castle", "castles")) \(m.to > m.from ? "king side" : "queen side")"
        }
        var text = "\(n) \(verb(n, "move", "moves")) \(pieceName(v)) from \(sq(m.from)) to \(sq(m.to))"
        let victim = p.board[m.to]
        if victim != 0 { text += ", taking the \(pieceName(victim))" }
        else if abs(v) == 1 && m.to == p.enPassant { text += ", taking the pawn en passant" }
        if m.promotion != 0 { text += ". The pawn becomes a \(Self.pieceNames[m.promotion])" }
        return text
    }

    // MARK: Words

    private func material(_ white: Bool) -> Int {
        let s = white ? 1 : -1
        return position.board.filter { $0 * s > 0 && abs($0) != 6 }.reduce(0) { $0 + [0, 1, 3, 3, 5, 9, 0][abs($1)] }
    }

    public var status: String {
        if let result { return "Game over. \(result)" }
        if !started {
            return "Chess against \(name(1)). Choose easy, medium or hard, then start as white or black. White moves first."
        }
        let s = currentSeat!
        var parts: [String] = []
        if let lastMove { parts.append(lastMove + ".") }
        let n = name(s)
        parts.append("\(possessive(n)) move, playing \(seatIsWhite(s) ? "white" : "black").")
        if ChessRules.inCheck(position, white: position.whiteToMove) { parts.append("\(n == "You" ? "You're" : "\(n) is") in check!") }
        if let p = picked { parts.append("Picked the \(pieceName(position.board[p])) on \(sq(p)).") }
        let me = seatIsWhite(0)
        let diff = material(me) - material(!me)
        if diff != 0 { parts.append(diff > 0 ? "You're ahead by \(plural(diff, "point", "points"))." : "You're behind by \(plural(-diff, "point", "points")).") }
        return parts.joined(separator: " ")
    }

    public var scoreboard: [String] {
        (0..<2).map { s in
            let white = seatIsWhite(s)
            return "\(name(s)): \(white ? "white" : "black"), \(plural(material(white), "point", "points")) of material" + (s == currentSeat ? ", to move" : "")
        }
    }

    public var tableDescription: String {
        var lines: [String] = []
        for white in [true, false] {
            let s = white ? 1 : -1
            let owner = seatIsWhite(0) == white ? "Your" : "\(possessive(name(1)))"
            var groups: [String] = []
            for kind in [6, 5, 4, 3, 2, 1] {
                let squares = (0..<64).filter { position.board[$0] == s * kind }.map(sq)
                guard !squares.isEmpty else { continue }
                groups.append("\(squares.count == 1 ? Self.pieceNames[kind] : Self.piecePlurals[kind]) \(spokenList(squares))")
            }
            lines.append("\(owner) pieces, \(white ? "white" : "black"): " + groups.joined(separator: "; ") + ".")
        }
        if let lastMove { lines.append("Last move: \(lastMove).") }
        lines.append("Move \(moveCount / 2 + 1).")
        return lines.joined(separator: "\n")
    }

    // MARK: Actions

    private var legal: [ChessMove] { ChessRules.legalMoves(position) }

    public func actions() -> [GameAction] {
        guard currentSeat != nil else { return [] }
        if !started {
            let levels = ["Easy", "Medium", "Hard"]
            var list = levels.indices.map { i in
                GameAction(id: "level:\(i)", label: "\(levels[i]) opponent",
                           hint: ["Makes mistakes. Good for learning.", "Looks a couple of moves ahead.", "Looks three moves ahead, plus every capture."][i],
                           kind: .toggle(isOn: level == i))
            }
            list.append(GameAction(id: "start:white", label: "Start as white", hint: "You move first."))
            list.append(GameAction(id: "start:black", label: "Start as black", hint: "\(name(1)) moves first."))
            return list
        }
        let moves = legal
        if let p = picked {
            var list = moves.filter { $0.from == p }.map { m in
                GameAction(id: m.id, label: moveWords(m, from: position, warn: true))
            }
            list.append(GameAction(id: "back", label: "Pick another piece"))
            return list
        }
        let froms = Array(Set(moves.map(\.from))).sorted { a, b in
            let ka = abs(position.board[a]), kb = abs(position.board[b])
            return ka != kb ? ka > kb : a < b
        }
        var list = froms.map { from -> GameAction in
            let mine = moves.filter { $0.from == from }
            let label = "\(pieceName(position.board[from]).capitalizedFirst) on \(sq(from))"
            let targets = spokenList(Array(Set(mine.map { sq($0.to) })).sorted())
            return GameAction(id: "pick:\(from)", label: label,
                              hint: "\(plural(Set(mine.map(\.to)).count, "move", "moves")): \(targets).",
                              subactions: mine.map { GameAction(id: $0.id, label: moveWords($0, from: position, warn: true)) })
        }
        list.append(GameAction(id: "hint", label: "Suggest a move", hint: "Tells you what the computer would play. It doesn't move for you."))
        return list
    }

    @discardableResult
    public func perform(_ actionID: String) -> [GameEvent] {
        guard let s = currentSeat else { return [GameEvent("The game is over.", sound: .error)] }
        let parts = actionID.split(separator: ":")
        if !started {
            if parts.first == "level", let l = Int(parts.last ?? ""), (0...2).contains(l) {
                level = l
                return [GameEvent("\(["Easy", "Medium", "Hard"][l]) opponent.", sound: .select)]
            }
            if parts.first == "start" {
                seatZeroWhite = parts.last == "white"
                started = true
                history[position.key, default: 0] += 1
                let line = seatZeroWhite ? "You play white. You move first." : "You play black. \(name(1)) moves first."
                return [GameEvent("\(line) Describe table reads where every piece is.", sound: .cardShuffle)]
            }
            return [GameEvent("Choose a level, then start.", sound: .error)]
        }
        if actionID == "back" { picked = nil; return [GameEvent("Pick a piece.", sound: .deselect)] }
        if actionID == "hint" {
            guard let m = ChessRules.bestMove(position, depth: 2, noise: 0, rng: &rng) else { return [] }
            return [GameEvent("Try this: \(moveWords(m, from: position, warn: false)). It's the \(pieceName(position.board[m.from])) on \(sq(m.from)).", sound: .select)]
        }
        if parts.first == "pick", let from = Int(parts.last ?? ""), legal.contains(where: { $0.from == from }) {
            picked = from
            let count = Set(legal.filter { $0.from == from }.map(\.to)).count
            return [GameEvent("\(pieceName(position.board[from]).capitalizedFirst) on \(sq(from)). \(plural(count, "move", "moves")).", sound: .select)]
        }
        guard parts.first == "move", parts.count == 4, let from = Int(parts[1]), let to = Int(parts[2]), let promo = Int(parts[3]) else {
            return [GameEvent("You can't do that right now.", sound: .error)]
        }
        let m = ChessMove(from: from, to: to, promotion: promo)
        guard legal.contains(m) else { return [GameEvent("That move isn't allowed.", sound: .error)] }
        let before = position
        let words = playedWords(m, by: s, in: before)
        let captured = before.board[to] != 0 || (abs(before.board[from]) == 1 && to == before.enPassant)
        position = ChessRules.make(before, m)
        picked = nil
        moveCount += 1
        history[position.key, default: 0] += 1
        lastMove = words
        var events = [GameEvent(words + ".", sound: captured ? .capture : .piece)]
        let replies = ChessRules.legalMoves(position)
        let check = ChessRules.inCheck(position, white: position.whiteToMove)
        let other = 1 - s
        if replies.isEmpty {
            if check {
                winner = s
                result = "Checkmate! \(name(s)) \(verb(name(s), "win", "wins"))."
                events.append(GameEvent(result!, sound: seats[s].isBot ? .lose : .win))
            } else {
                result = "Stalemate. \(name(other)) can't move but isn't in check. It's a draw."
                events.append(GameEvent(result!, sound: .bust))
            }
            return events
        }
        if history[position.key, default: 0] >= 3 { result = "The same position came up 3 times. It's a draw." }
        else if position.halfmoves >= 100 { result = "50 moves each with no capture or pawn move. It's a draw." }
        else if ChessRules.insufficientMaterial(position) { result = "Nobody has enough pieces left to checkmate. It's a draw." }
        if let result {
            events.append(GameEvent(result, sound: .bust))
            return events
        }
        if check { events.append(GameEvent("Check!", sound: .error)) }
        if !seats[other].isBot {
            var line = "Your move."
            if check { line = "You're in check. Get your king out of danger." }
            else if let h = hanging(after: position, white: position.whiteToMove) {
                line += " Watch out: your \(pieceName(position.board[h])) on \(sq(h)) can be taken."
            }
            events.append(GameEvent(line, sound: .turn))
        }
        return events
    }

    // MARK: Bot

    public func botChoice() -> String {
        guard currentSeat != nil else { return "" }
        if !started { return "start:white" }
        if picked != nil { return "back" }
        let (depth, noise) = [(1, 120), (2, 15), (3, 0)][level]
        let seen = Set(history.filter { $0.value >= 1 }.keys)
        guard let m = ChessRules.bestMove(position, depth: depth, noise: noise, avoid: seen, rng: &rng) else { return "" }
        return m.id
    }
}
