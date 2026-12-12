import Foundation

// Typed views over the web client's ledger items. Field names and values
// match apps/web/src/app/playbooks/EdgeLedger.tsx in rvsblabs/revalent.

public enum PlaybookType: String, CaseIterable, Identifiable, Sendable {
    case options
    case optionsSwing = "options-swing"
    case stocks
    case stocksSwing = "stocks-swing"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .options: return "Options"
        case .optionsSwing: return "Options Swing"
        case .stocks: return "Stocks"
        case .stocksSwing: return "Stocks Swing"
        }
    }

    public var isOptions: Bool { self == .options || self == .optionsSwing }

    /// Creating these needs premium (lib/premium.ts PREMIUM_PLAYBOOK_TYPES).
    public var isPremium: Bool { isOptions }
}

public struct PlaybookField: Sendable, Identifiable {
    public let key: String
    public let label: String
    public let placeholder: String
    /// The section heading this field starts, if any.
    public let section: String?
    public var id: String { key }
}

public extension PlaybookType {
    /// The playbook form, per type (FIELDS in EdgeLedger.tsx).
    var fields: [PlaybookField] {
        func f(_ k: String, _ l: String, _ p: String, _ s: String? = nil) -> PlaybookField {
            PlaybookField(key: k, label: l, placeholder: p, section: s)
        }
        let head = [
            f("name", "Setup name", "e.g. Pullback to 20 EMA", "The setup"),
            f("thesis", "The thesis (one line)", "Why this trade makes money"),
            f("regime", "Market regime", "When this works — e.g. uptrending, choppy, high-volatility"),
            f("trigger", "Trigger", "The specific condition that puts me in", "When I take it"),
            f("entryPlan", "Entry plan", "How I execute — scale in, limit vs market, confirmation"),
        ]
        let risk = [
            f("maxRisk", "Max risk per trade", "% of account", "Risk"),
            f("stop", "Stop / invalidation", "Price or condition that says I'm wrong"),
        ]
        switch self {
        case .options, .optionsSwing:
            var mid = [
                f("bias", "Direction / bias", "Bullish / Bearish / Neutral"),
                f("iv", "IV environment", "High or low IV rank"),
                f("play", "Play", self == .options ? "Put credit spread, iron condor…" : "Long calls, call debit spread…", "Structure"),
                f("strikes", "Strikes / DTE", "Delta target, days to expiration"),
            ]
            if self == .optionsSwing { mid.append(f("hold", "Typical hold", "e.g. 3–15 days")) }
            return head + mid + risk + [
                f("target", "Profit target", self == .options ? "e.g. 50% of max profit" : "e.g. 2R or key resistance", "Exit"),
                f("timeExit", "Time exit", self == .options ? "e.g. close by 21 DTE" : "e.g. close if thesis stalls 5 days"),
            ]
        case .stocks, .stocksSwing:
            var mid = [
                f("bias", "Direction / bias", "Long / Short"),
                f("catalyst", "Catalyst / context", "Earnings, news, key level…"),
                f("entryZone", "Entry zone", "Price or area to enter", "Structure"),
                f("size", "Position size", "Shares or % of account"),
            ]
            if self == .stocksSwing { mid.append(f("hold", "Typical hold", "e.g. 3–15 days")) }
            return head + mid + risk + [
                f("target", "Profit target", self == .stocks ? "e.g. prior high, +2R" : "e.g. 2R or key resistance", "Exit"),
                f("timeExit", "Time exit", self == .stocks ? "e.g. exit if flat by close" : "e.g. close if thesis stalls 5 days"),
            ]
        }
    }
}

/// A checklist line snapshotted onto a trade: `{ text, done }`.
public struct CheckItem: JSONRecord, Identifiable, Sendable {
    public var raw: [String: JSONValue]
    public init(raw: [String: JSONValue]) { self.raw = raw }
    public init(text: String, done: Bool = false) {
        raw = ["text": .string(text), "done": .bool(done)]
    }
    public var id: String { text }
    public var text: String { string("text") }
    public var done: Bool {
        get { raw["done"]?.boolValue ?? false }
        set { raw["done"] = .bool(newValue) }
    }
}

public struct Playbook: JSONRecord, Identifiable, Sendable {
    public var raw: [String: JSONValue]
    public init(raw: [String: JSONValue]) { self.raw = raw }

    public static func new(type: PlaybookType, now: Date = Date()) -> Playbook {
        Playbook(raw: [
            "id": .string("pb" + String(Int64(now.timeIntervalSince1970 * 1000))),
            "type": .string(type.rawValue),
            "fields": .object([:]),
            "checklist": .array([]),
            "questions": .array([]),
        ])
    }

