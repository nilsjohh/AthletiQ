import SwiftUI
import Charts

// MARK: - Level badge

struct LevelBadge: View {
    let level: PredictionLevel
    var size: CGFloat = 96
    var animated = true
    @State private var spin = false

    var body: some View {
        let c1 = Color(hex: level.colors[0]), c2 = Color(hex: level.colors[1])
        ZStack {
            if level.isTop {
                Circle().fill(LinearGradient(colors: [Color(hex: "2A2A2D"), .black], startPoint: .top, endPoint: .bottom))
                Circle()
                    .strokeBorder(AngularGradient(colors: [.white, Color(hex: "7DD3FC"), Color(hex: "C4B5FD"), Color(hex: "FFD54F"), .white], center: .center),
                                  lineWidth: size * 0.05)
                    .rotationEffect(.degrees(spin ? 360 : 0))
                QGlyph().fill(.white).frame(width: size * 0.44, height: size * 0.44)
            } else {
                Circle().fill(LinearGradient(colors: [c1, c2], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().strokeBorder(.white.opacity(0.35), lineWidth: size * 0.025).padding(size * 0.08)
                VStack(spacing: -size * 0.1) {
                    ForEach(0...level.index, id: \.self) { _ in
                        Image(systemName: "chevron.up").font(.system(size: size * 0.2, weight: .black))
                    }
                }
                .foregroundStyle(level.index == 2 ? Color.black.opacity(0.7) : .white)
                .offset(y: -size * 0.02)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: (level.isTop ? Color.white : c1).opacity(0.35), radius: size * 0.18)
        .onAppear {
            guard animated, level.isTop, !Snapshot.enabled else { return }
            withAnimation(.linear(duration: 6).repeatForever(autoreverses: false)) { spin = true }
        }
    }
}

// MARK: - Home tile

struct PredictionsTile: View {
    private var store: Predictions { Predictions.shared }
    private var router: Router { Router.shared }

    var body: some View {
        let lv = store.current
        let progress = min(1, max(0, store.promotionProgress))
        Button { router.push(.predictions) } label: {
            HStack(spacing: ph(16, 12)) {
                // Level badge inside a progress ring towards the next level.
                let badge: CGFloat = ph(64, 50)
                ZStack {
                    Circle().stroke(.white.opacity(0.1), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: max(0.04, progress))
                        .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: .white.opacity(0.5), radius: 4)
                    LevelBadge(level: lv, size: badge)
                }
                .frame(width: badge + 12, height: badge + 12)
                VStack(alignment: .leading, spacing: 4) {
                    Text("predictions").font(.num(ph(17, 15))).tracking(0.4).foregroundStyle(.white.opacity(0.6))
                    Text(lv.name).font(.system(size: ph(22, 19), weight: .heavy))
                    Text("\(store.weekPoints) pts this week")
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    ProgressBar(value: progress, tint: .white, height: 5, minFraction: 0.06)
                        .frame(maxWidth: 240).padding(.top, 2)
                    HStack(spacing: 4) {
                        Text(store.picksLeft > 0 ? "\(store.picksLeft) picks left · Make picks" : "All picks made · See your picks")
                        Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold))
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
                if !Device.isPhone, let up = lv.promote {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(max(0, up - store.weekPoints))").font(.num(30))
                        Text("pts to \(PredictionLevel.at(lv.index + 1).name)").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    }
                }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, ph(18, 14)).padding(.vertical, ph(14, 11))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    LinearGradient(colors: [Color(hex: "1C1C22"), Color(hex: "0B0B0F")], startPoint: .topLeading, endPoint: .bottomTrailing)
                    RadialGradient(colors: [Color(hex: lv.isTop ? "7DD3FC" : lv.colors[0]).opacity(0.28), .clear], center: .leading, startRadius: 4, endRadius: 360)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.12)))
            .foregroundStyle(.white)
        }
        .buttonStyle(PressableStyle(hoverScale: 1.015))
    }
}

struct ProgressBar: View {
    let value: Double
    var tint: Color = .white
    var height: CGFloat = 6
    /// Smallest share of the bar that is always filled, so an empty bar still shows where it starts.
    var minFraction: Double = 0
    @State private var shown = Snapshot.enabled
    var body: some View {
        GeometryReader { g in
            Capsule().fill(.white.opacity(0.12))
                .overlay(alignment: .leading) {
                    Capsule().fill(tint).frame(width: max(height, g.size.width * max(minFraction, shown ? value : 0)))
                        .shadow(color: tint.opacity(0.6), radius: 6)
                }
        }
        .frame(height: height)
        .onAppear { withAnimation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.2)) { shown = true } }
    }
}

// MARK: - Page

enum PredictTab: String, CaseIterable, Identifiable {
    case pick = "Make Picks", mine = "My Picks", levels = "Levels", friends = "Friends"
    var id: String { rawValue }
}

