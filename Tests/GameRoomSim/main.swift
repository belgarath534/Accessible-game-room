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
