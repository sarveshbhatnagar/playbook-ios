import Foundation

// Port of the web app's reviews.ts: trade reviews with a frozen chart window,
// pinned bars, five whys and a fix that can go back into the playbook.

public enum Verdict: String, Sendable { case clean, mistake }

public enum ReviewSource: String, Sendable { case symbol, index }

public struct TradeReview: JSONRecord, Identifiable, Equatable, Sendable {
    public var raw: [String: JSONValue]
    public init(raw: [String: JSONValue]) { self.raw = raw }

    public static let notInPlaybook = "Not in the playbook"
    public static let tradedToPlan = "Traded to plan"
    public static let whyCount = 5
    public static let maxText = 600
    public static let whyQuestions = [
        "Why did this cost what it cost?",
        "Why did that happen?",
        "And why was that the case?",
        "Why does that keep being true?",
        "Why have I not changed that?",
    ]
    static let legacyIndexSources: Set<String> = ["index", "mgtn", "semis"]

    public var id: String { string("id") }
    public var verdict: Verdict { string("verdict") == "clean" ? .clean : .mistake }
    public var tradeIds: [String] {
        if let a = raw["tradeIds"]?.arrayValue { return a.compactMap(\.stringValue).filter { !$0.isEmpty } }
        if let t = raw["tradeId"]?.stringValue, !t.isEmpty { return [t] }
        return []
    }
    public var chartTradeId: String {
        let c = string("chartTradeId")
        return tradeIds.contains(c) ? c : (tradeIds.first ?? "")
    }
    public var from: String { string("from") }
    public var to: String { string("to") }
    public var source: ReviewSource { Self.legacyIndexSources.contains(string("source")) ? .index : .symbol }
    public var sourceIxId: String? { optionalString("sourceIxId") }
    public var pins: [String] { (raw["pins"]?.arrayValue ?? []).compactMap(\.stringValue).sorted() }
    public var text: String { string("text") }
    public var rule: String { optionalString("rule") ?? Self.notInPlaybook }
    public var whys: [String] {
        var w = (raw["whys"]?.arrayValue ?? []).map(\.text)
        while w.count < Self.whyCount { w.append("") }
        return Array(w.prefix(Self.whyCount))
    }
    public var fix: String { string("fix") }
    public var cost: Double { raw["cost"]?.doubleValue ?? 0 }
    public var ts: Double { raw["ts"]?.doubleValue ?? 0 }
    /// Frozen AVWAP anchor dates, when the review saved them.
    public var anchors: [String]? { raw["anchors"]?.arrayValue?.compactMap(\.stringValue) }

    var isValid: Bool { !id.isEmpty && !from.isEmpty && !to.isEmpty }
}

public struct RuleGroup: Equatable, Sendable {
    public let label: String
    public let rules: [String]
}

public enum ReviewLogic {
    /// The ticker as the user typed it, for matching against basket names.
    static func key(_ ticker: String) -> String { ticker.trimmingCharacters(in: .whitespaces).uppercased() }

    /// True when the trade's ticker is the name of one of the baskets: then the
    /// "traded symbol" choice has no bars behind it and is not offered.
    public static func tickerIsBasket(_ ticker: String, indices: [IndexDef]) -> Bool {
        let t = key(ticker)
        return !t.isEmpty && indices.contains { key($0.name) == t }
    }

    /// defaultSource: which series a new review starts on. A remembered choice
    /// wins, then a basket named exactly like the ticker. Only when the ticker
    /// has no bars of its own (hasBars false) does it guess by a normalized or
    /// unambiguous partial name match.
    public static func defaultSource(ticker: String, indices: [IndexDef], remembered: [String: String], hasBars: Bool) -> (source: ReviewSource, ixId: String?) {
        let t = key(ticker)
        guard !t.isEmpty else { return (.symbol, nil) }
        if let id = remembered[t], indices.contains(where: { $0.id == id }) { return (.index, id) }
        if let ix = indices.first(where: { key($0.name) == t }) { return (.index, ix.id) }
        if hasBars { return (.symbol, nil) }
        func norm(_ x: String) -> String { x.uppercased().filter { $0.isLetter || $0.isNumber } }
        let nt = norm(t)
        let normed = indices.filter { norm($0.name) == nt }
        if normed.count == 1 { return (.index, normed[0].id) }
        let contains = indices.filter {
            let ni = norm($0.name)
            return !ni.isEmpty && !nt.isEmpty && ni != nt && (ni.contains(nt) || nt.contains(ni))
        }
        if contains.count == 1 { return (.index, contains[0].id) }
        return (.symbol, nil)
    }