struct PredictionsView: View {
    private var store: Predictions { Predictions.shared }
    private var gc: GameCenter { GameCenter.shared }
    @State private var tab: PredictTab = .pick

    private var tabs: [PredictTab] { PredictTab.allCases.filter { $0 != .friends || gc.enabled } }

    var body: some View {
        ZStack {
            Page {
                PredictionsHero().appear(0)
                TabBar(tabs: tabs, selection: $tab, title: { $0.rawValue }, accent: .white)
                    .frame(maxWidth: .infinity)
                    .appear(1)
                Group {
                    switch tab {
                    case .pick: PickBoard()
                    case .mine: MyPicks()
                    case .levels: LevelsPage()
                    case .friends: FriendsBoard()
                    }
                }
                .id(tab)
                .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .bottom)), removal: .opacity))
            }
            if let change = store.celebration {
                LevelCelebration(change: change) { withAnimation(AQ.spring) { store.celebration = nil } }
                    .transition(.opacity.combined(with: .scale(scale: 1.05)))
                    .zIndex(2)
            }
        }
        .animation(AQ.spring, value: tab)
        .animation(AQ.spring, value: store.celebration)
        .refreshing(id: "predictions", every: { 120 }) { await store.refresh() }
    }
}

struct PredictionsHero: View {
    private var store: Predictions { Predictions.shared }

    var body: some View {
        let lv = store.current
        let tint = Color(hex: lv.isTop ? "7DD3FC" : lv.colors[0])
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(hex: "1E1E26"), Color(hex: "08080B")], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [tint.opacity(0.35), .clear], center: .topLeading, startRadius: 10, endRadius: 460)
            if lv.isTop { MarqueeLayer(kind: .starball, intensity: 0.8) }
            AdaptiveStack(spacing: ph(28, 18), alignment: .center) {
                HStack(spacing: ph(24, 16)) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.1), lineWidth: 6)
                        Circle().trim(from: 0, to: store.promotionProgress)
                            .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .shadow(color: tint.opacity(0.7), radius: 8)
                        LevelBadge(level: lv, size: ph(104, 80))
                    }
                    .frame(width: ph(132, 104), height: ph(132, 104))
                    VStack(alignment: .leading, spacing: 6) {
                        Text("YOUR LEVEL").font(.system(size: 11, weight: .heavy)).tracking(1.2).opacity(0.6)
                        Text(lv.name).font(.system(size: ph(44, 32), weight: .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                        Text(statusLine).font(.system(size: ph(15, 13), weight: .medium)).opacity(0.75)
                    }
                }
                if !Device.isPhone { Spacer(minLength: 0) }
                HStack(spacing: 10) {
                    stat("\(store.weekPoints)", "This week")
                    stat("\(store.picksLeft)", "Picks left")
                    stat(store.streak > 0 ? "\(store.streak)" : "–", "Streak")
                }
            }
            .padding(ph(30, 18))
        }
        .clipShape(RoundedRectangle(cornerRadius: ph(28, 22), style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ph(28, 22), style: .continuous).strokeBorder(.white.opacity(0.1)))
        .shadow(color: tint.opacity(0.25), radius: 30, y: 14)
        .foregroundStyle(.white)
    }

    private var statusLine: String {
        let lv = store.current, pts = store.weekPoints
        let days = max(0, Predictions.calendar.dateComponents([.day], from: Date(), to: store.weekEnd).day ?? 0)
        let left = days <= 1 ? "Week ends tonight" : "\(days) days left"
        if let up = lv.promote, pts >= up { return "Promotion secured · \(left)" }
        if let up = lv.promote { return "\(up - pts) pts to \(PredictionLevel.at(lv.index + 1).name) · \(left)" }
        if let down = lv.relegate, pts < down { return "\(down - pts) pts to stay at Q Level · \(left)" }
        return "Holding Q Level · \(left)"
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            CountUpText(text: value).font(.num(ph(28, 22)))
            Text(label).font(.system(size: 10.5, weight: .semibold)).opacity(0.6)
        }
        .frame(width: ph(92, 0) == 0 ? nil : 92)
        .frame(maxWidth: Device.isPhone ? .infinity : nil)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.07)))
    }
}

// MARK: - Making picks

enum PickSport: String, CaseIterable, Identifiable {
    case football = "Football", basketball = "Basketball", americanFootball = "NFL", hockey = "Hockey", baseball = "Baseball",
         rugby = "Rugby", f1 = "F1", golf = "Golf", tennis = "Tennis", ufc = "UFC"
    var id: String { rawValue }
    var sport: SportID {
        switch self {
        case .football: .football; case .basketball: .basketball; case .americanFootball: .americanFootball; case .hockey: .hockey
        case .baseball: .baseball; case .rugby: .rugby; case .f1: .motorsport; case .golf: .golf; case .tennis: .tennis; case .ufc: .mma
        }
    }
    var isTeamSport: Bool { sport.leagues.first?.kind == .team }
}

