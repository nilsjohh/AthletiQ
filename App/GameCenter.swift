import SwiftUI
import GameKit

/// Optional weekly leaderboard with friends through Apple's Game Center.
/// The leaderboard must exist in App Store Connect as a *recurring* leaderboard
/// (resets every Monday) with the ID below.
@Observable @MainActor
final class GameCenter {
    static let shared = GameCenter()
    static let leaderboardID = "athletiq.weekly.points"

    struct Entry: Identifiable, Hashable {
        let id: String
        let name: String
        let rank: Int
        let score: Int
        let isMe: Bool
    }

    enum Scope: String, CaseIterable, Identifiable { case friends = "Friends", everyone = "Everyone"; var id: String { rawValue } }

    private(set) var enabled = UserDefaults.standard.bool(forKey: "gc.enabled")
    private(set) var authenticated = false
    private(set) var playerName: String?
    private(set) var entries: [Entry] = []
    private(set) var message: String?
    private(set) var loading = false
    var scope: Scope = .friends

    static var isSupported: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        UserDefaults.standard.set(on, forKey: "gc.enabled")
        if on { authenticate() } else { entries = []; message = nil }
    }

    func start() { if enabled { authenticate() } }

    func authenticate() {
        #if os(iOS)
        guard Self.isSupported else { return }
        if GKLocalPlayer.local.isAuthenticated { didAuthenticate(); return }
        GKLocalPlayer.local.authenticateHandler = { [weak self] vc, error in
            Task { @MainActor in
                guard let self else { return }
                if let vc {
                    Self.present(vc)
                } else if GKLocalPlayer.local.isAuthenticated {
                    self.didAuthenticate()
                } else {
                    self.authenticated = false
                    self.message = error == nil ? "Sign in to Game Center in Settings to compete with friends."
                                                : "Game Center isn't available right now."
                }
            }
        }
        #endif
    }

    private func didAuthenticate() {
        authenticated = true
        message = nil
        playerName = GKLocalPlayer.local.displayName
        Task {
            await submit(Predictions.shared.weekPoints)
            await load()
        }
    }

    func submit(_ points: Int) async {
        guard enabled, authenticated else { return }
        try? await GKLeaderboard.submitScore(points, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [Self.leaderboardID])
    }

    func load() async {
        guard enabled, authenticated else { return }
        loading = true
        defer { loading = false }
        do {
            guard let board = try await GKLeaderboard.loadLeaderboards(IDs: [Self.leaderboardID]).first else {
                message = "The weekly leaderboard isn't set up yet."; return
            }
            let players: GKLeaderboard.PlayerScope = scope == .friends ? .friendsOnly : .global
            let (local, list, _) = try await board.loadEntries(for: players, timeScope: .allTime, range: NSRange(location: 1, length: 50))
            var out = list.map { e in
                Entry(id: e.player.gamePlayerID, name: e.player.displayName, rank: e.rank, score: e.score,
                      isMe: e.player.gamePlayerID == GKLocalPlayer.local.gamePlayerID)
            }
            if let local, !out.contains(where: \.isMe) {
                out.append(Entry(id: local.player.gamePlayerID, name: local.player.displayName, rank: local.rank, score: local.score, isMe: true))
            }
            entries = out
            message = out.isEmpty ? (scope == .friends ? "No friends have played this week yet." : "No scores yet this week.") : nil
        } catch {
            message = "Couldn't load the leaderboard."
        }
    }

    #if os(iOS)
    private static func present(_ vc: UIViewController) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              var top = scene.keyWindow?.rootViewController else { return }
        while let p = top.presentedViewController { top = p }
        top.present(vc, animated: true)
    }
    #endif
}
