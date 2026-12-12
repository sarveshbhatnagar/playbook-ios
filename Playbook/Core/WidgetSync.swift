import Foundation
import PlaybookKit
import WidgetKit

/// Keeps the Home Screen widget's snapshot in step with the ledger.
@MainActor
enum WidgetSync {
    private static var last: WidgetSnapshot?

    static func update(_ ledger: Ledger) {
        guard let group = WidgetSnapshot.appGroup else { return }
        let snap = WidgetSnapshot(ledger: ledger)
        guard snap != last else { return }
        last = snap
        WidgetSnapshot.write(snap, group: group)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func clear() {
        last = nil
        guard let group = WidgetSnapshot.appGroup else { return }
        WidgetSnapshot.clear(group: group)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
