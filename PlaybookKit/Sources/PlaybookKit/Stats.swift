import Foundation

/// The Stats tab's numbers, computed the way EdgeLedger.tsx does.
public struct LedgerStats: Sendable {
    public let streak: Int
    public let reviewCount: Int
    public let heldRate: Double?
    public let wins: Int
    public let losses: Int
    public let avgR: Double?
    public let totalPL: Double?
    public let matchRate: Double?
    public let byPlaybook: [PlaybookStats]

    public init(ledger: Ledger, today: Date = Date()) {
        let reviews = ledger.reviews
        streak = Grades.streak(reviews: reviews, today: today)
        reviewCount = reviews.count
        let held = reviews.values.filter { $0.meddle == "held" }.count
        heldRate = reviews.isEmpty ? nil : Double(held) / Double(reviews.count)

        let closed = ledger.closedTrades
        wins = closed.filter { $0.wl == "W" }.count
        losses = closed.filter { $0.wl == "L" }.count
        let rs = closed.compactMap(\.r)
        avgR = rs.isEmpty ? nil : rs.reduce(0, +) / Double(rs.count)
        let pls = closed.compactMap { Numbers.parse($0.pl) }
        totalPL = pls.isEmpty ? nil : pls.reduce(0, +)
        let known = closed.filter { !$0.matched.isEmpty }
        matchRate = known.isEmpty
            ? nil
            : Double(known.filter { $0.matched == "yes" }.count) / Double(known.count)

        var rows: [PlaybookStats] = ledger.playbooks.map { pb in
            PlaybookStats(id: pb.id, name: pb.name, trades: closed.filter { $0.pbId == pb.id })
        }
        let orphans = closed.filter { t in ledger.playbook(id: t.pbId) == nil }
        if !orphans.isEmpty {
            rows.append(PlaybookStats(id: "", name: "No playbook", trades: orphans))
        }
        byPlaybook = rows.filter { $0.count > 0 }
    }
}

public struct PlaybookStats: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let count: Int
    public let wins: Int
    public let losses: Int
    public let avgR: Double?
    public let totalPL: Double?
    public let avgGrade: String?
    public let matchRate: Double?

    init(id: String, name: String, trades: [Trade]) {
        self.id = id
        self.name = name
        count = trades.count
        wins = trades.filter { $0.wl == "W" }.count
        losses = trades.filter { $0.wl == "L" }.count
        let rs = trades.compactMap(\.r)
        avgR = rs.isEmpty ? nil : rs.reduce(0, +) / Double(rs.count)
        let pls = trades.compactMap { Numbers.parse($0.pl) }
        totalPL = pls.isEmpty ? nil : pls.reduce(0, +)
        avgGrade = Grades.average(trades.map(\.grade))
        let known = trades.filter { !$0.matched.isEmpty }
        matchRate = known.isEmpty
            ? nil
            : Double(known.filter { $0.matched == "yes" }.count) / Double(known.count)
    }
}

public enum Grades {
    public static let process = ["A", "B", "C", "D", "F"]
    public static let quality = ["A", "B", "C", "D"]

    /// Mean of A–F grades, rounded to a grade.
    public static func average(_ grades: [String]) -> String? {
        let v: [String: Double] = ["A": 4, "B": 3, "C": 2, "D": 1, "F": 0]
        let vals = grades.compactMap { v[$0] }
        guard !vals.isEmpty else { return nil }
        let m = vals.reduce(0, +) / Double(vals.count)
        // JS Math.round: halves round up.
        let idx = Int((m + 0.5).rounded(.down))
        return ["F", "D", "C", "B", "A"][max(0, min(4, idx))]
    }

    /// Consecutive logged weekdays ending today (or yesterday, if today is
    /// not logged yet). Weekends neither count nor break the streak.
    public static func streak(reviews: [String: DailyReview], today: Date = Date()) -> Int {
        let cal = Calendar(identifier: .gregorian)
        func logged(_ d: Date) -> Bool { reviews[Dates.iso(d)]?.isLogged ?? false }
        func weekend(_ d: Date) -> Bool {
            let w = cal.component(.weekday, from: d)
            return w == 1 || w == 7
        }
        var d = today
        if !logged(d) && !weekend(d) { d = cal.date(byAdding: .day, value: -1, to: d)! }
        var n = 0
        var guardDays = 0
        while (logged(d) || weekend(d)) && guardDays < 3650 {
            if logged(d) { n += 1 }
            d = cal.date(byAdding: .day, value: -1, to: d)!
            guardDays += 1
        }
        return n
    }
}
