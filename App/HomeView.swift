import SwiftUI

@MainActor
final class LeagueLogoStore {
    static let shared = LeagueLogoStore()
    private var logos: [String: URL] = [:]
    private var inflight: [String: Task<URL?, Never>] = [:]
    func cached(_ path: String) -> URL? { logos[path] }
    func logo(_ league: LeagueRef) async -> URL? {
        if let l = logos[league.path] { return l }
        if let t = inflight[league.path] { return await t.value }
        let t = Task { await ESPN.leagueLogo(league) }
        inflight[league.path] = t
        let u = await t.value
        inflight[league.path] = nil
        if let u { logos[league.path] = u }
        return u
    }
}

/// League badge from TheSportsDB; the sport's symbol when there isn't one.
struct LeagueLogo: View {
    let league: LeagueRef
    var size: CGFloat
    var body: some View {
        let symbol = Image(systemName: league.sport.symbol).font(.system(size: size * 0.5, weight: .light)).foregroundStyle(.white.opacity(0.9))
            .frame(width: size, height: size)
        if let url = LogoBook.league(league.path, size: size) {
            RemoteImage([url], size: size, fallback: AnyView(symbol))
        } else {
            symbol
        }
    }
}

// MARK: - Home

enum BigEvent: Identifiable, Hashable {
    case playoffs(LeagueRef, Bracket)
    case fight(LeagueRef, FightCard)
    case race(LeagueRef, RaceWeekend)
    case golf(LeagueRef, GolfTournament, String)
    case tennis(LeagueRef, TennisTournament)
    case competition(LeagueRef, [Game])

    var league: LeagueRef {
        switch self {
        case .playoffs(let l, _), .fight(let l, _), .race(let l, _), .golf(let l, _, _), .tennis(let l, _), .competition(let l, _): l
        }
    }

    var marquee: Marquee? {
        switch self {
        case .playoffs: .spotlight
        case .tennis(_, let t): t.major ? .gold : nil
        case .golf: nil
        default: Marquee.of(league)
        }
    }

    var id: String {
        switch self {
        case .playoffs(let l, _): "po-\(l.path)"
        case .fight(_, let c): "f-\(c.id)"
        case .race(_, let r): "r-\(r.id)"
        case .golf(_, let g, _): "g-\(g.id)"
        case .tennis(_, let t): "t-\(t.id)"
        case .competition(let l, _): "c-\(l.path)"
        }
    }
}

@Observable @MainActor
final class HomeModel {
    var games: [Game] = []
    var events: [BigEvent] = []
    var favoriteFeeds: [String: TeamFeed] = [:]
    var gamedays: [Gameday] = []
    var loaded = false
    /// How long a finished favourite game stays in the Gameday section.
    nonisolated(unsafe) static var finishedWindow: TimeInterval = 12 * 3600

    var hasLive: Bool { games.contains { $0.state == .live } || gamedays.contains { $0.game.state == .live } }

    static let featured = ["soccer/eng.1", "soccer/esp.1", "soccer/uefa.champions", "soccer/ita.1", "soccer/ger.1",
                           "basketball/nba", "football/nfl", "hockey/nhl", "baseball/mlb"]

    func refresh(favorites: Favorites) async {
        let paths = Array(NSOrderedSet(array: favorites.leagues + Self.featured)) as! [String]
        let leagues = paths.compactMap(Catalog.league).filter { $0.kind == .team }
        async let gamesTask: [Game] = withTaskGroup(of: [Game].self) { g in
            for l in leagues { g.addTask { await ESPN.todaysGames(l) } }
            var out: [Game] = []
            for await x in g { out += x }
            return out
        }
        async let eventsTask = loadEvents()
        let favs = favorites.teams.map(\.key)
        async let feedsTask: [String: TeamFeed] = withTaskGroup(of: (String, TeamFeed?).self) { g in
            for k in favs { g.addTask { ("\(k.leaguePath)|\(k.id)", await TeamFeed.load(k, withTable: false)) } }
            var out: [String: TeamFeed] = [:]
            for await (k, f) in g { if let f { out[k] = f } }
            return out
        }
        let all = await gamesTask
        let now = Date()
        games = all.filter { $0.state == .live || Calendar.current.isDateInToday($0.date) || ($0.state == .post && now.timeIntervalSince($0.date) < 14 * 3600) }
            .sorted { (rank($0), $0.date) < (rank($1), $1.date) }
        events = await eventsTask
        let feeds = await feedsTask
        favoriteFeeds = feeds
        gamedays = await loadGamedays(favorites.teams, feeds: feeds)
        loaded = true
    }