    public var id: String { string("id") }

    public var type: PlaybookType {
        get { PlaybookType(rawValue: string("type")) ?? .stocks }
        set { set("type", newValue.rawValue) }
    }

    public var fields: [String: JSONValue] {
        get { raw["fields"]?.objectValue ?? [:] }
        set { raw["fields"] = .object(newValue) }
    }

    public func field(_ key: String) -> String { fields[key]?.text ?? "" }

    public mutating func setField(_ key: String, _ value: String) {
        var f = fields
        f[key] = .string(value)
        fields = f
    }

    public var name: String {
        let n = field("name").trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "Untitled setup" : n
    }

    /// Setup quality, A–D.
    public var quality: String {
        get { field("quality") }
        set { setField("quality", newValue) }
    }

    /// Risk rating: low / medium / high.
    public var riskRating: String {
        get { field("riskRating") }
        set { setField("riskRating", newValue) }
    }

    private func lines(_ v: JSONValue?) -> [String] {
        (v?.arrayValue ?? []).compactMap(\.stringValue)
    }

    /// Execution checklist, ticked off over the life of a position.
    public var checklist: [String] {
        get { lines(raw["checklist"]) }
        set { raw["checklist"] = .array(newValue.map(JSONValue.string)) }
    }

    /// One-time gate checked at entry.
    public var entryChecklist: [String] {
        get { lines(fields["entryChecklist"]) }
        set {
            var f = fields
            f["entryChecklist"] = .array(newValue.map(JSONValue.string))
            fields = f
        }
    }

    /// Checked when closing a position.
    public var exitChecklist: [String] {
        get { lines(fields["exitChecklist"]) }
        set {
            var f = fields
            f["exitChecklist"] = .array(newValue.map(JSONValue.string))
            fields = f
        }
    }
}

public enum TradeStatus: String, Sendable, CaseIterable {
    case planned, open, closed
}

/// A daily mark on an open trade: `{ date, mark, note, plan, images }`.
public struct TradeLog: JSONRecord, Sendable {
    public var raw: [String: JSONValue]
    public init(raw: [String: JSONValue]) { self.raw = raw }
    public init(date: String, mark: String, note: String) {
        raw = [
            "date": .string(date), "mark": .string(mark), "note": .string(note),
            "plan": .null, "images": .array([]),
        ]
    }
    public var date: String { string("date") }
    public var mark: String { string("mark") }
    public var note: String { string("note") }
    /// Written by the Robinhood sync rather than the user.
    public var isAuto: Bool { raw["auto"]?.boolValue ?? false }
}

public struct Trade: JSONRecord, Identifiable, Sendable {
    public var raw: [String: JSONValue]
    public init(raw: [String: JSONValue]) { self.raw = raw }

    public static func newID(now: Date = Date()) -> String {
        "t" + String(Int64(now.timeIntervalSince1970 * 1000))
    }

    public var id: String { string("id") }

    public var status: TradeStatus {
        get { TradeStatus(rawValue: string("status")) ?? .planned }
        set { set("status", newValue.rawValue) }
    }

    public var pbId: String? {
        get { optionalString("pbId") }
        set { raw["pbId"] = newValue.map(JSONValue.string) ?? .null }
    }

    public var ticker: String { string("ticker") }
    public var entry: String { string("entry") }
    public var exit: String { string("exit") }
    public var expiry: String { string("expiry") }
    public var contracts: String { string("contracts") }
    public var structure: String { string("structure") }
    public var risk: String { string("risk") }
    public var ev: String { string("ev") }
    public var stop: String { string("stop") }
    public var target: String { string("target") }
    public var timeExit: String { string("timeExit") }
    public var notes: String { string("notes") }

    /// "W" or "L".
    public var wl: String { string("wl") }
    public var pl: String { string("pl") }
    public var dd: String { string("dd") }
    /// "yes" when the trade matched its playbook, "no" when it drifted.
    public var matched: String { string("matched") }
    public var grade: String { string("grade") }
    public var exitReason: String { string("exitReason") }
    public var well: String { string("well") }
    public var mistake: String { string("mistake") }
    public var lesson: String { string("lesson") }

    /// R multiple; stored as a number by the close form, sometimes a string.
    public var r: Double? {
        guard let v = raw["r"] else { return nil }
        if let n = v.doubleValue { return n }
        return Numbers.parse(v.text)
    }

    public var logs: [TradeLog] {
        get { TradeLog.list(raw["logs"]) }
        set { raw["logs"] = newValue.asJSON }
    }

    public var checklist: [CheckItem] {
        get { CheckItem.list(raw["checklist"]) }
        set { raw["checklist"] = newValue.asJSON }
    }

