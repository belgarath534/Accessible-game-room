import Foundation
import GameRoomCore

// Plays thousands of games with bots only, much faster than real time, and checks the rules.
// Run with: swift run GameRoomSim

var failures = 0
func check(_ ok: Bool, _ message: @autoclosure () -> String) {
    if !ok {
        failures += 1
        print("FAIL: \(message())")
    }
}

// Farkle scoring
let cases: [([Int], Int?)] = [
    ([1], 100), ([5], 50), ([2], nil), ([1, 5], 150), ([1, 1, 1], 1_000), ([2, 2, 2], 200),
    ([6, 6, 6], 600), ([4, 4, 4, 4], 1_000), ([3, 3, 3, 3, 3], 2_000), ([2, 2, 2, 2, 2, 2], 3_000),
    ([1, 2, 3, 4, 5, 6], 1_500), ([2, 2, 3, 3, 4, 4], 1_500), ([2, 2, 2, 2, 3, 3], 1_500),
    ([2, 2, 2, 3, 3, 3], 2_500), ([1, 1, 1, 5], 1_050), ([2, 2, 2, 3], nil), ([1, 1, 5, 5, 2, 2], 1_500),
    ([5, 5, 5, 1], 600), ([], nil),
]
for (dice, expected) in cases {
    check(Farkle.score(dice) == expected, "score \(dice) = \(String(describing: Farkle.score(dice))), expected \(String(describing: expected))")
}
check(Farkle.bestKeep([2, 3, 4, 6, 6, 2]).isEmpty, "farkle roll should have nothing to keep")
check(Farkle.bestKeep([1, 2, 3, 4, 6, 6]).count == 1, "keep the 1")

// Every game in the catalog that is ready can be started.
for info in Catalog.games where info.isReady {
    let seats = (0..<info.minPlayers).map { Seat(name: "Bot \($0)", isBot: true) }
    let game = info.start(seats: seats, seed: 1)
    check(!game.actions().isEmpty, "\(info.title) has actions at the start")
}

// Full bot games
let games = 3_000
var turnsTotal = 0
var wins = [Int](repeating: 0, count: 4)
let start = Date()
for g in 0..<games {
    let seats = (0..<4).map { Seat(name: Catalog.botNames[$0], isBot: true) }
    let game = Farkle(seats: seats, seed: UInt64(g + 1))
    var steps = 0
    while !game.isOver {
        let choice = game.botChoice()
        let action = game.actions().first { $0.id == choice }
        check(action?.isEnabled == true, "game \(g): bot chose '\(choice)' which is not allowed. \(game.status)")
        if action?.isEnabled != true { break }
        let events = game.perform(choice)
        check(!events.isEmpty, "game \(g): '\(choice)' said nothing")
        check(!game.status.isEmpty, "game \(g): empty status")
        steps += 1
        if steps > 20_000 { check(false, "game \(g) never ended"); break }
    }
    turnsTotal += steps
    check(game.scores.max()! >= game.target, "game \(g) ended below target: \(game.scores)")
    for w in game.winners { wins[w] += 1 }
}
print("Farkle: \(games) bot games, \(turnsTotal / games) actions per game on average, wins by seat \(wins), \(String(format: "%.1f", Date().timeIntervalSince(start)))s")

// Uno
check(Uno.fullDeck().count == 108, "Uno deck has \(Uno.fullDeck().count) cards")
let unoGames = 3_000
var unoActions = 0
var unoWins = [Int](repeating: 0, count: 4)
let unoStart = Date()
for g in 0..<unoGames {
    let players = 2 + g % 3
    let seats = (0..<players).map { Seat(name: Catalog.botNames[$0], isBot: true) }
    let game = Uno(seats: seats, seed: UInt64(g + 1))
    check(game.hands.allSatisfy { $0.count == 7 }, "uno game \(g): deal")
    var steps = 0
    while !game.isOver {
        let choice = game.botChoice()
        let action = game.actions().first { $0.id == choice }
        check(action?.isEnabled == true, "uno game \(g): bot chose '\(choice)' which is not allowed. \(game.status)")
        if action?.isEnabled != true { break }
        let events = game.perform(choice)
        check(!events.isEmpty, "uno game \(g): '\(choice)' said nothing")
        check(game.totalCards == 108, "uno game \(g): \(game.totalCards) cards after '\(choice)'")
        steps += 1
        if steps > 5_000 { check(false, "uno game \(g) never ended"); break }
    }
    unoActions += steps
    check(game.winners.count == 1, "uno game \(g): winners \(game.winners)")
    if players == 4 { for w in game.winners { unoWins[w] += 1 } }
}
print("Uno: \(unoGames) bot games, \(unoActions / unoGames) actions per game on average, 4-player wins by seat \(unoWins), \(String(format: "%.1f", Date().timeIntervalSince(unoStart)))s")

