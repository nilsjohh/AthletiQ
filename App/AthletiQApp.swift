import SwiftUI
import WidgetKit

@main
struct AthletiQApp: App {
    init() {
        #if os(macOS)
        // Dark only: title bar, toolbar, menus and sheets ignore the system's light appearance.
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        #endif
    }

    var body: some Scene {
        WindowGroup("AthletiQ") {
            RootView()
                .preferredColorScheme(.dark)
                .modifier(PlatformWindow())
                .onAppear {
                    WidgetCenter.shared.reloadAllTimelines()
                    GameCenter.shared.start()
                }
                .onOpenURL { url in
                    // athletiq://game/<league~path>/<id> from the Live Activity
                    let parts = url.pathComponents.filter { $0 != "/" }
                    if url.host() == "game", parts.count == 2 {
                        Router.shared.path = [.game(path: parts[0].replacingOccurrences(of: "~", with: "/"), id: parts[1])]
                    }
                }
                #if os(iOS)
                .task {
                    // Keep your teams' Live Activities current while the app is open.
                    var forced: (String, String)? = nil
                    if let f = UserDefaults.standard.string(forKey: "AQLive")?.split(separator: ":").map(String.init), f.count == 2 { forced = (f[0], f[1]) }
                    while !Task.isCancelled {
                        await LiveMatches.shared.sync(forcing: forced.map { (path: $0.0, id: $0.1) })
                        try? await Task.sleep(for: .seconds(30))
                    }
                }
                #endif
        }
        #if os(iOS)
        .backgroundTask(.appRefresh(LiveMatches.refreshID)) {
            await LiveMatches.shared.sync()
        }
        #endif
        #if os(macOS)
        .defaultSize(width: 1320, height: 900)
        .windowToolbarStyle(.unified(showsTitle: false))
        #endif
    }
}

// MARK: - Navigation

enum Route: Hashable {
    case sport(SportID)
    case league(String)
    case team(TeamKey)
    case game(path: String, id: String)
    case bracket(String)
    case fightCard(FightCard)
    case race(RaceWeekend, String)
    case golf(String, startDate: String, name: String)
    case tennis(TennisTournament, String)
    case predictions
    case bigPredictions
}

@Observable @MainActor
final class Router {
    static let shared = Router()
    var path: [Route] = []
    func push(_ r: Route) { withAnimation(AQ.snappy) { path.append(r) } }
    func team(_ team: TeamInfo, _ leaguePath: String?) {
        guard let leaguePath else { return }
        push(.team(TeamKey(leaguePath: leaguePath, id: team.id)))
    }
}

enum SidebarItem: Hashable {
    case home
    case sport(SportID)
    case league(String)
    case team(TeamKey)
}

// MARK: - Favourites

struct FavoriteTeam: Codable, Hashable, Identifiable {
    let key: TeamKey
    let name: String
    let logo: URL?
    let colorHex: String?
    var id: String { "\(key.leaguePath)|\(key.id)" }
}

@Observable @MainActor
final class Favorites {
    static let shared = Favorites()
    private(set) var teams: [FavoriteTeam] = []
    private(set) var leagues: [String] = []

    init() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "fav.teams"), let t = try? JSONDecoder().decode([FavoriteTeam].self, from: data) { teams = t }
        leagues = d.stringArray(forKey: "fav.leagues") ?? []
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(try? JSONEncoder().encode(teams), forKey: "fav.teams")
        d.set(leagues, forKey: "fav.leagues")
    }

    func isFavorite(team key: TeamKey) -> Bool { teams.contains { $0.key.id == key.id && $0.key.leaguePath.split(separator: "/").first == key.leaguePath.split(separator: "/").first } }
    func isFavorite(league path: String) -> Bool { leagues.contains(path) }

    func toggle(team info: TeamInfo, key: TeamKey) {
        if isFavorite(team: key) {
            teams.removeAll { $0.key.id == key.id && $0.key.leaguePath.split(separator: "/").first == key.leaguePath.split(separator: "/").first }
        } else {
            teams.append(FavoriteTeam(key: key, name: info.name, logo: info.darkLogo ?? info.logo, colorHex: info.colorHex))
        }
        save()
    }

    func toggle(league path: String) {
        if let i = leagues.firstIndex(of: path) { leagues.remove(at: i) } else { leagues.append(path) }
        save()
    }
}

// MARK: - Root