    /// Favourite teams playing today (upcoming, live or just finished), with full match detail.
    private func loadGamedays(_ favs: [FavoriteTeam], feeds: [String: TeamFeed]) async -> [Gameday] {
        let cal = Calendar.current, now = Date()
        var picks: [(FavoriteTeam, Game, TeamFeed)] = []
        var seen = Set<String>()
        for fav in favs {
            guard let feed = feeds[fav.id] else { continue }
            let game = feed.live
                ?? feed.upcoming.first { cal.isDateInToday($0.date) }
                ?? feed.results.first { now.timeIntervalSince($0.date) < Self.finishedWindow }
            guard let g = game, seen.insert(g.id).inserted else { continue }
            picks.append((fav, g, feed))
        }
        let details = await withTaskGroup(of: (String, GameDetail?).self) { group in
            for (_, g, _) in picks {
                guard let path = g.leaguePath else { continue }
                group.addTask { (g.id, await ESPN.summary(path, id: g.id)) }
            }
            var out: [String: GameDetail] = [:]
            for await (id, d) in group { if let d { out[id] = d } }
            return out
        }
        return picks.map { fav, g, feed in
            var game = g
            if let fresh = details[g.id]?.game { game.state = fresh.state; game.home = fresh.home; game.away = fresh.away
                game.detail = fresh.detail; game.shortDetail = fresh.shortDetail; game.completed = fresh.completed }
            return Gameday(fav: fav, game: game, detail: details[g.id], feed: feed)
        }.sorted { ($0.game.state == .live ? 0 : 1, $0.game.date) < ($1.game.state == .live ? 0 : 1, $1.game.date) }
    }

    private func rank(_ g: Game) -> Int { g.state == .live ? 0 : (g.state == .pre ? 1 : 2) }

    private func loadEvents() async -> [BigEvent] {
        let month = Calendar.current.component(.month, from: Date())
        var out: [BigEvent] = []
        await withTaskGroup(of: [BigEvent].self) { g in
            for l in Catalog.leagues where l.playoffMonths.contains(month) {
                g.addTask { if let b = await ESPN.bracket(l), b.isLive { return [.playoffs(l, b)] }; return [] }
            }
            if let ufc = Catalog.league("mma/ufc") {
                g.addTask {
                    let cards = await ESPN.fightCards(ufc)
                    let next = cards.first { $0.state != .post && $0.date > Date().addingTimeInterval(-12 * 3600) && $0.date < Date().addingTimeInterval(21 * 86400) }
                    return next.map { [.fight(ufc, $0)] } ?? []
                }
            }
            if let f1 = Catalog.league("racing/f1") {
                g.addTask {
                    let races = await ESPN.raceSeason(f1)
                    let next = races.first { $0.state != .post && $0.date < Date().addingTimeInterval(21 * 86400) }
                    return next.map { [.race(f1, $0)] } ?? []
                }
            }
            if let pga = Catalog.league("golf/pga") {
                g.addTask {
                    let t = await ESPN.tournaments(pga)
                    guard let e = t.current.first, let gt = e.golfTournament(), gt.state != .post else { return [] }
                    return [.golf(pga, gt, e.date ?? "")]
                }
            }
            if let atp = Catalog.league("tennis/atp") {
                g.addTask {
                    let t = await ESPN.tournaments(atp)
                    return t.current.compactMap { $0.tennisTournament() }.filter { $0.state != .post }.prefix(1).map { .tennis(atp, $0) }
                }
            }
            for path in Marquee.featuredCompetitions {
                guard let l = Catalog.league(path) else { continue }
                g.addTask {
                    var games = await ESPN.upcomingWeek(l)
                    // The Champions League only counts as a big event from the knockouts on.
                    if l.path == "soccer/uefa.champions" { games = games.filter { $0.stage.map { !$0.contains("league") } ?? false } }
                    return games.isEmpty ? [] : [.competition(l, games)]
                }
            }
            for await x in g { out += x }
        }
        func order(_ e: BigEvent) -> Int {
            switch e { case .competition: 0; case .playoffs: 1; case .fight: 2; case .race: 3; case .golf: 4; case .tennis: 5 }
        }
        return out.sorted { order($0) < order($1) }
    }
}

