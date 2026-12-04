import Foundation

/// The rules of chess: the board, legal moves, check, and a small search for the bot.
/// Squares are 0 to 63: a1 is 0, b1 is 1, h1 is 7, a2 is 8, h8 is 63.
/// Pieces are numbers: 1 pawn, 2 knight, 3 bishop, 4 rook, 5 queen, 6 king.
/// White pieces are positive, black negative, 0 is empty.
public struct ChessPosition: Equatable, Sendable {
    public var board: [Int]
    public var whiteToMove = true
    /// White king side, white queen side, black king side, black queen side.
    public var castling = [true, true, true, true]
    /// The square a pawn skipped over last move, where it can be taken en passant.
    public var enPassant: Int?
    /// Moves since the last capture or pawn move (for the 50 move rule).
    public var halfmoves = 0

    public static let start = ChessPosition(fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")!

    /// Reads a position in the standard FEN text form (used by the tests).
    public init?(fen: String) {
        let parts = fen.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        board = Array(repeating: 0, count: 64)
        let rows = parts[0].split(separator: "/")
        guard rows.count == 8 else { return nil }
        for (i, row) in rows.enumerated() {
            let rank = 7 - i
            var file = 0
            for ch in row {
                if let n = ch.wholeNumberValue { file += n; continue }
                guard let kind = "pnbrqk".firstIndex(of: Character(ch.lowercased())), file < 8 else { return nil }
                let piece = "pnbrqk".distance(from: "pnbrqk".startIndex, to: kind) + 1
                board[rank * 8 + file] = ch.isUppercase ? piece : -piece
                file += 1
            }
        }
        whiteToMove = parts[1] == "w"
        let c = parts.count > 2 ? String(parts[2]) : "-"
        castling = [c.contains("K"), c.contains("Q"), c.contains("k"), c.contains("q")]
        if parts.count > 3, parts[3] != "-", let sq = ChessPosition.square(String(parts[3])) { enPassant = sq }
        if parts.count > 4 { halfmoves = Int(parts[4]) ?? 0 }
    }

    public static func square(_ name: String) -> Int? {
        let chars = Array(name)
        guard chars.count == 2, let f = "abcdefgh".firstIndex(of: chars[0]), let r = chars[1].wholeNumberValue, (1...8).contains(r) else { return nil }
        return (r - 1) * 8 + "abcdefgh".distance(from: "abcdefgh".startIndex, to: f)
    }

    public static func name(_ sq: Int) -> String {
        "\(Array("abcdefgh")[sq % 8])\(sq / 8 + 1)"
    }

    /// Key for spotting a repeated position.
    var key: String {
        board.map(String.init).joined(separator: ",") + (whiteToMove ? "w" : "b") + castling.map { $0 ? "1" : "0" }.joined() + "\(enPassant ?? -1)"
    }
}

public struct ChessMove: Equatable, Hashable, Sendable {
    public var from: Int
    public var to: Int
    /// The piece a pawn becomes on the last rank (2 to 5), or 0.
    public var promotion = 0

    public var id: String { "move:\(from):\(to):\(promotion)" }
}

public enum ChessRules {
    static let knightSteps = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
    static let kingSteps = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
    static let rookDirs = [(1, 0), (-1, 0), (0, 1), (0, -1)]
    static let bishopDirs = [(1, 1), (1, -1), (-1, 1), (-1, -1)]

    @inline(__always) static func step(_ sq: Int, _ df: Int, _ dr: Int) -> Int? {
        let f = sq % 8 + df, r = sq / 8 + dr
        return (f >= 0 && f < 8 && r >= 0 && r < 8) ? r * 8 + f : nil
    }

    /// Is `sq` attacked by the side `byWhite`?
    static func attacked(_ p: ChessPosition, _ sq: Int, byWhite: Bool) -> Bool {
        let s = byWhite ? 1 : -1
        // Pawns attack diagonally forward, so look backward from the square.
        for df in [-1, 1] {
            if let t = step(sq, df, -s), p.board[t] == s * 1 { return true }
        }
        for (df, dr) in knightSteps {
            if let t = step(sq, df, dr), p.board[t] == s * 2 { return true }
        }
        for (df, dr) in kingSteps {
            if let t = step(sq, df, dr), p.board[t] == s * 6 { return true }
        }
        for (df, dr) in rookDirs {
            var t = step(sq, df, dr)
            while let x = t {
                let v = p.board[x]
                if v != 0 { if v == s * 4 || v == s * 5 { return true }; break }
                t = step(x, df, dr)
            }
        }
        for (df, dr) in bishopDirs {
            var t = step(sq, df, dr)
            while let x = t {
                let v = p.board[x]
                if v != 0 { if v == s * 3 || v == s * 5 { return true }; break }
                t = step(x, df, dr)
            }
        }
        return false
    }

