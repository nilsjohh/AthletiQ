import SwiftUI

// MARK: - Levels

struct PredictionLevel: Identifiable, Hashable {
    let index: Int
    let name: String
    /// Weekly points needed to move up (nil at the top).
    let promote: Int?
    /// Fewer weekly points than this drops you a level (nil at the bottom).
    let relegate: Int?
    let colors: [String]
    var id: Int { index }

    static let all: [PredictionLevel] = [
        .init(index: 0, name: "Casual", promote: 8, relegate: nil, colors: ["8E8E93", "3A3A3C"]),
        .init(index: 1, name: "Amateur", promote: 12, relegate: 4, colors: ["D7925B", "6B3E1D"]),
        .init(index: 2, name: "Semi-Pro", promote: 17, relegate: 7, colors: ["D9DEE6", "5C6470"]),
        .init(index: 3, name: "Pro", promote: 22, relegate: 10, colors: ["FFD54F", "8A6A12"]),
        .init(index: 4, name: "World Class", promote: 28, relegate: 14, colors: ["7DD3FC", "3730A3"]),
        .init(index: 5, name: "Q Level", promote: nil, relegate: 18, colors: ["FFFFFF", "0A0A0B"]),
    ]

    static func at(_ i: Int) -> PredictionLevel { all[max(0, min(all.count - 1, i))] }
    var isTop: Bool { promote == nil }
}

// MARK: - Picks

enum PickTarget: Codable, Hashable {
    case match(path: String, gameID: String)
    case fight(cardID: String, fightID: String)
    case race(path: String, raceID: String)
    case golf(path: String, tournamentID: String, startDate: String)
    case tennis(path: String, tournamentID: String, matchID: String)
}

enum PickStatus: String, Codable { case open, won, lost, void }

struct Prediction: Codable, Identifiable, Hashable {
    var id: String
    var target: PickTarget
    var leaguePath: String
    var title: String
    var date: Date
    /// "home" / "away" / "draw", or an athlete id / driver name.
    var pick: String
    var pickLabel: String
    var value: Int
    var status: PickStatus = .open
    var points: Int = 0
    var streakBonus: Int = 0
    var result: String?
    var placed: Date = Date()
    /// 3 while a Big Prediction boost is active.
    var multiplier: Int = 1

    var league: LeagueRef? { Catalog.league(leaguePath) }
}

struct WeekRecord: Codable, Hashable, Identifiable {
    let weekStart: Date
    let points: Int
    let picks: Int
    let correct: Int
    let levelBefore: Int
    let levelAfter: Int
    var id: Date { weekStart }
    var movement: Int { levelAfter - levelBefore }
}

/// A level change waiting to be celebrated on screen.
struct LevelChange: Equatable {
    let from: Int
    let to: Int
    let points: Int
}

// MARK: - Points

enum PickValue {
    static let weeklyPicks = 12
    static let race = 8
    static let golf = 10
    static let athleteMatch = 3

    /// Favourites are worth 2, coin flips 3, long shots up to 6.
    static func fromProbability(_ p: Double?) -> Int {
        guard let p, p > 0 else { return 3 }
        return max(2, min(6, Int((1.5 / p).rounded())))
    }
}

// MARK: - Store

@Observable @MainActor
final class Predictions {
    static let shared = Predictions()

    private(set) var picks: [Prediction] = []
    private(set) var level = 0
    private(set) var bestLevel = 0
    private(set) var history: [WeekRecord] = []
    private(set) var bigCalls: [BigCall] = []
    /// Picks left that score triple after a correct Big Prediction.
    private(set) var boostRemaining = 0
    /// After a correct Big Prediction, Q Level can't be lost until this week has been played.
    private var protectedUntil: Date?
    var celebration: LevelChange?
    var bigWin: BigCall?
    private var lastProcessedWeek: Date?
    private(set) var settling = false

    private struct Saved: Codable {
        var picks: [Prediction]
        var level: Int
        var bestLevel: Int
        var history: [WeekRecord]
        var lastProcessedWeek: Date?
        var bigCalls: [BigCall]?
        var boostRemaining: Int?
        var protectedUntil: Date?
    }
    private let key = "predictions.v1"