struct HomeView: View {
    @Binding var selection: SidebarItem?
    private var favorites: Favorites { Favorites.shared }
    private var router: Router { Router.shared }
    @State private var model: HomeModel

    init(selection: Binding<SidebarItem?>, model: HomeModel? = nil) {
        _selection = selection
        _model = State(initialValue: model ?? HomeModel())
    }

    /// The team card currently in focus in the "Your Teams" carousel; it colours the Home backdrop.
    @State private var focusedTeam: String?

    private var glowColor: Color {
        let fav = favorites.teams.first { $0.id == focusedTeam } ?? favorites.teams.first
        return fav.map { Color.team($0.colorHex) } ?? AQ.homeLowGlow
    }

    var body: some View {
        Page(transparent: true) {
            header.appear(0)

            if !model.gamedays.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    SectionTitle("Gameday")
                    ForEach(Array(model.gamedays.enumerated()), id: \.element.id) { i, d in
                        GamedayCard(day: d).appear(i + 1)
                    }
                }
            }

            if !favorites.teams.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionTitle("Your Teams")
                    teamCarousel
                }
            }

            PredictionsTile().appear(1)

            if !favorites.leagues.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionTitle("Your Leagues")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: gm(250)), spacing: 14)], spacing: 14) {
                        ForEach(Array(favorites.leagues.compactMap(Catalog.league).enumerated()), id: \.element.id) { i, l in
                            LeagueTile(league: l).appear(i)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                SectionTitle("Sports")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: ph(175, 150)), spacing: ph(14, 10))], spacing: ph(14, 10)) {
                    ForEach(Array(SportID.allCases.enumerated()), id: \.element) { i, s in
                        SportTile(sport: s) { router.push(.sport(s)) }.appear(i)
                    }
                }
            }

            if !model.events.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionTitle("Big Events")
                    HScroll {
                        HStack(spacing: 16) {
                            ForEach(Array(model.events.enumerated()), id: \.element.id) { i, e in
                                BigEventCard(event: e).appear(i)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                SectionTitle("Live & Today", trailing: model.games.contains { $0.state == .live } ? "\(model.games.filter { $0.state == .live }.count) live" : nil)
                if !model.loaded {
                    LoadingState(label: "Gathering scores")
                } else if model.games.isEmpty {
                    EmptyNote(text: "No games today in your leagues")
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: gm(270)), spacing: 14, alignment: .top)], spacing: 14) {
                        ForEach(Array(model.games.prefix(24).enumerated()), id: \.element.id) { i, g in GameCard(game: g).appear(i) }
                    }
                }
            }

        }
        .refreshing(id: "home-\(favorites.teams.count)-\(favorites.leagues.count)",
                    every: { model.hasLive ? 30 : 180 }) {
            await model.refresh(favorites: favorites)
        }
        .background {
            HomeBackground(glow: glowColor)
                .animation(.easeInOut(duration: 0.6), value: focusedTeam)
        }
    }

    /// Edge-to-edge carousel: it runs under the page's side padding, while the content margin keeps
    /// the first card lined up with the section titles. Not clipped, so the cards' glow fades out softly.
    @ViewBuilder private var teamCarousel: some View {
        let cards = HStack(spacing: 14) {
            ForEach(Array(favorites.teams.enumerated()), id: \.element.id) { i, t in
                FavoriteTeamCard(fav: t, feed: model.favoriteFeeds[t.id]).appear(i)
            }
        }
        if Snapshot.enabled {
            HScroll { cards.padding(.vertical, 6) }
        } else {
            let inset: CGFloat = ph(30, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                cards
                    .scrollTargetLayout()
                    .padding(.vertical, 22)
            }
            .scrollPosition(id: $focusedTeam, anchor: .leading)
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
            .contentMargins(.horizontal, inset, for: .scrollContent)
            .padding(.horizontal, -inset)
            .padding(.vertical, -16)
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Wordmark(size: ph(38, 28))
            }
            Spacer()
            Button { ProfileState.shared.open() } label: {
                Label("Your Q Profile", systemImage: "person.crop.circle")
                    .labelStyle(PhoneIconOnly())
                    .font(.system(size: ph(13, 18), weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(AQ.fill))
                    .overlay(Capsule().strokeBorder(AQ.stroke))
            }
            .buttonStyle(PressableStyle(hoverScale: 1.05, pressScale: 0.94))
        }
        .padding(.top, 6)
    }
}

