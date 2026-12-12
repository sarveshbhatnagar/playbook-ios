import Foundation
import Observation

/// Where a `revalentplaybook://` link from a widget should land.
///   today · trade/new · trade/<id> · reviews · coach
@MainActor
@Observable
final class AppRouter {
    var tab: Int
    var newTrade = false
    var tradeId: String?
    var reviews: Bool
    var coach = false

    init() {
        // `-tab N` / `-open reviews` on launch (used for screenshots).
        tab = UserDefaults.standard.integer(forKey: "tab")
        reviews = UserDefaults.standard.string(forKey: "open") == "reviews"
    }

    func open(_ url: URL) {
        guard url.scheme == "revalentplaybook" else { return }
        let parts = ([url.host ?? ""] + url.pathComponents.filter { $0 != "/" }).filter { !$0.isEmpty }
        switch parts.first {
        case "today":
            tab = 0
        case "trade":
            tab = 1
            if parts.count > 1 {
                if parts[1] == "new" { newTrade = true } else { tradeId = parts[1] }
            }
        case "reviews":
            tab = 4
            reviews = true
        case "coach":
            coach = true
        default:
            break
        }
    }
}