    static var calendar: Calendar = {
        var c = Calendar(identifier: .iso8601)
        c.firstWeekday = 2
        return c
    }()

    static func weekStart(_ d: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: d)?.start ?? calendar.startOfDay(for: d)
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: key), let s = try? JSONDecoder().decode(Saved.self, from: data) {
            picks = s.picks; level = s.level; bestLevel = s.bestLevel; history = s.history; lastProcessedWeek = s.lastProcessedWeek
            bigCalls = s.bigCalls ?? []; boostRemaining = s.boostRemaining ?? 0; protectedUntil = s.protectedUntil
        }
    }

    private func save() {
        let s = Saved(picks: picks, level: level, bestLevel: bestLevel, history: history, lastProcessedWeek: lastProcessedWeek,
                      bigCalls: bigCalls, boostRemaining: boostRemaining, protectedUntil: protectedUntil)
        UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: key)
    }

    // Current week

    var currentWeek: Date { Self.weekStart(Date()) }
    var weekEnd: Date { Self.calendar.date(byAdding: .day, value: 7, to: currentWeek) ?? Date() }
    func picks(in week: Date) -> [Prediction] { picks.filter { Self.weekStart($0.placed) == week } }
    var thisWeek: [Prediction] { picks(in: currentWeek) }
    var weekPoints: Int { thisWeek.reduce(0) { $0 + $1.points } }
    var picksLeft: Int { max(0, PickValue.weeklyPicks - thisWeek.filter { $0.status != .void }.count) }
    var open: [Prediction] { picks.filter { $0.status == .open }.sorted { $0.date < $1.date } }
    var settled: [Prediction] { picks.filter { $0.status != .open }.sorted { $0.date > $1.date } }
    var current: PredictionLevel { .at(level) }
    var totalPoints: Int { picks.reduce(0) { $0 + $1.points } }
    var accuracy: Double? {
        let done = picks.filter { $0.status == .won || $0.status == .lost }
        return done.isEmpty ? nil : Double(done.filter { $0.status == .won }.count) / Double(done.count)
    }
    var streak: Int {
        var n = 0
        for p in picks.filter({ $0.status == .won || $0.status == .lost }).sorted(by: { $0.date > $1.date }) {
            if p.status == .won { n += 1 } else { break }
        }
        return n
    }

    /// Progress toward promotion this week (0...1).
    var promotionProgress: Double {
        guard let target = current.promote else { return min(1, Double(weekPoints) / Double(current.relegate ?? 1)) }
        return min(1, Double(weekPoints) / Double(target))
    }

    // Picking

    func pick(for id: String) -> Prediction? { picks.first { $0.id == id } }

    func canPick(_ id: String) -> Bool { pick(for: id) != nil || picksLeft > 0 }

    /// Place or change a pick. Tapping the same choice again removes it.
    func place(_ p: Prediction) {
        guard p.date > Date() else { return }
        if let i = picks.firstIndex(where: { $0.id == p.id }) {
            guard picks[i].status == .open else { return }
            if picks[i].pick == p.pick {
                if picks[i].multiplier > 1 { boostRemaining += 1 }   // hand the boost back
                picks.remove(at: i)
            } else {
                var np = p; np.placed = picks[i].placed; np.multiplier = picks[i].multiplier; picks[i] = np
            }
        } else {
            guard picksLeft > 0 else { return }
            var np = p
            if boostRemaining > 0 { np.multiplier = Self.boostMultiplier; boostRemaining -= 1 }
            picks.append(np)
        }
        if lastProcessedWeek == nil { lastProcessedWeek = Self.calendar.date(byAdding: .day, value: -7, to: currentWeek) }
        save()
    }

    // Settling

    func refresh() async {
        guard !settling else { return }
        settling = true
        defer { settling = false }
        let due = picks.filter { $0.status == .open && $0.date < Date() }
        var outcomes: [String: (PickStatus, String?)] = [:]
        await withTaskGroup(of: (String, PickStatus, String?)?.self) { g in
            for p in due { g.addTask { await Self.resolve(p).map { (p.id, $0.0, $0.1) } } }
            for await r in g { if let r { outcomes[r.0] = (r.1, r.2) } }
        }
        // Apply in kick-off order so streak bonuses are fair.
        for id in due.sorted(by: { $0.date < $1.date }).map(\.id) {
            guard let (status, result) = outcomes[id], let i = picks.firstIndex(where: { $0.id == id }) else { continue }
            let run = streak
            picks[i].status = status
            picks[i].result = result
            if status == .won {
                picks[i].streakBonus = min(3, run)
                picks[i].points = (picks[i].value + picks[i].streakBonus) * picks[i].multiplier
            }
        }
        processWeeks()
        await settleBigCalls()
        save()
        await GameCenter.shared.submit(weekPoints)
    }

    /// Promote or relegate for every finished week.
    private func processWeeks() {
        guard var last = lastProcessedWeek else { return }
        let cal = Self.calendar
        while let next = cal.date(byAdding: .day, value: 7, to: last), next < currentWeek {
            let weekPicks = picks(in: next)
            // Wait for late results, up to two days into the following week.
            if weekPicks.contains(where: { $0.status == .open }),
               Date() < cal.date(byAdding: .day, value: 9, to: next) ?? Date() { break }
            for i in picks.indices where Self.weekStart(picks[i].placed) == next && picks[i].status == .open { picks[i].status = .void }
            let pts = weekPicks.reduce(0) { $0 + $1.points }
            let lv = PredictionLevel.at(level)
            var newLevel = level
            if let up = lv.promote, pts >= up { newLevel += 1 }
            else if let down = lv.relegate, pts < down, next >= (protectedUntil ?? .distantPast) { newLevel -= 1 }
            history.append(WeekRecord(weekStart: next, points: pts, picks: weekPicks.count,
                                      correct: weekPicks.filter { $0.status == .won }.count, levelBefore: level, levelAfter: newLevel))
            if newLevel != level { celebration = LevelChange(from: level, to: newLevel, points: pts) }
            level = newLevel
            bestLevel = max(bestLevel, level)
            last = next
        }
        lastProcessedWeek = last
        history = Array(history.suffix(52))
        picks = picks.filter { $0.status == .open || Date().timeIntervalSince($0.date) < 120 * 86400 }
    }

    // Big Predictions

    func bigCall(_ comp: BigCompetition, season: Int) -> BigCall? { bigCalls.first { $0.path == comp.path && $0.season == season } }

    /// Locks in a season call. It can never be changed.
    func lockBigCall(_ comp: BigCompetition, team: TeamInfo) {
        let season = comp.season()
        guard comp.isOpen(season), bigCall(comp, season: season) == nil else { return }
        bigCalls.append(BigCall(path: comp.path, season: season, teamID: team.id, teamName: team.name,
                                teamLogo: team.logo, teamColor: team.colorHex))
        save()
    }

    private func settleBigCalls() async {
        for i in bigCalls.indices where bigCalls[i].status == .open {
            guard let comp = BigCompetition.all.first(where: { $0.path == bigCalls[i].path }), let league = comp.league,
                  Date() >= comp.resolves(bigCalls[i].season) else { continue }
            let season = bigCalls[i].season
            let champion: TeamInfo?
            switch comp.decider {
            case .table:
                champion = await ESPN.standings(league, season: season).groups.first?.rows.first?.team
            case .final(let months, let offset):
                let y = season + offset
                champion = await ESPN.finalWinner(league, months: months.map { "\(y)\(String(format: "%02d", $0))" })
            }
            guard let champion else { continue }
            bigCalls[i].winnerName = champion.name
            if champion.id == bigCalls[i].teamID {
                bigCalls[i].status = .won
                level = PredictionLevel.all.count - 1
                bestLevel = level
                boostRemaining += Self.boostPicks
                protectedUntil = Self.calendar.date(byAdding: .day, value: 7, to: currentWeek)
                bigWin = bigCalls[i]
            } else {
                bigCalls[i].status = .lost
            }
        }
    }

    private static func resolve(_ p: Prediction) async -> (PickStatus, String?)? {
        let stale = Date().timeIntervalSince(p.date) > 5 * 86400
        switch p.target {
        case .match(let path, let id):
            guard let g = await ESPN.summary(path, id: id)?.game else { return stale ? (.void, nil) : nil }
            let low = g.detail.lowercased()
            if low.contains("postponed") || low.contains("canceled") || low.contains("cancelled") || low.contains("abandoned") { return (.void, g.detail) }
            guard g.state == .post, let h = g.home.scoreValue, let a = g.away.scoreValue else { return stale ? (.void, nil) : nil }
            var outcome = h > a ? "home" : (a > h ? "away" : "draw")
            if outcome == "draw", g.home.winner == true { outcome = "home" }   // shoot-outs / overtime
            if outcome == "draw", g.away.winner == true { outcome = "away" }
            return (p.pick == outcome ? .won : .lost, "\(g.home.team.abbreviation) \(g.home.score ?? "") – \(g.away.score ?? "") \(g.away.team.abbreviation)")

        case .fight(let cardID, let fightID):
            guard let ufc = Catalog.league("mma/ufc"),
                  let fight = await ESPN.fightCards(ufc).first(where: { $0.id == cardID })?.fights.first(where: { $0.id == fightID }),
                  fight.state == .post else { return stale ? (.void, nil) : nil }
            guard let w = fight.fighters.first(where: { $0.winner == true }) else { return (.void, "No contest") }
            return (w.athlete.id == p.pick ? .won : .lost, "\(w.athlete.name) won")

        case .race(let path, let raceID):
            guard let l = Catalog.league(path),
                  let race = await ESPN.raceSeason(l).first(where: { $0.id == raceID }),
                  let session = race.mainSession, session.state == .post,
                  let w = session.results.first(where: { $0.winner }) ?? session.results.first(where: { $0.position == 1 })
            else { return stale ? (.void, nil) : nil }
            let won = w.athlete.id == p.pick || w.athlete.name.lowercased() == p.pick.lowercased()
            return (won ? .won : .lost, "\(w.athlete.name) won")

        case .golf(let path, _, let start):
            guard let l = Catalog.league(path), let t = await ESPN.tournament(l, startDate: start)?.golfTournament(),
                  t.state == .post, let w = t.players.first else { return Date().timeIntervalSince(p.date) > 10 * 86400 ? (.void, nil) : nil }
            return (w.athlete.id == p.pick ? .won : .lost, "\(w.athlete.name) won")

        case .tennis(let path, let tid, let mid):
            guard let l = Catalog.league(path) else { return nil }
            let events = await ESPN.tournaments(l).current
            guard let t = events.compactMap({ $0.tennisTournament() }).first(where: { $0.id == tid }),
                  let m = t.matches.first(where: { $0.id == mid }), m.state == .post else { return stale ? (.void, nil) : nil }
            guard let w = m.players.first(where: { $0.winner == true }) else { return (.void, m.detail) }
            return (w.athlete.id == p.pick ? .won : .lost, "\(w.athlete.name) won")
        }
    }
}