struct SportTile: View {
    let sport: SportID
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [Color(hex: sport.primaryHex), Color(hex: sport.primaryHex).mix(with: .black, by: 0.6)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                SportPattern(kind: sport.pattern, opacity: hovering ? 0.22 : 0.13, lineWidth: 1.5)
                    .scaleEffect(hovering ? 1.08 : 1)
                Image(systemName: sport.symbol)
                    .font(.system(size: ph(40, 30), weight: .light))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(.white.opacity(0.9))
                    .rotationEffect(.degrees(hovering ? -10 : 0))
                    .scaleEffect(hovering ? 1.12 : 1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(16)
                    .symbolEffect(.bounce, value: hovering)
                VStack(alignment: .leading, spacing: 2) {
                    Text(sport.name).font(.system(size: 16, weight: .bold))
                    Text("\(sport.leagues.count) \(sport.leagues.count == 1 ? "competition" : "competitions")")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                }
                .padding(14)
            }
            .frame(height: ph(140, 118))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(hovering ? 0.3 : 0.1)))
            .shadow(color: Color(hex: sport.primaryHex).opacity(hovering ? 0.55 : 0.2), radius: hovering ? 22 : 10, y: 8)
            .foregroundStyle(.white)
            .animation(AQ.spring, value: hovering)
            .onHover { hovering = $0 }
        }
        .buttonStyle(PressableStyle(hoverScale: 1.03, pressScale: 0.95))
        .tilt(7)
    }
}

struct FavoriteTeamCard: View {
    let fav: FavoriteTeam
    let feed: TeamFeed?
    private var router: Router { Router.shared }