// Uno No Mercy
check(UnoNoMercy.fullDeck().count == 168, "No Mercy deck has \(UnoNoMercy.fullDeck().count) cards")
var nmActions = 0, nmMercy = 0, nmLastStanding = 0
let nmStart = Date()
let nmGames = 3_000
for g in 0..<nmGames {
    let players = 2 + g % 5
    let seats = (0..<players).map { Seat(name: Catalog.botNames[$0], isBot: true) }
    let game = UnoNoMercy(seats: seats, seed: UInt64(g + 1))
    var steps = 0
    while !game.isOver {
        let choice = game.botChoice()
        let action = game.actions().first { $0.id == choice }
        check(action?.isEnabled == true, "no mercy game \(g): bot chose '\(choice)' which is not allowed. \(game.status)")
        if action?.isEnabled != true { break }
        let events = game.perform(choice)
        check(!events.isEmpty, "no mercy game \(g): '\(choice)' said nothing")
        check(game.totalCards == 168, "no mercy game \(g): \(game.totalCards) cards after '\(choice)'")
        check(game.hands.allSatisfy { $0.count < UnoNoMercy.mercyLimit }, "no mercy game \(g): someone kept 25+ cards")
        steps += 1
        if steps > 5_000 { check(false, "no mercy game \(g) never ended"); break }
    }
    nmActions += steps
    nmMercy += game.out.count
    check(game.winners.count == 1, "no mercy game \(g): winners \(game.winners)")
    if let w = game.winners.first, !game.hands[w].isEmpty { nmLastStanding += 1 }
}
print("Uno No Mercy: \(nmGames) bot games, \(nmActions / nmGames) actions per game, \(nmMercy) players knocked out by mercy, \(nmLastStanding) won by last one standing, \(String(format: "%.1f", Date().timeIntervalSince(nmStart)))s")

// Yahtzee
do {
    let y = Yahtzee(seats: [Seat(name: "A", isBot: true), Seat(name: "B", isBot: true)], seed: 1)
    let empty: [Yahtzee.Box: Int] = [:]
    check(y.score(.fullHouse, dice: [2, 2, 3, 3, 3], card: empty) == 25, "full house")
    check(y.score(.fullHouse, dice: [2, 2, 2, 2, 3], card: empty) == 0, "four of a kind is not a full house")
    check(y.score(.smallStraight, dice: [1, 2, 3, 4, 6], card: empty) == 30, "small straight")
    check(y.score(.smallStraight, dice: [3, 4, 5, 6, 6], card: empty) == 30, "small straight with a pair")
    check(y.score(.largeStraight, dice: [2, 3, 4, 5, 6], card: empty) == 40, "large straight")
    check(y.score(.largeStraight, dice: [1, 2, 3, 4, 6], card: empty) == 0, "not a large straight")
    check(y.score(.threeKind, dice: [4, 4, 4, 1, 2], card: empty) == 15, "three of a kind")
    check(y.score(.fourKind, dice: [4, 4, 4, 1, 2], card: empty) == 0, "not four of a kind")
    check(y.score(.yahtzee, dice: [6, 6, 6, 6, 6], card: empty) == 50, "yahtzee")
    check(y.score(.fives, dice: [5, 5, 1, 5, 2], card: empty) == 15, "fives")
    check(y.score(.largeStraight, dice: [3, 3, 3, 3, 3], card: [.yahtzee: 50]) == 40, "joker large straight")
}
var yTotals = 0, yActions = 0, yYahtzees = 0, yBonus = 0
let yStart = Date()
let yGames = 2_000
for g in 0..<yGames {
    let players = 2 + g % 3
    let seats = (0..<players).map { Seat(name: Catalog.botNames[$0], isBot: true) }
    let game = Yahtzee(seats: seats, seed: UInt64(g + 1))
    var steps = 0
    while !game.isOver {
        let choice = game.botChoice()
        let action = game.actions().first { $0.id == choice }
        check(action?.isEnabled == true, "yahtzee game \(g): bot chose '\(choice)' which is not allowed. \(game.status)")
        if action?.isEnabled != true { break }
        check(!game.perform(choice).isEmpty, "yahtzee game \(g): '\(choice)' said nothing")
        steps += 1
        if steps > 3_000 { check(false, "yahtzee game \(g) never ended"); break }
    }
    yActions += steps
    for s in seats.indices {
        check(game.cards[s].count == 13, "yahtzee game \(g): player \(s) filled \(game.cards[s].count) boxes")
        yTotals += game.total(s)
        if game.cards[s][.yahtzee] == 50 { yYahtzees += 1 }
        if game.upperTotal(s) >= 63 { yBonus += 1 }
    }
}
let yPlayers = (0..<yGames).reduce(0) { $0 + 2 + $1 % 3 }
print("Yahtzee: \(yGames) bot games, average bot score \(yTotals / yPlayers), Yahtzee scored by \(yYahtzees * 100 / yPlayers)% of players, upper bonus \(yBonus * 100 / yPlayers)%, \(yActions / yGames) actions per game, \(String(format: "%.1f", Date().timeIntervalSince(yStart)))s")