struct PickBoard: View {
    @State private var sport: PickSport = .football
    @State private var leaguePath: String?
    private var store: Predictions { Predictions.shared }
    private var favorites: Favorites { Favorites.shared }

    private var leagues: [LeagueRef] {
        let all = sport.sport.leagues.filter { $0.kind == .team && $0.kind != .cricket }
        return all.filter { favorites.isFavorite(league: $0.path) } + all.filter { !favorites.isFavorite(league: $0.path) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            BigPredictionsBanner()
            if Predictions.shared.boostRemaining > 0 { BoostPill(remaining: Predictions.shared.boostRemaining) }
            rules
            HScroll {
                HStack(spacing: 8) {
                    ForEach(PickSport.allCases) { s in
                        Chip(title: s.rawValue, symbol: s.sport.symbol, selected: s == sport, tint: Color(hex: s.sport.accentHex)) {
                            sport = s; leaguePath = nil
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            if sport.isTeamSport {
                let selected = leaguePath ?? leagues.first?.path
                HScroll {
                    HStack(spacing: 8) {
                        ForEach(leagues) { l in
                            Chip(title: l.short, selected: l.path == selected, tint: Color(hex: l.colorHex).mix(with: .white, by: 0.35)) { leaguePath = l.path }
                        }
                    }
                    .padding(.vertical, 2)
                }
                if let selected, let l = Catalog.league(selected) { MatchPicks(league: l).id(selected) }
            } else {
                switch sport {
                case .f1: RacePicks()
                case .golf: GolfPicks()
                case .tennis: TennisPicks()
                case .ufc: FightPicks()
                default: EmptyView()
                }
            }
        }
        .animation(AQ.spring, value: sport)
    }

    private var rules: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "info.circle").font(.system(size: 15, weight: .semibold)).foregroundStyle(AQ.secondary)
            Text("You get \(PickValue.weeklyPicks) picks a week. Favourites are worth 2 pts, long shots up to 6, race winners \(PickValue.race) and golf winners \(PickValue.golf). Each correct pick in a row adds a bonus point (up to +3). Picks lock at kick-off, and levels change every Monday.")
                .font(.system(size: 12.5)).foregroundStyle(AQ.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 14, radius: 16)
    }
}

struct Chip: View {
    let title: String
    var symbol: String? = nil
    let selected: Bool
    var tint: Color = .white
    let action: () -> Void
    var body: some View {
        Button(action: { withAnimation(AQ.spring) { action() } }) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)) }
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .foregroundStyle(selected ? Color.black : Color.primary)
            .background(Capsule().fill(selected ? AnyShapeStyle(tint) : AnyShapeStyle(AQ.fill)))
            .overlay(Capsule().strokeBorder(selected ? .clear : AQ.stroke))
        }
        .buttonStyle(PressableStyle(hoverScale: 1.05, pressScale: 0.92))
    }
}

/// Events you can still pick: before kick-off and inside this week (plus Monday).
@MainActor private func pickable(_ d: Date) -> Bool {
    let store = Predictions.shared
    return d > Date() && d < store.weekEnd.addingTimeInterval(86400)
}

struct MatchPicks: View {
    let league: LeagueRef
    @State private var games: [Game] = []
    @State private var loaded = false

    var body: some View {
        Group {
            if !loaded {
                LoadingState(label: "Finding fixtures")
            } else if games.isEmpty {
                EmptyNote(text: "No \(league.short) games left to pick this week", symbol: "calendar")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: gm(330)), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(Array(games.enumerated()), id: \.element.id) { i, g in PickMatchCard(game: g, league: league).appear(i) }
                }
            }
        }
        .task {
            games = await ESPN.upcomingWeek(league).filter { $0.state == .pre && pickable($0.date) }
            loaded = true
        }
    }
}

@MainActor
final class OddsCache {
    static let shared = OddsCache()
    var values: [String: (home: Int, away: Int, draw: Int)] = [:]
}

struct PickMatchCard: View {
    let game: Game
    let league: LeagueRef
    @State private var values: (home: Int, away: Int, draw: Int)?
    private var store: Predictions { Predictions.shared }

    private var allowsDraw: Bool { league.isSoccer || league.sport == .rugby }
    private var pickID: String { "m|\(game.id)" }

