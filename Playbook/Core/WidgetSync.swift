import Foundation
import PlaybookKit
import WidgetKit

/// Keeps the Home Screen widget's snapshot in step with the ledger.
@MainActor
enum WidgetSync {
    private static var last: WidgetSnapshot?

    static func update(_ ledger: Ledger, server: URL) {
        guard let group = WidgetSnapshot.appGroup else { return }
        let snap = WidgetSnapshot(ledger: ledger, server: server.absoluteString)
        guard snap != last else { return }
        last = snap
        WidgetSnapshot.write(snap, group: group)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Apply log answers tapped on the widget that it couldn't save itself
    /// (offline, or an unsigned build without the shared Keychain).
    static func applyPending(_ store: LedgerStore) {
        guard let group = WidgetSnapshot.appGroup else { return }
        let pending = WidgetLogQueue.all(group: group)
        guard !pending.isEmpty else { return }
        store.update { l in for e in pending { l.logDay(e) } }
        WidgetLogQueue.remove(pending, group: group)
    }

    static func clear() {
        last = nil
        guard let group = WidgetSnapshot.appGroup else { return }
        WidgetSnapshot.clear(group: group)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