struct RootView: View {
    @Bindable private var router = Router.shared

    private var profile: ProfileState { ProfileState.shared }

    var body: some View {
        ZStack {
            NavigationStack(path: $router.path) {
                HomeView(selection: .constant(.home))
                    .navigationDestination(for: Route.self) { destination($0) }
            }
            if profile.isPresented {
                QProfileView()
                    .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.04)), removal: .opacity.combined(with: .scale(scale: 0.96))))
                    .zIndex(1)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                if !router.path.isEmpty {
                    Button {
                        withAnimation(AQ.spring) { router.path.removeAll() }
                    } label: {
                        Label("Home", systemImage: "house")
                    }
                    .help("Back to Home")
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .animation(AQ.spring, value: router.path.isEmpty)
        #if DEBUG
        .task { await openDebugRoute() }
        #endif
    }

    #if DEBUG
    /// Screenshots only: `-AQRoute team:soccer/eng.1:359`, `game:soccer/eng.1:<id>`, `league:<path>`, `bracket:<path>`, `sport:<id>`.
    private func openDebugRoute() async {
        guard let r = UserDefaults.standard.string(forKey: "AQRoute") else { return }
        let parts = r.split(separator: ":", maxSplits: 2).map(String.init)
        try? await Task.sleep(for: .milliseconds(300))
        switch parts.first {
        case "team" where parts.count == 3: router.path = [.team(TeamKey(leaguePath: parts[1], id: parts[2]))]
        case "game" where parts.count == 3: router.path = [.game(path: parts[1], id: parts[2])]
        case "league" where parts.count >= 2: router.path = [.league(parts[1])]
        case "bracket" where parts.count >= 2: router.path = [.bracket(parts[1])]
        case "sport" where parts.count >= 2: if let s = SportID(rawValue: parts[1]) { router.path = [.sport(s)] }
        case "profile": ProfileState.shared.open()
        case "predictions": router.path = [.predictions]
        case "big": router.path = [.predictions, .bigPredictions]
        default: break
        }
    }
    #endif

    @ViewBuilder private func destination(_ r: Route) -> some View {
        switch r {
        case .sport(let s): SportView(sport: s)
        case .league(let p): LeagueView(path: p)
        case .team(let k): TeamView(key: k)
        case .game(let p, let id): GameView(path: p, id: id)
        case .bracket(let p): BracketPage(path: p)
        case .fightCard(let c): FightCardView(card: c)
        case .race(let r, let p): RaceView(race: r, path: p)
        case .golf(let p, let start, let name): GolfTournamentView(path: p, startDate: start, name: name)
        case .tennis(let t, let p): TennisTournamentView(tournament: t, path: p)
        case .predictions: PredictionsView()
        case .bigPredictions: BigPredictionsView()
        }
    }
}

struct Wordmark: View {
    var size: CGFloat = 18
    var body: some View {
        HStack(spacing: size * 0.45) {
            AppMark(size: size * 1.45)
            Text("AthletiQ")
                .font(.system(size: size, weight: .semibold))
                .tracking(-0.2)
                .foregroundStyle(.primary)
        }
    }
}

/// The app mark: a black rounded square with a single white "Q" ring.
struct AppMark: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: "2A2A2D"), Color(hex: "0A0A0B")], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
            QGlyph().fill(.white).frame(width: size * 0.56, height: size * 0.56)
        }
        .frame(width: size, height: size)
    }
}

/// A ring with a short diagonal tail.
struct QGlyph: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width
        let lw = w * 0.17
        var p = Path()
        p.addEllipse(in: r.insetBy(dx: lw / 2, dy: lw / 2))
        let ring = p.strokedPath(StrokeStyle(lineWidth: lw))
        var tail = Path()
        tail.move(to: CGPoint(x: r.minX + w * 0.62, y: r.minY + w * 0.62))
        tail.addLine(to: CGPoint(x: r.minX + w * 0.98, y: r.minY + w * 0.98))
        return ring.union(tail.strokedPath(StrokeStyle(lineWidth: lw, lineCap: .round)))
    }
}

/// Mac: minimum window size. iPhone: tell every screen to use its compact layout.
struct PlatformWindow: ViewModifier {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    func body(content: Content) -> some View {
        #if os(macOS)
        content.frame(minWidth: 1040, minHeight: 700)
        #else
        content.environment(\.isCompact, sizeClass == .compact)
        #endif
    }
}