    var body: some View {
        let current = store.pick(for: pickID)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(Fmt.shortDay(game.date)) · \(Fmt.time(game.date))").font(.num(13)).foregroundStyle(AQ.secondary)
                Spacer()
                if let current {
                    Label("Picked", systemImage: "checkmark.circle.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(AQ.win)
                        .transition(.scale.combined(with: .opacity))
                    let _ = current
                }
            }
            HStack(spacing: 8) {
                option("home", game.home.team, value: values?.home, current: current?.pick)
                if allowsDraw { drawOption(current: current?.pick) }
                option("away", game.away.team, value: values?.away, current: current?.pick)
            }
        }
        .card(padding: 14, radius: 18, tint: current != nil ? AQ.win : nil)
        .animation(AQ.spring, value: current?.pick)
        .task {
            if let v = OddsCache.shared.values[game.id] { values = v; return }
            let p = await ESPN.probabilities(league.path, id: game.id)
            let v = (PickValue.fromProbability(p?.home), PickValue.fromProbability(p?.away),
                     p?.draw.map { PickValue.fromProbability($0) } ?? 4)
            OddsCache.shared.values[game.id] = v
            withAnimation(AQ.spring) { values = v }
        }
    }

    private func option(_ side: String, _ team: TeamInfo, value: Int?, current: String?) -> some View {
        let selected = current == side
        let tint = Color.team(team.colorHex, alt: team.altColorHex)
        return Button { place(side, label: team.name, value: value ?? 3) } label: {
            VStack(spacing: 6) {
                TeamLogo(team: team, size: 36)
                Text(team.shortName).font(.system(size: 12.5, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
                PointsTag(value: value, selected: selected)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(selected ? AnyShapeStyle(tint.opacity(0.45)) : AnyShapeStyle(AQ.fill)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? Color.white.opacity(0.7) : AQ.stroke, lineWidth: selected ? 1.5 : 1))
            .scaleEffect(selected ? 1.03 : 1)
        }
        .buttonStyle(PressableStyle(hoverScale: 1.04, pressScale: 0.93))
        .disabled(!store.canPick(pickID))
        .opacity(store.canPick(pickID) ? 1 : 0.45)
    }

    private func drawOption(current: String?) -> some View {
        let selected = current == "draw"
        return Button { place("draw", label: "Draw", value: values?.draw ?? 4) } label: {
            VStack(spacing: 6) {
                Image(systemName: "equal").font(.system(size: 18, weight: .bold)).frame(height: 36)
                Text("Draw").font(.system(size: 12.5, weight: .bold))
                PointsTag(value: values?.draw, selected: selected)
            }
            .frame(width: 74).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(selected ? AnyShapeStyle(Color.white.opacity(0.22)) : AnyShapeStyle(AQ.fill)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? Color.white.opacity(0.7) : AQ.stroke, lineWidth: selected ? 1.5 : 1))
            .scaleEffect(selected ? 1.03 : 1)
        }
        .buttonStyle(PressableStyle(hoverScale: 1.04, pressScale: 0.93))
        .disabled(!store.canPick(pickID))
        .opacity(store.canPick(pickID) ? 1 : 0.45)
    }

    private func place(_ side: String, label: String, value: Int) {
        withAnimation(AQ.spring) {
            store.place(Prediction(id: pickID, target: .match(path: league.path, gameID: game.id), leaguePath: league.path,
                                   title: "\(game.home.team.shortName) v \(game.away.team.shortName)", date: game.date,
                                   pick: side, pickLabel: label, value: value))
        }
    }
}

struct PointsTag: View {
    let value: Int?
    var selected = false
    var body: some View {
        Text(value.map { "\($0) pts" } ?? "– pts")
            .font(.num(10.5))
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(Capsule().fill(selected ? Color.white : Color.white.opacity(0.1)))
            .foregroundStyle(selected ? Color.black : (value ?? 0) >= 5 ? AQ.gold : AQ.secondary)
            .contentTransition(.numericText())
    }
}

/// Two-sided pick between athletes (UFC bouts, tennis matches).
struct DuelPickCard: View {
    let pickID: String
    let target: PickTarget
    let leaguePath: String
    let header: String
    let date: Date
    let sides: [Athlete]
    var notes: [String?] = []
    private var store: Predictions { Predictions.shared }