    var body: some View {
        let color = Color.team(fav.colorHex)
        Button { router.push(.team(fav.key)) } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    TeamLogo(team: feed?.info ?? TeamInfo(id: fav.key.id, abbreviation: String(fav.name.prefix(3)).uppercased(), name: fav.name, shortName: fav.name, colorHex: fav.colorHex, altColorHex: nil, logo: fav.logo), size: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(fav.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
                        Text(feed?.standingSummary ?? feed?.record ?? " ").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }
                }
                Divider().opacity(0.3)
                if let g = feed?.live ?? feed?.upcoming.first {
                    let opp = g.opponent(of: fav.key.id)
                    HStack(spacing: 8) {
                        TeamLogo(team: opp?.team, size: 20)
                        Text("\(g.side(of: fav.key.id)?.isHome == true ? "vs" : "@") \(opp?.team.shortName ?? "")")
                            .font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 4)
                        if g.state == .live {
                            Text("\(g.side(of: fav.key.id)?.score ?? "0")–\(opp?.score ?? "0")").font(.num(13))
                            Circle().fill(AQ.live).frame(width: 7, height: 7)
                        } else {
                            Text("\(Fmt.shortDay(g.date)) \(Fmt.time(g.date))").font(.num(13)).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                } else if feed == nil {
                    Text("Loading…").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                } else {
                    Text("No upcoming games").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(14)
            .frame(width: 260, alignment: .leading)
            .background(LinearGradient(colors: [color.opacity(0.85), color.mix(with: .black, by: 0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.14)))
            .shadow(color: color.opacity(0.35), radius: 14, y: 6)
        }
        .buttonStyle(PressableStyle(hoverScale: 1.025))
    }
}

struct BigEventCard: View {
    let event: BigEvent
    private var router: Router { Router.shared }

    var body: some View {
        Button(action: open) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [color, color.mix(with: .black, by: 0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
                SportPattern(kind: sport.pattern, opacity: 0.14)
                if let m = event.marquee { MarqueeLayer(kind: m) }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: icon).font(.system(size: 12, weight: .bold))
                        Text(kicker).font(.system(size: 11, weight: .heavy)).tracking(0.8).lineLimit(1)
                        if isLive { LivePill(label: "LIVE") }
                        Spacer(minLength: 0)
                        if case .competition = event { LeagueLogo(league: event.league, size: 30) }
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    detailView
                    Text(title).font(.system(size: 20, weight: .heavy)).lineLimit(2)
                    Text(subtitle).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                }
                .padding(18)
            }
            .frame(width: 340, height: 200)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.14)))
            .shadow(color: color.opacity(0.4), radius: 18, y: 8)
            .foregroundStyle(.white)
        }
        .buttonStyle(PressableStyle(hoverScale: 1.025))
        .tilt(6)
    }

    private var sport: SportID { event.league.sport }
    private var color: Color {
        if case .competition(let l, _) = event { return Color(hex: l.colorHex).mix(with: .black, by: 0.1) }
        return Color(hex: event.league.colorHex).mix(with: Color(hex: sport.primaryHex), by: 0.3)
    }
    private var icon: String {
        switch event {
        case .playoffs: "trophy.fill"; case .fight: "figure.martial.arts"; case .race: "flag.checkered"; case .golf: "figure.golf"; case .tennis: "tennis.racket"
        case .competition: event.marquee == .starball ? "star.fill" : "trophy.fill"
        }
    }
    private var kicker: String {
        switch event {
        case .playoffs(let l, _): "\(l.short) PLAYOFFS"
        case .fight: "UFC FIGHT NIGHT"
        case .race(let l, _): l.short.uppercased()
        case .golf(let l, _, _): l.short.uppercased()
        case .tennis(let l, _): l.short.uppercased()
        case .competition(let l, let games): games.contains { $0.state == .live } ? l.name.uppercased() : "\(l.name.uppercased()) · THIS WEEK"
        }
    }
    private var isLive: Bool {
        switch event {
        case .playoffs(_, let b): b.rounds.last?.matchups.contains { $0.games.contains { $0.state == .live } } ?? false
        case .fight(_, let c): c.state == .live
        case .race(_, let r): r.state == .live
        case .golf(_, let g, _): g.state == .live
        case .tennis(_, let t): t.state == .live
        case .competition(_, let games): games.contains { $0.state == .live }
        }
    }
    private var featured: Game? {
        guard case .competition(_, let games) = event else { return nil }
        return games.first { $0.state == .live } ?? games.first { $0.state == .pre } ?? games.last
    }
    private var title: String {
        switch event {
        case .playoffs(_, let b): b.finalMatchup?.round ?? b.title
        case .fight(_, let c): c.name
        case .race(_, let r): r.name
        case .golf(_, let g, _): g.name
        case .tennis(_, let t): t.name
        case .competition(let l, _): featured.map { "\($0.home.team.shortName) v \($0.away.team.shortName)" } ?? l.name
        }
    }
    private var subtitle: String {
        switch event {
        case .playoffs(_, let b): b.finalMatchup?.summary ?? b.title
        case .fight(_, let c): "\(Fmt.day(c.date)) · \(c.venue ?? "")"
        case .race(_, let r): [r.circuit, Fmt.range(r.date, r.endDate)].compactMap { $0 }.joined(separator: " · ")
        case .golf(_, let g, _): g.players.first.map { "Leader: \($0.athlete.name) \($0.toPar)" } ?? Fmt.range(g.date, g.endDate)
        case .tennis(_, let t): Fmt.range(t.date, t.endDate)
        case .competition(_, let games): competitionLine(games.count)
        }
    }
    private func competitionLine(_ n: Int) -> String {
        let count = "\(n) \(n == 1 ? "game" : "games") this week"
        guard let f = featured else { return count }
        if f.state == .live { return "\(f.home.score ?? "0")–\(f.away.score ?? "0") · \(f.shortDetail) · \(count)" }
        if f.state == .post { return "FT \(f.home.score ?? "")–\(f.away.score ?? "") · \(count)" }
        return "\(Fmt.shortDay(f.date)) \(Fmt.time(f.date)) · \(count)"
    }
    @ViewBuilder private var detailView: some View {
        switch event {
        case .playoffs(_, let b):
            if let m = b.finalMatchup {
                HStack(spacing: 10) {
                    ForEach(Array(m.teams.enumerated()), id: \.offset) { i, t in
                        HStack(spacing: 6) {
                            TeamLogo(team: t, size: 30)
                            Text("\(m.wins[i])").font(.num(26))
                        }
                        if i == 0 { Text("–").font(.title2.weight(.bold)).opacity(0.6) }
                    }
                }
            }
        case .fight(_, let c):
            if let main = c.fights.first {
                HStack(spacing: -10) {
                    ForEach(main.fighters, id: \.athlete.id) { f in
                        RemoteImage([f.athlete.photo("mma/ufc")], size: 54, circular: true, placeholder: "person.fill")
                            .background(Circle().fill(.black.opacity(0.3)))
                            .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1.5))
                    }
                }
            }
        case .competition:
            if let f = featured {
                HStack(spacing: -8) {
                    TeamLogo(team: f.home.team, size: 40)
                    TeamLogo(team: f.away.team, size: 40)
                }
            }
        default: EmptyView()
        }
    }

    private func open() {
        switch event {
        case .playoffs(let l, _): router.push(.bracket(l.path))
        case .fight(_, let c): router.push(.fightCard(c))
        case .race(let l, let r): router.push(.race(r, l.path))
        case .golf(let l, let g, let start): router.push(.golf(l.path, startDate: start, name: g.name))
        case .tennis(let l, let t): router.push(.tennis(t, l.path))
        case .competition(let l, _): router.push(.league(l.path))
        }
    }
}