    /// rememberSource: record (or clear) the basket a ticker charts against.
    public static func rememberSource(_ map: [String: String], ticker: String, ixId: String?) -> [String: String] {
        let t = key(ticker)
        var next = map
        guard !t.isEmpty else { return next }
        next[t] = ixId
        return next
    }

    public static let padOptions: [(pad: Int, label: String)] = [(3, "Tight"), (6, "Trade window"), (12, "Wide")]
    public static let remindOptions = ["1W", "2W", "1M"]

    /// Every rule a playbook can be judged against, de-duplicated across groups.
    public static func ruleGroups(_ pb: Playbook?) -> [RuleGroup] {
        guard let pb else { return [] }
        var seen = Set<String>()
        func take(_ label: String, _ raw: [String]) -> RuleGroup? {
            var rules: [String] = []
            for r in raw {
                let s = r.trimmingCharacters(in: .whitespacesAndNewlines)
                if s.isEmpty || seen.contains(s) { continue }
                seen.insert(s)
                rules.append(s)
            }
            return rules.isEmpty ? nil : RuleGroup(label: label, rules: rules)
        }
        let adds = (pb.fields["addChecklist"]?.arrayValue ?? []).compactMap(\.stringValue)
        return [
            take("Entry", pb.entryChecklist),
            take("Adds", adds),
            take("Exit", pb.exitChecklist),
            take("Learned from past reviews", pb.checklist),
        ].compactMap { $0 }
    }