    var body: some View {
        let current = store.pick(for: pickID)?.pick
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(header).font(.system(size: 11, weight: .heavy)).foregroundStyle(AQ.secondary).lineLimit(1)
                Spacer()
                Text("\(Fmt.shortDay(date)) · \(Fmt.time(date))").font(.num(13)).foregroundStyle(AQ.tertiary)
            }
            HStack(spacing: 8) {
                ForEach(Array(sides.enumerated()), id: \.offset) { i, a in
                    let selected = current == a.id
                    Button {
                        withAnimation(AQ.spring) {
                            store.place(Prediction(id: pickID, target: target, leaguePath: leaguePath,
                                                   title: sides.map(\.shortName).joined(separator: " v "), date: date,
                                                   pick: a.id, pickLabel: a.name, value: PickValue.athleteMatch))
                        }
                    } label: {
                        VStack(spacing: 6) {
                            RemoteImage([a.photo(leaguePath)], size: 46, circular: true, placeholder: "person.fill")
                                .background(Circle().fill(.white.opacity(0.06)))
                            Text(a.name).font(.system(size: 12.5, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                            HStack(spacing: 4) {
                                CountryTag(url: a.flag)
                                if i < notes.count, let n = notes[i] { Text(n).font(.system(size: 10)).foregroundStyle(AQ.tertiary) }
                            }
                            PointsTag(value: PickValue.athleteMatch, selected: selected)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(selected ? AnyShapeStyle(Color.white.opacity(0.2)) : AnyShapeStyle(AQ.fill)))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? Color.white.opacity(0.7) : AQ.stroke, lineWidth: selected ? 1.5 : 1))
                        .scaleEffect(selected ? 1.03 : 1)
                    }
                    .buttonStyle(PressableStyle(hoverScale: 1.04, pressScale: 0.93))
                    .disabled(!store.canPick(pickID))
                    .opacity(store.canPick(pickID) ? 1 : 0.45)
                }
            }
        }
        .card(padding: 14, radius: 18, tint: current != nil ? AQ.win : nil)
        .animation(AQ.spring, value: current)
    }
}

struct FightPicks: View {
    @State private var card: FightCard?
    @State private var loaded = false
    var body: some View {
        Group {
            if !loaded { LoadingState(label: "Loading the fight card") }
            else if let card, !card.fights.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(card.name, trailing: Fmt.day(card.date))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: gm(330)), spacing: 14, alignment: .top)], spacing: 14) {
                        ForEach(Array(card.fights.filter { $0.fighters.count == 2 && $0.state == .pre && pickable($0.date) }.enumerated()), id: \.element.id) { i, f in
                            DuelPickCard(pickID: "f|\(f.id)", target: .fight(cardID: card.id, fightID: f.id), leaguePath: "mma/ufc",
                                         header: i == 0 ? "MAIN EVENT · \(f.weightClass.uppercased())" : f.weightClass.uppercased(),
                                         date: f.date, sides: f.fighters.map(\.athlete), notes: f.fighters.map(\.record)).appear(i)
                        }
                    }
                }
            } else {
                EmptyNote(text: "No UFC card to pick this week", symbol: "figure.martial.arts")
            }
        }
        .task {
            if let ufc = Catalog.league("mma/ufc") {
                card = await ESPN.fightCards(ufc).first { $0.state == .pre && pickable($0.date) }
            }
            loaded = true
        }
    }
}

struct TennisPicks: View {
    @State private var items: [(LeagueRef, TennisTournament, TennisMatch)] = []
    @State private var loaded = false
    var body: some View {
        Group {
            if !loaded { LoadingState(label: "Loading the order of play") }
            else if items.isEmpty { EmptyNote(text: "No ATP or WTA matches to pick right now", symbol: "tennis.racket") }
            else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: gm(330)), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(Array(items.prefix(40).enumerated()), id: \.element.2.id) { i, it in
                        let (l, t, m) = it
                        DuelPickCard(pickID: "t|\(m.id)", target: .tennis(path: l.path, tournamentID: t.id, matchID: m.id), leaguePath: l.path,
                                     header: "\(l.short) · \(t.name.uppercased()) · \(m.round.uppercased())", date: m.date,
                                     sides: m.players.map(\.athlete), notes: m.players.map { $0.seed.flatMap { $0.isEmpty || $0 == "0" ? nil : "(\($0))" } }).appear(i)
                    }
                }
            }
        }
        .task {
            var out: [(LeagueRef, TennisTournament, TennisMatch)] = []
            for l in SportID.tennis.leagues {
                for t in await ESPN.tournaments(l).current.compactMap({ $0.tennisTournament() }) {
                    for m in t.matches where m.state == .pre && m.players.count == 2 && pickable(m.date)
                        && !m.players.contains(where: { $0.athlete.name.lowercased().contains("tbd") }) {
                        out.append((l, t, m))
                    }
                }
            }
            items = out.sorted { $0.2.date < $1.2.date }
            loaded = true
        }
    }
}

/// Pick one winner from a field (F1, golf).
struct FieldPick: View {
    let pickID: String
    let target: PickTarget
    let leaguePath: String
    let title: String
    let subtitle: String
    let date: Date
    let value: Int
    let field: [(id: String, name: String, flag: URL?, note: String?)]
    private var store: Predictions { Predictions.shared }

