import SwiftUI

private let gold = Color(hex: "FFD54F")
private let goldDeep = Color(hex: "B8860B")

// MARK: - Animated trophy with turning light rays

struct TrophyRays: View {
    var size: CGFloat = 120
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: Snapshot.enabled)) { tl in
            let t = Snapshot.enabled ? 1.0 : tl.date.timeIntervalSinceReferenceDate
            ZStack {
                Canvas { ctx, sz in
                    let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
                    let r = min(sz.width, sz.height) / 2
                    for i in 0..<14 {
                        let a = t * 0.25 + Double(i) * .pi * 2 / 14
                        var p = Path()
                        p.move(to: c)
                        p.addLine(to: CGPoint(x: c.x + cos(a - 0.09) * r, y: c.y + sin(a - 0.09) * r))
                        p.addLine(to: CGPoint(x: c.x + cos(a + 0.09) * r, y: c.y + sin(a + 0.09) * r))
                        p.closeSubpath()
                        ctx.fill(p, with: .radialGradient(Gradient(colors: [gold.opacity(0.35), .clear]), center: c, startRadius: r * 0.15, endRadius: r))
                    }
                }
                Circle().fill(RadialGradient(colors: [gold.opacity(0.5), .clear], center: .center, startRadius: 2, endRadius: size * 0.32))
                    .scaleEffect(1 + 0.06 * sin(t * 2))
                Image(systemName: "trophy.fill")
                    .font(.system(size: size * 0.34, weight: .regular))
                    .foregroundStyle(LinearGradient(colors: [Color(hex: "FFF3C4"), gold, goldDeep], startPoint: .top, endPoint: .bottom))
                    .shadow(color: gold.opacity(0.8), radius: 14)
                    .offset(y: -3 * sin(t * 1.4))
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

struct BoostPill: View {
    let remaining: Int
    @State private var glow = false
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "bolt.fill").font(.system(size: 11, weight: .heavy))
            Text("3× POINTS · \(remaining) \(remaining == 1 ? "PICK" : "PICKS") LEFT").font(.system(size: 11, weight: .heavy)).tracking(0.6)
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(LinearGradient(colors: [Color(hex: "FFF3C4"), gold], startPoint: .top, endPoint: .bottom)))
        .shadow(color: gold.opacity(glow ? 0.9 : 0.3), radius: glow ? 14 : 5)
        .onAppear { if !Snapshot.enabled { withAnimation(.easeInOut(duration: 1.1).repeatForever()) { glow = true } } }
    }
}

// MARK: - Banner (top of Make Picks)

struct BigPredictionsBanner: View {
    private var router: Router { Router.shared }

    var body: some View {
        Button { router.push(.bigPredictions) } label: {
            HStack {
                Text("Big Predictions").font(.system(size: ph(22, 19), weight: .heavy))
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).opacity(0.6)
            }
            .foregroundStyle(Color(hex: "1A1404"))
            .padding(.horizontal, 22).padding(.vertical, ph(22, 18))
            .background(LinearGradient(colors: [Color(hex: "FFF1B8"), gold, Color(hex: "D9A521")], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 0.8))
        }
        .buttonStyle(PressableStyle(hoverScale: 1.015))
    }
}

// MARK: - Page

struct BigPredictionsView: View {
    private var store: Predictions { Predictions.shared }
    @State private var picking: BigCompetition?