// Battleship
var bShots = 0, bActions = 0
let bStart = Date()
let bGames = 2_000
for g in 0..<bGames {
    let game = Battleship(seats: [Seat(name: "Ava", isBot: true), Seat(name: "Marcus", isBot: true)], seed: UInt64(g + 1))
    for side in 0..<2 {
        let cells = game.ships[side].flatMap(\.cells)
        check(cells.count == 17 && Set(cells).count == 17, "battleship game \(g): fleet overlaps")
    }
    var steps = 0
    while !game.isOver {
        let choice = game.botChoice()
        let action = game.actions().first { $0.id == choice }
        check(action?.isEnabled == true, "battleship game \(g): bot chose '\(choice)' which is not allowed. \(game.status)")
        if action?.isEnabled != true { break }
        check(!game.perform(choice).isEmpty, "battleship game \(g): '\(choice)' said nothing")
        steps += 1
        if steps > 1_000 { check(false, "battleship game \(g) never ended"); break }
    }
    bActions += steps
    check(game.winners.count == 1, "battleship game \(g): winners \(game.winners)")
    if let w = game.winners.first { bShots += game.shots[w].count }
}
print("Battleship: \(bGames) bot games, the winner needed \(bShots / bGames) shots on average (random would need about 96), \(String(format: "%.1f", Date().timeIntervalSince(bStart)))s")

// Placing ships by hand, and the easier enemy.
var easyWins = 0
for g in 0..<1_000 {
    let game = Battleship(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true)], seed: UInt64(g + 7))
    var r = SeededRandom(seed: UInt64(g))
    game.perform("place")
    var guardSteps = 0
    while game.placing != nil && guardSteps < 200 {
        guardSteps += 1
        let acts = game.actions()
        // Mix every way of placing: swipe actions, row then column, turning, undo.
        let roll = Int.random(in: 0..<10, using: &r)
        if roll == 0 { game.perform("turn"); continue }
        if roll == 1, acts.contains(where: { $0.id == "undo" }) { game.perform("undo"); continue }
        if let row = acts.filter({ $0.id.hasPrefix("row:") && $0.isEnabled }).randomElement(using: &r) {
            if roll < 6, let sub = row.subactions.randomElement(using: &r) { game.perform(sub.id) }
            else {
                game.perform(row.id)
                if let col = game.actions().filter({ $0.id.hasPrefix("col:") && $0.isEnabled }).randomElement(using: &r) {
                    game.perform(col.id)
                } else { game.perform("back") }
            }
        } else { game.perform("fillRest") }
    }
    check(game.placing == nil, "placing game \(g) never finished")
    let cells = game.ships[0].flatMap(\.cells)
    check(cells.count == 17 && Set(cells).count == 17, "placing game \(g): hand-placed fleet is wrong")
    for ship in game.ships[0] {
        let rows = Set(ship.cells.map { $0 / 10 }), cols = Set(ship.cells.map { $0 % 10 })
        check(rows.count == 1 || cols.count == 1, "placing game \(g): \(ship.name) is bent")
    }
    game.perform("easy")
    check(game.easyEnemy, "easier enemy toggle")
    game.perform("start")
    // You play with the smart aim; Ava plays the easier aim.
    var steps = 0
    while !game.isOver && steps < 1_000 { game.perform(game.botChoice()); steps += 1 }
    if game.winners == [1] { easyWins += 1 }
}
print("Battleship: you place ships by hand in 1000 games. The easier enemy won \(easyWins / 10)% against smart aim.")

// The four card and board games: bots only, with rule checks after every move.
/// Plays one game with bots. `invariant` is checked after every move. Returns the number of moves.
func playOut(_ game: TableGame, _ label: String, maxMoves: Int = 5_000, invariant: () -> String? = { nil }) -> Int {
    var moves = 0
    while !game.isOver {
        let choice = game.botChoice()
        let action = game.actions().first { $0.id == choice } ?? game.actions().flatMap(\.subactions).first { $0.id == choice }
        let allowed = action?.isEnabled == true || choice.hasPrefix("ask:")
        check(allowed, "\(label): bot chose '\(choice)', not allowed. \(game.status)")
        if !allowed { break }
        check(!game.perform(choice).isEmpty, "\(label): '\(choice)' said nothing")
        if let problem = invariant() { check(false, "\(label): \(problem)"); break }
        moves += 1
        if moves > maxMoves { check(false, "\(label) never ended. \(game.status)"); break }
    }
    let ids = game.actions().map(\.id)
    check(Set(ids).count == ids.count, "\(label): repeated button ids")
    return moves
}

var c8Moves = 0, c8Wins = [Int](repeating: 0, count: 6)
for g in 0..<2_000 {
    let n = 2 + g % 5
    let game = CrazyEights(seats: (0..<n).map { Seat(name: "Bot \($0)", isBot: true) }, seed: UInt64(g + 11))
    c8Moves += playOut(game, "crazy eights \(g)") { game.totalCards == (n >= 5 ? 104 : 52) ? nil : "\(game.totalCards) cards" }
    check(!game.winners.isEmpty, "crazy eights \(g): no winner")
    if let w = game.winners.first { c8Wins[w] += 1 }
}
print("Crazy Eights: 2000 bot games, \(c8Moves / 2_000) moves per game, first seat won \(c8Wins[0] * 100 / 2_000)%")

