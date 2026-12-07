import WidgetKit
import SwiftUI

#if os(macOS)
@main
struct AthletiQWidgets: WidgetBundle {
    var body: some Widget { TeamWidget() }
}
#else
/// iPhone: no home-screen widget, only the Live Activity that appears during your teams' matches.
@main
struct AthletiQWidgets: WidgetBundle {
    var body: some Widget { MatchLiveActivity() }
}
#endif
