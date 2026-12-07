import Foundation
#if canImport(UIKit)
import UIKit
#endif

#if os(iOS)
import ActivityKit

/// Lock-screen / Dynamic Island Live Activity for a favourite team's match.
struct MatchAttributes: ActivityAttributes {
    struct Team: Codable, Hashable {
        let id: String
        let abbreviation: String
        let shortName: String
        let colorHex: String?
    }

    struct ContentState: Codable, Hashable {
        var homeScore: String
        var awayScore: String
        /// "67'", "Q3 4:12", "HT", "FT", or the kick-off time before the start.
        var clock: String
        var state: String            // GameState raw value
        /// Latest goal, e.g. "Saka 67'".
        var lastGoal: String?
        var lastGoalTeamID: String?
    }

    let path: String
    let gameID: String
    let league: String
    let home: Team
    let away: Team
    /// The favourite team this activity is for.
    let favoriteID: String
}
#endif

/// Team crests shared between the app and the Live Activity through the app group
/// (widgets can't download images while rendering).
enum SharedLogos {
    static let group = "group.com.nilsjohansson.athletiq"

    static func url(_ teamID: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("logos", isDirectory: true)
            .appendingPathComponent("\(teamID).png")
    }

    static func data(_ teamID: String) -> Data? { url(teamID).flatMap { try? Data(contentsOf: $0) } }

    static func store(_ teamID: String, from remote: URL?) async {
        guard let remote, let dest = url(teamID), !FileManager.default.fileExists(atPath: dest.path) else { return }
        guard let (data, resp) = try? await URLSession.shared.data(from: remote),
              (resp as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { return }
        try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (small(data) ?? data).write(to: dest)
    }

    /// Live Activities only render small images, so crests are stored at 96 px.
    private static func small(_ data: Data) -> Data? {
        #if canImport(UIKit)
        guard let img = UIImage(data: data) else { return nil }
        let side: CGFloat = 96
        let scale = min(side / img.size.width, side / img.size.height, 1)
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }.pngData()
        #else
        return nil
        #endif
    }
}