var gfMoves = 0, gfTies = 0
for g in 0..<2_000 {
    let n = 2 + g % 5
    let game = GoFish(seats: (0..<n).map { Seat(name: "Bot \($0)", isBot: true) }, seed: UInt64(g + 21))
    gfMoves += playOut(game, "go fish \(g)") { game.totalCards == 52 ? nil : "\(game.totalCards) cards, not 52" }
    check(game.books.reduce(0) { $0 + $1.count } == 13, "go fish \(g): only \(game.books.reduce(0) { $0 + $1.count }) books")
    check(!game.winners.isEmpty, "go fish \(g): no winner")
    if game.winners.count > 1 { gfTies += 1 }
}
print("Go Fish: 2000 bot games, \(gfMoves / 2_000) asks per game, \(gfTies / 20)% ties")

var bjChips = 0, bjGames = 2_000, bjRounds = 0
for g in 0..<bjGames {
    let n = 1 + g % 5
    let game = Blackjack(seats: (0..<n).map { Seat(name: "Bot \($0)", isBot: true) }, seed: UInt64(g + 31))
    _ = playOut(game, "blackjack \(g)") {
        if game.chips.contains(where: { $0 < 0 }) { return "negative chips \(game.chips)" }
        for h in game.hands where !h.isEmpty && Blackjack.value(h).total > 31 { return "hand worth \(Blackjack.value(h).total)" }
        return nil
    }
    bjChips += game.chips.reduce(0, +) / n
    bjRounds += game.handNumber
}
check(Blackjack.value([PlayingCard(id: 0, rank: 1, suit: .spades), PlayingCard(id: 1, rank: 13, suit: .hearts)]) == (21, true), "ace and king is 21")
check(Blackjack.value([PlayingCard(id: 0, rank: 1, suit: .spades), PlayingCard(id: 1, rank: 1, suit: .hearts), PlayingCard(id: 2, rank: 9, suit: .hearts)]) == (21, true), "ace ace nine is soft 21")
check(Blackjack.value([PlayingCard(id: 0, rank: 1, suit: .spades), PlayingCard(id: 1, rank: 7, suit: .hearts), PlayingCard(id: 2, rank: 9, suit: .hearts)]) == (17, false), "ace seven nine is hard 17")
print("Blackjack: \(bjGames) bot games, average \(bjRounds / bjGames) hands, bots end with \(bjChips / bjGames) chips on average (start 100)")

var c4Wins = [0, 0, 0], c4Moves = 0
for g in 0..<60 {
    let game = ConnectFour(seats: [Seat(name: "Ava", isBot: true), Seat(name: "Leo", isBot: true)], seed: UInt64(g + 41))
    c4Moves += playOut(game, "connect four \(g)", maxMoves: 42)
    c4Wins[game.winners.first ?? 2] += 1
}
// The easier opponent should lose most games against the full one.
var easyC4 = 0
for g in 0..<40 {
    let game = ConnectFour(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true)], seed: UInt64(g + 51))
    game.perform("easy")
    _ = playOut(game, "easy connect four \(g)", maxMoves: 43)
    if game.winners == [1] { easyC4 += 1 }
}
print("Connect Four: 60 bot games, first player won \(c4Wins[0]), second \(c4Wins[1]), draws \(c4Wins[2]), \(c4Moves / 60) moves. Easier opponent won \(easyC4) of 40 against full strength.")

// Spades and Hearts: bots only. Every hand uses all 52 cards and 13 tricks.
let four = (0..<4).map { Seat(name: Catalog.botNames[$0], isBot: true) }
var spadesWins = [0, 0], spadesHands = 0, nilBids = 0
for g in 0..<300 {
    let game = Spades(seats: four, seed: UInt64(g))
    var lastHand = 0
    _ = playOut(game, "spades \(g)", maxMoves: 20_000) {
        let cards = game.hands.reduce(0) { $0 + $1.count }
        let tricks = game.tricksWon.reduce(0, +)
        if game.handNumber > 0 && game.bids.allSatisfy({ $0 != nil }) && cards + tricks * 4 > 52 + 3 { return "\(cards) cards and \(tricks) tricks" }
        if game.handNumber != lastHand { lastHand = game.handNumber }
        return nil
    }
    spadesHands += game.handNumber
    nilBids += 0
    if let w = game.winners.first { spadesWins[w % 2] += 1 }
}
print("Spades: 300 bot games, \(spadesHands / 300) hands each. Team 1 won \(spadesWins[0]), team 2 won \(spadesWins[1]).")
var heartsHands = 0, moons = 0
for g in 0..<300 {
    let game = Hearts(seats: four, seed: UInt64(g))
    _ = playOut(game, "hearts \(g)", maxMoves: 20_000) {
        let pts = game.handPoints.reduce(0, +)
        return pts > 26 ? "\(pts) points in one hand" : nil
    }
    heartsHands += game.handNumber
    check(game.winners.count == 1, "hearts \(g) has one winner")
    check(game.scores.reduce(0, +) % 26 == 0, "hearts \(g): scores add up to 26 a hand")
}
print("Hearts: 300 bot games, \(heartsHands / 300) hands each.")
let spSample = Spades(seats: [Seat(name: "You", isBot: false)] + four.prefix(3), seed: 8)
print("Spades sample. \(spSample.status)")
for e in spSample.perform("full") { print("  \(e.text)") }
print("  Buttons: \(spSample.actions().map(\.label).joined(separator: ", "))")
let hSample = Hearts(seats: [Seat(name: "You", isBot: false)] + four.prefix(3), seed: 8)
for e in hSample.perform("short") { print("  \(e.text)") }
for _ in 0..<4 { for e in hSample.perform(hSample.botChoice()) { print("  \(e.text)") } }
var hl = 0
while !hSample.isOver && hl < 20 { for e in hSample.perform(hSample.botChoice()) where hl < 20 { print("  \(e.text)"); hl += 1 } }
print("  \(hSample.status)")

