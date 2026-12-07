import Foundation

/// AthletiQ "Q Ratings": a 0–10 match rating per player, worked out from ESPN box-score stats.
/// These are the app's own estimate, not an official rating.
enum Ratings {
    static func compute(_ raw: RawSummary, game: Game, path: String) -> [PlayerRating] {
        if path.hasPrefix("soccer") { return football(raw, game: game) }
        if path.hasPrefix("basketball") { return basketball(raw) }
        return []
    }

    private static func clamp(_ x: Double) -> Double { (min(10, max(3, x)) * 10).rounded() / 10 }

    // MARK: Football

    /// Base 6.0. Goals, assists, shots on target, saves and clean sheets push it up; cards, own goals,
    /// goals conceded (for defenders and keepers) and defeat pull it down. Players who did not come on are left out.
    static func football(_ raw: RawSummary, game: Game) -> [PlayerRating] {
        guard let rosters = raw.rosters else { return [] }
        var out: [PlayerRating] = []
        for r in rosters {
            guard let teamID = r.team?.id else { continue }
            let mine = teamID == game.home.team.id ? game.home : game.away
            let theirs = teamID == game.home.team.id ? game.away : game.home
            let gf = mine.scoreValue ?? 0, ga = theirs.scoreValue ?? 0
            let result = gf > ga ? 0.35 : (gf < ga ? -0.35 : 0)

            for e in r.roster ?? [] {
                guard let a = e.athlete, let id = a.id, let name = a.displayName, let stats = e.stats, !stats.isEmpty else { continue }
                let starter = e.starter == true
                let played = starter || e.subbedIn == true || e.stat("appearances") > 0 || e.stat("subIns") > 0
                guard played else { continue }

                // ESPN lists substitutes as "SUB", which says nothing about where they played.
                let rawPos = (e.position?.abbreviation ?? "").uppercased()
                let pos = rawPos == "SUB" ? "" : rawPos
                let isGK = pos == "G" || pos == "GK"
                let isDef = !isGK && (pos.contains("D") || pos.hasSuffix("B")) && !pos.contains("M")
                let isFwd = pos.contains("F") || pos.contains("ST") || pos.contains("W") || pos == "CF"

                let goals = e.stat("totalGoals"), assists = e.stat("goalAssists")
                let sot = e.stat("shotsOnTarget"), shots = e.stat("totalShots")
                // A clean sheet only counts if the team kept one, not just while this player was on.
                let saves = e.stat("saves"), conceded = max(e.stat("goalsConceded"), ga > 0 && !starter ? 1 : 0)
                let yellow = e.stat("yellowCards"), red = e.stat("redCards"), og = e.stat("ownGoals")
                let fc = e.stat("foulsCommitted"), fs = e.stat("foulsSuffered"), off = e.stat("offsides")
                // Players who came on, or went off, were involved for less of the match.
                let share = starter ? (e.subbedOut == true ? 0.75 : 1) : 0.45

                var x = 6.3
                x += result * share
                x += goals * (isFwd ? 1.0 : 1.25)
                x += assists * 0.75
                x += max(0, sot - goals) * 0.18
                x += max(0, shots - sot) * 0.04
                x += fs * 0.06 - fc * 0.07 - off * 0.05
                x -= yellow * 0.3 + red * 1.4 + og * 1.0
                if isGK {
                    x += saves * 0.3
                    x += conceded == 0 ? 0.9 * share : -max(0, conceded - 1) * 0.3
                } else if isDef {
                    x += conceded == 0 ? 0.6 * share : -max(0, conceded - 1) * 0.2
                } else if !isFwd, conceded == 0 {
                    x += 0.2 * share
                }

                var bits: [String] = []
                if goals > 0 { bits.append("\(Int(goals)) G") }
                if assists > 0 { bits.append("\(Int(assists)) A") }
                if isGK, saves > 0 { bits.append("\(Int(saves)) SV") }
                if isGK || isDef, ga == 0 { bits.append("Clean sheet") }
                if bits.isEmpty, shots > 0 { bits.append("\(Int(shots)) SH") }
                if red > 0 { bits.append("Red card") } else if yellow > 0 { bits.append("Yellow") }
                if !starter { bits.append("Sub") }

                out.append(PlayerRating(id: id, name: name, teamID: teamID, position: pos.isEmpty ? nil : e.position?.abbreviation,
                                        jersey: e.jersey ?? a.jersey, headshot: a.headshot?.url, starter: starter,
                                        rating: clamp(x), line: bits.joined(separator: " · ")))
            }
        }
        return out
    }

    // MARK: Basketball

    /// Hollinger's Game Score (PTS + 0.4 FGM − 0.7 FGA − 0.4 missed FT + 0.7 OREB + 0.3 DREB + STL + 0.7 AST
    /// + 0.7 BLK − 0.4 PF − TOV) mapped onto 0–10, with a small nudge from plus/minus.
    static func basketball(_ raw: RawSummary) -> [PlayerRating] {
        guard let teams = raw.boxscore?.players else { return [] }
        var out: [PlayerRating] = []
        for t in teams {
            guard let teamID = t.team?.id, let g = t.statistics?.first, let labels = g.labels else { continue }
            func idx(_ l: String) -> Int? { labels.firstIndex(of: l) }
            for p in g.athletes ?? [] {
                guard p.didNotPlay != true, let a = p.athlete, let id = a.id, let name = a.displayName,
                      let st = p.stats, st.count == labels.count else { continue }
                func v(_ l: String) -> Double { idx(l).flatMap { Double(st[$0]) } ?? 0 }
                func pair(_ l: String) -> (Double, Double) {
                    guard let i = idx(l) else { return (0, 0) }
                    let parts = st[i].split(separator: "-").compactMap { Double($0) }
                    return parts.count == 2 ? (parts[0], parts[1]) : (0, 0)
                }
                let min = v("MIN")
                guard min > 0 else { continue }
                let (fgm, fga) = pair("FG"), (ftm, fta) = pair("FT")
                let pts = v("PTS"), reb = v("REB"), ast = v("AST")
                let gs = pts + 0.4 * fgm - 0.7 * fga - 0.4 * (fta - ftm) + 0.7 * v("OREB") + 0.3 * v("DREB")
                    + v("STL") + 0.7 * ast + 0.7 * v("BLK") - 0.4 * v("PF") - v("TO")
                // Short stints are pulled towards an average 6.0.
                let weight = Swift.min(1, min / 20)
                let x = 6.0 + ((gs * 0.11 - 0.6) + v("+/-") * 0.015) * weight

                var bits = ["\(Int(pts)) PTS"]
                if reb >= 3 { bits.append("\(Int(reb)) REB") }
                if ast >= 3 { bits.append("\(Int(ast)) AST") }
                out.append(PlayerRating(id: id, name: name, teamID: teamID, position: a.position?.abbreviation,
                                        jersey: a.jersey, headshot: a.headshot?.url, starter: p.starter == true,
                                        rating: clamp(x), line: bits.joined(separator: " · ")))
            }
        }
        return out
    }
}