    static func kingSquare(_ p: ChessPosition, white: Bool) -> Int {
        p.board.firstIndex(of: white ? 6 : -6) ?? 0
    }

    static func inCheck(_ p: ChessPosition, white: Bool) -> Bool {
        attacked(p, kingSquare(p, white: white), byWhite: !white)
    }

    /// Moves that follow how the pieces move, before checking whether they leave the king in check.
    static func pseudoMoves(_ p: ChessPosition) -> [ChessMove] {
        var moves: [ChessMove] = []
        moves.reserveCapacity(48)
        let s = p.whiteToMove ? 1 : -1
        for from in 0..<64 {
            let v = p.board[from]
            guard v * s > 0 else { continue }
            switch abs(v) {
            case 1:
                let lastRank = p.whiteToMove ? 7 : 0
                func add(_ to: Int) {
                    if to / 8 == lastRank {
                        for promo in [5, 4, 3, 2] { moves.append(ChessMove(from: from, to: to, promotion: promo)) }
                    } else {
                        moves.append(ChessMove(from: from, to: to))
                    }
                }
                if let one = step(from, 0, s), p.board[one] == 0 {
                    add(one)
                    let startRank = p.whiteToMove ? 1 : 6
                    if from / 8 == startRank, let two = step(one, 0, s), p.board[two] == 0 { add(two) }
                }
                for df in [-1, 1] {
                    if let t = step(from, df, s), p.board[t] * s < 0 || t == p.enPassant { add(t) }
                }
            case 2:
                for (df, dr) in knightSteps {
                    if let t = step(from, df, dr), p.board[t] * s <= 0 { moves.append(ChessMove(from: from, to: t)) }
                }
            case 6:
                for (df, dr) in kingSteps {
                    if let t = step(from, df, dr), p.board[t] * s <= 0 { moves.append(ChessMove(from: from, to: t)) }
                }
                let home = p.whiteToMove ? 4 : 60
                if from == home && !attacked(p, home, byWhite: !p.whiteToMove) {
                    let (k, q) = p.whiteToMove ? (0, 1) : (2, 3)
                    if p.castling[k], p.board[home + 1] == 0, p.board[home + 2] == 0, p.board[home + 3] == s * 4,
                       !attacked(p, home + 1, byWhite: !p.whiteToMove) {
                        moves.append(ChessMove(from: home, to: home + 2))
                    }
                    if p.castling[q], p.board[home - 1] == 0, p.board[home - 2] == 0, p.board[home - 3] == 0, p.board[home - 4] == s * 4,
                       !attacked(p, home - 1, byWhite: !p.whiteToMove) {
                        moves.append(ChessMove(from: home, to: home - 2))
                    }
                }
            default:
                let dirs = abs(v) == 3 ? bishopDirs : abs(v) == 4 ? rookDirs : rookDirs + bishopDirs
                for (df, dr) in dirs {
                    var t = step(from, df, dr)
                    while let x = t {
                        let w = p.board[x]
                        if w * s > 0 { break }
                        moves.append(ChessMove(from: from, to: x))
                        if w != 0 { break }
                        t = step(x, df, dr)
                    }
                }
            }
        }
        return moves
    }

    static func make(_ p: ChessPosition, _ m: ChessMove) -> ChessPosition {
        var n = p
        let v = p.board[m.from]
        let s = v > 0 ? 1 : -1
        let captured = p.board[m.to]
        n.board[m.from] = 0
        n.board[m.to] = m.promotion != 0 ? s * m.promotion : v
        n.enPassant = nil
        if abs(v) == 1 {
            if m.to == p.enPassant && captured == 0 { n.board[m.to - 8 * s] = 0 }
            if abs(m.to - m.from) == 16 { n.enPassant = (m.from + m.to) / 2 }
        }
        if abs(v) == 6 && abs(m.to - m.from) == 2 {
            // Castling: move the rook too.
            if m.to > m.from { n.board[m.from + 1] = n.board[m.from + 3]; n.board[m.from + 3] = 0 }
            else { n.board[m.from - 1] = n.board[m.from - 4]; n.board[m.from - 4] = 0 }
        }
        for sq in [m.from, m.to] {
            switch sq {
            case 4: n.castling[0] = false; n.castling[1] = false
            case 60: n.castling[2] = false; n.castling[3] = false
            case 7: n.castling[0] = false
            case 0: n.castling[1] = false
            case 63: n.castling[2] = false
            case 56: n.castling[3] = false
            default: break
            }
        }
        n.halfmoves = (abs(v) == 1 || captured != 0) ? 0 : p.halfmoves + 1
        n.whiteToMove.toggle()
        return n
    }

    public static func legalMoves(_ p: ChessPosition) -> [ChessMove] {
        pseudoMoves(p).filter { !inCheck(make(p, $0), white: p.whiteToMove) }
    }