    public static func whyLocked(_ whys: [String], _ i: Int) -> Bool {
        guard i > 0 else { return false }
        return (whys.indices.contains(i - 1) ? whys[i - 1] : "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Rung `i`'s question, built from the previous answer after the first.
    public static func whyQuestion(_ whys: [String], _ i: Int) -> String {
        let qs = TradeReview.whyQuestions
        if i == 0 { return qs[0] }
        let prev = (whys.indices.contains(i - 1) ? whys[i - 1] : "").trimmingCharacters(in: .whitespacesAndNewlines)
        if prev.isEmpty { return qs[min(i, qs.count - 1)] }
        var stem = prev.replacingOccurrences(of: #"^(?i)because\s+"#, with: "", options: .regularExpression)
        stem = stem.replacingOccurrences(of: #"[.!?]+$"#, with: "", options: .regularExpression)
        return "Why: \(stem)?"
    }

    /// The deepest answer given: what gets promoted to Learnings.
    public static func rootCause(_ whys: [String]) -> String {
        for w in whys.reversed() {
            let t = w.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { return t }
        }
        return ""
    }

    public static func parseNum(_ s: String) -> Double? {
        let cleaned = s.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        // parseFloat semantics: leading number only.
        guard let m = cleaned.range(of: #"^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?"#, options: .regularExpression) else { return nil }
        return Double(cleaned[m])
    }

    /// Shares, or contracts × 100 for anything option-shaped.
    public static func multiplier(_ t: Trade) -> Double {
        if let c = parseNum(t.contracts), c > 0 { return c * 100 }
        return 1
    }

    /// What the pinned bars cost against the planned stop. Never positive.
    public static func mistakeCost(stop: Double?, pinnedCloses: [Double], multiplier: Double, short: Bool = false) -> Double {
        guard let stop, stop.isFinite, !pinnedCloses.isEmpty, multiplier.isFinite, multiplier > 0 else { return 0 }
        let worst = short ? pinnedCloses.max()! : pinnedCloses.min()!
        let adverse = short ? worst - stop : stop - worst
        let loss = (max(0, adverse) * multiplier).rounded()
        return loss > 0 ? -loss : 0
    }

    /// Each trade priced against its own stop and size on its own bars, summed.
    public static func cost(pins: [String], trades: [Trade], barsFor: (Trade) -> [Bar]) -> Double {
        trades.reduce(0) { total, t in
            let bars = barsFor(t)
            let closes = pins.compactMap { p in bars.first { $0.d == p }?.c }
            return total + mistakeCost(stop: parseNum(t.stop), pinnedCloses: closes, multiplier: multiplier(t))
        }
    }

    /// The span a position was live for, widened to cover adds and trims.
    public static func span(_ t: Trade) -> (entry: String, exit: String?) {
        var entry = t.entry
        var exit: String? = t.exit.isEmpty ? nil : t.exit
        let dates = ((t.raw["adds"]?.arrayValue ?? []) + (t.raw["trims"]?.arrayValue ?? []))
            .compactMap { $0.objectValue?["date"]?.stringValue }.filter { !$0.isEmpty }
        for d in dates {
            if entry.isEmpty || d < entry { entry = d }
            if let e = exit, d > e { exit = d }
        }
        return (entry, exit)
    }

    /// Inclusive window around a trade, clamped to the available dates.
    public static func window(_ dates: [String], entry: String, exit: String?, pad: Int) -> (from: String, to: String) {
        guard !dates.isEmpty else { return (entry, exit ?? entry) }
        func idx(_ d: String) -> Int {
            if let i = dates.firstIndex(of: d) { return i }
            var best = 0
            for (k, x) in dates.enumerated() where x <= d { best = k }
            return best
        }
        let a = max(0, idx(entry) - pad)
        let b = min(dates.count - 1, idx(exit ?? dates[dates.count - 1]) + pad)
        return (dates[a], dates[max(a, b)])
    }

    public static func window(_ dates: [String], trades: [Trade], pad: Int) -> (from: String, to: String) {
        let usable = trades.map(span).filter { !$0.entry.isEmpty }
        guard !usable.isEmpty, !dates.isEmpty else { return (dates.first ?? "", dates.last ?? "") }
        var from = "", to = ""
        for s in usable {
            let w = window(dates, entry: s.entry, exit: s.exit, pad: pad)
            if from.isEmpty || w.from < from { from = w.from }
            if to.isEmpty || w.to > to { to = w.to }
        }
        return (from, to)
    }
}

/// An in-progress review, as the editor holds it.
public struct ReviewDraft: Equatable, Sendable {
    public var verdict: Verdict?
    public var tradeIds: [String]
    public var chartTradeId: String
    public var from = ""
    public var to = ""
    public var pad = 6
    public var source: ReviewSource = .symbol
    public var sourceIxId: String?
    public var pins: [String] = []
    public var noChart = false
    public var text = ""
    public var rule: String?
    public var whys = Array(repeating: "", count: TradeReview.whyCount)
    public var fix = ""
    public var addRule = true
    public var promote = false
    public var remind = "2W"
    public var editOf: TradeReview?

    public init(tradeId: String) {
        tradeIds = [tradeId]
        chartTradeId = tradeId
    }

    /// Reopen a saved review. The checklist and Learnings toggles start off:
    /// they already fired when it was first saved.
    public init(review r: TradeReview) {
        verdict = r.verdict
        tradeIds = r.tradeIds
        chartTradeId = r.chartTradeId
        from = r.from
        to = r.to
        source = r.source
        sourceIxId = r.sourceIxId
        pins = r.pins
        text = r.text
        rule = r.rule
        whys = r.whys
        fix = r.fix
        addRule = false
        promote = false
        editOf = r
    }

    /// Prefill what the close form already captured.
    public mutating func prefill(from t: Trade) {
        if verdict == nil { verdict = t.matched == "yes" ? .clean : t.matched == "no" ? .mistake : nil }
        if text.isEmpty {
            let mistake = t.mistake.trimmingCharacters(in: .whitespacesAndNewlines)
            let lesson = t.lesson.trimmingCharacters(in: .whitespacesAndNewlines)
            text = String([mistake, lesson.isEmpty ? "" : "Lesson: \(lesson)"].filter { !$0.isEmpty }
                .joined(separator: "\n\n").prefix(TradeReview.maxText))
        }
    }

    /// Why the review can't be saved yet, as the message the user sees.
    public var blocker: String? {
        guard verdict != nil else { return "Choose clean or mistake" }
        if pins.isEmpty && !noChart { return "Pin at least one bar on the chart" }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Write what happened first" }
        if verdict == .mistake && whys.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return "Answer at least the first why"
        }
        return nil
    }

    public mutating func togglePin(_ date: String) {
        if pins.contains(date) { pins.removeAll { $0 == date } } else { pins = (pins + [date]).sorted() }
    }
}

public extension Ledger {
    /// Saved reviews (read from `mistakes` too, the key's old name).
    var tradeReviews: [TradeReview] {
        TradeReview.list(raw["tradeReviews"] ?? raw["mistakes"]).filter(\.isValid)
    }

    /// Trades held out of review.
    var reviewSkips: [String] {
        get {
            let live = Set(trades.map(\.id))
            var out: [String] = []
            for v in raw["reviewSkips"]?.arrayValue ?? [] {
                if let s = v.stringValue, live.contains(s), !out.contains(s) { out.append(s) }
            }
            return out
        }
        set { raw["reviewSkips"] = .array(newValue.map(JSONValue.string)) }
    }

    /// Closed trades with no review and not held out, oldest exit first.
    var unreviewedClosed: [Trade] {
        let reviewed = Set(tradeReviews.flatMap(\.tradeIds))
        let held = Set(reviewSkips)
        return closedTrades
            .filter { !reviewed.contains($0.id) && !held.contains($0.id) }
            .sorted { $0.exit < $1.exit }
    }

    /// Save a review in one write: the review, the fix appended to its
    /// playbook's checklist, and the root cause promoted into Learnings
    /// (EdgeLedger.tsx saveReview / reviews.ts buildReview).
    @discardableResult
    mutating func saveReview(_ d: ReviewDraft, cost: Double, anchors: [String], inds: JSONValue?, now: Date = Date()) -> TradeReview {
        let ms = Double(Int64(now.timeIntervalSince1970 * 1000))
        var d = d
        // A review needs a window to be read back; without bars, frame the trade's own dates.
        if d.from.isEmpty || d.to.isEmpty, let t = trade(id: d.chartTradeId) {
            let sp = ReviewLogic.span(t)
            if d.from.isEmpty { d.from = sp.entry.isEmpty ? Dates.iso(now) : sp.entry }
            if d.to.isEmpty { d.to = sp.exit ?? Dates.iso(now) }
        }
        let clean = d.verdict == .clean
        let fix = d.fix.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = ReviewLogic.rootCause(d.whys)
        let id = d.editOf?.id ?? "m" + String(Int64(ms))
        var r: [String: JSONValue] = d.editOf?.raw ?? [:]
        r["id"] = .string(id)
        r["verdict"] = .string(clean ? "clean" : "mistake")
        r["tradeIds"] = .array(d.tradeIds.map(JSONValue.string))
        r["tradeId"] = nil
        r["chartTradeId"] = .string(d.chartTradeId)
        r["from"] = .string(d.from)
        r["to"] = .string(d.to)
        r["source"] = .string(d.source.rawValue)
        r["sourceIxId"] = d.sourceIxId.map(JSONValue.string)
        r["pins"] = .array(d.pins.sorted().map(JSONValue.string))
        r["text"] = .string(d.text.trimmingCharacters(in: .whitespacesAndNewlines))
        r["rule"] = .string(d.rule ?? (clean ? TradeReview.tradedToPlan : TradeReview.notInPlaybook))
        r["whys"] = .array(d.whys.map(JSONValue.string))
        r["fix"] = .string(fix)
        r["cost"] = .number(clean ? 0 : cost)
        r["ts"] = .number(d.editOf?.ts ?? ms)
        if d.editOf == nil {
            if let inds { r["inds"] = inds }
            if !anchors.isEmpty { r["anchors"] = .array(anchors.map(JSONValue.string)) }
        }
        let review = TradeReview(raw: r)

        var list = tradeReviews
        if let i = list.firstIndex(where: { $0.id == id }) { list[i] = review } else { list.insert(review, at: 0) }
        raw["tradeReviews"] = list.asJSON
        raw["mistakes"] = nil

        let chartTrade = trade(id: d.chartTradeId)
        if d.addRule, !fix.isEmpty, let pbId = chartTrade?.pbId {
            var pbs = playbooks
            if let i = pbs.firstIndex(where: { $0.id == pbId }) {
                pbs[i].checklist.append(fix)
                playbooks = pbs
            }
        }
        if d.promote, !root.isEmpty {
            let topic = d.rule.flatMap { $0 != TradeReview.notInPlaybook ? $0 : nil } ?? "Process"
            var l = Learning.new(text: root, tag: topic, now: now)
            l.raw["id"] = .string("l" + String(Int64(ms)))
            l.raw["fromReview"] = .string(id)
            learnings = [l] + learnings
        }
        return review
    }

    mutating func deleteReview(id: String) {
        raw["tradeReviews"] = tradeReviews.filter { $0.id != id }.asJSON
        raw["mistakes"] = nil
    }
}