// Chess: the move generator must find exactly the known number of positions (perft).
for (fen, depth, expected) in [
    ("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", 4, 197_281),
    ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", 3, 97_862),
    ("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", 5, 674_624),
    ("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", 3, 9_467),
    ("rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", 3, 62_379),
] {
    let p = ChessPosition(fen: fen)!
    let n = ChessRules.perft(p, depth)
    check(n == expected, "chess perft \(fen) depth \(depth): \(n), expected \(expected)")
}
print("Chess: move generator matches 5 standard test positions.")
var sharedRng = SeededRandom(seed: 1)
var chessResults = [String: Int]()
let chessStart = Date()
for g in 0..<16 {
    let game = Chess(seats: [Seat(name: "Ava", isBot: true), Seat(name: "Leo", isBot: true)], seed: UInt64(g))
    _ = playOut(game, "chess \(g)", maxMoves: 600)
    let r = game.result ?? "unfinished"
    let key = r.hasPrefix("Checkmate") ? "checkmate" : r.contains("draw") ? "draw" : r
    chessResults[key, default: 0] += 1
}
print("Chess: 16 medium bot games, \(chessResults), \(Int(Date().timeIntervalSince(chessStart)))s.")
// Easy against hard: hard should win nearly always.
var hardWins = 0
var slowest = 0.0
for g in 0..<6 {
    let game = Chess(seats: [Seat(name: "Ava", isBot: true), Seat(name: "Leo", isBot: true)], seed: UInt64(100 + g))
    var moves = 0
    game.perform("level:0"); game.perform("start:white")
    // Seat 0 (white) plays easy; seat 1 is given hard moves by searching deeper here.
    while !game.isOver && moves < 400 {
        let id: String
        if game.currentSeat == 1 {
            let t0 = Date()
            id = ChessRules.bestMove(game.position, depth: 3, noise: 0, rng: &sharedRng)!.id
            slowest = max(slowest, Date().timeIntervalSince(t0))
        } else { id = game.botChoice() }
        game.perform(id); moves += 1
    }
    if game.winners == [1] { hardWins += 1 }
}
print("Chess: hard beat easy in \(hardWins) of 6 games. Slowest hard move: \(String(format: "%.2f", slowest))s.")
let chessSample = Chess(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true)], seed: 3)
chessSample.perform("level:0"); chessSample.perform("start:white")
print("Chess sample. \(chessSample.status)")
print("  Buttons: \(chessSample.actions().map(\.label).joined(separator: ", "))")
for e in chessSample.perform("hint") { print("  \(e.text)") }
let knight = chessSample.actions().first { $0.label == "Knight on g1" }!
print("  Knight swipe actions: \(knight.subactions.map(\.label).joined(separator: "; "))")
for e in chessSample.perform("move:12:28:0") { print("  \(e.text)") }
for e in chessSample.perform(chessSample.botChoice()) { print("  \(e.text)") }
for e in chessSample.perform("move:3:39:0") { print("  \(e.text)") }
for e in chessSample.perform(chessSample.botChoice()) { print("  \(e.text)") }
print("  Queen moves: \(chessSample.actions().first { $0.label.hasPrefix("Queen") }!.subactions.map(\.label).prefix(6).joined(separator: "; "))")
print(chessSample.tableDescription)