    var body: some View {
        let current = store.pick(for: pickID)?.pick
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: ph(22, 19), weight: .bold))
                    Text(subtitle).font(.system(size: 12.5)).foregroundStyle(AQ.secondary)
                }
                Spacer()
                PointsTag(value: value, selected: current != nil)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: gm(200)), spacing: 8)], spacing: 8) {
                ForEach(Array(field.enumerated()), id: \.element.id) { i, p in
                    let selected = current == p.id
                    Button {
                        withAnimation(AQ.spring) {
                            store.place(Prediction(id: pickID, target: target, leaguePath: leaguePath, title: title, date: date,
                                                   pick: p.id, pickLabel: p.name, value: value))
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text("\(i + 1)").font(.num(11)).foregroundStyle(AQ.tertiary).frame(width: 20)
                            CountryTag(url: p.flag)
                            Text(p.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Spacer(minLength: 2)
                            if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(AQ.win).transition(.scale) }
                            else if let n = p.note { Text(n).font(.system(size: 10.5)).foregroundStyle(AQ.tertiary).lineLimit(1) }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? AnyShapeStyle(Color.white.opacity(0.18)) : AnyShapeStyle(AQ.fill)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(selected ? Color.white.opacity(0.6) : .clear))
                    }
                    .buttonStyle(PressableStyle(hoverScale: 1.03, pressScale: 0.95))
                    .disabled(!store.canPick(pickID))
                }
            }
        }
        .card()
    }
}

struct RacePicks: View {
    @State private var race: RaceWeekend?
    @State private var drivers: [DriverStanding] = []
    @State private var loaded = false
    var body: some View {
        Group {
            if !loaded { LoadingState(label: "Loading the grid") }
            else if let race, let main = race.mainSession, !drivers.isEmpty {
                FieldPick(pickID: "r|\(race.id)", target: .race(path: "racing/f1", raceID: race.id), leaguePath: "racing/f1",
                          title: race.name, subtitle: "Pick the race winner · \(Fmt.day(main.date)) \(Fmt.time(main.date))",
                          date: main.date, value: PickValue.race,
                          field: drivers.map { (id: $0.name, name: $0.name, flag: $0.flag, note: "\($0.points) pts") })
            } else {
                EmptyNote(text: "No Grand Prix to pick this week", symbol: "flag.checkered")
            }
        }
        .task {
            guard let f1 = Catalog.league("racing/f1") else { loaded = true; return }
            async let r = ESPN.raceSeason(f1)
            async let d = ESPN.driverStandings(f1)
            race = await r.first { ($0.mainSession?.state ?? $0.state) == .pre && pickable($0.mainSession?.date ?? $0.date) }
            drivers = (await d).first?.1 ?? []
            loaded = true
        }
    }
}

struct GolfPicks: View {
    @State private var tournament: GolfTournament?
    @State private var startDate = ""
    @State private var loaded = false
    var body: some View {
        Group {
            if !loaded { LoadingState(label: "Loading the field") }
            else if let t = tournament, !t.players.isEmpty {
                FieldPick(pickID: "g|\(t.id)", target: .golf(path: "golf/pga", tournamentID: t.id, startDate: startDate), leaguePath: "golf/pga",
                          title: t.name, subtitle: "Pick the winner · tees off \(Fmt.day(t.date))", date: t.date, value: PickValue.golf,
                          field: t.players.prefix(60).map { (id: $0.athlete.id, name: $0.athlete.name, flag: $0.athlete.flag, note: nil) })
            } else {
                EmptyNote(text: "No PGA Tour event to pick this week", symbol: "figure.golf")
            }
        }
        .task {
            if let pga = Catalog.league("golf/pga"), let e = await ESPN.tournaments(pga).current.first,
               let g = e.golfTournament(), g.state == .pre, pickable(g.date) {
                tournament = g; startDate = e.date ?? ""
            }
            loaded = true
        }
    }
}

// MARK: - My picks

struct MyPicks: View {
    private var store: Predictions { Predictions.shared }
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if store.picks.isEmpty {
                EmptyNote(text: "No picks yet. Make your first one in Make Picks.", symbol: "checklist")
            }
            if !store.open.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle("Open", trailing: "\(store.open.count)")
                    ForEach(Array(store.open.enumerated()), id: \.element.id) { i, p in PickRow(pick: p).appear(i) }
                }
            }
            if !store.settled.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle("Settled", trailing: store.accuracy.map { "\(Int(($0 * 100).rounded()))% correct" })
                    ForEach(Array(store.settled.prefix(60).enumerated()), id: \.element.id) { i, p in PickRow(pick: p).appear(i) }
                }
            }
        }
    }
}

