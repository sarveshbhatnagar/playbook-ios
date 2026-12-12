import Foundation

/// What the Home Screen widgets show. The app writes it to the shared App
/// Group container whenever the ledger changes; the widget reads it, and
/// the large widget's log buttons update it optimistically.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public struct Position: Codable, Equatable, Sendable, Identifiable {
        public let id: String
        public let ticker: String
        public let playbook: String
        /// Days since entry, when the entry date is known.
        public let days: Int?
        public let stop: String
        public var target: String?
        /// Days until the time exit, when it's written as a date.
        public var timeExitDays: Int?
        /// Sum of the logged marks, e.g. +120.
        public var mark: Double?
    }

    /// Today's daily log so far: each answer may still be empty.
    public struct DayLog: Codable, Equatable, Sendable {
        public var valid: String
        public var meddle: String
        public var grade: String
        public init(valid: String = "", meddle: String = "", grade: String = "") {
            self.valid = valid; self.meddle = meddle; self.grade = grade
        }
        public var complete: Bool { !valid.isEmpty && !meddle.isEmpty && !grade.isEmpty }
    }

    /// The day this snapshot describes (local ISO date).
    public var date: String
    public var streak: Int
    public var loggedToday: Bool
    public var open: [Position]
    public var toReview: Int
    /// Today's coach morning read, if there is one.
    public var morningRead: String?
    public var today: DayLog?
    public var planned: Int?
    /// Grades of the last 7 calendar days, oldest first ("" = not logged).
    public var week: [String]?
    /// Server the app talks to, so the widget saves to the same place.
    public var server: String?
    public var watching: String?

    public init(date: String, streak: Int, loggedToday: Bool, open: [Position], toReview: Int, morningRead: String?) {
        self.date = date; self.streak = streak; self.loggedToday = loggedToday
        self.open = open; self.toReview = toReview; self.morningRead = morningRead
    }

    public init(ledger: Ledger, now: Date = Date(), server: String? = nil) {
        let today = Dates.iso(now)
        let cal = Calendar(identifier: .gregorian)
        func daysBetween(_ a: Date, _ b: Date) -> Int {
            cal.dateComponents([.day], from: cal.startOfDay(for: a), to: cal.startOfDay(for: b)).day ?? 0
        }
        date = today
        streak = LedgerStats(ledger: ledger, today: now).streak
        let rec = ledger.reviews[today]
        loggedToday = rec?.isLogged == true
        do {
            self.today = rec.map { DayLog(valid: $0.valid, meddle: $0.meddle, grade: $0.grade) } ?? DayLog()
        }
        open = ledger.openTrades.sorted { $0.entry > $1.entry }.map { t in
            var p = Position(
                id: t.id, ticker: t.ticker, playbook: ledger.playbook(id: t.pbId)?.name ?? "",
                days: Dates.date(t.entry).map { daysBetween($0, now) }, stop: t.stop
            )
            p.target = t.target.isEmpty ? nil : t.target
            p.timeExitDays = Dates.date(String(t.timeExit.prefix(10))).map { daysBetween(now, $0) }
            let marks = t.logs.compactMap { ReviewLogic.parseNum($0.mark) }
            p.mark = marks.isEmpty ? nil : marks.reduce(0, +)
            return p
        }
        toReview = ledger.unreviewedClosed.count
        morningRead = ledger.coachDaily.flatMap { $0.date == today ? $0.text : nil }
        planned = ledger.plannedTrades.count
        week = (0 ..< 7).reversed().map { off in
            let d = Dates.iso(cal.date(byAdding: .day, value: -off, to: now) ?? now)
            let r = ledger.reviews[d]
            return r?.isLogged == true ? r!.grade : ""
        }
        self.server = server
        let w = ledger.reviews.keys.sorted().last.flatMap { ledger.reviews[$0]?.watching } ?? ""
        watching = w.isEmpty ? nil : w
    }

    /// Open positions decide whether "still valid?" is a real question.
    public var asksValid: Bool { !open.isEmpty }

    /// Read as of `now`: a snapshot from an earlier day hasn't logged today.
    public func asOf(_ now: Date = Date()) -> WidgetSnapshot {
        let today = Dates.iso(now)
        guard today != date else { return self }
        var s = self
        s.date = today
        s.loggedToday = false
        s.today = DayLog()
        s.morningRead = nil
        if var w = s.week, let gap = Calendar(identifier: .gregorian).dateComponents(
            [.day], from: Dates.date(date) ?? now, to: Dates.date(today) ?? now
        ).day, gap > 0 {
            w.append(contentsOf: Array(repeating: "", count: min(gap, 7)))
            s.week = Array(w.suffix(7))
        }
        // The streak survives one unlogged day, so leave it as it was.
        return s
    }

    /// Apply a log answer locally, as the widget does before it syncs.
    public mutating func apply(_ entry: WidgetLogEntry) {
        guard entry.date == date else { return }
        var d = today ?? DayLog()
        switch entry.field {
        case .valid: d.valid = entry.value
        case .meddle: d.meddle = entry.value
        case .grade: d.grade = entry.value
        }
        if !asksValid, d.valid.isEmpty { d.valid = "yes" }
        let was = loggedToday
        today = d
        loggedToday = d.complete
        if d.complete, !was {
            streak += 1
            if var w = week, !w.isEmpty { w[w.count - 1] = d.grade; week = w }
        } else if d.complete, var w = week, !w.isEmpty {
            w[w.count - 1] = d.grade
            week = w
        }
    }

    public static let placeholder: WidgetSnapshot = {
        var s = WidgetSnapshot(
            date: Dates.iso(), streak: 6, loggedToday: false,
            open: [
                Position(id: "1", ticker: "NVDA", playbook: "Pullback to 20 EMA", days: 4, stop: "128.40", target: "142", timeExitDays: 3, mark: 120),
                Position(id: "2", ticker: "AMD", playbook: "Breakout retest", days: 1, stop: "151", target: "2R", timeExitDays: 0, mark: -40),
                Position(id: "3", ticker: "META", playbook: "Earnings drift", days: 9, stop: "560", target: nil, timeExitDays: nil, mark: nil),
            ],
            toReview: 2, morningRead: "Your last three closes matched the playbook. Today: one setup, planned size, no adds."
        )
        s.today = DayLog(valid: "yes", meddle: "", grade: "")
        s.planned = 1
        s.week = ["A", "B", "", "A", "C", "B", ""]
        s.watching = "NVDA 142, AMD pullback"
        return s
    }()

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
        WidgetLogQueue.clear(group: group)
    }
    #endif

    /// The App Group id, from the `AppGroup` Info.plist key (group.<app bundle id>).
    public static var appGroup: String? {
        Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String
    }
}