// MARK: - Big Predictions (season-long calls)

struct BigCompetition: Identifiable, Hashable {
    enum Decider: Hashable { case table, final(months: [Int], yearOffset: Int) }
    let path: String
    let question: String
    /// Month the season starts; dates in or after it belong to that season.
    let seasonStartMonth: Int
    /// Last day to make the call: month/day, and whether it falls in the season's second calendar year.
    let deadline: (month: Int, day: Int, nextYear: Bool)
    /// When the result is known (first day of the month, in the season's second year unless the season is one calendar year).
    let resolveMonth: Int
    let resolveNextYear: Bool
    let decider: Decider
    var id: String { path }
    var league: LeagueRef? { Catalog.league(path) }

    static func == (a: Self, b: Self) -> Bool { a.path == b.path }
    func hash(into h: inout Hasher) { h.combine(path) }

    static let all: [BigCompetition] = [
        .init(path: "soccer/eng.1", question: "Who wins the Premier League?", seasonStartMonth: 7, deadline: (12, 31, false), resolveMonth: 6, resolveNextYear: true, decider: .table),
        .init(path: "soccer/esp.1", question: "Who wins LaLiga?", seasonStartMonth: 7, deadline: (12, 31, false), resolveMonth: 6, resolveNextYear: true, decider: .table),
        .init(path: "soccer/ita.1", question: "Who wins Serie A?", seasonStartMonth: 7, deadline: (12, 31, false), resolveMonth: 6, resolveNextYear: true, decider: .table),
        .init(path: "soccer/ger.1", question: "Who wins the Bundesliga?", seasonStartMonth: 7, deadline: (12, 31, false), resolveMonth: 6, resolveNextYear: true, decider: .table),
        .init(path: "soccer/fra.1", question: "Who wins Ligue 1?", seasonStartMonth: 7, deadline: (12, 31, false), resolveMonth: 6, resolveNextYear: true, decider: .table),
        .init(path: "soccer/uefa.champions", question: "Who wins the Champions League?", seasonStartMonth: 7, deadline: (1, 31, true), resolveMonth: 7, resolveNextYear: true, decider: .final(months: [5, 6], yearOffset: 1)),
        .init(path: "basketball/nba", question: "Who wins the NBA title?", seasonStartMonth: 10, deadline: (1, 31, true), resolveMonth: 7, resolveNextYear: true, decider: .final(months: [6], yearOffset: 1)),
        .init(path: "football/nfl", question: "Who wins the Super Bowl?", seasonStartMonth: 9, deadline: (10, 31, false), resolveMonth: 3, resolveNextYear: true, decider: .final(months: [2], yearOffset: 1)),
        .init(path: "hockey/nhl", question: "Who wins the Stanley Cup?", seasonStartMonth: 10, deadline: (1, 31, true), resolveMonth: 7, resolveNextYear: true, decider: .final(months: [6], yearOffset: 1)),
        .init(path: "baseball/mlb", question: "Who wins the World Series?", seasonStartMonth: 1, deadline: (5, 31, false), resolveMonth: 12, resolveNextYear: false, decider: .final(months: [10, 11], yearOffset: 0)),
    ]