struct PickRow: View {
    let pick: Prediction
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(tint.opacity(0.18))
                Image(systemName: symbol).font(.system(size: 14, weight: .bold)).foregroundStyle(tint)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(pick.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    Text("Your pick: \(pick.pickLabel)").font(.system(size: 12)).foregroundStyle(AQ.secondary).lineLimit(1)
                    if let r = pick.result { Text("· \(r)").font(.system(size: 12)).foregroundStyle(AQ.tertiary).lineLimit(1) }
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                switch pick.status {
                case .open:
                    Text("\(pick.value) pts").font(.num(13))
                    Text("\(Fmt.shortDay(pick.date)) \(Fmt.time(pick.date))").font(.system(size: 10.5)).foregroundStyle(AQ.tertiary)
                case .won:
                    Text("+\(pick.points)").font(.num(16)).foregroundStyle(AQ.win)
                    if pick.streakBonus > 0 { Text("incl. +\(pick.streakBonus) streak").font(.system(size: 10)).foregroundStyle(AQ.tertiary) }
                case .lost:
                    Text("0").font(.num(16)).foregroundStyle(AQ.tertiary)
                case .void:
                    Text("Void").font(.system(size: 12, weight: .semibold)).foregroundStyle(AQ.tertiary)
                }
            }
        }
        .card(padding: 12, radius: 16)
    }
    private var tint: Color {
        switch pick.status { case .open: .white; case .won: AQ.win; case .lost: AQ.loss; case .void: AQ.draw }
    }
    private var symbol: String {
        switch pick.status { case .open: pick.league?.sport.symbol ?? "clock"; case .won: "checkmark"; case .lost: "xmark"; case .void: "minus" }
    }
}

// MARK: - Levels

struct LevelsPage: View {
    private var store: Predictions { Predictions.shared }
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("The ladder", trailing: "Best: \(PredictionLevel.at(store.bestLevel).name)")
                VStack(spacing: 0) {
                    ForEach(PredictionLevel.all.reversed()) { lv in
                        LadderRow(level: lv, isCurrent: lv.index == store.level)
                        if lv.index > 0 { Divider().opacity(0.35).padding(.leading, 74) }
                    }
                }
                .card(padding: 8)
                if GameCenter.isSupported { GameCenterToggle() }
                Text("Each week runs Monday to Sunday. Score the promotion target to move up; finish below the drop line and you go down a level. Weeks without picks count as zero.")
                    .font(.system(size: 12)).foregroundStyle(AQ.tertiary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Your season")
                if store.history.isEmpty {
                    EmptyNote(text: "Your weekly results will appear here after your first full week", symbol: "chart.line.uptrend.xyaxis")
                } else {
                    Chart(store.history) { w in
                        LineMark(x: .value("Week", w.weekStart), y: .value("Level", w.levelAfter))
                            .interpolationMethod(.stepEnd)
                            .foregroundStyle(.white)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                        PointMark(x: .value("Week", w.weekStart), y: .value("Level", w.levelAfter))
                            .foregroundStyle(w.movement > 0 ? AQ.win : (w.movement < 0 ? AQ.loss : .white))
                    }
                    .chartYScale(domain: 0...5)
                    .chartYAxis {
                        AxisMarks(values: Array(0...5)) { v in
                            AxisGridLine().foregroundStyle(.white.opacity(0.08))
                            AxisValueLabel { Text(PredictionLevel.at(v.as(Int.self) ?? 0).name).font(.system(size: 10)) }
                        }
                    }
                    .frame(height: 220)
                    .card()
                    ForEach(store.history.reversed().prefix(12)) { w in WeekRow(week: w) }
                }
            }
        }
    }
}

struct LadderRow: View {
    let level: PredictionLevel
    let isCurrent: Bool
    var body: some View {
        HStack(spacing: 14) {
            LevelBadge(level: level, size: 48, animated: isCurrent)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(level.name).font(.system(size: 16, weight: .bold))
                    if isCurrent {
                        Text("YOU").font(.system(size: 9.5, weight: .heavy)).tracking(0.8)
                            .padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(.white)).foregroundStyle(.black)
                    }
                }
                Text(rule).font(.system(size: 12)).foregroundStyle(AQ.secondary)
            }
            Spacer()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isCurrent ? Color.white.opacity(0.07) : .clear))
    }
    private var rule: String {
        switch (level.promote, level.relegate) {
        case let (up?, down?): "Up at \(up) pts · down below \(down)"
        case let (up?, nil): "Up at \(up) pts a week"
        case let (nil, down?): "The best. Keep \(down) pts a week to stay"
        default: ""
        }
    }
}

