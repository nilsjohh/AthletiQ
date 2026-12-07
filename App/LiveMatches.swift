import Foundation
import SwiftUI

#if os(iOS)
import ActivityKit
import BackgroundTasks

/// Starts a Live Activity when one of your favourite teams kicks off, keeps the score up to date,
/// and ends it shortly after the final whistle. Nothing shows when your teams aren't playing.
///
/// Updates come from the app itself (while open, and through background refresh when iOS allows it),
/// so on the lock screen the score can lag by a few minutes when the app hasn't been opened.
@MainActor
final class LiveMatches {
    static let shared = LiveMatches()
    static let refreshID = "com.nilsjohansson.athletiq.live"
    static let maxActivities = 3

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "live.enabled") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "live.enabled")
            Task { newValue ? await sync() : await endAll() }
        }
    }

    private var syncing = false

    /// Competitions a favourite club can also play in, besides its own league.
    private static let footballCups = ["soccer/uefa.champions", "soccer/uefa.europa", "soccer/uefa.europa.conf", "soccer/eng.fa"]

    func sync(forcing forced: (path: String, id: String)? = nil) async {
        guard !syncing, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        syncing = true
        defer { syncing = false; scheduleRefresh() }

        let favs = Favorites.shared.teams
        var paths = Set(favs.map(\.key.leaguePath))
        if favs.contains(where: { $0.key.leaguePath.hasPrefix("soccer") }) { paths.formUnion(Self.footballCups) }
        if let forced { paths.insert(forced.path) }

        // Today's games that involve a favourite (or the forced test game).
        var games: [String: (Game, String)] = [:]   // game id → (game, favourite team id)
        await withTaskGroup(of: [Game].self) { group in
            for p in paths { if let l = Catalog.league(p) { group.addTask { await ESPN.todaysGames(l) } } }
            for await list in group {
                for g in list {
                    if let forced, g.id == forced.id { games[g.id] = (g, g.home.team.id); continue }
                    let ids = favs.filter { $0.key.leaguePath.split(separator: "/").first == g.leaguePath?.split(separator: "/").first }.map(\.key.id)
                    if let fav = [g.home.team.id, g.away.team.id].first(where: ids.contains) { games[g.id] = (g, fav) }
                }
            }
        }

        let running = Activity<MatchAttributes>.activities
        for a in running {
            guard let (g, _) = games[a.attributes.gameID] else {
                // Not in today's list any more (past midnight etc.): finish it.
                if a.activityState == .active { await a.end(nil, dismissalPolicy: .default) }
                continue
            }
            let state = await content(g)
            if g.state == .post && g.id != forced?.id {
                await a.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(20 * 60)))
            } else if state != a.content.state {
                await a.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(20 * 60)))
            }
        }

        guard enabled || forced != nil else { return }
        let runningIDs = Set(running.map(\.attributes.gameID))
        let startable = games.values.filter { g, _ in
            !runningIDs.contains(g.id) && (g.state == .live || (g.state == .pre && g.date.timeIntervalSinceNow < 10 * 60))
                || g.id == forced?.id && !runningIDs.contains(g.id)
        }
        .sorted { $0.0.date < $1.0.date }
        for (g, fav) in startable.prefix(max(0, Self.maxActivities - running.count)) {
            await start(g, favoriteID: fav)
        }
    }

    private func start(_ g: Game, favoriteID: String) async {
        guard let path = g.leaguePath else { return }
        await SharedLogos.store(g.home.team.id, from: LogoBook.team(g.home.team, size: 90) ?? g.home.team.logo)
        await SharedLogos.store(g.away.team.id, from: LogoBook.team(g.away.team, size: 90) ?? g.away.team.logo)
        func team(_ t: TeamInfo) -> MatchAttributes.Team {
            .init(id: t.id, abbreviation: t.abbreviation, shortName: t.shortName, colorHex: t.colorHex)
        }
        let attrs = MatchAttributes(path: path, gameID: g.id, league: Catalog.league(path)?.short ?? g.competition ?? "",
                                    home: team(g.home.team), away: team(g.away.team), favoriteID: favoriteID)
        let state = await content(g)
        _ = try? Activity.request(attributes: attrs, content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(20 * 60)))
    }

    private func content(_ g: Game) async -> MatchAttributes.ContentState {
        var goal: (String, String?)? = nil
        if let path = g.leaguePath, path.hasPrefix("soccer"), g.state != .pre,
           let d = await ESPN.summary(path, id: g.id), let e = d.keyEvents.last(where: \.isGoal) {
            let full = e.scorer ?? "Goal"
            let surname = full.split(separator: " ").count > 1 ? full.split(separator: " ").dropFirst().joined(separator: " ") : full
            goal = ("\(surname) \(e.clock)", e.teamID)
        }
        let clock: String
        switch g.state {
        case .pre: clock = Fmt.time(g.date)
        case .live: clock = g.liveLabel
        case .post: clock = g.shortDetail.isEmpty ? "Final" : g.shortDetail
        }
        return .init(homeScore: g.home.score ?? "0", awayScore: g.away.score ?? "0", clock: clock,
                     state: g.state.rawValue, lastGoal: goal?.0, lastGoalTeamID: goal?.1)
    }

    func endAll() async {
        for a in Activity<MatchAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
    }

    /// Ask iOS to wake the app again soon while a match is on (it decides the exact timing).
    func scheduleRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        req.earliestBeginDate = Date().addingTimeInterval(Activity<MatchAttributes>.activities.isEmpty ? 30 * 60 : 5 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }
}

/// On/off for the match Live Activities, shown under "Pick your teams".
struct LiveActivityToggle: View {
    @State private var on = LiveMatches.shared.enabled
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "lock.iphone").font(.system(size: 18)).frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AQ.fill))
            VStack(alignment: .leading, spacing: 2) {
                Text("Live on your Lock Screen").font(.system(size: 15, weight: .bold))
                Text("Your teams' scores appear on the Lock Screen and Dynamic Island while they play.")
                    .font(.system(size: 12)).foregroundStyle(AQ.secondary)
            }
            Spacer()
            Toggle("", isOn: $on).labelsHidden()
                .onChange(of: on) { _, v in LiveMatches.shared.enabled = v }
        }
        .card(padding: 14, radius: 18)
    }
}
#endif
