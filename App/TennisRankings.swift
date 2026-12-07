import SwiftUI

// MARK: - Rankings cache

@MainActor
final class RankingsStore {
    static let shared = RankingsStore()
    private var cache: [String: (Rankings, Date)] = [:]

    func rankings(_ league: LeagueRef) async -> Rankings? {
        if let (r, at) = cache[league.path], Date().timeIntervalSince(at) < 1800 { return r }
        let r = await ESPN.rankings(league)
        if let r { cache[league.path] = (r, Date()) }
        return r ?? cache[league.path]?.0
    }
}

// MARK: - Tennis landing: two big tour buttons

struct TennisTours: View {
    private var tours: [LeagueRef] { SportID.tennis.leagues }

    var body: some View {
        Page {
            HStack(spacing: 10) {
                Image(systemName: SportID.tennis.symbol)
                Text("TENNIS")
            }
            .font(.system(size: 12, weight: .heavy)).tracking(1.2).foregroundStyle(AQ.secondary)
            .appear(0)
            Text("Choose a tour").font(.system(size: ph(40, 30), weight: .heavy)).appear(0)

            AdaptiveStack(spacing: ph(18, 14)) {
                ForEach(Array(tours.enumerated()), id: \.element.id) { i, t in
                    TourButton(league: t).appear(i + 1)
                }
            }
        }
    }
}

struct TourButton: View {
    let league: LeagueRef
    @State private var leader: RankingEntry?
    @State private var hovering = false
    @State private var bounce = false
    private var router: Router { Router.shared }

    var body: some View {
        let color = Color(hex: league.colorHex)
        Button { router.push(.league(league.path)) } label: {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [color.mix(with: .white, by: 0.08), color.mix(with: .black, by: 0.55), Color(hex: "0E1A06")],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                SportPattern(kind: .tennis, opacity: hovering ? 0.2 : 0.12, lineWidth: 2)
                    .padding(-10)
                RadialGradient(colors: [Color(hex: SportID.tennis.accentHex).opacity(0.28), .clear], center: .topTrailing, startRadius: 4, endRadius: 320)

                // Bouncing ball
                Circle()
                    .fill(Color(hex: SportID.tennis.accentHex))
                    .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1).padding(3))
                    .frame(width: 18, height: 18)
                    .shadow(color: Color(hex: SportID.tennis.accentHex).opacity(0.8), radius: 10)
                    .offset(y: bounce ? -6 : 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(26)

                if let p = leader {
                    RemoteImage([p.athlete.photo(league.path)], size: ph(170, 130))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
                        .offset(x: -10)
                        .scaleEffect(hovering ? 1.04 : 1, anchor: .bottomTrailing)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(league.short)
                        .font(.num(ph(84, 64)))
                        .tracking(-2)
                    Text(league.sport == .tennis && league.short == "WTA" ? "Women's Tour" : "Men's Tour")
                        .font(.system(size: ph(17, 15), weight: .semibold)).opacity(0.8)
                    if let p = leader {
                        HStack(spacing: 6) {
                            Text("No. 1").font(.system(size: 11, weight: .heavy)).padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Capsule().fill(.white.opacity(0.18)))
                            Text(p.athlete.name).font(.system(size: 13, weight: .bold))
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(ph(28, 20))
            }
            .frame(maxWidth: .infinity)
            .frame(height: ph(300, 220))
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(hovering ? 0.3 : 0.12)))
            .shadow(color: color.opacity(hovering ? 0.6 : 0.35), radius: hovering ? 30 : 18, y: 10)
            .foregroundStyle(.white)
            .onHover { h in withAnimation(AQ.spring) { hovering = h } }
        }
        .buttonStyle(PressableStyle(hoverScale: 1.02, pressScale: 0.96))
        .tilt(5)
        .task {
            if !Snapshot.enabled {
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { bounce = true }
            }
            let r = await RankingsStore.shared.rankings(league)
            withAnimation(AQ.spring) { leader = r?.entries.first }
        }
    }
}