struct WeekRow: View {
    let week: WeekRecord
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: week.movement > 0 ? "arrow.up.circle.fill" : (week.movement < 0 ? "arrow.down.circle.fill" : "equal.circle.fill"))
                .font(.system(size: 22)).foregroundStyle(week.movement > 0 ? AQ.win : (week.movement < 0 ? AQ.loss : AQ.draw))
            VStack(alignment: .leading, spacing: 2) {
                Text("Week of \(week.weekStart.formatted(.dateTime.day().month(.abbreviated)))").font(.system(size: 13.5, weight: .semibold))
                Text("\(week.correct) of \(week.picks) correct · \(PredictionLevel.at(week.levelAfter).name)").font(.system(size: 11.5)).foregroundStyle(AQ.secondary)
            }
            Spacer()
            Text("\(week.points) pts").font(.num(15))
        }
        .card(padding: 12, radius: 16)
    }
}

// MARK: - Friends (Game Center)

struct FriendsBoard: View {
    private var gc: GameCenter { GameCenter.shared }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Picker("", selection: Binding(get: { gc.scope }, set: { gc.scope = $0; Task { await gc.load() } })) {
                    ForEach(GameCenter.Scope.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).frame(maxWidth: 260)
                Spacer()
                if let n = gc.playerName { Text(n).font(.system(size: 12, weight: .semibold)).foregroundStyle(AQ.secondary) }
            }
            if !gc.authenticated {
                EmptyNote(text: gc.message ?? "Connecting to Game Center…", symbol: "person.2")
            } else if gc.loading && gc.entries.isEmpty {
                LoadingState(label: "Loading this week's table")
            } else if gc.entries.isEmpty {
                EmptyNote(text: gc.message ?? "No scores yet this week", symbol: "person.2")
            } else {
                VStack(spacing: 0) {
                    ForEach(gc.entries) { e in
                        HStack(spacing: 12) {
                            Text("\(e.rank)").font(.num(15)).frame(width: 30)
                                .foregroundStyle(e.rank <= 3 ? podium(e.rank) : .primary)
                            Text(e.name).font(.system(size: 14, weight: e.isMe ? .heavy : .semibold)).lineLimit(1)
                            if e.isMe { Text("YOU").font(.system(size: 9, weight: .heavy)).padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(.white)).foregroundStyle(.black) }
                            Spacer()
                            Text("\(e.score) pts").font(.num(14)).monospacedDigit()
                        }
                        .padding(.horizontal, 12).padding(.vertical, 11)
                        .background(e.isMe ? Color.white.opacity(0.07) : .clear)
                        if e.id != gc.entries.last?.id { Divider().opacity(0.35) }
                    }
                }
                .card(padding: 4)
            }
            Text("Resets every Monday with the weekly levels.").font(.system(size: 11.5)).foregroundStyle(AQ.tertiary)
        }
        .task { await gc.load() }
    }
}

/// Settings row shown under the ladder (and on the Levels tab): switch Game Center on or off.
struct GameCenterToggle: View {
    private var gc: GameCenter { GameCenter.shared }
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "gamecontroller.fill").font(.system(size: 18)).frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AQ.fill))
            VStack(alignment: .leading, spacing: 2) {
                Text("Compete with friends").font(.system(size: 15, weight: .bold))
                Text("Optional. Uses Game Center for a weekly table with your friends.").font(.system(size: 12)).foregroundStyle(AQ.secondary)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { gc.enabled }, set: { gc.setEnabled($0) })).labelsHidden()
        }
        .card(padding: 14, radius: 18)
    }
}

// MARK: - Celebration

struct LevelCelebration: View {
    let change: LevelChange
    let dismiss: () -> Void
    @State private var shown = false

    private var up: Bool { change.to > change.from }
    private var level: PredictionLevel { .at(change.to) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.82).ignoresSafeArea()
            if up { MarqueeLayer(kind: level.isTop ? .starball : .gold).ignoresSafeArea() }
            VStack(spacing: 18) {
                Text(up ? "PROMOTED" : "RELEGATED").font(.system(size: 13, weight: .heavy)).tracking(2)
                    .foregroundStyle(up ? AQ.gold : AQ.secondary)
                LevelBadge(level: level, size: 150)
                    .scaleEffect(shown ? 1 : 0.4)
                    .rotationEffect(.degrees(shown ? 0 : (up ? -30 : 0)))
                Text(level.name).font(.system(size: 44, weight: .heavy))
                Text(up ? "\(change.points) pts last week. Welcome to \(level.name)." : "\(change.points) pts last week. Win it back this week.")
                    .font(.system(size: 15)).foregroundStyle(AQ.secondary).multilineTextAlignment(.center)
                Button(action: dismiss) {
                    Text("Continue").font(.system(size: 15, weight: .bold)).foregroundStyle(.black)
                        .padding(.horizontal, 34).padding(.vertical, 12).background(Capsule().fill(.white))
                }
                .buttonStyle(PressableStyle(hoverScale: 1.05, pressScale: 0.94))
                .padding(.top, 6)
            }
            .padding(30)
            .opacity(shown ? 1 : 0)
        }
        .foregroundStyle(.white)
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.6)) { shown = true } }
    }
}