// MARK: - Logging from the widget

public enum DayField: String, Codable, Sendable, CaseIterable { case valid, meddle, grade }

/// One tap on the large widget: set one answer of one day's log.
public struct WidgetLogEntry: Codable, Equatable, Sendable {
    public let date: String
    public let field: DayField
    public let value: String
    public init(date: String, field: DayField, value: String) {
        self.date = date; self.field = field; self.value = value
    }
}

public extension Ledger {
    /// Set one answer of a day's log, keeping the rest of that day's record.
    /// With no open positions there's nothing to invalidate, so "valid"
    /// defaults to yes, as the Today screen does.
    mutating func logDay(_ e: WidgetLogEntry) {
        var all = reviews
        var rec = all[e.date] ?? DailyReview(raw: [:])
        rec.set(e.field.rawValue, e.value)
        if openTrades.isEmpty, rec.valid.isEmpty { rec.set("valid", "yes") }
        all[e.date] = rec
        reviews = all
    }
}

/// Widget taps not yet confirmed by the server. The widget saves straight
/// away when it can; the app applies whatever is left the next time it opens.
public enum WidgetLogQueue {
    #if canImport(Darwin)
    static let fileName = "widget-pending.json"

    private static func url(_ group: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent(fileName)
    }

    public static func all(group: String) -> [WidgetLogEntry] {
        guard let u = url(group), let d = try? Data(contentsOf: u) else { return [] }
        return (try? JSONDecoder().decode([WidgetLogEntry].self, from: d)) ?? []
    }

    public static func append(_ e: WidgetLogEntry, group: String) {
        var list = all(group: group).filter { !($0.date == e.date && $0.field == e.field) }
        list.append(e)
        save(list, group: group)
    }

    public static func remove(_ done: [WidgetLogEntry], group: String) {
        save(all(group: group).filter { !done.contains($0) }, group: group)
    }

    public static func clear(group: String) {
        guard let u = url(group) else { return }
        try? FileManager.default.removeItem(at: u)
    }

    private static func save(_ list: [WidgetLogEntry], group: String) {
        guard let u = url(group), let d = try? JSONEncoder().encode(list) else { return }
        try? d.write(to: u, options: .atomic)
    }
    #endif
}

// MARK: - One question at a time (Lock Screen)

public struct LogQuestion: Equatable, Sendable {
    public struct Option: Equatable, Sendable, Identifiable {
        public let label: String
        public let value: String
        public var id: String { value }
    }

    public let field: DayField
    public let prompt: String
    public let options: [Option]
}

public extension WidgetSnapshot {
    /// The next unanswered question of today's log, or nil once it's done.
    var nextQuestion: LogQuestion? {
        let d = today ?? DayLog()
        if asksValid, d.valid.isEmpty {
            return LogQuestion(field: .valid, prompt: "Still valid?", options: [.init(label: "Yes", value: "yes"), .init(label: "No", value: "no")])
        }
        if d.meddle.isEmpty {
            return LogQuestion(field: .meddle, prompt: "Held or tinkered?", options: [.init(label: "Held", value: "held"), .init(label: "Tinkered", value: "tinkered")])
        }
        if d.grade.isEmpty {
            return LogQuestion(field: .grade, prompt: "Grade the day", options: ["A", "B", "C", "D", "F"].map { .init(label: $0, value: $0) })
        }
        return nil
    }

    /// How much of today's log is answered, 0…1 (for the Lock Screen ring).
    var logProgress: Double {
        let d = today ?? DayLog()
        let parts = asksValid ? [d.valid, d.meddle, d.grade] : [d.meddle, d.grade]
        return Double(parts.filter { !$0.isEmpty }.count) / Double(parts.count)
    }

    /// Open positions ordered by the nearest time exit, then the newest.
    var byTimeExit: [Position] {
        open.enumerated().sorted { a, b in
            switch (a.element.timeExitDays, b.element.timeExitDays) {
            case let (x?, y?): return x != y ? x < y : a.offset < b.offset
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.offset < b.offset
            }
        }.map(\.element)
    }
}
