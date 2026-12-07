import SwiftUI

@Observable @MainActor
final class GameModel {
    let path: String
    let id: String
    var detail: GameDetail?
    var loaded = false
    init(path: String, id: String) { self.path = path; self.id = id }
    func refresh() async {
        if let d = await ESPN.summary(path, id: id) { withAnimation(AQ.snappy) { detail = d } }
        loaded = true
    }
}

struct GameView: View {
    let path: String
    let id: String
    @State private var model: GameModel
    private var router: Router { Router.shared }

    init(path: String, id: String, model: GameModel? = nil) {
        self.path = path; self.id = id
        _model = State(initialValue: model ?? GameModel(path: path, id: id))
    }

    private var homeFirst: Bool { path.hasPrefix("soccer") || path.hasPrefix("rugby") }

    /// The favourite team in this game, if any.
    private func favoriteSide(_ g: Game) -> String? {
        let favIDs = Set(Favorites.shared.teams.map(\.key.id))
        if favIDs.contains(g.home.team.id) { return g.home.team.id }
        if favIDs.contains(g.away.team.id) { return g.away.team.id }
        return nil
    }

    @State private var tab: GameTab = .summary

    var body: some View {
        ZStack(alignment: .top) {
            AQ.bg.ignoresSafeArea()
            if let d = model.detail {
                let (l, r) = sides(d)
                GameBackdrop(left: Color.team(l.team.colorHex, alt: l.team.altColorHex),
                             right: Color.kit(away: r.team, home: l.team))
                    .ignoresSafeArea()
            }
            Page(transparent: true) {
                if let d = model.detail {
                    header(d).appear(0)
                    if !d.periodLabels.isEmpty && !d.game.home.linescores.isEmpty && !path.hasPrefix("soccer") { linescore(d).appear(1) }
                    GameTabs(tabs: tabs(d), selection: Binding(get: { tabs(d).contains(tab) ? tab : .summary }, set: { tab = $0 }))
                        .appear(1)
                    Group {
                        switch tabs(d).contains(tab) ? tab : .summary {
                        case .summary: summary(d)
                        case .timeline: timeline(d)
                        case .lineups: LineupSection(detail: d, compact: true)
                        case .ratings: RatingsSection(detail: d, homeFirst: homeFirst)
                        case .stats: teamStats(d, limit: nil)
                        }
                    }
                    .id(tab)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else if model.loaded {
                    EmptyNote(text: "Game details aren't available", symbol: "sportscourt")
                } else {
                    LoadingState(label: "Loading game")
                }
            }
        }
        .animation(AQ.spring, value: tab)
        .refreshing(id: "\(path)-\(id)", every: { model.detail?.game.state == .live ? 15 : 120 }) { await model.refresh() }
    }

    private func tabs(_ d: GameDetail) -> [GameTab] {
        var t: [GameTab] = [.summary]
        if !d.keyEvents.isEmpty { t.append(.timeline) }
        if d.lineup(for: d.game.home.team.id) != nil && d.lineup(for: d.game.away.team.id) != nil { t.append(.lineups) }
        if !d.ratings.isEmpty { t.append(.ratings) }
        if !d.teamStats.isEmpty { t.append(.stats) }
        return t
    }

    private func sides(_ d: GameDetail) -> (Side, Side) { homeFirst ? (d.game.home, d.game.away) : (d.game.away, d.game.home) }

    // MARK: Header

    private func header(_ d: GameDetail) -> some View {
        let (l, r) = sides(d)
        let g = d.game
        return VStack(spacing: ph(14, 10)) {
            Text((Catalog.league(path)?.short ?? g.competition ?? "").uppercased())
                .font(.system(size: 12, weight: .semibold)).tracking(0.6).foregroundStyle(.white.opacity(0.7))
            if let n = g.note, !n.isEmpty {
                Text(n).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            HStack(alignment: .top, spacing: 0) {
                teamColumn(l, g)
                centre(g).frame(width: ph(170, 96))
                teamColumn(r, g)
            }
            let ls = scorers(d, l.team.id), rs = scorers(d, r.team.id)
            if !ls.isEmpty || !rs.isEmpty {
                HStack(alignment: .top, spacing: 0) {
                    scorerList(ls)
                    Image(systemName: "soccerball").font(.system(size: 13)).foregroundStyle(.white.opacity(0.55))
                        .frame(width: ph(170, 96))
                    scorerList(rs)
                }
                .padding(.top, 2)
            }
            if let fav = favoriteSide(g), g.state == .post {
                ResultBanner(game: g, teamID: fav, size: 26)
                    .foregroundStyle(.white)
            }
        }
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .padding(.top, ph(10, 0))
        .foregroundStyle(.white)
    }

    private func teamColumn(_ s: Side, _ g: Game) -> some View {
        let dim = g.isLoser(s)
        return VStack(spacing: ph(10, 8)) {
            if g.hasScore {
                Text(s.score ?? "0")
                    .font(.system(size: ph(96, 68), weight: .semibold)).fontWidth(.compressed)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .opacity(dim ? 0.5 : 1)
                    .frame(height: ph(100, 72))
                TeamLogo(team: s.team, size: ph(46, 36))
            } else {
                TeamLogo(team: s.team, size: ph(84, 64)).frame(height: ph(100, 72))
            }
            TeamLink(team: s.team, path: path, font: .system(size: ph(16, 14), weight: .semibold), short: true)
                .lineLimit(1).minimumScaleFactor(0.7)
            if let rec = s.record, !rec.isEmpty {
                Text(rec).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.55))
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// "Saka 23', 67'" per player, in the order they first scored.
    private func scorers(_ d: GameDetail, _ teamID: String) -> [String] {
        guard path.hasPrefix("soccer") else { return [] }
        var order: [String] = []
        var minutes: [String: [String]] = [:]
        for e in d.keyEvents where e.isGoal && e.teamID == teamID {
            let full = e.scorer ?? "Goal"
            let name = full.split(separator: " ").count > 1 ? full.split(separator: " ").dropFirst().joined(separator: " ") : full
            let t = e.type.lowercased()
            let tag = t.contains("own") ? " (OG)" : (t.contains("penalty") ? " (P)" : "")
            if minutes[name] == nil { order.append(name) }
            minutes[name, default: []].append(e.clock + tag)
        }
        return order.map { "\($0) \(minutes[$0]!.joined(separator: ", "))" }
    }

    private func scorerList(_ lines: [String]) -> some View {
        VStack(spacing: 3) {
            ForEach(lines, id: \.self) { l in
                Text(l).font(.system(size: ph(14, 12.5), weight: .medium)).foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func centre(_ g: Game) -> some View {
        VStack(spacing: 6) {
            switch g.state {
            case .live:
                HStack(spacing: 6) {
                    Circle().fill(AQ.live).frame(width: 7, height: 7)
                    Text(g.liveLabel).font(.system(size: ph(16, 14), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                }
            case .post:
                Text(g.shortDetail.isEmpty ? "Final" : g.shortDetail).font(.system(size: ph(16, 14), weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
            case .pre:
                Text(Fmt.time(g.date)).font(.num(ph(34, 26)))
                Text(Fmt.shortDay(g.date)).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.65))
            }
            if let s = g.seriesSummary, !s.isEmpty {
                Text(s).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
            }
            if let v = g.venue, !Device.isPhone {
                Text(v).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45)).multilineTextAlignment(.center).lineLimit(2)
            }
        }
        .padding(.top, ph(34, 24))
    }

    // MARK: Linescore

    private func linescore(_ d: GameDetail) -> some View {
        let (l, r) = sides(d)
        let w: CGFloat = ph(30, 22)
        return VStack(spacing: 6) {
            HStack(spacing: 0) {
                Text("").frame(width: 46, alignment: .leading)
                ForEach(d.periodLabels, id: \.self) { Text($0).lineLimit(1).minimumScaleFactor(0.6).frame(width: w) }
                Text("T").frame(width: w + 6)
            }
            .foregroundStyle(.white.opacity(0.45))
            ForEach([l, r], id: \.team.id) { s in
                HStack(spacing: 0) {
                    Text(s.team.abbreviation).font(.system(size: 13, weight: .semibold)).frame(width: 46, alignment: .leading)
                    ForEach(Array(d.periodLabels.enumerated()), id: \.offset) { i, _ in
                        Text(i < s.linescores.count ? s.linescores[i] : "-").frame(width: w).foregroundStyle(.white.opacity(0.85))
                    }
                    Text(s.score ?? "-").font(.system(size: 13, weight: .bold)).frame(width: w + 6)
                }
            }
        }
        .font(.system(size: 12.5, weight: .medium)).monospacedDigit()
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
    }

    // MARK: Summary

    @ViewBuilder private func summary(_ d: GameDetail) -> some View {
        VStack(spacing: 16) {
            if d.game.state == .pre, d.game.date > Date(), let league = Catalog.league(path), league.kind == .team {
                GlassCard(title: "Your Prediction") { PickMatchCard(game: d.game, league: league) }
            }
            if let p = d.potm { POTMCard(player: p, game: d.game, live: d.game.state == .live) { tab = .ratings } }
            if !d.teamStats.isEmpty { teamStats(d, limit: 5) }
            if !d.keyEvents.isEmpty { timeline(d, limit: 5) }
            if !d.performers.isEmpty { performers(d) }
            if d.teamStats.isEmpty && d.keyEvents.isEmpty && d.performers.isEmpty && d.game.state == .pre {
                GlassCard(title: "Match Info") {
                    VStack(spacing: 6) {
                        Text(Fmt.day(d.game.date)).font(.system(size: 14, weight: .semibold))
                        if let v = d.game.venue { Text(v).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private func timeline(_ d: GameDetail, limit: Int? = nil) -> some View {
        let events = limit.map { Array(d.keyEvents.suffix($0)) } ?? d.keyEvents
        return GlassCard(title: path.hasPrefix("soccer") ? "Key Moments" : "Scoring") {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(events.enumerated()), id: \.element.id) { i, e in
                let isHome = e.teamID == d.game.home.team.id
                HStack(alignment: .top, spacing: 12) {
                    Text(e.clock).font(.system(size: 12, weight: .bold)).monospacedDigit().foregroundStyle(AQ.secondary)
                        .frame(width: 58, alignment: .leading)
                    ZStack {
                        Circle().fill(eventColor(e.type)).frame(width: 26, height: 26)
                        Image(systemName: eventSymbol(e.type)).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.type).font(.system(size: 13, weight: .bold))
                        Text(e.text).font(.system(size: 12)).foregroundStyle(AQ.secondary).lineLimit(3)
                    }
                    Spacer(minLength: 0)
                    TeamLogo(team: isHome ? d.game.home.team : d.game.away.team, size: 20).opacity(e.teamID == nil ? 0 : 1)
                }
                .padding(.vertical, 8)
                .appear(i)
                if i < events.count - 1 { Divider().opacity(0.3).padding(.leading, 70) }
            }
        }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private func eventColor(_ t: String) -> Color {
        let l = t.lowercased()
        if l.contains("red") { return AQ.loss }
        if l.contains("yellow") { return Color(hex: "FFCC00").opacity(0.9) }
        return AQ.win.opacity(0.85)
    }
    private func eventSymbol(_ t: String) -> String {
        let l = t.lowercased()
        if l.contains("card") { return "rectangle.portrait.fill" }
        if l.contains("goal") || l.contains("penalty") { return "soccerball" }
        if l.contains("touchdown") { return "football.fill" }
        if l.contains("home run") { return "baseball.fill" }
        return "plus"
    }

    private func teamStats(_ d: GameDetail, limit: Int?) -> some View {
        let (l, r) = sides(d)
        let lc = Color.team(l.team.colorHex, alt: l.team.altColorHex)
        let rc = Color.kit(away: r.team, home: l.team)
        let stats = limit.map { Array(d.teamStats.prefix($0)) } ?? d.teamStats
        return GlassCard(title: "Team Stats") {
            VStack(spacing: 14) {
                ForEach(Array(stats.enumerated()), id: \.element.id) { i, s in
                    let lv = homeFirst ? s.home : s.away
                    let rv = homeFirst ? s.away : s.home
                    StatBar(label: s.label, left: lv, right: rv, leftColor: lc, rightColor: rc).appear(i)
                }
            }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private func performers(_ d: GameDetail) -> some View {
        GlassCard(title: "Top Performers") {
            VStack(spacing: 14) {
                ForEach(Array(d.performers.enumerated()), id: \.element.id) { i, p in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(p.category.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.6).foregroundStyle(.white.opacity(0.5))
                            .frame(maxWidth: .infinity)
                        HStack {
                            performer(homeFirst ? p.home : p.away, team: homeFirst ? d.game.home.team : d.game.away.team)
                            Spacer()
                            performer(homeFirst ? p.away : p.home, team: homeFirst ? d.game.away.team : d.game.home.team)
                                .environment(\.layoutDirection, .rightToLeft)
                        }
                    }
                    .appear(i)
                    if i < d.performers.count - 1 { Divider().opacity(0.25) }
                }
            }
        }
    }

    @ViewBuilder private func performer(_ l: Leader?, team: TeamInfo) -> some View {
        if let l {
            HStack(spacing: 10) {
                RemoteImage([l.headshot], size: 40, circular: true, placeholder: "person.fill")
                    .background(Circle().fill(Color.team(team.colorHex, alt: team.altColorHex).opacity(0.4)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(l.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).environment(\.layoutDirection, .leftToRight)
                    Text(l.value).font(.system(size: 12, weight: .bold)).foregroundStyle(AQ.secondary).lineLimit(1).environment(\.layoutDirection, .leftToRight)
                }
            }
        }
    }
}

enum GameTab: String, CaseIterable, Identifiable {
    case summary = "Summary", timeline = "Timeline", lineups = "Lineups", ratings = "Ratings", stats = "Stats"
    var id: String { rawValue }
}

/// Apple Sports-style text tabs.
struct GameTabs: View {
    let tabs: [GameTab]
    @Binding var selection: GameTab
    var body: some View {
        HStack(spacing: ph(30, 22)) {
            ForEach(tabs) { t in
                Button { withAnimation(AQ.spring) { selection = t } } label: {
                    Text(t.rawValue)
                        .font(.system(size: ph(16, 15), weight: t == selection ? .semibold : .regular))
                        .foregroundStyle(t == selection ? Color.white : Color.white.opacity(0.45))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }
}

/// Frosted card with a centred title, laid over the team-colour backdrop.
struct GlassCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(spacing: 14) {
            Text(title).font(.system(size: 15, weight: .semibold))
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.08)))
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }
}

/// Soft wash of both teams' colours behind the top of the match screen.
struct GameBackdrop: View {
    let left: Color
    let right: Color
    var body: some View {
        ZStack {
            LinearGradient(colors: [left.mix(with: .black, by: 0.15), left.mix(with: right, by: 0.5).mix(with: .black, by: 0.35), right.mix(with: .black, by: 0.15)],
                           startPoint: .topLeading, endPoint: .topTrailing)
            RadialGradient(colors: [.white.opacity(0.12), .clear], center: .top, startRadius: 0, endRadius: 420)
        }
        .frame(height: ph(620, 560))
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.75), location: 0.45), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }
}

struct StatBar: View {
    let label: String
    let left: String
    let right: String
    let leftColor: Color
    let rightColor: Color
    @State private var grow = false

    private func num(_ s: String) -> Double {
        let cleaned = s.replacingOccurrences(of: "%", with: "")
        if let d = Double(cleaned) { return d }
        if let first = cleaned.split(separator: "-").first, let d = Double(first) { return d }
        return 0
    }

    var body: some View {
        let a = num(left), b = num(right)
        let total = max(a + b, 0.0001)
        VStack(spacing: 5) {
            HStack {
                Text(left).font(.system(size: 13, weight: .bold)).monospacedDigit()
                Spacer()
                Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(AQ.secondary)
                Spacer()
                Text(right).font(.system(size: 13, weight: .bold)).monospacedDigit()
            }
            GeometryReader { geo in
                HStack(spacing: 4) {
                    Capsule().fill(leftColor.gradient).frame(width: max(4, (geo.size.width - 4) * (grow ? a / total : 0.5)))
                    Capsule().fill(rightColor.gradient)
                }
            }
            .frame(height: 6)
            .opacity(a + b == 0 ? 0.3 : 1)
        }
        .onAppear { withAnimation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.15)) { grow = true } }
    }
}

// MARK: - Bracket

struct BracketPage: View {
    let path: String
    @State private var bracket: Bracket?
    @State private var loaded = false

    init(path: String, bracket: Bracket? = nil) {
        self.path = path
        _bracket = State(initialValue: bracket)
        _loaded = State(initialValue: bracket != nil)
    }

    var body: some View {
        let league = Catalog.league(path)
        Page {
            if let league {
                Hero(color: Color(hex: league.colorHex), secondary: Color(hex: "B8860B"), pattern: league.sport.pattern, height: 190, effect: .spotlight) {
                    HStack(spacing: 20) {
                        Image(systemName: "trophy").font(.system(size: 46, weight: .light))
                            .frame(width: 92, height: 92)
                            .background(Circle().fill(.white.opacity(0.12)))
                            .overlay(Circle().strokeBorder(.white.opacity(0.25)))
                            .symbolEffect(.bounce, value: loaded)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("POSTSEASON").font(.system(size: 11, weight: .heavy)).tracking(1.2).opacity(0.75)
                            Text(bracket?.title ?? "\(league.short) Playoffs").font(.system(size: 38, weight: .heavy))
                            if let f = bracket?.finalMatchup { Text("\(f.round) · \(f.summary)").font(.title3.weight(.medium)).opacity(0.85) }
                        }
                    }
                }
                .appear(0)
                if let bracket {
                    BracketView(bracket: bracket, league: league)
                } else if loaded {
                    EmptyNote(text: "No playoff games yet this season", symbol: "trophy")
                } else {
                    LoadingState(label: "Building bracket")
                }
            }
        }
        .refreshing(id: path, every: { 60 }) {
            if let l = Catalog.league(path) { bracket = await ESPN.bracket(l) }
            loaded = true
        }
    }
}

struct BracketView: View {
    let bracket: Bracket
    let league: LeagueRef

    var body: some View {
        HScroll {
            HStack(alignment: .center, spacing: 22) {
                ForEach(Array(bracket.rounds.enumerated()), id: \.element.id) { ri, round in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            if ri == bracket.rounds.count - 1 { Image(systemName: "trophy.fill").foregroundStyle(Color(hex: "FFD54F")) }
                            Text(round.name.uppercased()).font(.system(size: 11, weight: .heavy)).tracking(1).foregroundStyle(AQ.secondary)
                        }
                        VStack(spacing: 14) {
                            ForEach(Array(round.matchups.enumerated()), id: \.element.id) { mi, m in
                                SeriesCard(matchup: m, league: league, isFinal: ri == bracket.rounds.count - 1)
                                    .appear(ri * 3 + mi)
                            }
                        }
                        .frame(maxHeight: .infinity, alignment: .center)
                    }
                    .frame(width: 250)
                    if ri < bracket.rounds.count - 1 {
                        Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(AQ.tertiary)
                    }
                }
            }
            .padding(.vertical, 6)
        }
    }
}

struct SeriesCard: View {
    let matchup: SeriesMatchup
    let league: LeagueRef
    var isFinal = false
    private var router: Router { Router.shared }

    var body: some View {
        Button {
            if let g = matchup.games.last(where: { $0.state != .pre }) ?? matchup.games.first {
                router.push(.game(path: league.path, id: g.id))
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                if matchup.round != "" {
                    Text(matchup.round).font(.system(size: 10, weight: .bold)).foregroundStyle(AQ.tertiary).lineLimit(1)
                }
                ForEach(Array(matchup.teams.enumerated()), id: \.element.id) { i, t in
                    let lost = matchup.winnerID != nil && matchup.winnerID != t.id
                    HStack(spacing: 8) {
                        TeamLogo(team: t, size: 24)
                        TeamLink(team: t, path: league.path, font: .system(size: 13.5, weight: matchup.winnerID == t.id ? .heavy : .semibold))
                        Spacer(minLength: 4)
                        Text("\(matchup.wins[i])").font(.num(18)).monospacedDigit()
                            .foregroundStyle(matchup.winnerID == t.id ? AQ.gold : Color.primary)
                    }
                    .opacity(lost ? 0.45 : 1)
                }
                HStack(spacing: 6) {
                    if matchup.games.contains(where: { $0.state == .live }) { LivePill() }
                    Text(matchup.summary).font(.system(size: 11, weight: .semibold)).foregroundStyle(AQ.secondary).lineLimit(1)
                }
            }
            .card(padding: 12, radius: 16, tint: isFinal ? Color(hex: "D4A017") : nil)
            .overlay {
                if isFinal { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color(hex: "FFD54F").opacity(0.5), lineWidth: 1.2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(hoverScale: 1.03))
    }
}