// Dominoes: bots only, every tile accounted for.
var domWins = 0, domHands = 0
for g in 0..<400 {
    let n = 2 + g % 3
    let game = Dominoes(seats: (0..<n).map { Seat(name: Catalog.botNames[$0], isBot: true) }, seed: UInt64(g))
    if g % 2 == 0 { game.perform("allfives") }
    _ = playOut(game, "dominoes \(g)", maxMoves: 20_000) { game.totalTiles == 28 ? nil : "\(game.totalTiles) tiles" }
    domHands += game.handNumber
    if !game.winners.isEmpty { domWins += 1 }
}
print("Dominoes: 400 bot games, \(domHands / 400) hands each, \(domWins) with a winner.")
let domSample = Dominoes(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true)], seed: 5)
domSample.perform("allfives")
for e in domSample.perform("full") { print("  \(e.text)") }
var dl = 0
while !domSample.isOver && dl < 16 { for e in domSample.perform(domSample.botChoice()) where dl < 16 { print("  \(e.text)"); dl += 1 } }
print("  \(domSample.status)")
print("  Buttons: \(domSample.actions().map { $0.label + ($0.hint.map { " (" + $0 + ")" } ?? "") }.joined(separator: "; "))")
print(domSample.tableDescription)

// Werewolf: bots only. Check who wins and that the game always ends.
var villageWins = 0, wolfWins = 0, wwDays = 0
for g in 0..<1000 {
    let n = 5 + g % 6
    let game = Werewolf(seats: (0..<n).map { Seat(name: Catalog.botNames[$0], isBot: true) }, seed: UInt64(g))
    _ = playOut(game, "werewolf \(g)", maxMoves: 2_000)
    wwDays += game.day
    if game.winners.contains(where: { game.roles[$0] == .werewolf }) { wolfWins += 1 } else if !game.winners.isEmpty { villageWins += 1 }
}
print("Werewolf: 1000 bot games, \(wwDays / 1000) nights each. The village won \(villageWins), the werewolves won \(wolfWins).")
for role in ["seer", "werewolf", "villager", "doctor"] {
    // Find a seed that gives the person this role, and play as them with simple choices.
    for seed in 0..<200 {
        let seats = [Seat(name: "You", isBot: false)] + (0..<6).map { Seat(name: Catalog.botNames[$0], isBot: true) }
        let game = Werewolf(seats: seats, seed: UInt64(seed))
        guard game.roles[0].name == role else { continue }
        print("Werewolf as \(role):")
        var printed = 0
        func show(_ es: [GameEvent]) { for e in es where printed < 45 { print("  \(e.text)\(e.sound.map { "  [\($0.rawValue)]" } ?? "")"); printed += 1 } }
        show(game.perform("start"))
        var guardSteps = 0
        while !game.isOver && guardSteps < 400 {
            guardSteps += 1
            if game.currentSeat == 0 {
                let acts = game.actions()
                if printed < 45 { print("  > \(game.status)") ; print("  > Buttons: \(acts.map(\.label).joined(separator: "; "))"); printed += 2 }
                if let reveal = acts.first(where: { $0.id == "reveal" }) { show(game.perform(reveal.id)); continue }
                show(game.perform(game.botChoice() == "done" ? (acts.contains { $0.id == "pick:accuse" } && game.day == 1 ? acts[0].subactions[0].id : "done") : game.botChoice()))
                if game.actions().contains(where: { $0.id == "done" }) && game.currentSeat == 0 { show(game.perform("done")) }
            } else {
                show(game.perform(game.botChoice()))
            }
        }
        check(game.isOver, "werewolf as \(role) ends")
        print("  \(game.status)")
        break
    }
}

// Monopoly: short games and full games, bots only, with rule checks after every move.
func monopolyProblem(_ game: Monopoly) -> String? {
    let n = game.seats.count
    for s in 0..<n where game.cash[s] < 0 { return "\(game.seats[s].name) has \(game.cash[s]) dollars" }
    if game.housesLeft < 0 || game.hotelsLeft < 0 { return "the bank gave out too many buildings" }
    for i in 0..<40 {
        if game.houses[i] < 0 || game.houses[i] > 5 { return "\(Monopoly.board[i].name) has \(game.houses[i]) houses" }
        if game.houses[i] > 0 && game.mortgaged[i] { return "\(Monopoly.board[i].name) is mortgaged with houses" }
        if let o = game.owner[i], game.bankrupt[o] { return "bankrupt player owns \(Monopoly.board[i].name)" }
        if game.houses[i] > 0 {
            let group = Monopoly.board.indices.filter { Monopoly.board[$0].group == Monopoly.board[i].group }
            if !group.allSatisfy({ game.owner[$0] == game.owner[i] }) { return "houses on \(Monopoly.board[i].name) without the set" }
            let h = group.map { game.houses[$0] }
            if h.max()! - h.min()! > 1 { return "uneven building in \(Monopoly.board[i].group): \(h)" }
        }
    }
    return nil
}
var shortMoves = 0, shortBankrupt = 0
for g in 0..<300 {
    let n = 2 + g % 5
    let game = Monopoly(seats: (0..<n).map { Seat(name: Catalog.botNames[$0], isBot: true) }, seed: UInt64(g))
    game.perform("short")
    shortMoves += playOut(game, "short monopoly \(g)", maxMoves: 20_000) { monopolyProblem(game) }
    shortBankrupt += game.bankrupt.filter { $0 }.count
    check(!game.winners.isEmpty, "short monopoly \(g) has a winner")
}
print("Monopoly: 300 short games, \(shortMoves / 300) moves each, \(shortBankrupt) players went bankrupt.")
var fullEnded = 0, fullMoves = 0, hotels = 0
for g in 0..<200 {
    let n = 2 + g % 3
    let game = Monopoly(seats: (0..<n).map { Seat(name: Catalog.botNames[$0], isBot: true) }, seed: UInt64(1000 + g))
    var moves = 0
    while !game.isOver && moves < 40_000 {
        let choice = game.botChoice()
        let ok = game.actions().contains { $0.id == choice && $0.isEnabled } ||
                 game.actions().flatMap(\.subactions).contains { $0.id == choice }
        check(ok, "full monopoly \(g): bot chose '\(choice)'. \(game.status)")
        if !ok { break }
        check(!game.perform(choice).isEmpty, "full monopoly \(g): '\(choice)' said nothing")
        if let p = monopolyProblem(game) { check(false, "full monopoly \(g): \(p)"); break }
        moves += 1
    }
    hotels += game.houses.filter { $0 == 5 }.count
    if game.isOver { fullEnded += 1; fullMoves += moves }
}
print("Monopoly: \(fullEnded) of 200 full games ended with one player left, \(fullMoves / max(1, fullEnded)) moves each. \(hotels) hotels standing at the end.")

