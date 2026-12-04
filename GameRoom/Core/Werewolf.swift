import Foundation

/// Werewolf: a village hides werewolves. At night they attack; by day everyone argues and votes
/// someone out. The bots reason from votes, accusations, deaths and the seer's claims.
public final class Werewolf: TableGame {
    public static let title = "Werewolf"
    public static let summary = "Find the werewolves hiding in the village before they get you."
    public static let rules = """
    Everyone gets a secret role. Werewolves know each other. Everyone else is on the village's side.
    With 5 or 6 players there is 1 werewolf. With 7 or more there are 2. There is also a seer and a doctor. Everyone else is a villager.
    At night, the werewolves choose someone to attack. The seer checks one player and learns if they're a werewolf. The doctor protects one player from the attack, but not the same player two nights in a row.
    In the morning you hear who was attacked. Their role is shown when they're out.
    By day, everyone talks: they accuse, defend, and sometimes claim to be the seer. Werewolves lie, and can pretend to be the seer too.
    Then everyone votes. The player with the most votes is out, and their role is shown. A tie means nobody goes out.
    The village wins when every werewolf is out. The werewolves win when there are as many werewolves as everyone else.
    If you're out, you keep watching to see how it ends.
    Describe table tells you who's still in, every role that's been shown, what you know, and how everyone voted.
    """
    public static let minPlayers = 5
    public static let maxPlayers = 10

    public enum Role: Int, Sendable {
        case villager, werewolf, seer, doctor
        public var name: String { ["villager", "werewolf", "seer", "doctor"][rawValue] }
        var article: String { "a \(name)" }
    }

    enum Phase: Equatable {
        case setup
        /// Night actions still to take, in order.
        case night([Role])
        /// Players still to speak today.
        case talk([Int])
        /// Players still to vote today.
        case vote([Int])
        case over
    }

    struct Claim {
        var claimant: Int
        var target: Int
        var saysWolf: Bool
        var day: Int
    }

    public private(set) var seats: [Seat]
    public private(set) var roles: [Role]
    public private(set) var alive: [Bool]
    public private(set) var day = 0
    private var phase: Phase = .setup
    private var winningSide: Role?
    private var attack: Int?
    private var protected: Int?
    private var lastProtected: Int?
    /// What each seer has learned (only the real seer's checks are true).
    private var checks: [Int: Bool] = [:]
    private var revealedChecks: Set<Int> = []
    private var claims: [Claim] = []
    /// suspicion[a][b]: how much player a suspects b. Each bot only uses its own row.
    private var suspicion: [[Double]]
    private var reasons: [[String]]
    /// Today's accusations (accuser, target) and votes (voter, target or nil).
    private var accusations: [(Int, Int)] = []
    private var votes: [(Int, Int?)] = []
    private var history: [String] = []
    /// While the person picks who to accuse or trust today.
    private var picking: String?
    private var rng: SeededRandom

    public init(seats: [Seat], seed: UInt64? = nil) {
        precondition(seats.count >= Self.minPlayers && seats.count <= Self.maxPlayers)
        self.seats = seats
        rng = seed.map(SeededRandom.init(seed:)) ?? SeededRandom()
        let n = seats.count
        var deck: [Role] = Array(repeating: .werewolf, count: n >= 7 ? 2 : 1) + [.seer, .doctor]
        deck += Array(repeating: .villager, count: n - deck.count)
        roles = deck.shuffled(using: &rng)
        alive = Array(repeating: true, count: n)
        suspicion = (0..<n).map { _ in (0..<n).map { _ in 0 } }
        reasons = Array(repeating: Array(repeating: "", count: n), count: n)
        var r = rng
        for a in 0..<n {
            for b in 0..<n where a != b {
                suspicion[a][b] = Double.random(in: 0...0.3, using: &r)
                if roles[a] == .werewolf && roles[b] == .werewolf { suspicion[a][b] = -100 }
            }
        }
        rng = r
    }