// MARK: - Sport

struct SportView: View {
    let sport: SportID
    private var router: Router { Router.shared }
    private var favorites: Favorites { Favorites.shared }

    var body: some View {
        if sport.leagues.count == 1, let only = sport.leagues.first {
            LeagueView(path: only.path)
        } else if sport == .tennis {
            TennisTours()
        } else {
            Page {
                Hero(color: Color(hex: sport.primaryHex), pattern: sport.pattern, height: 200) {
                    HStack(spacing: 20) {
                        Image(systemName: sport.symbol)
                            .font(.system(size: ph(46, 32), weight: .light))
                            .frame(width: ph(96, 64), height: ph(96, 64))
                            .background(Circle().fill(.white.opacity(0.14)))
                            .overlay(Circle().strokeBorder(.white.opacity(0.25)))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(sport.name).font(.system(size: ph(42, 28), weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                            Text("\(sport.leagues.count) competitions").font(.title3.weight(.medium)).opacity(0.8)
                        }
                    }
                }
                .appear(0)

                if sport == .football {
                    let regions = Array(NSOrderedSet(array: sport.leagues.map(\.region))) as! [String]
                    ForEach(regions, id: \.self) { r in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(r).font(.system(size: 13, weight: .heavy)).tracking(1).foregroundStyle(AQ.secondary)
                            grid(sport.leagues.filter { $0.region == r })
                        }
                    }
                } else if sport.leagues.count <= 4 {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: ph(360, 300)), spacing: ph(18, 14))], spacing: ph(18, 14)) {
                        ForEach(Array(sport.leagues.enumerated()), id: \.element.id) { i, l in
                            BigLeagueCard(league: l).appear(i + 1)
                        }
                    }
                } else {
                    grid(sport.leagues)
                }
            }
        }
    }

    private func grid(_ leagues: [LeagueRef]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: gm(250)), spacing: 14)], spacing: 14) {
            ForEach(Array(leagues.enumerated()), id: \.element.id) { i, l in
                LeagueTile(league: l).appear(i)
            }
        }
    }
}