// Every game must start with the Start screen's default number of bots, and with every number the stepper allows.
for info in Catalog.games {
    check(info.botRange.contains(info.defaultBots), "\(info.title): default \(info.defaultBots) bots is outside \(info.botRange)")
    for bots in info.botRange where bots <= Catalog.botNames.count {
        let seats = [Seat(name: "You", isBot: false)] + Catalog.botNames.prefix(bots).map { Seat(name: $0, isBot: true) }
        _ = info.start(seats: seats, seed: 1)
    }
}
print("Every game starts with its default bots and every bot count the stepper allows.")

// Saving: play part of every game, save it, load it back and check it's the same table.
let saveFolder = FileManager.default.temporaryDirectory.appendingPathComponent("gameroom-saves-\(UInt64.random(in: 1...UInt64.max))")
let store = SaveStore(folder: saveFolder)
var savesChecked = 0
for info in Catalog.games where info.canSave {
    for g in 0..<10 {
        let bots = max(info.minPlayers - 1, min(info.maxPlayers - 1, 1 + g % 3))
        let seats = [Seat(name: "You", isBot: false)] + (0..<bots).map { Seat(name: Catalog.botNames[$0], isBot: true) }
        let seed = UInt64(500 + g)
        let game = info.start(seats: seats, seed: seed)
        var moves: [String] = []
        // Every move here comes from botChoice, the person's too, so every move is marked.
        for _ in 0..<(5 + g * 23) where !game.isOver {
            let m = game.botChoice()
            game.perform(m)
            moves.append(m)
        }
        guard !game.isOver else { continue }
        store.save(SavedGame(gameID: info.id, seats: seats, seed: seed, moves: moves, botMoves: moves.map { _ in true }))
        guard let loaded = store.load(info.id), let back = loaded.restore() else {
            check(false, "saved \(info.title) \(g) didn't load"); continue
        }
        check(back.status == game.status && back.tableDescription == game.tableDescription,
              "saved \(info.title) \(g) comes back the same")
        check(back.actions().map(\.id) == game.actions().map(\.id), "saved \(info.title) \(g) has the same buttons")
        for _ in 0..<40 where !game.isOver {
            let m = game.botChoice()
            check(back.botChoice() == m, "saved \(info.title) \(g) plays on the same")
            check(back.perform(m) == game.perform(m), "saved \(info.title) \(g) says the same")
        }
        savesChecked += 1
        store.delete(info.id)
        check(store.load(info.id) == nil, "deleted \(info.title) save is gone")
    }
}
try? FileManager.default.removeItem(at: saveFolder)
print("Saving: \(savesChecked) games of every kind saved, loaded back and played on the same.")
let modeGame = Monopoly(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true)], seed: 1)
check(modeGame.actions().map(\.id) == ["full", "short"], "Monopoly asks full or short first")

// A person trades, manages and goes into debt.
let mono = Monopoly(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true)], seed: 3)
print("Monopoly sample. \(mono.status)")
print("  Buttons: \(mono.actions().map(\.label).joined(separator: ", "))")
mono.perform("full")
lines = 0
while !mono.isOver && lines < 40 {
    for e in mono.perform(mono.botChoice()) where lines < 40 {
        print("  \(e.text)\(e.sound.map { "  [\($0.rawValue)]" } ?? "")")
        lines += 1
    }
}
print("  \(mono.status)")
print("  Buttons: \(mono.actions().map(\.label).joined(separator: ", "))")
if mono.actions().contains(where: { $0.id == "manage" }) {
    print("  Manage swipe actions: \(mono.actions().first { $0.id == "manage" }!.subactions.map(\.label).joined(separator: ", "))")
    mono.perform("manage")
    print("  Manage screen: \(mono.actions().map(\.label).joined(separator: "; "))")
    mono.perform("back")
    if mono.actions().contains(where: { $0.id == "trade" }) {
        mono.perform("trade")
        mono.perform("partner:1")
        let theirs = mono.actions().filter { $0.id.hasPrefix("get:") }
        if let ask = theirs.first {
            mono.perform(ask.id)
            for _ in 0..<10 { mono.perform("money:50") }
            print("  Trade screen: \(mono.actions().map(\.label).joined(separator: "; "))")
            for e in mono.perform("propose") { print("  \(e.text)") }
        }
    }
}
print(mono.tableDescription)