    var body: some View {
        ZStack {
            Page {
                hero.appear(0)
                rules.appear(1)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: gm(330)), spacing: 16, alignment: .top)], spacing: 16) {
                    ForEach(Array(BigCompetition.all.enumerated()), id: \.element.id) { i, c in
                        BigCallCard(comp: c) { picking = c }.appear(i + 2)
                    }
                }
                let past = store.bigCalls.filter { $0.status != .open }
                if !past.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle("Past calls")
                        ForEach(past.sorted { $0.placed > $1.placed }) { c in PastCallRow(call: c) }
                    }
                }
            }
            if let c = picking {
                BigTeamPicker(comp: c) { withAnimation(AQ.spring) { picking = nil } }
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    .zIndex(1)
            }
            if let win = store.bigWin {
                BigWinCelebration(call: win) { withAnimation(AQ.spring) { store.bigWin = nil } }
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .animation(AQ.spring, value: picking)
        .animation(AQ.spring, value: store.bigWin)
        .task { await store.refresh() }
    }

    private var hero: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "352A0A"), Color(hex: "120E04"), .black], startPoint: .top, endPoint: .bottom)
            MarqueeLayer(kind: .gold)
            VStack(spacing: 10) {
                TrophyRays(size: ph(170, 130))
                Text("BIG PREDICTIONS").font(.system(size: 12, weight: .heavy)).tracking(2.4).foregroundStyle(gold)
                Text("Call the champions").font(.system(size: ph(40, 30), weight: .heavy)).multilineTextAlignment(.center)
                Text("One call per competition, per season. No changes.")
                    .font(.system(size: ph(15, 13), weight: .medium)).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                if store.boostRemaining > 0 { BoostPill(remaining: store.boostRemaining).padding(.top, 4) }
            }
            .padding(.vertical, ph(28, 20)).padding(.horizontal, 20)
        }
        .clipShape(RoundedRectangle(cornerRadius: ph(30, 24), style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ph(30, 24), style: .continuous).strokeBorder(gold.opacity(0.45), lineWidth: 1.2))
        .shadow(color: gold.opacity(0.3), radius: 30, y: 12)
        .foregroundStyle(.white)
    }

    private var rules: some View {
        AdaptiveStack(spacing: 12) {
            rule("lock.fill", "Once per season", "Each call is final the moment you lock it in.")
            rule("crown.fill", "Straight to Q Level", "Get one right and you jump to the top level.")
            rule("bolt.fill", "3× points", "Your next 10 picks after a correct call score triple.")
        }
    }

    private func rule(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15, weight: .bold)).foregroundStyle(gold)
                .frame(width: 34, height: 34).background(Circle().fill(gold.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .bold))
                Text(text).font(.system(size: 12)).foregroundStyle(AQ.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14, radius: 18)
    }
}

// MARK: - Card

struct BigCallCard: View {
    let comp: BigCompetition
    let onPick: () -> Void
    private var store: Predictions { Predictions.shared }
    @State private var shine: CGFloat = -1