    // MARK: Basics

    public var isOver: Bool { phase == .over }
    public var winners: [Int] {
        guard let side = winningSide else { return [] }
        return seats.indices.filter { (roles[$0] == .werewolf) == (side == .werewolf) }
    }
    private var me: Int? { seats.firstIndex { !$0.isBot } }
    private func name(_ s: Int) -> String { seats[s].name }
    /// A player's name inside a bot's sentence: "you" for the person.
    private func said(_ s: Int) -> String { s == me ? "you" : seats[s].name }
    private var living: [Int] { seats.indices.filter { alive[$0] } }
    private func isWolf(_ s: Int) -> Bool { roles[s] == .werewolf }
    private var wolvesLeft: Int { living.filter(isWolf).count }

    public var currentSeat: Int? {
        switch phase {
        case .setup: return me ?? 0
        case .over: return nil
        case .night(let steps): return actor(for: steps[0])
        case .talk(let queue): return queue[0]
        case .vote(let queue): return queue[0]
        }
    }

    /// Who acts for a night role: a living person if they have it, otherwise the first living bot.
    private func actor(for role: Role) -> Int {
        let holders = living.filter { roles[$0] == role }
        if let m = me, holders.contains(m) { return m }
        return holders[0]
    }

    // MARK: Words

    public var status: String {
        switch phase {
        case .setup:
            return "Werewolf with \(seats.count) players. Your role is secret until you start."
        case .over:
            return "Game over. " + (winningSide == .werewolf ? "The werewolves win." : "The village wins.")
        case .night(let steps):
            var text = "Night \(day). "
            if let m = me, currentSeat == m {
                switch steps[0] {
                case .werewolf: text += "You're a werewolf. Choose who to attack."
                case .seer: text += "You're the seer. Choose someone to check."
                case .doctor: text += "You're the doctor. Choose someone to protect."
                default: break
                }
            } else {
                text += "The village sleeps."
            }
            return text
        case .talk(let queue):
            let s = queue[0]
            if s == me { return "Day \(day). Your turn to speak. Accuse someone, say who you trust, or start the vote. \(roleReminder)" }
            return "Day \(day). \(name(s)) is speaking. \(living.count) players left."
        case .vote(let queue):
            let s = queue[0]
            var text = "Day \(day), voting. "
            if !votes.isEmpty { text += "So far: " + voteWords() + ". " }
            text += s == me ? "Your vote. \(roleReminder)" : "\(name(s)) is voting."
            return text
        }
    }

    private var roleReminder: String {
        guard let m = me else { return "" }
        if !alive[m] { return "You're out, watching." }
        var text = "You're \(roles[m].article)."
        if roles[m] == .werewolf {
            let partners = seats.indices.filter { $0 != m && isWolf($0) }
            if !partners.isEmpty { text += " Your partner is \(spokenList(partners.map(name)))" + (partners.allSatisfy { alive[$0] } ? "." : ", who is out.") }
        }
        return text
    }