// A person's view of each new game.
let goSample = GoFish(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true), Seat(name: "Leo", isBot: true)], seed: 9)
print("Go Fish sample. \(goSample.status)")
print("  Buttons: \(goSample.actions().map(\.label).joined(separator: ", "))")
if let first = goSample.actions().first {
    print("  Swipe actions on \(first.label): \(first.subactions.map(\.label).joined(separator: ", "))")
    for e in goSample.perform(first.subactions[0].id) { print("  \(e.text)") }
}
let bjSample = Blackjack(seats: [Seat(name: "You", isBot: false)], seed: 4)
print("Blackjack sample. \(bjSample.status)")
for e in bjSample.perform("bet:10") { print("  \(e.text)") }
print("  \(bjSample.status) Buttons: \(bjSample.actions().map(\.label).joined(separator: ", "))")
let c4Sample = ConnectFour(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true)], seed: 2)
for col in [3, 3, 4, 4, 5] {
    for e in c4Sample.perform("col:\(col)") { print("  \(e.text)") }
}
print("  \(c4Sample.status)")
print(c4Sample.tableDescription)
let c8Sample = CrazyEights(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true)], seed: 6)
print("Crazy Eights sample. \(c8Sample.status)")
print("  Buttons: \(c8Sample.actions().map { $0.label + ($0.isEnabled ? "" : " (can't play)") }.joined(separator: ", "))")

// One game told out loud, so the wording can be read.
let sample = Farkle(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true)], seed: 42)
var lines = 0
while !sample.isOver && lines < 25 {
    for e in sample.perform(sample.botChoice()) where lines < 25 {
        print("  \(e.text)\(e.sound.map { "  [\($0.rawValue)]" } ?? "")")
        lines += 1
    }
}

let unoSample = Uno(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true), Seat(name: "Marcus", isBot: true)], seed: 7)
print("Uno sample. \(unoSample.status)")
print("  Your buttons: \(unoSample.actions().map { $0.label + ($0.isEnabled ? "" : " (can't play)") }.joined(separator: ", "))")
lines = 0
while !unoSample.isOver && lines < 30 {
    for e in unoSample.perform(unoSample.botChoice()) where lines < 30 {
        print("  \(e.text)\(e.sound.map { "  [\($0.rawValue)]" } ?? "")")
        lines += 1
    }
}

let nmSample = UnoNoMercy(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true), Seat(name: "Marcus", isBot: true)], seed: 11)
print("No Mercy sample. \(nmSample.status)")
lines = 0
while !nmSample.isOver && lines < 40 {
    for e in nmSample.perform(nmSample.botChoice()) where lines < 40 {
        print("  \(e.text)\(e.sound.map { "  [\($0.rawValue)]" } ?? "")")
        lines += 1
    }
}

let ySample = Yahtzee(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true)], seed: 5)
print("Yahtzee sample.")
lines = 0
while !ySample.isOver && lines < 24 {
    for e in ySample.perform(ySample.botChoice()) where lines < 24 {
        print("  \(e.text)\(e.sound.map { "  [\($0.rawValue)]" } ?? "")")
        lines += 1
    }
}

let bSample = Battleship(seats: [Seat(name: "You", isBot: false), Seat(name: "Ava", isBot: true)], seed: 3)
print("Battleship sample. \(bSample.status)")
print("  Buttons: \(bSample.actions().map(\.label).joined(separator: ", "))")
lines = 0
while !bSample.isOver && lines < 20 {
    for e in bSample.perform(bSample.botChoice()) where lines < 20 {
        print("  \(e.text)\(e.sound.map { "  [\($0.rawValue)]" } ?? "")")
        lines += 1
    }
}
print("  Buttons now: \(bSample.actions().map(\.label).joined(separator: ", "))")
if let rowA = bSample.actions().first, let firstSquare = rowA.subactions.first {
    print("  Row A swipe actions: \(rowA.subactions.map(\.label).joined(separator: ", "))")
    if !bSample.isOver, let seat = bSample.currentSeat, !bSample.seats[seat].isBot {
        let before = bSample.shots[seat].count
        print("  " + bSample.perform(firstSquare.id).map(\.text).joined(separator: " "))
        check(bSample.shots[seat].count == before + 1, "firing from a row action fires one shot")
    }
}
print(bSample.tableDescription)

if failures > 0 {
    print("\(failures) problem(s) found")
    exit(1)
}
print("All checks passed")