    var body: some View {
        let season = comp.season()
        let call = store.bigCall(comp, season: season)
        let open = comp.isOpen(season)
        let color = Color(hex: comp.league?.colorHex ?? "333333")
        Button { if call == nil && open { onPick() } } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    if let l = comp.league {
                        LeagueLogo(league: l, size: 34).frame(width: 46, height: 46)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.white.opacity(0.1)))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(comp.league?.name.uppercased() ?? "").font(.system(size: 10.5, weight: .heavy)).tracking(0.8).foregroundStyle(.white.opacity(0.6))
                        Text(comp.question).font(.system(size: 16, weight: .bold)).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                if let call {
                    lockedRow(call)
                } else if open {
                    HStack {
                        Label("Make your call", systemImage: "hand.point.up.left.fill")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(.black)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(gold))
                        Spacer()
                        Text("Closes \(comp.closes(season).addingTimeInterval(-1).formatted(.dateTime.day().month(.abbreviated)))")
                            .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    }
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.slash").font(.system(size: 12, weight: .bold))
                        Text("Calls for \(comp.label(season)) are closed. Next season opens soon.")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    LinearGradient(colors: [color.opacity(0.7), color.mix(with: .black, by: 0.85)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if call != nil {
                        GeometryReader { g in
                            LinearGradient(colors: [.clear, gold.opacity(0.25), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: g.size.width * 0.4)
                                .offset(x: shine * g.size.width * 1.4)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(call != nil ? gold.opacity(0.7) : .white.opacity(0.12), lineWidth: call != nil ? 1.4 : 1))
            .foregroundStyle(.white)
            .opacity(!open && call == nil ? 0.6 : 1)
        }
        .buttonStyle(PressableStyle(hoverScale: call == nil && open ? 1.02 : 1))
        .onAppear {
            guard !Snapshot.enabled else { return }
            withAnimation(.linear(duration: 2.8).repeatForever(autoreverses: false)) { shine = 1 }
        }
    }

    private func lockedRow(_ call: BigCall) -> some View {
        HStack(spacing: 12) {
            TeamLogo(team: TeamInfo(id: call.teamID, abbreviation: String(call.teamName.prefix(3)).uppercased(), name: call.teamName,
                                    shortName: call.teamName, colorHex: call.teamColor, altColorHex: nil, logo: call.teamLogo), size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(call.teamName).font(.system(size: 17, weight: .heavy))
                Text("Locked in · \(comp.label(call.season))").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(gold)
            }
            Spacer()
            Image(systemName: "lock.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(gold)
                .frame(width: 36, height: 36).background(Circle().fill(gold.opacity(0.15)))
        }
    }
}

struct PastCallRow: View {
    let call: BigCall
    var body: some View {
        let comp = BigCompetition.all.first { $0.path == call.path }
        HStack(spacing: 12) {
            Image(systemName: call.status == .won ? "crown.fill" : "xmark")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(call.status == .won ? gold : AQ.loss)
                .frame(width: 36, height: 36).background(Circle().fill((call.status == .won ? gold : AQ.loss).opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(comp?.league?.name ?? "") \(comp?.label(call.season) ?? "")").font(.system(size: 14, weight: .semibold))
                Text("You called \(call.teamName)\(call.winnerName.map { " · Champion: \($0)" } ?? "")").font(.system(size: 12)).foregroundStyle(AQ.secondary)
            }
            Spacer()
        }
        .card(padding: 12, radius: 16)
    }
}

// MARK: - Team picker with confirmation

struct BigTeamPicker: View {
    let comp: BigCompetition
    let close: () -> Void
    @State private var teams: [(TeamInfo, Int?)] = []
    @State private var loaded = false
    @State private var choice: TeamInfo?
    @State private var locking = false
    private var store: Predictions { Predictions.shared }

    var body: some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea().onTapGesture { if !locking { close() } }
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("BIG PREDICTION · \(comp.label(comp.season()))").font(.system(size: 10.5, weight: .heavy)).tracking(1.2).foregroundStyle(gold)
                        Text(comp.question).font(.system(size: 20, weight: .heavy))
                    }
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).frame(width: 32, height: 32).background(Circle().fill(AQ.fill))
                    }
                    .buttonStyle(PressableStyle()).disabled(locking)
                }
                .padding(18)
                Divider().opacity(0.4)
                if let choice {
                    confirm(choice)
                } else if !loaded {
                    LoadingState(label: "Loading teams").padding(30)
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                            ForEach(teams, id: \.0.id) { t, rank in
                                Button { withAnimation(AQ.spring) { choice = t } } label: {
                                    HStack(spacing: 10) {
                                        TeamLogo(team: t, size: 30)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(t.shortName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                            if let rank { Text(Fmt.ordinal(rank)).font(.system(size: 10.5)).foregroundStyle(AQ.tertiary) }
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AQ.fill))
                                }
                                .buttonStyle(PressableStyle(hoverScale: 1.04, pressScale: 0.94))
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .frame(maxWidth: 620, maxHeight: Device.isPhone ? .infinity : 620)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color(hex: "141416")))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(gold.opacity(0.4)))
            .padding(Device.isPhone ? 12 : 40)
            .foregroundStyle(.white)
        }
        .task {
            guard let l = comp.league else { return }
            async let st = ESPN.standings(l)
            async let all = ESPN.teams(l)
            let groups = (await st).groups
            let rows = groups.flatMap(\.rows)
            let showRank = groups.count == 1
            var list: [(TeamInfo, Int?)] = rows.sorted { $0.rank < $1.rank }.map { ($0.team, showRank ? $0.rank : nil) }
            if list.isEmpty { list = (await all).map { ($0, nil) } }
            var seen = Set<String>()
            teams = list.filter { seen.insert($0.0.id).inserted }
            loaded = true
        }
    }

    private func confirm(_ t: TeamInfo) -> some View {
        VStack(spacing: 16) {
            ZStack {
                TrophyRays(size: 190)
                TeamLogo(team: t, size: 84).scaleEffect(locking ? 1.15 : 1)
            }
            Text(t.name).font(.system(size: 28, weight: .heavy))
            Text("Lock in \(t.shortName) to win \(comp.league?.name ?? "")? You can't change this call this season.")
                .font(.system(size: 14)).foregroundStyle(AQ.secondary).multilineTextAlignment(.center).padding(.horizontal, 24)
            HStack(spacing: 12) {
                Button { withAnimation(AQ.spring) { choice = nil } } label: {
                    Text("Back").font(.system(size: 15, weight: .bold)).frame(width: 120, height: 44).background(Capsule().fill(AQ.fill))
                }
                .buttonStyle(PressableStyle()).disabled(locking)
                Button {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { locking = true }
                    Task {
                        try? await Task.sleep(for: .milliseconds(900))
                        store.lockBigCall(comp, team: t)
                        close()
                    }
                } label: {
                    Label(locking ? "Locked" : "Lock it in", systemImage: locking ? "lock.fill" : "lock.open.fill")
                        .contentTransition(.symbolEffect(.replace))
                        .font(.system(size: 15, weight: .heavy)).foregroundStyle(.black)
                        .frame(width: 170, height: 44)
                        .background(Capsule().fill(LinearGradient(colors: [Color(hex: "FFF3C4"), gold], startPoint: .top, endPoint: .bottom)))
                        .shadow(color: gold.opacity(locking ? 0.9 : 0.4), radius: locking ? 20 : 8)
                }
                .buttonStyle(PressableStyle(hoverScale: 1.05, pressScale: 0.93)).disabled(locking)
            }
        }
        .padding(.vertical, 26)
        .frame(maxWidth: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 0.95)))
    }
}