    public var entryCheck: [CheckItem] { CheckItem.list(raw["entryCheck"]) }
    public var exitCheck: [CheckItem] { CheckItem.list(raw["exitCheck"]) }

    /// Imported from Robinhood fills.
    public var robinhoodKey: String? { raw["rh"]?["key"]?.stringValue }

    /// Uploaded chart screenshots on the trade itself.
    public var images: [Attachment] {
        get { Attachment.list(raw["images"]) }
        set { raw["images"] = newValue.asJSON }
    }

    /// Every uploaded image on the trade, its adds, logs and trims.
    public var allImages: [Attachment] {
        var out = images
        for key in ["adds", "logs", "trims"] {
            for item in raw[key]?.arrayValue ?? [] {
                out += Attachment.list(item["images"])
            }
        }
        return out.filter(\.isImage)
    }

    public var imageCount: Int { allImages.count }
}

/// A file attached to a trade or note. Uploaded images carry
/// `{ id, name, mime, size, ts }`; index-chart attachments carry a chart
/// definition instead and have no image to fetch.
public struct Attachment: JSONRecord, Identifiable, Sendable {
    public var raw: [String: JSONValue]
    public init(raw: [String: JSONValue]) { self.raw = raw }
    public var id: String { string("id") }
    public var name: String { string("name") }
    public var mime: String { string("mime") }
    public var isImage: Bool { !id.isEmpty && mime.hasPrefix("image/") }
}

/// One day's log in `reviews`, keyed by ISO date.
public struct DailyReview: JSONRecord, Sendable {
    public var raw: [String: JSONValue]
    public init(raw: [String: JSONValue]) { self.raw = raw }

    /// "yes" / "no": are open positions still valid?
    public var valid: String { string("valid") }
    /// "held" / "tinkered".
    public var meddle: String { string("meddle") }
    public var grade: String { string("grade") }
    public var regime: String? { optionalString("regime") }
    public var watching: String { string("watching") }

    /// levels.ts isDayLogged.
    public var isLogged: Bool { !grade.isEmpty && !valid.isEmpty && !meddle.isEmpty }
}

public enum Regime: String, CaseIterable, Identifiable, Sendable {
    case uptrend
    case mildUptrend = "mild-uptrend"
    case choppy
    case mildDowntrend = "mild-downtrend"
    case downtrend

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .uptrend: return "Uptrend"
        case .mildUptrend: return "Mild uptrend"
        case .choppy: return "Choppy"
        case .mildDowntrend: return "Mild downtrend"
        case .downtrend: return "Downtrend"
        }
    }
}

/// A journal note: `{ id, date, ts, text, images }`.
public struct Note: JSONRecord, Identifiable, Sendable {
    public var raw: [String: JSONValue]
    public init(raw: [String: JSONValue]) { self.raw = raw }
    public var images: [Attachment] { Attachment.list(raw["images"]).filter(\.isImage) }

    public static func new(text: String, now: Date = Date()) -> Note {
        let ms = Int64(now.timeIntervalSince1970 * 1000)
        return Note(raw: [
            "id": .string("n" + String(ms)), "date": .string(Dates.iso(now)),
            "ts": .number(Double(ms)), "text": .string(text), "images": .array([]),
        ])
    }
    public var id: String { string("id") }
    public var date: String { string("date") }
    public var text: String { string("text") }
    public var ts: Double { raw["ts"]?.doubleValue ?? 0 }
}

/// A durable, topic-tagged lesson: `{ id, date, ts, text, tag, pinned }`.
public struct Learning: JSONRecord, Identifiable, Sendable {
    public var raw: [String: JSONValue]
    public init(raw: [String: JSONValue]) { self.raw = raw }

    public static let presetTags = ["Trend", "Levels", "Entries", "Exits", "Risk", "Psychology"]

    public static func new(text: String, tag: String, now: Date = Date()) -> Learning {
        let ms = Int64(now.timeIntervalSince1970 * 1000)
        return Learning(raw: [
            "id": .string("ln" + String(ms)), "date": .string(Dates.iso(now)),
            "ts": .number(Double(ms)), "text": .string(text), "tag": .string(tag),
            "pinned": .bool(false),
        ])
    }
    public var id: String { string("id") }
    public var date: String { string("date") }
    public var text: String { string("text") }
    public var tag: String { string("tag") }
    public var ts: Double { raw["ts"]?.doubleValue ?? 0 }
    public var pinned: Bool {
        get { raw["pinned"]?.boolValue ?? false }
        set { raw["pinned"] = .bool(newValue) }
    }
}