/// Large card used when a sport only has a handful of competitions.
struct BigLeagueCard: View {
    let league: LeagueRef
    @State private var hovering = false
    private var router: Router { Router.shared }
    private var favorites: Favorites { Favorites.shared }

    var body: some View {
        let color = Color(hex: league.colorHex)
        Button { router.push(.league(league.path)) } label: {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [color.mix(with: .white, by: 0.1), color.mix(with: .black, by: 0.45), color.mix(with: .black, by: 0.8)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                SportPattern(kind: league.sport.pattern, opacity: hovering ? 0.2 : 0.12, lineWidth: 2)
                    .padding(-10)
                RadialGradient(colors: [.white.opacity(0.16), .clear], center: .topTrailing, startRadius: 4, endRadius: 300)

                // Oversized faded logo as a watermark
                LeagueLogo(league: league, size: ph(220, 170))
                    .opacity(0.16)
                    .rotationEffect(.degrees(-8))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .offset(x: ph(50, 40), y: ph(10, 6))
                    .scaleEffect(hovering ? 1.05 : 1, anchor: .trailing)

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        LeagueLogo(league: league, size: ph(64, 52))
                            .frame(width: ph(92, 76), height: ph(92, 76))
                            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.12)))
                            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.15)))
                            .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
                        Spacer()
                        if favorites.isFavorite(league: league.path) {
                            Image(systemName: "star.fill").font(.system(size: 14)).foregroundStyle(.yellow)
                                .padding(9).background(Circle().fill(.black.opacity(0.25)))
                        }
                    }
                    Spacer(minLength: 12)
                    Text(league.name)
                        .font(.system(size: ph(32, 26), weight: .heavy))
                        .lineLimit(2).minimumScaleFactor(0.7)
                    HStack(spacing: 6) {
                        Text(league.region.isEmpty ? league.sport.name : league.region)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                    }
                    .font(.system(size: ph(15, 14), weight: .semibold)).opacity(0.7)
                    .padding(.top, 4)
                }
                .padding(ph(26, 20))
            }
            .frame(maxWidth: .infinity)
            .frame(height: ph(250, 200))
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(hovering ? 0.3 : 0.12)))
            .shadow(color: color.opacity(hovering ? 0.55 : 0.3), radius: hovering ? 28 : 16, y: 10)
            .foregroundStyle(.white)
            .onHover { h in withAnimation(AQ.spring) { hovering = h } }
        }
        .buttonStyle(PressableStyle(hoverScale: 1.02, pressScale: 0.96))
        .tilt(5)
    }
}

struct LeagueTile: View {
    let league: LeagueRef
    private var router: Router { Router.shared }
    private var favorites: Favorites { Favorites.shared }

    var body: some View {
        let color = Color(hex: league.colorHex)
        Button { router.push(.league(league.path)) } label: {
            HStack(spacing: 14) {
                LeagueLogo(league: league, size: 44)
                    .frame(width: 58, height: 58)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.1)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(league.name).font(.system(size: 15, weight: .bold)).lineLimit(1)
                    Text(league.region.isEmpty ? league.sport.name : league.region).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                }
                Spacer(minLength: 4)
                if favorites.isFavorite(league: league.path) {
                    Image(systemName: "star.fill").font(.system(size: 12)).foregroundStyle(.yellow).transition(.scale.combined(with: .opacity))
                }
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(.white.opacity(0.4))
            }
            .padding(14)
            // Mostly a dark surface, with only a hint of the league colour.
            .background {
                ZStack {
                    AQ.surface
                    LinearGradient(colors: [color.opacity(0.22), color.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(LinearGradient(colors: [color.opacity(0.55), color.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .foregroundStyle(.white)
        }
        .buttonStyle(PressableStyle(hoverScale: 1.025))
    }
}

struct Gameday: Identifiable {
    let fav: FavoriteTeam
    let game: Game
    let detail: GameDetail?
    let feed: TeamFeed
    var id: String { game.id }
}