    /// Counts positions to a depth: the standard way to check a move generator.
    public static func perft(_ p: ChessPosition, _ depth: Int) -> Int {
        if depth == 0 { return 1 }
        let moves = legalMoves(p)
        if depth == 1 { return moves.count }
        return moves.reduce(0) { $0 + perft(make(p, $1), depth - 1) }
    }

    /// Not enough pieces left for anyone to checkmate.
    static func insufficientMaterial(_ p: ChessPosition) -> Bool {
        let pieces = p.board.filter { $0 != 0 && abs($0) != 6 }
        if pieces.isEmpty { return true }
        if pieces.count == 1 && (abs(pieces[0]) == 2 || abs(pieces[0]) == 3) { return true }
        return false
    }

    // MARK: Search

    static let values = [0, 100, 320, 330, 500, 900, 0]

    /// Score for the side to move: material, plus a little for good squares.
    static func evaluate(_ p: ChessPosition) -> Int {
        var score = 0
        var material = 0
        for sq in 0..<64 {
            let v = p.board[sq]
            guard v != 0 else { continue }
            let kind = abs(v), white = v > 0
            let f = sq % 8, r = sq / 8
            let rel = white ? r : 7 - r
            let center = 6 - (abs(2 * f - 7) + abs(2 * r - 7)) / 2   // 0 at the corners, 6 in the middle
            var value = values[kind]
            if kind != 6 { material += values[kind] }
            switch kind {
            case 1: value += rel * 8 + (f >= 2 && f <= 5 ? rel * 3 : 0)
            case 2: value += center * 6
            case 3: value += center * 4
            case 4: value += rel == 6 ? 20 : 0
            case 5: value += center * 2
            default: break
            }
            score += white ? value : -value
        }
        // Kings: hide in the corner early on, come to the middle in the endgame.
        for white in [true, false] {
            let k = kingSquare(p, white: white)
            let f = k % 8, rel = white ? k / 8 : 7 - k / 8
            let center = 6 - (abs(2 * f - 7) + abs(2 * (k / 8) - 7)) / 2
            let bonus = material > 2600 ? ((f <= 2 || f >= 6) && rel == 0 ? 25 : -rel * 10) : center * 5
            score += white ? bonus : -bonus
        }
        return p.whiteToMove ? score : -score
    }

    static func ordered(_ p: ChessPosition, _ moves: [ChessMove]) -> [ChessMove] {
        moves.sorted { a, b in
            func rank(_ m: ChessMove) -> Int {
                let victim = abs(p.board[m.to])
                return (victim > 0 ? 10 * values[victim] - values[abs(p.board[m.from])] / 10 : 0) + m.promotion * 1000
            }
            return rank(a) > rank(b)
        }
    }

    static func quiesce(_ p: ChessPosition, _ alpha: Int, _ beta: Int, _ depth: Int) -> Int {
        let stand = evaluate(p)
        if depth == 0 || stand >= beta { return stand }
        var alpha = max(alpha, stand)
        let captures = pseudoMoves(p).filter { p.board[$0.to] != 0 || $0.promotion == 5 }
        for m in ordered(p, captures) {
            let n = make(p, m)
            if inCheck(n, white: p.whiteToMove) { continue }
            let score = -quiesce(n, -beta, -alpha, depth - 1)
            if score >= beta { return score }
            alpha = max(alpha, score)
        }
        return alpha
    }

    static func search(_ p: ChessPosition, _ depth: Int, _ alpha: Int, _ beta: Int, ply: Int) -> Int {
        if depth == 0 { return quiesce(p, alpha, beta, 4) }
        if p.halfmoves >= 100 { return 0 }
        var alpha = alpha
        var any = false
        var best = -1_000_000
        for m in ordered(p, pseudoMoves(p)) {
            let n = make(p, m)
            if inCheck(n, white: p.whiteToMove) { continue }
            any = true
            let score = -search(n, depth - 1, -beta, -alpha, ply: ply + 1)
            best = max(best, score)
            alpha = max(alpha, score)
            if alpha >= beta { break }
        }
        if !any { return inCheck(p, white: p.whiteToMove) ? -100_000 + ply : 0 }
        return best
    }

    /// The best move by a search `depth` moves deep. `noise` adds randomness so easy bots make mistakes.
    public static func bestMove(_ p: ChessPosition, depth: Int, noise: Int, avoid: Set<String> = [], rng: inout SeededRandom) -> ChessMove? {
        let moves = ordered(p, legalMoves(p))
        guard !moves.isEmpty else { return nil }
        var best: ChessMove?
        var bestScore = Int.min
        for m in moves {
            let n = make(p, m)
            var score = -search(n, depth - 1, -1_000_000, 1_000_000, ply: 1)
            // Don't walk into a repeated position when ahead.
            if avoid.contains(n.key) && score > 0 { score -= 50 }
            if noise > 0 { score += Int.random(in: -noise...noise, using: &rng) }
            if score > bestScore { bestScore = score; best = m }
        }
        return best
    }
}