    private static var cal: Calendar { Calendar(identifier: .gregorian) }

    /// The season (by starting year) that is current on `date`.
    func season(on date: Date = Date()) -> Int {
        let c = Self.cal.dateComponents([.year, .month], from: date)
        return (c.month ?? 1) >= seasonStartMonth ? (c.year ?? 2026) : (c.year ?? 2026) - 1
    }

    func label(_ season: Int) -> String {
        seasonStartMonth == 1 ? "\(season)" : "\(season)–\(String((season + 1) % 100).leftPadded(2))"
    }

    func closes(_ season: Int) -> Date {
        let y = season + (deadline.nextYear ? 1 : 0)
        let d = Self.cal.date(from: DateComponents(year: y, month: deadline.month, day: deadline.day)) ?? Date()
        return Self.cal.date(byAdding: .day, value: 1, to: d) ?? d   // end of that day
    }

    func resolves(_ season: Int) -> Date {
        Self.cal.date(from: DateComponents(year: season + (resolveNextYear ? 1 : 0), month: resolveMonth, day: 1)) ?? Date()
    }

    func isOpen(_ season: Int, now: Date = Date()) -> Bool { now < closes(season) }
}

private extension String {
    func leftPadded(_ n: Int) -> String { String(repeating: "0", count: max(0, n - count)) + self }
}

struct BigCall: Codable, Identifiable, Hashable {
    let path: String
    let season: Int
    let teamID: String
    let teamName: String
    let teamLogo: URL?
    let teamColor: String?
    var status: PickStatus = .open
    var winnerName: String?
    var placed = Date()
    var id: String { "\(path)|\(season)" }
}

extension Predictions {
    static let boostMultiplier = 3
    static let boostPicks = 10
}
