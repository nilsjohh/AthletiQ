import SwiftUI

// MARK: - Rating colour scale

enum RatingScale {
    static func color(_ r: Double) -> Color {
        switch r {
        case 9...: Color(hex: "3D8BFF")     // outstanding
        case 8..<9: Color(hex: "1DB954")    // very good
        case 7..<8: Color(hex: "7CC242")    // good
        case 6.5..<7: Color(hex: "E3B505")  // average
        case 6..<6.5: Color(hex: "F08A24")  // below par
        default: Color(hex: "E5484D")       // poor
        }
    }
}

struct RatingPill: View {
    let rating: Double
    var size: CGFloat = 15
    var body: some View {
        Text(String(format: "%.1f", rating))
            .font(.num(size, .bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, size * 0.5).padding(.vertical, size * 0.22)
            .frame(minWidth: size * 2.9)
            .background(RoundedRectangle(cornerRadius: size * 0.45, style: .continuous).fill(RatingScale.color(rating)))
    }
}

/// Headshot when ESPN has one, otherwise the shirt number on the team colour.
struct PlayerFace: View {
    let player: PlayerRating
    let team: TeamInfo
    let size: CGFloat
    var body: some View {
        let c = Color.team(team.colorHex, alt: team.altColorHex)
        let number = ZStack {
            Circle().fill(LinearGradient(colors: [c.mix(with: .white, by: 0.15), c.mix(with: .black, by: 0.35)], startPoint: .top, endPoint: .bottom))
            Text(player.jersey ?? "").font(.num(size * 0.46, .bold)).foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        if player.headshot != nil {
            RemoteImage([player.headshot], size: size, circular: true, fallback: AnyView(number))
                .background(Circle().fill(c.opacity(0.45)))
        } else {
            number
        }
    }
}

// MARK: - Q POTM

struct POTMCard: View {
    let player: PlayerRating
    let game: Game
    var live = false
    var onTap: () -> Void = {}

    var body: some View {
        let team = player.teamID == game.home.team.id ? game.home.team : game.away.team
        let gold = Color(hex: "F5C451")
        Button(action: onTap) {
            HStack(spacing: 16) {
                ZStack(alignment: .bottomTrailing) {
                    PlayerFace(player: player, team: team, size: ph(84, 68))
                        .overlay(Circle().strokeBorder(gold.opacity(0.9), lineWidth: 2))
                    TeamLogo(team: team, size: 24)
                        .padding(3)
                        .background(Circle().fill(.black.opacity(0.6)))
                        .offset(x: 4, y: 4)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(live ? "Q TOP RATED SO FAR" : "Q POTM")
                            .font(.num(ph(20, 18))).tracking(0.6)
                            .foregroundStyle(gold)
                    }
                    Text(player.name).font(.system(size: ph(22, 19), weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    if !player.line.isEmpty {
                        Text(player.line).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                VStack(spacing: 2) {
                    Text(player.display).font(.num(ph(44, 38), .bold)).foregroundStyle(gold)
                    Text("Q RATING").font(.system(size: 9, weight: .heavy)).tracking(0.8).foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(colors: [gold.opacity(0.22), gold.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .environment(\.colorScheme, .dark)
            .foregroundStyle(.white)
        }
        .buttonStyle(PressableStyle(hoverScale: 1.01, pressScale: 0.98))
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Ratings tab

struct RatingsSection: View {
    let detail: GameDetail
    let homeFirst: Bool

    var body: some View {
        let g = detail.game
        let order = homeFirst ? [g.home, g.away] : [g.away, g.home]
        let best = detail.potm?.id
        VStack(spacing: 16) {
            if let p = detail.potm { POTMCard(player: p, game: g, live: g.state == .live) }
            ForEach(order, id: \.team.id) { side in
                let players = detail.ratings.filter { $0.teamID == side.team.id }
                    .sorted { $0.starter != $1.starter ? $0.starter : $0.rating > $1.rating }
                if !players.isEmpty {
                    GlassCard(title: side.team.shortName) {
                        VStack(spacing: 0) {
                            HStack {
                                TeamLogo(team: side.team, size: 28)
                                Spacer()
                                Text("Avg").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                                RatingPill(rating: players.map(\.rating).reduce(0, +) / Double(players.count), size: 13)
                            }
                            .padding(.bottom, 8)
                            ForEach(Array(players.enumerated()), id: \.element.id) { i, p in
                                if i > 0, players[i - 1].starter, !p.starter {
                                    Text("SUBSTITUTES").font(.system(size: 11, weight: .semibold)).tracking(0.6)
                                        .foregroundStyle(.white.opacity(0.45))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.top, 14).padding(.bottom, 4)
                                } else if i > 0 {
                                    Divider().opacity(0.25).padding(.leading, 50)
                                }
                                RatingRow(player: p, team: side.team, best: p.id == best).appear(i)
                            }
                        }
                    }
                }
            }
            Text("Q Ratings are AthletiQ's own estimate from each player's match stats.")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }
}

struct RatingRow: View {
    let player: PlayerRating
    let team: TeamInfo
    let best: Bool

    var body: some View {
        HStack(spacing: 12) {
            PlayerFace(player: player, team: team, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(player.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    if best {
                        Text("POTM").font(.system(size: 9, weight: .heavy)).tracking(0.5)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Capsule().fill(Color(hex: "F5C451")))
                            .foregroundStyle(.black)
                    }
                }
                HStack(spacing: 6) {
                    if let pos = player.position, !pos.isEmpty {
                        Text(pos).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                    }
                    if !player.line.isEmpty {
                        Text(player.line).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 6)
            RatingPill(rating: player.rating)
        }
        .padding(.vertical, 8)
    }
}