// MARK: - Win celebration

struct BigWinCelebration: View {
    let call: BigCall
    let dismiss: () -> Void
    @State private var shown = false
    var body: some View {
        let comp = BigCompetition.all.first { $0.path == call.path }
        ZStack {
            Color.black.opacity(0.88).ignoresSafeArea()
            MarqueeLayer(kind: .gold).ignoresSafeArea()
            MarqueeLayer(kind: .starball, intensity: 0.7).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("BIG PREDICTION CORRECT").font(.system(size: 13, weight: .heavy)).tracking(2).foregroundStyle(gold)
                ZStack {
                    TrophyRays(size: 230)
                    LevelBadge(level: .at(PredictionLevel.all.count - 1), size: 120)
                        .scaleEffect(shown ? 1 : 0.3)
                        .rotationEffect(.degrees(shown ? 0 : -90))
                }
                Text("\(call.teamName) won \(comp?.league?.name ?? "it")").font(.system(size: 30, weight: .heavy)).multilineTextAlignment(.center)
                Text("You're now Q Level, and your next \(Predictions.boostPicks) picks score triple.")
                    .font(.system(size: 15)).foregroundStyle(AQ.secondary).multilineTextAlignment(.center)
                BoostPill(remaining: Predictions.shared.boostRemaining)
                Button(action: dismiss) {
                    Text("Let's go").font(.system(size: 15, weight: .bold)).foregroundStyle(.black)
                        .padding(.horizontal, 36).padding(.vertical, 12).background(Capsule().fill(.white))
                }
                .buttonStyle(PressableStyle(hoverScale: 1.05, pressScale: 0.94)).padding(.top, 6)
            }
            .padding(30)
            .opacity(shown ? 1 : 0)
        }
        .foregroundStyle(.white)
        .onAppear { withAnimation(.spring(response: 0.8, dampingFraction: 0.55)) { shown = true } }
    }
}
