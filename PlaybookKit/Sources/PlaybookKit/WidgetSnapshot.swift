import Foundation

/// What the Home Screen widget shows. The app writes it to the shared App
/// Group container whenever the ledger changes; the widget only reads it.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public struct Position: Codable, Equatable, Sendable, Identifiable {
        public let id: String
        public let ticker: String
        public let playbook: String
        /// Days since entry, when the entry date is known.
        public let days: Int?
        public let stop: String
    }

    /// The day this snapshot describes (local ISO date).
    public let date: String
    public let streak: Int
    public let loggedToday: Bool
    public let open: [Position]
    public let toReview: Int
    /// Today's coach morning read, if there is one.
    public let morningRead: String?

    public init(date: String, streak: Int, loggedToday: Bool, open: [Position], toReview: Int, morningRead: String?) {
        self.date = date; self.streak = streak; self.loggedToday = loggedToday
        self.open = open; self.toReview = toReview; self.morningRead = morningRead
    }

    public init(ledger: Ledger, now: Date = Date()) {
        let today = Dates.iso(now)
        date = today
        streak = LedgerStats(ledger: ledger, today: now).streak
        loggedToday = ledger.reviews[today]?.isLogged == true
        open = ledger.openTrades.map { t in
            let days = Dates.date(t.entry).map {
                Calendar(identifier: .gregorian).dateComponents([.day], from: $0, to: now).day ?? 0
            }
            return Position(id: t.id, ticker: t.ticker, playbook: ledger.playbook(id: t.pbId)?.name ?? "", days: days, stop: t.stop)
        }
        toReview = ledger.unreviewedClosed.count
        morningRead = ledger.coachDaily.flatMap { $0.date == today ? $0.text : nil }
    }

    /// Read as of `now`: a snapshot from an earlier day hasn't logged today.
    public func asOf(_ now: Date = Date()) -> WidgetSnapshot {
        let today = Dates.iso(now)
        guard today != date else { return self }
        return WidgetSnapshot(date: today, streak: streak, loggedToday: false, open: open, toReview: toReview, morningRead: nil)
    }

    public static let placeholder = WidgetSnapshot(
        date: Dates.iso(), streak: 6, loggedToday: false,
        open: [Position(id: "1", ticker: "NVDA", playbook: "Pullback to 20 EMA", days: 4, stop: "128.40"),
               Position(id: "2", ticker: "AMD", playbook: "Breakout retest", days: 1, stop: "151")],
        toReview: 2, morningRead: nil
    )

    // MARK: shared storage

    #if canImport(Darwin)
    static let fileName = "widget-snapshot.json"

    public static func write(_ s: WidgetSnapshot, group: String) {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group),
              let data = try? JSONEncoder().encode(s) else { return }
        try? data.write(to: dir.appendingPathComponent(fileName), options: .atomic)
    }

    public static func read(group: String) -> WidgetSnapshot? {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group),
              let data = try? Data(contentsOf: dir.appendingPathComponent(fileName)) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    public static func clear(group: String) {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(fileName))
    }

    #endif

    /// The App Group id, from the `AppGroup` Info.plist key (group.<app bundle id>).
    public static var appGroup: String? {
        Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String
    }
}
