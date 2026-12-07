#if os(iOS)
import ActivityKit
import WidgetKit
import SwiftUI

/// Apple Sports-style Live Activity: lock screen banner plus Dynamic Island.
struct MatchLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MatchAttributes.self) { ctx in
            MatchLockScreen(attrs: ctx.attributes, state: ctx.state)
                .activityBackgroundTint(Color.black.opacity(0.82))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(link(ctx.attributes))
        } dynamicIsland: { ctx in
            let a = ctx.attributes, s = ctx.state
            let (l, r) = order(a)
            let (ls, rs) = scores(a, s)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    IslandTeam(team: l).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandTeam(team: r).padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text("\(ls)  \(rs)")
                            .font(.system(size: 36, weight: .semibold).width(.compressed))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        StatusText(state: s)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let g = s.lastGoal {
                        GoalLine(text: g).padding(.top, 2)
                    }
                }
            } compactLeading: {
                HStack(spacing: 5) {
                    Crest(team: l, size: 20)
                    Text(ls).font(.system(size: 15, weight: .semibold).width(.condensed)).monospacedDigit()
                }
            } compactTrailing: {
                HStack(spacing: 5) {
                    Text(rs).font(.system(size: 15, weight: .semibold).width(.condensed)).monospacedDigit()
                    Crest(team: r, size: 20)
                }
            } minimal: {
                let fav = a.favoriteID == a.home.id ? a.home : a.away
                Crest(team: fav, size: 20)
            }
            .widgetURL(link(a))
            .keylineTint(Color(hex: (a.favoriteID == a.home.id ? a.home : a.away).colorHex))
        }
    }
}

/// Football and rugby list the home side first; US sports list the away side first.
private func homeFirst(_ a: MatchAttributes) -> Bool { a.path.hasPrefix("soccer") || a.path.hasPrefix("rugby") }
private func order(_ a: MatchAttributes) -> (MatchAttributes.Team, MatchAttributes.Team) { homeFirst(a) ? (a.home, a.away) : (a.away, a.home) }
private func scores(_ a: MatchAttributes, _ s: MatchAttributes.ContentState) -> (String, String) {
    homeFirst(a) ? (s.homeScore, s.awayScore) : (s.awayScore, s.homeScore)
}
private func link(_ a: MatchAttributes) -> URL? {
    URL(string: "athletiq://game/\(a.path.replacingOccurrences(of: "/", with: "~"))/\(a.gameID)")
}

// MARK: - Lock screen

struct MatchLockScreen: View {
    let attrs: MatchAttributes
    let state: MatchAttributes.ContentState

    var body: some View {
        let (l, r) = order(attrs)
        let (ls, rs) = scores(attrs, state)
        let pre = state.state == "pre"
        let lDim = state.state == "post" && (Int(ls) ?? 0) < (Int(rs) ?? 0)
        let rDim = state.state == "post" && (Int(rs) ?? 0) < (Int(ls) ?? 0)
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 0) {
                side(l, score: ls, dim: lDim, pre: pre, leading: true)
                VStack(spacing: 3) {
                    Text(attrs.league.uppercased())
                        .font(.system(size: 10, weight: .semibold)).tracking(0.5)
                        .foregroundStyle(.white.opacity(0.55))
                    StatusText(state: state)
                }
                .frame(width: 92)
                side(r, score: rs, dim: rDim, pre: pre, leading: false)
            }
            if let g = state.lastGoal {
                GoalLine(text: g)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background(
            LinearGradient(colors: [Color(hex: l.colorHex).opacity(0.35), .clear, Color(hex: r.colorHex).opacity(0.35)],
                           startPoint: .leading, endPoint: .trailing)
        )
        .foregroundStyle(.white)
    }

    @ViewBuilder private func side(_ t: MatchAttributes.Team, score: String, dim: Bool, pre: Bool, leading: Bool) -> some View {
        HStack(spacing: 10) {
            if !leading, !pre { scoreText(score, dim: dim) ; Spacer(minLength: 0) }
            VStack(spacing: 4) {
                Crest(team: t, size: 38)
                Text(t.abbreviation).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
            }
            if leading, !pre { Spacer(minLength: 0); scoreText(score, dim: dim) }
        }
        .frame(maxWidth: .infinity)
    }

    private func scoreText(_ s: String, dim: Bool) -> some View {
        Text(s)
            .font(.system(size: 46, weight: .semibold).width(.compressed))
            .monospacedDigit()
            .contentTransition(.numericText())
            .opacity(dim ? 0.5 : 1)
    }
}

// MARK: - Pieces

struct StatusText: View {
    let state: MatchAttributes.ContentState
    var body: some View {
        HStack(spacing: 5) {
            if state.state == "live" {
                Circle().fill(Color(hex: "FF3B30")).frame(width: 6, height: 6)
            }
            Text(state.clock)
                .font(.system(size: 14, weight: .semibold).width(.condensed))
                .foregroundStyle(state.state == "post" ? .white.opacity(0.7) : .white)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

struct GoalLine: View {
    let text: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "soccerball").font(.system(size: 11, weight: .semibold))
            Text(text).font(.system(size: 13, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(Capsule().fill(.white.opacity(0.12)))
    }
}

struct IslandTeam: View {
    let team: MatchAttributes.Team
    var body: some View {
        VStack(spacing: 4) {
            Crest(team: team, size: 34)
            Text(team.abbreviation).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
        }
    }
}

/// Crest from the app-group cache, or the abbreviation on the team colour.
struct Crest: View {
    let team: MatchAttributes.Team
    let size: CGFloat
    var body: some View {
        if let d = SharedLogos.data(team.id), let img = UIImage(data: d) {
            Image(uiImage: img).resizable().scaledToFit().frame(width: size, height: size)
        } else {
            ZStack {
                Circle().fill(Color(hex: team.colorHex))
                Text(team.abbreviation.prefix(3)).font(.system(size: size * 0.32, weight: .bold)).foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
            }
            .frame(width: size, height: size)
        }
    }
}
#endif