    private func voteWords() -> String {
        votes.map { v in "\(name(v.0)) \(v.1.map { "voted for \(name($0))" } ?? "didn't vote")" }.joined(separator: ", ")
    }

    public var scoreboard: [String] {
        seats.indices.map { s in
            if !alive[s] { return "\(name(s)): out, was \(roles[s].article)" }
            var line = "\(name(s)): in"
            if s == me { line += ", you're \(roles[s].article)" }
            else if let m = me, roles[m] == .werewolf, isWolf(s) { line += ", werewolf, your partner" }
            else if let k = checks[s], let m = me, roles[m] == .seer { line += k ? ", you checked: werewolf!" : ", you checked: not a werewolf" }
            return line
        }
    }

    public var tableDescription: String {
        var lines = scoreboard.map { $0 + "." }
        let shown = claims.map { "Day \($0.day): \(name($0.claimant)) claimed to be the seer and said \(name($0.target)) \($0.saysWolf ? "is a werewolf" : "is not a werewolf")." }
        lines += shown
        if !votes.isEmpty { lines.append("Votes today: \(voteWords()).") }
        lines += history.suffix(6)
        return lines.joined(separator: "\n")
    }

    // MARK: Actions

    public func actions() -> [GameAction] {
        guard let s = currentSeat else { return [] }
        switch phase {
        case .setup:
            return [GameAction(id: "start", label: "Start the game", hint: "You'll hear your secret role.")]
        case .over:
            return []
        case .night(let steps):
            let others = living.filter { $0 != s }
            switch steps[0] {
            case .werewolf:
                return others.filter { !isWolf($0) }.map { t in
                    GameAction(id: "attack:\(t)", label: "Attack \(name(t))", hint: publicHint(t))
                }
            case .seer:
                let unchecked = others.filter { checks[$0] == nil || roles[s] != .seer }
                return (unchecked.isEmpty ? others : unchecked).map { t in
                    GameAction(id: "check:\(t)", label: "Check \(name(t))", hint: publicHint(t))
                }
            default:
                return living.filter { $0 != lastProtected }.map { t in
                    GameAction(id: "protect:\(t)", label: t == s ? "Protect yourself" : "Protect \(name(t))", hint: publicHint(t))
                }
            }
        case .talk:
            if seats[s].isBot { return [GameAction(id: "speak", label: "Speak")] }
            let others = living.filter { $0 != s }
            if let p = picking {
                var list = others.map { t in
                    GameAction(id: "\(p):\(t)", label: (p == "accuse" ? "Accuse " : p == "trust" ? "Trust " : "Say \(name(t)) is a werewolf, ") + (p == "fake" ? "as the seer" : name(t)), hint: publicHint(t))
                }
                list.append(GameAction(id: "back", label: "Back"))
                return list
            }
            var list = [GameAction(id: "pick:accuse", label: "Accuse someone", hint: "Say who you think is a werewolf.",
                                   subactions: others.map { GameAction(id: "accuse:\($0)", label: "Accuse \(name($0))") }),
                        GameAction(id: "pick:trust", label: "Say who you trust",
                                   subactions: others.map { GameAction(id: "trust:\($0)", label: "Trust \(name($0))") })]
            if roles[s] == .seer, alive[s], checks.keys.contains(where: { !revealedChecks.contains($0) }) {
                list.append(GameAction(id: "reveal", label: "Reveal that you're the seer", hint: "Tell everyone what you've seen. The werewolves will come for you."))
            }
            if roles[s] == .werewolf {
                list.append(GameAction(id: "pick:fake", label: "Pretend to be the seer", hint: "Claim someone is a werewolf. Risky if the real seer speaks up.",
                                       subactions: others.filter { !isWolf($0) }.map { GameAction(id: "fake:\($0)", label: "Claim \(name($0)) is a werewolf") }))
            }
            list.append(GameAction(id: "done", label: "Start the vote"))
            return list
        case .vote:
            var list = living.filter { $0 != s }.map { t in
                GameAction(id: "vote:\(t)", label: "Vote for \(name(t))", hint: votesFor(t))
            }
            list.append(GameAction(id: "vote:none", label: "Don't vote"))
            return list
        }
    }

    private func votesFor(_ t: Int) -> String? {
        let n = votes.filter { $0.1 == t }.count
        return n == 0 ? nil : "\(plural(n, "vote", "votes")) so far."
    }

    /// What everyone knows about a player, to help choose.
    private func publicHint(_ t: Int) -> String? {
        var parts: [String] = []
        if let m = me, roles[m] == .seer, let k = checks[t] { parts.append(k ? "You saw a werewolf." : "You saw they're not a werewolf.") }
        for c in claims where c.target == t { parts.append("\(name(c.claimant)) said \(c.saysWolf ? "werewolf" : "not a werewolf").") }
        if claims.contains(where: { $0.claimant == t }) { parts.append("Claimed to be the seer.") }
        let accusedBy = accusations.filter { $0.1 == t }.map { name($0.0) }
        if !accusedBy.isEmpty { parts.append("Accused by \(spokenList(accusedBy)).") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    // MARK: Doing things

    @discardableResult
    public func perform(_ actionID: String) -> [GameEvent] {
        guard let s = currentSeat else { return [GameEvent("The game is over.", sound: .error)] }
        let parts = actionID.split(separator: ":")
        let target = parts.count > 1 ? Int(parts[1]) : nil
        switch phase {
        case .setup:
            guard actionID == "start" else { break }
            var events = [GameEvent("The village of \(seats.count) gathers. \(plural(seats.indices.filter(isWolf).count, "werewolf hides", "werewolves hide")) among you.", sound: .night)]
            if let m = me {
                var line = "Your secret role: \(roles[m].article)."
                switch roles[m] {
                case .werewolf:
                    let p = seats.indices.filter { $0 != m && isWolf($0) }
                    line += p.isEmpty ? " You hunt alone." : " Your partner is \(spokenList(p.map(name)))."
                case .seer: line += " Each night, check one player."
                case .doctor: line += " Each night, protect one player."
                case .villager: line += " Find the werewolves and vote them out."
                }
                events.append(GameEvent(line))
            }
            return events + startNight()
        case .night(var steps):
            let role = steps[0]
            guard let t = target, alive[t] else { break }
            switch (role, parts[0]) {
            case (.werewolf, "attack") where !isWolf(t):
                attack = t
            case (.seer, "check") where t != s:
                if roles[s] == .seer { checks[t] = isWolf(t) }
                let line = s == me ? "\(name(t)) \(isWolf(t) ? "is a werewolf!" : "is not a werewolf.")" : nil
                steps.removeFirst()
                phase = .night(steps)
                if steps.isEmpty { return (line.map { [GameEvent($0, sound: isWolf(t) ? .bust : .select)] } ?? []) + morning() }
                return [GameEvent(line ?? "The seer has looked.", sound: line == nil ? nil : (isWolf(t) ? .bust : .select))] + nightPrompt()
            case (.doctor, "protect") where t != lastProtected:
                protected = t
                lastProtected = t
            default:
                return [GameEvent("You can't do that right now.", sound: .error)]
            }
            let done = role == .werewolf ? (s == me ? "You choose \(name(t))." : "The werewolves have chosen.") : (s == me ? "You protect \(t == s ? "yourself" : name(t))." : "The doctor has chosen.")
            steps.removeFirst()
            phase = .night(steps)
            if steps.isEmpty { return [GameEvent(done)] + morning() }
            return [GameEvent(done)] + nightPrompt()
        case .talk(var queue):
            if seats[s].isBot {
                guard actionID == "speak" else { break }
                let events = botSpeak(s)
                queue.removeFirst()
                phase = .talk(queue)
                if queue.isEmpty { return events + startVote() }
                return events + talkPrompt()
            }
            switch parts[0] {
            case "pick":
                picking = String(parts[1])
                return [GameEvent(picking == "accuse" ? "Who do you accuse?" : picking == "trust" ? "Who do you trust?" : "Who will you say is a werewolf?", sound: .select)]
            case "back":
                picking = nil
                return [GameEvent("Back.", sound: .deselect)]
            case "accuse":
                guard let t = target, alive[t], t != s else { break }
                picking = nil
                accuse(s, t, reason: "acc:\(s)")
                return [GameEvent("You say: I think \(name(t)) is a werewolf.", sound: .select)] + reactions(to: s, accusing: t)
            case "trust":
                guard let t = target, alive[t], t != s else { break }
                picking = nil
                for b in living where b != s && seats[b].isBot && !isWolf(b) { suspicion[b][t] -= 0.4 }
                return [GameEvent("You say: I trust \(name(t)).", sound: .select)]
            case "reveal":
                guard roles[s] == .seer else { break }
                return seerClaim(s, honest: true)
            case "fake":
                guard let t = target, roles[s] == .werewolf, alive[t] else { break }
                picking = nil
                return makeClaim(s, about: t, saysWolf: true)
            case "done":
                picking = nil
                queue.removeFirst()
                phase = .talk(queue)
                if queue.isEmpty { return [GameEvent("You're done talking.")] + startVote() }
                return [GameEvent("You're done talking.")] + talkPrompt()
            default: break
            }
        case .vote(var queue):
            guard parts[0] == "vote" else { break }
            let t: Int? = parts.count > 1 && parts[1] == "none" ? nil : target
            if let t, !alive[t] || t == s { break }
            votes.append((s, t))
            queue.removeFirst()
            phase = .vote(queue)
            let line = t.map { "\(name(s)) \(verb(name(s), "vote", "votes")) for \(name($0))." } ?? "\(name(s)) \(verb(name(s), "don't", "doesn't")) vote."
            var events = [GameEvent(line, sound: .chips)]
            if queue.isEmpty { events += countVotes() } else { events += votePrompt() }
            return events
        case .over:
            break
        }
        return [GameEvent("You can't do that right now.", sound: .error)]
    }

    // MARK: Night and day

    private func startNight() -> [GameEvent] {
        day += 1
        attack = nil
        protected = nil
        var steps: [Role] = [.werewolf]
        if living.contains(where: { roles[$0] == .seer }) { steps.append(.seer) }
        if living.contains(where: { roles[$0] == .doctor }) { steps.append(.doctor) }
        phase = .night(steps)
        return [GameEvent("Night \(day) falls. The village sleeps.", sound: .night)] + nightPrompt()
    }

    private func nightPrompt() -> [GameEvent] {
        guard case .night(let steps) = phase, let s = currentSeat, s == me else { return [] }
        let line = ["", "Werewolf, choose who to attack.", "Seer, choose someone to check.", "Doctor, choose someone to protect."][steps[0].rawValue]
        return [GameEvent(line, sound: .turn)]
    }

    private func morning() -> [GameEvent] {
        var events: [GameEvent] = []
        if let t = attack, t != protected {
            alive[t] = false
            let line = t == me ? "Morning comes. You were attacked in the night. You're out, but you can keep watching."
                               : "Morning comes. \(name(t)) was attacked in the night and is out. \(name(t)) was \(roles[t].article)."
            events.append(GameEvent(line, sound: .howl))
            history.append("Night \(day): \(name(t)) was attacked. They were \(roles[t].article).")
            learnFromDeath(t, byVote: false)
            if roles[t] == .seer, let m = me, m != t { events.append(GameEvent("The seer is gone.")) }
        } else {
            events.append(GameEvent("Morning comes. Nobody was hurt. The doctor must have saved someone.", sound: .morning))
            history.append("Night \(day): nobody was hurt.")
        }
        if let end = checkEnd() { return events + end }
        accusations = []
        votes = []
        // Talk starts with a different player each day.
        let order = living
        let start = (day - 1) % order.count
        phase = .talk(Array(order[start...] + order[..<start]))
        events.append(GameEvent("Day \(day). \(living.count) players left. Time to talk."))
        return events + talkPrompt()
    }

    private func talkPrompt() -> [GameEvent] {
        guard currentSeat == me, me != nil else { return [] }
        return [GameEvent("Your turn to speak. Accuse someone, or start the vote.", sound: .turn)]
    }

    private func startVote() -> [GameEvent] {
        let order = living
        let start = day % order.count
        phase = .vote(Array(order[start...] + order[..<start]))
        votes = []
        return [GameEvent("Time to vote.", sound: .select)] + votePrompt()
    }

    private func votePrompt() -> [GameEvent] {
        guard currentSeat == me, me != nil else { return [] }
        return [GameEvent("Your vote.", sound: .turn)]
    }

    private func countVotes() -> [GameEvent] {
        var tally: [Int: Int] = [:]
        for v in votes { if let t = v.1 { tally[t, default: 0] += 1 } }
        let top = tally.values.max() ?? 0
        let leaders = tally.filter { $0.value == top }.map(\.key)
        var events: [GameEvent] = []
        if top == 0 || leaders.count > 1 {
            events.append(GameEvent("It's a tie. Nobody goes out today.", sound: .deselect))
            history.append("Day \(day): the vote tied.")
        } else {
            let t = leaders[0]
            alive[t] = false
            events.append(GameEvent(t == me ? "You're voted out with \(plural(top, "vote", "votes")). You can keep watching."
                                            : "\(name(t)) is voted out with \(plural(top, "vote", "votes")). \(name(t)) was \(roles[t].article)!",
                                    sound: isWolf(t) ? .win : .bust))
            history.append("Day \(day): \(name(t)) was voted out. They were \(roles[t].article).")
            learnFromDeath(t, byVote: true)
        }
        if let end = checkEnd() { return events + end }
        return events + startNight()
    }

    private func checkEnd() -> [GameEvent]? {
        let wolves = wolvesLeft
        let others = living.count - wolves
        var side: Role?
        if wolves == 0 { side = .villager }
        else if wolves >= others { side = .werewolf }
        guard let side else { return nil }
        winningSide = side
        phase = .over
        let wolfNames = spokenList(seats.indices.filter(isWolf).map(name))
        let human = me.map { (roles[$0] == .werewolf) == (side == .werewolf) } ?? false
        let line = side == .werewolf
            ? "The werewolves win! There are as many werewolves left as villagers. The werewolves were \(wolfNames)."
            : "The village wins! Every werewolf is out. The werewolves were \(wolfNames)."
        return [GameEvent(line, sound: human ? .win : .lose)]
    }

    // MARK: Talking

    private func accuse(_ a: Int, _ t: Int, reason: String) {
        accusations.append((a, t))
        for b in living where b != a && b != t && seats[b].isBot && !isWolf(b) {
            suspicion[b][t] += seats[a].isBot ? 0.5 : 0.8
            if reasons[b][t].isEmpty { reasons[b][t] = reason }
        }
    }

    /// Bots who already suspect the accused agree out loud; a wolf partner may push back.
    private func reactions(to a: Int, accusing t: Int) -> [GameEvent] {
        var events: [GameEvent] = []
        if seats[t].isBot && alive[t] {
            events.append(GameEvent("\(name(t)): That's not true. I'm on the village's side.", sound: .deselect))
        }
        return events
    }

    private func makeClaim(_ c: Int, about t: Int, saysWolf: Bool) -> [GameEvent] {
        let earlier = claims.first { $0.claimant != c && alive[$0.claimant] }
        claims.append(Claim(claimant: c, target: t, saysWolf: saysWolf, day: day))
        let them = said(t)
        let isIt = t == me ? (saysWolf ? "you're a werewolf!" : "you're not a werewolf.") : "\(them) \(saysWolf ? "is a werewolf!" : "is not a werewolf.")"
        var text = "\(name(c)): I'm the seer. I checked \(them), and \(isIt)"
        if let e = earlier { text = "\(name(c)): \(said(e.claimant).capitalizedFirst) \(e.claimant == me ? "are" : "is") lying. I'm the real seer, and \(isIt)" }
        if c == me { text = "You say: I'm the seer. I checked \(name(t)), and \(name(t)) \(saysWolf ? "is a werewolf!" : "is not a werewolf.")" }
        for b in living where b != c && seats[b].isBot {
            if isWolf(b) { continue }
            if roles[b] == .seer {
                // The real seer knows a fake when they hear one.
                suspicion[b][c] += 100
                continue
            }
            if let e = earlier {
                // Two seers: believe one of them.
                let believeFirst = Double.random(in: 0...1, using: &rng) < 0.55
                let liar = believeFirst ? c : e.claimant
                suspicion[b][liar] += 3
                reasons[b][liar] = "\(name(liar)) claimed to be the seer, and I don't believe it"
            } else {
                suspicion[b][c] -= 1
            }
            if saysWolf && !(earlier != nil && suspicion[b][c] > suspicion[b][earlier!.claimant]) {
                suspicion[b][t] += 3
                reasons[b][t] = "\(name(c)) said they're a werewolf"
            } else if !saysWolf {
                suspicion[b][t] -= 2
            }
        }
        return [GameEvent(text, sound: .reveal)]
    }

    private func seerClaim(_ s: Int, honest: Bool) -> [GameEvent] {
        let fresh = checks.keys.sorted().filter { !revealedChecks.contains($0) }
        guard let t = fresh.first(where: { checks[$0] == true && alive[$0] }) ?? fresh.first else { return [] }
        revealedChecks.insert(t)
        return makeClaim(s, about: t, saysWolf: checks[t]!)
    }

    private func botSpeak(_ s: Int) -> [GameEvent] {
        let others = living.filter { $0 != s }
        let n = name(s)
        // The seer reveals a werewolf they've found.
        if roles[s] == .seer, let t = checks.first(where: { $0.value && alive[$0.key] && !revealedChecks.contains($0.key) })?.key {
            revealedChecks.insert(t)
            var events = makeClaim(s, about: t, saysWolf: true)
            // A wolf who's been named may fight back with a fake claim.
            if seats[t].isBot, Int.random(in: 0..<2, using: &rng) == 0 {
                events += makeClaim(t, about: s, saysWolf: true)
            }
            return events
        }
        if isWolf(s) {
            // Push suspicion onto a villager, ideally one others already doubt.
            let targets = others.filter { !isWolf($0) }
            let seerClaimants = claims.filter { alive[$0.claimant] && !isWolf($0.claimant) && isWolf($0.target) }.map(\.claimant)
            let t = seerClaimants.first ?? targets.max { a, b in
                accusations.filter { $0.1 == a }.count < accusations.filter { $0.1 == b }.count
            } ?? targets[0]
            if day == 1 && accusations.isEmpty && Int.random(in: 0..<2, using: &rng) == 0 {
                return [GameEvent("\(n): It's too early to say. Let's listen first.")]
            }
            accuse(s, t, reason: "acc:\(s)")
            let them = t == me ? "you" : "them"
            let lines = ["I don't trust \(said(t)). Something's off about \(them).",
                         "\(said(t).capitalizedFirst) \(t == me ? "have" : "has") been too quiet. I'm watching \(them).",
                         "My gut says \(said(t)). Call it a feeling."]
            return [GameEvent("\(n): \(lines[Int.random(in: 0..<lines.count, using: &rng)])")]
        }
        guard let t = others.max(by: { suspicion[s][$0] < suspicion[s][$1] }) else { return [GameEvent("\(n) says nothing.")] }
        if suspicion[s][t] < 0.6 {
            let lines = ["I'm not sure who to trust yet.", "I need to hear more before I accuse anyone.", "Nobody stands out to me yet."]
            return [GameEvent("\(n): \(lines[Int.random(in: 0..<lines.count, using: &rng)])")]
        }
        var why = reasons[s][t]
        if why.hasPrefix("acc:"), let a = Int(why.dropFirst(4)) {
            why = a == me ? "You said so too" : "\(name(a)) thinks so too"
        }
        if t == me && why.hasPrefix("they ") { why = "you " + why.dropFirst(5) }
        accuse(s, t, reason: "acc:\(s)")
        let who = t == me ? "you're a werewolf" : "\(name(t)) is a werewolf"
        return [GameEvent("\(n): I think \(who).\(why.isEmpty ? "" : " " + why.capitalizedFirst + ".")")]
    }

    /// Everyone on the village's side learns from who went out and what they were.
    private func learnFromDeath(_ t: Int, byVote: Bool) {
        let wolf = isWolf(t)
        for b in living where seats[b].isBot && !isWolf(b) {
            if byVote {
                for v in votes where v.0 != b && alive[v.0] {
                    if v.1 == t { suspicion[b][v.0] += wolf ? -0.6 : 0.7 }
                    else if wolf { suspicion[b][v.0] += 0.3 }
                    if v.1 == t && !wolf { reasons[b][v.0] = "they voted out \(said(t)), who was \(roles[t].article)" }
                    if v.1 != t && wolf && v.1 != nil { reasons[b][v.0] = "they didn't vote for \(said(t)), who was a werewolf" }
                }
            }
            for (a, x) in accusations where x == t && alive[a] && a != b {
                suspicion[b][a] += wolf ? -0.8 : 0.6
                if !wolf { reasons[b][a] = "they accused \(said(t)), who was \(roles[t].article)" }
            }
            // Someone who called a werewolf a werewolf is probably honest; claims about a villager are lies.
            for c in claims where c.target == t && alive[c.claimant] && c.claimant != b {
                if c.saysWolf == wolf { suspicion[b][c.claimant] -= 3 }
                else { suspicion[b][c.claimant] += 5; reasons[b][c.claimant] = "they lied about \(said(t))" }
            }
            if !byVote {
                // The werewolves attacked someone; the people that person suspected look a little worse.
                for (a, x) in accusations where a == t && alive[x] && x != b { suspicion[b][x] += 0.3 }
            }
        }
    }

    // MARK: Bot

    public func botChoice() -> String {
        guard let s = currentSeat else { return "" }
        switch phase {
        case .setup: return "start"
        case .over: return ""
        case .night(let steps):
            let others = living.filter { $0 != s }
            switch steps[0] {
            case .werewolf:
                let prey = others.filter { !isWolf($0) }
                // The open seer first, then whoever is hunting the wolves, then anyone.
                if let seer = claims.last(where: { alive[$0.claimant] && !isWolf($0.claimant) })?.claimant, prey.contains(seer) { return "attack:\(seer)" }
                let hunter = prey.max { a, b in
                    accusations.filter { $0.0 == a && isWolf($0.1) }.count < accusations.filter { $0.0 == b && isWolf($0.1) }.count
                }
                if let h = hunter, accusations.contains(where: { $0.0 == h && isWolf($0.1) }) { return "attack:\(h)" }
                return "attack:\(prey.randomElement(using: &rng)!)"
            case .seer:
                let unchecked = others.filter { checks[$0] == nil }
                let pool = unchecked.isEmpty ? others : unchecked
                return "check:\(pool.max { suspicion[s][$0] < suspicion[s][$1] }!)"
            default:
                let options = living.filter { $0 != lastProtected }
                if let seer = claims.last(where: { alive[$0.claimant] && options.contains($0.claimant) && suspicion[s][$0.claimant] < 1 })?.claimant {
                    return "protect:\(seer)"
                }
                if options.contains(s) && Int.random(in: 0..<3, using: &rng) == 0 { return "protect:\(s)" }
                let trusted = options.min { suspicion[s][$0] < suspicion[s][$1] }!
                return "protect:\(trusted)"
            }
        case .talk:
            return seats[s].isBot ? "speak" : "done"
        case .vote:
            let others = living.filter { $0 != s }
            if isWolf(s) {
                // Join the crowd against a villager, or pick the biggest threat.
                var tally: [Int: Int] = [:]
                for v in votes { if let t = v.1, !isWolf(t) { tally[t, default: 0] += 1 } }
                if let top = tally.max(by: { $0.value < $1.value })?.key { return "vote:\(top)" }
                let accusedNonWolf = accusations.map(\.1).filter { !isWolf($0) && alive[$0] && $0 != s }
                if let t = accusedNonWolf.first { return "vote:\(t)" }
                return "vote:\(others.filter { !isWolf($0) }.randomElement(using: &rng)!)"
            }
            let t = others.max { suspicion[s][$0] < suspicion[s][$1] }!
            return "vote:\(t)"
        }
    }
}
