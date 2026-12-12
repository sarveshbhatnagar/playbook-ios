import AppIntents
import Foundation
import PlaybookKit
import WidgetKit

/// A tap on one of the large widget's log buttons: set one answer of today's
/// daily log. The widget redraws with the answer at once; the save goes to
/// revalent.ai with the shared sign-in, and anything that can't be saved now
/// is queued for the app to apply the next time it opens.
struct LogDayIntent: AppIntent {
    static let title: LocalizedStringResource = "Log the day"
    static let description = IntentDescription("Answer one question of today's daily log.")
    static let isDiscoverable = false

    @Parameter(title: "Question") var field: String
    @Parameter(title: "Answer") var value: String

    init() {}

    init(_ field: DayField, _ value: String) {
        self.field = field.rawValue
        self.value = value
    }

    func perform() async throws -> some IntentResult {
        guard let group = WidgetSnapshot.appGroup, let f = DayField(rawValue: field) else { return .result() }
        let entry = WidgetLogEntry(date: Dates.iso(), field: f, value: value)
        WidgetLogQueue.append(entry, group: group)

        var snap = WidgetSnapshot.read(group: group)?.asOf()
        if var s = snap {
            s.apply(entry)
            WidgetSnapshot.write(s, group: group)
            snap = s
        }
        await Self.sync(group: group, server: snap?.server)
        return .result()
    }

    /// Push every queued answer in one save. Fetches the ledger first so the
    /// patch only replaces `reviews` with the current one plus these answers.
    static func sync(group: String, server: String?) async {
        let pending = WidgetLogQueue.all(group: group)
        guard !pending.isEmpty, let token = SharedKeychain.read("token") else { return }
        let base = server.flatMap(URL.init(string:)) ?? APIClient.defaultBaseURL
        let client = APIClient(baseURL: base, token: token)
        do {
            let current = try await client.fetchLedger().data
            var next = current
            for e in pending { next.logDay(e) }
            if let patch = LedgerPatch.diff(from: current, to: next) {
                let res = try await client.save(patch)
                guard res.ok else { return }
            }
            WidgetLogQueue.remove(pending, group: group)
            // Refresh the snapshot from what the server now holds.
            if var s = WidgetSnapshot.read(group: group) {
                let fresh = WidgetSnapshot(ledger: next, server: s.server)
                s = fresh
                WidgetSnapshot.write(s, group: group)
            }
        } catch {
            // Stays queued; the app applies it next time it opens.
        }
    }
}