// MARK: - Rankings list

struct RankingsView: View {
    let league: LeagueRef
    let rankings: Rankings

    var body: some View {
        let top = Array(rankings.entries.prefix(3))
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(league.short) Singles Rankings").font(.system(size: ph(22, 20), weight: .bold))
                Spacer()
                if let d = rankings.updated {
                    Text("Updated \(d.formatted(.dateTime.day().month(.abbreviated)))").font(.callout).foregroundStyle(AQ.secondary)
                }
            }
            AdaptiveStack(spacing: 14) {
                ForEach(Array(top.enumerated()), id: \.element.id) { i, e in
                    PodiumCard(entry: e, path: league.path, color: Color(hex: league.colorHex)).appear(i)
                }
            }
            LazyVStack(spacing: 0) {
                ForEach(Array(rankings.entries.dropFirst(3).enumerated()), id: \.element.id) { i, e in
                    RankingRow(entry: e, path: league.path, leaderPoints: rankings.entries.first?.points ?? 1)
                    if i < rankings.entries.count - 4 { Divider().opacity(0.4).padding(.leading, 60) }
                }
            }
            .card(padding: 6)
        }
    }
}

struct MovementBadge: View {
    let movement: Int
    var body: some View {
        HStack(spacing: 2) {
            if movement > 0 {
                Image(systemName: "arrowtriangle.up.fill").font(.system(size: 7))
                Text("\(movement)")
            } else if movement < 0 {
                Image(systemName: "arrowtriangle.down.fill").font(.system(size: 7))
                Text("\(-movement)")
            } else {
                Text("–")
            }
        }
        .font(.num(10.5))
        .foregroundStyle(movement > 0 ? AQ.win : (movement < 0 ? AQ.loss : AQ.tertiary))
    }
}

struct PodiumCard: View {
    let entry: RankingEntry
    let path: String
    let color: Color

    var body: some View {
        let medal = podium(entry.rank)
        HStack(spacing: 14) {
            RemoteImage([entry.athlete.photo(path)], size: ph(76, 58), circular: true, placeholder: "person.fill")
                .background(Circle().fill(.white.opacity(0.08)))
                .overlay(Circle().strokeBorder(medal.opacity(0.9), lineWidth: 2))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("\(entry.rank)").font(.num(26)).foregroundStyle(medal)
                    MovementBadge(movement: entry.movement)
                }
                Text(entry.athlete.name).font(.system(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                HStack(spacing: 6) {
                    CountryTag(url: entry.athlete.flag)
                    CountUpText(text: entry.points.formatted()).font(.system(size: 12, weight: .semibold))
                    Text("pts").font(.system(size: 11)).foregroundStyle(AQ.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [color.opacity(0.55), color.mix(with: .black, by: 0.8)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(medal.opacity(0.35)))
        .foregroundStyle(.white)
    }
}

struct RankingRow: View {
    let entry: RankingEntry
    let path: String
    let leaderPoints: Int

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 1) {
                Text("\(entry.rank)").font(.num(15)).monospacedDigit()
                MovementBadge(movement: entry.movement)
            }
            .frame(width: 36)
            RemoteImage([entry.athlete.photo(path)], size: 34, circular: true, placeholder: "person.fill")
                .background(Circle().fill(AQ.fill))
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.athlete.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    CountryTag(url: entry.athlete.flag)
                    if let age = entry.age { Text("Age \(age)").font(.system(size: 11)).foregroundStyle(AQ.tertiary) }
                }
            }
            Spacer(minLength: 6)
            if !Device.isPhone {
                Capsule().fill(AQ.fill).frame(width: 140, height: 5)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Color(hex: SportID.tennis.accentHex).opacity(0.8))
                            .frame(width: 140 * CGFloat(entry.points) / CGFloat(max(leaderPoints, 1)), height: 5)
                    }
            }
            Text(entry.points.formatted()).font(.num(14)).monospacedDigit()
                .frame(minWidth: 52, alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
    }
}
