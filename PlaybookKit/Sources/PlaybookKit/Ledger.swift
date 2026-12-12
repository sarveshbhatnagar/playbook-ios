import Foundation

/// The user's whole ledger: one JSON object, the same blob the web app
/// stores. Typed accessors cover the keys the app edits; every other key
/// (charts, reviews, coach caches…) is carried along untouched.
public struct Ledger: Equatable, Sendable {
    public var raw: [String: JSONValue]

    public init(raw: [String: JSONValue] = [:]) { self.raw = raw }

    public var playbooks: [Playbook] {
        get { Playbook.list(raw["playbooks"]) }
        set { raw["playbooks"] = newValue.asJSON }
    }

    public var trades: [Trade] {
        get { Trade.list(raw["trades"]) }
        set { raw["trades"] = newValue.asJSON }
    }

    public var reviews: [String: DailyReview] {
        get {
            (raw["reviews"]?.objectValue ?? [:]).compactMapValues {
                $0.objectValue.map(DailyReview.init(raw:))
            }
        }
        set { raw["reviews"] = .object(newValue.mapValues(\.asJSON)) }
    }

    public var notes: [Note] {
        get { Note.list(raw["notes"]) }
        set { raw["notes"] = newValue.asJSON }
    }

    public var learnings: [Learning] {
        get { Learning.list(raw["learnings"]) }
        set { raw["learnings"] = newValue.asJSON }
    }

    /// The coach's cached morning read: `{ date, text }`, one per day.
    public var coachDaily: (date: String, text: String)? {
        get {
            guard let o = raw["coachDaily"]?.objectValue,
                  let d = o["date"]?.stringValue, let t = o["text"]?.stringValue else { return nil }
            return (d, t)
        }
        set {
            raw["coachDaily"] = newValue.map { .object(["date": .string($0.date), "text": .string($0.text)]) }
        }
    }

    /// The coach's distilled rules from Learnings: `{ ts, text }`.
    public var learnInsights: (ts: Double, text: String)? {
        get {
            guard let o = raw["learnInsights"]?.objectValue, let t = o["text"]?.stringValue, !t.isEmpty else { return nil }
            return (o["ts"]?.doubleValue ?? 0, t)
        }
        set {
            raw["learnInsights"] = newValue.map { .object(["ts": .number($0.ts), "text": .string($0.text)]) } ?? .null
        }
    }

    public var rhIgnored: [String] {
        get { (raw["rhIgnored"]?.arrayValue ?? []).compactMap(\.stringValue) }
        set { raw["rhIgnored"] = .array(newValue.map(JSONValue.string)) }
    }

    // MARK: lookups and edits

    public func playbook(id: String?) -> Playbook? {
        guard let id else { return nil }
        return playbooks.first { $0.id == id }
    }

    public func trade(id: String) -> Trade? {
        trades.first { $0.id == id }
    }

    public mutating func upsert(_ trade: Trade) {
        var all = trades
        if let i = all.firstIndex(where: { $0.id == trade.id }) {
            all[i] = trade
        } else {
            all.append(trade)
        }
        trades = all
    }

    public mutating func upsert(_ playbook: Playbook) {
        var all = playbooks
        if let i = all.firstIndex(where: { $0.id == playbook.id }) {
            all[i] = playbook
        } else {
            all.append(playbook)
        }
        playbooks = all
    }

    /// Remove a trade. One that came from Robinhood leaves its position key in
    /// `rhIgnored` so the sync never recreates it (withoutTrade, PLY-67).
    public mutating func deleteTrade(id: String) {
        guard let t = trade(id: id) else { return }
        trades = trades.filter { $0.id != id }
        if let key = t.robinhoodKey { rhIgnored = rhIgnored + [key] }
    }

    public mutating func deletePlaybook(id: String) {
        playbooks = playbooks.filter { $0.id != id }
    }

    /// Write a day's log, keeping anything else recorded against that day
    /// (support/resistance dots are written from the Charts tab).
    public mutating func saveDailyReview(
        date: String, valid: String, meddle: String, grade: String,
        regime: Regime?, watching: String
    ) {
        var all = reviews
        var rec = all[date] ?? DailyReview(raw: [:])
        rec.set("valid", valid)
        rec.set("meddle", meddle)
        rec.set("grade", grade)
        rec.set("regime", regime.map { JSONValue.string($0.rawValue) } ?? .null)
        rec.set("watching", watching.trimmingCharacters(in: .whitespacesAndNewlines))
        all[date] = rec
        reviews = all
    }

    public var openTrades: [Trade] { trades.filter { $0.status == .open } }
    public var plannedTrades: [Trade] { trades.filter { $0.status == .planned } }
    public var closedTrades: [Trade] {
        trades.filter { $0.status == .closed }.sorted { $0.exit > $1.exit }
    }
}

extension Ledger: Codable {
    public init(from decoder: Decoder) throws {
        raw = try [String: JSONValue](from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try raw.encode(to: encoder)
    }
}

/// A partial save: the top-level keys to overwrite, and keys to remove
/// (ledgerPatch.ts in revalent).
public struct LedgerPatch: Codable, Equatable, Sendable {
    public var set: [String: JSONValue]
    public var unset: [String]

    public init(set: [String: JSONValue] = [:], unset: [String] = []) {
        self.set = set
        self.unset = unset
    }

    public var isEmpty: Bool { self.set.isEmpty && self.unset.isEmpty }

    /// What `next` changes relative to `base`, the last ledger the server
    /// acknowledged. Compared by value, key by key.
    public static func diff(from base: Ledger, to next: Ledger) -> LedgerPatch? {
        var set: [String: JSONValue] = [:]
        for (k, v) in next.raw where base.raw[k] != v { set[k] = v }
        let unset = base.raw.keys.filter { next.raw[$0] == nil }.sorted()
        let patch = LedgerPatch(set: set, unset: unset)
        return patch.isEmpty ? nil : patch
    }

    /// `ledger` with this patch applied (applyLedgerPatch).
    public func applied(to ledger: Ledger) -> Ledger {
        var out = ledger
        for k in unset { out.raw[k] = nil }
        for (k, v) in set { out.raw[k] = v }
        return out
    }
}
