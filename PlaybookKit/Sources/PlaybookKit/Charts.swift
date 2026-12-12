import Foundation

// Port of the web app's indexEngine.ts and levels.ts: custom index baskets,
// the indicator maths, chart settings and support/resistance readings.
// Pure Foundation so it is unit tested on Linux too.

// MARK: - Index definitions

public enum IndexWeighting: String, CaseIterable, Identifiable, Sendable {
    case equal, dollar, custom
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .equal: return "Equal"
        case .dollar: return "Volume-weighted"
        case .custom: return "Custom"
        }
    }
}

public struct IndexMember: Equatable, Hashable, Sendable {
    public var t: String
    /// Custom weight, kept as text like the web form does.
    public var w: String
    public init(t: String, w: String = "") { self.t = t; self.w = w }
}

public struct IndexDef: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var weighting: IndexWeighting
    public var members: [IndexMember]

    public init(id: String = Ids.make(), name: String, weighting: IndexWeighting = .equal, members: [IndexMember]) {
        self.id = id; self.name = name; self.weighting = weighting; self.members = members
    }

    public var tickers: [String] {
        var out: [String] = []
        for m in members {
            let t = m.t.trimmingCharacters(in: .whitespaces).uppercased()
            if !t.isEmpty, !out.contains(t) { out.append(t) }
        }
        return out
    }

    /// The key S/R readings are stored under in `reviews[date].sr`.
    public var srKey: String { "ix:\(id)" }

    init?(json: JSONValue) {
        guard let o = json.objectValue, let id = o["id"]?.stringValue, !id.isEmpty else { return nil }
        self.id = id
        name = o["name"]?.stringValue ?? ""
        weighting = IndexWeighting(rawValue: o["weighting"]?.stringValue ?? "") ?? .equal
        members = (o["members"]?.arrayValue ?? []).compactMap { m in
            guard let mo = m.objectValue else { return nil }
            return IndexMember(t: mo["t"]?.text ?? "", w: mo["w"]?.text ?? "")
        }
    }

    var asJSON: JSONValue {
        .object([
            "id": .string(id),
            "name": .string(name),
            "weighting": .string(weighting.rawValue),
            "members": .array(members.map { .object(["t": .string($0.t), "w": .string($0.w)]) }),
        ])
    }
}

public enum Ids {
    public static func make() -> String {
        String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10)).lowercased()
    }
}

// MARK: - Chart settings

public struct IndicatorSetting: Equatable, Sendable {
    public var on: Bool
    public var p: Int
    public init(on: Bool, p: Int) { self.on = on; self.p = p }
}

public enum ChartTimeframe: String, Sendable { case D, W }

public struct ChartSettings: Equatable, Sendable {
    public static let ranges: [(val: String, n: Int)] = [
        ("1M", 21), ("3M", 63), ("6M", 126), ("1Y", 252), ("2Y", 504),
    ]
    public static let indicatorKeys = ["sma1", "sma2", "ema", "vwap", "bb", "rsi", "macd"]
    static let defaultPeriod: [String: Int] = ["sma1": 20, "sma2": 50, "ema": 21, "vwap": 0, "bb": 20, "rsi": 14, "macd": 0]
    public static let maxAnchors = 3
    /// Daily bars fetched: the widest range plus warm-up for long overlays.
    public static let fetchBars = 504 + 220

    public var chartId: String?
    public var range: String = "6M"
    public var tf: ChartTimeframe = .D
    public var volWidth = true
    public var volBright = true
    public var inds: [String: IndicatorSetting]
    public var anchors: [String: [String]] = [:]
    /// Trade ticker -> index id: which basket a review charts that ticker against.
    public var sourceMap: [String: String] = [:]
    /// Keys this app doesn't model, kept so saving never drops the web's settings.
    var extra: [String: JSONValue] = [:]

    public init() {
        var inds: [String: IndicatorSetting] = [:]
        for k in Self.indicatorKeys {
            inds[k] = IndicatorSetting(on: k == "sma1" || k == "rsi", p: Self.defaultPeriod[k] ?? 0)
        }
        self.inds = inds
    }

    public var rangeBars: Int { Self.ranges.first { $0.val == range }?.n ?? 126 }

    public func indicator(_ k: String) -> IndicatorSetting {
        inds[k] ?? IndicatorSetting(on: false, p: Self.defaultPeriod[k] ?? 0)
    }

    /// normalizeSettings: every field is untrusted.
    public init(json: JSONValue?) {
        self.init()
        guard let r = json?.objectValue else { return }
        extra = r
        if let raw = r["sourceMap"]?.objectValue {
            for (k, v) in raw { if let id = v.stringValue, !id.isEmpty { sourceMap[k] = id } }
        }
        if let raw = r["inds"]?.objectValue {
            for k in Self.indicatorKeys {
                guard let rec = raw[k]?.objectValue else { continue }
                let on = rec["on"]?.boolValue ?? false
                var p = inds[k]?.p ?? 0
                if let n = rec["p"]?.doubleValue, n.isFinite { p = max(0, min(400, Int(n.rounded(.down)))) }
                inds[k] = IndicatorSetting(on: on, p: p)
            }
        }
        if let raw = r["anchors"]?.objectValue {
            for (id, list) in raw {
                guard let arr = list.arrayValue else { continue }
                var clean: [String] = []
                for v in arr { if let s = v.stringValue, Self.isIsoDate(s), !clean.contains(s) { clean.append(s) } }
                clean = Array(clean.prefix(Self.maxAnchors))
                if !clean.isEmpty { anchors[id] = clean }
            }
        }
        chartId = r["chartId"]?.stringValue
        if let rg = r["range"]?.stringValue, Self.ranges.contains(where: { $0.val == rg }) { range = rg }
        tf = r["tf"]?.stringValue == "W" ? .W : .D
        if let b = r["volWidth"]?.boolValue { volWidth = b }
        if let b = r["volBright"]?.boolValue { volBright = b }
    }

    public var asJSON: JSONValue {
        var o = extra
        o["chartId"] = chartId.map(JSONValue.string) ?? .null
        o["range"] = .string(range)
        o["tf"] = .string(tf.rawValue)
        o["volWidth"] = .bool(volWidth)
        o["volBright"] = .bool(volBright)
        if sourceMap.isEmpty { o.removeValue(forKey: "sourceMap") } else {
            o["sourceMap"] = .object(sourceMap.mapValues(JSONValue.string))
        }
        o["inds"] = .object(inds.mapValues { .object(["on": .bool($0.on), "p": .number(Double($0.p))]) })
        o["anchors"] = .object(anchors.mapValues { .array($0.map(JSONValue.string)) })
        return .object(o)
    }

    /// pruneSettings: drop anchors and chartId for indices that are gone.
    public func pruned(for indices: [IndexDef]) -> ChartSettings {
        let live = Set(indices.map(\.id))
        var s = self
        s.anchors = anchors.filter { live.contains($0.key) }
        if let id = chartId, !live.contains(id) { s.chartId = nil }
        return s
    }

    static func isIsoDate(_ s: String) -> Bool {
        s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
    }
}

// MARK: - Indicators

public enum Indicators {
    public static func sma(_ v: [Double], _ p: Int) -> [Double?] {
        guard p > 0 else { return v.map { _ in nil } }
        var o: [Double?] = []
        var sum = 0.0
        for i in v.indices {
            sum += v[i]
            if i >= p { sum -= v[i - p] }
            o.append(i >= p - 1 ? sum / Double(p) : nil)
        }
        return o
    }

    public static func ema(_ v: [Double], _ p: Int) -> [Double?] {
        let k = 2 / (Double(p) + 1)
        var o: [Double?] = []
        var e: Double?
        for (i, x) in v.enumerated() {
            e = e.map { x * k + $0 * (1 - k) } ?? x
            o.append(i >= p - 1 ? e : nil)
        }
        return o
    }

    public struct Band: Equatable, Sendable { public let m, u, l: Double }

    public static func bollinger(_ v: [Double], _ p: Int, _ k: Double = 2) -> [Band?] {
        let m = sma(v, p)
        return v.indices.map { i in
            guard let mi = m[i] else { return nil }
            var s2 = 0.0
            for j in (i - p + 1) ... i { s2 += pow(v[j] - mi, 2) }
            let sd = (s2 / Double(p)).squareRoot()
            return Band(m: mi, u: mi + k * sd, l: mi - k * sd)
        }
    }

    /// Wilder-smoothed RSI.
    public static func rsi(_ v: [Double], _ p: Int) -> [Double?] {
        guard !v.isEmpty else { return [] }
        guard p > 0 else { return v.map { _ in nil } }
        var o: [Double?] = [nil]
        var g = 0.0, l = 0.0
        let pd = Double(p)
        for i in 1 ..< v.count {
            let d = v[i] - v[i - 1]
            let gg = max(0, d), ll = max(0, -d)
            if i <= p {
                g += gg / pd; l += ll / pd
                o.append(i == p ? 100 - 100 / (1 + g / (l == 0 ? 1e-9 : l)) : nil)
            } else {
                g = (g * (pd - 1) + gg) / pd
                l = (l * (pd - 1) + ll) / pd
                o.append(100 - 100 / (1 + g / (l == 0 ? 1e-9 : l)))
            }
        }
        return o
    }

    public struct MACD: Sendable { public let m, sig, hist: [Double?] }

    public static func macd(_ v: [Double]) -> MACD {
        let f = ema(v, 12), s = ema(v, 26)
        let m: [Double?] = v.indices.map { i in
            guard let a = f[i], let b = s[i] else { return nil }
            return a - b
        }
        let sigRaw = ema(m.map { $0 ?? 0 }, 9)
        let sig: [Double?] = m.indices.map { m[$0] == nil ? nil : sigRaw[$0] }
        let hist: [Double?] = m.indices.map { i in
            guard let a = m[i], let b = sig[i] else { return nil }
            return a - b
        }
        return MACD(m: m, sig: sig, hist: hist)
    }

    /// Cumulative VWAP from bar `from` onward.
    public static func vwap(_ bars: [IndexBar], from: Int) -> [Double?] {
        var pv = 0.0, vv = 0.0
        return bars.enumerated().map { i, b in
            if i < from { return nil }
            pv += (b.h + b.l + b.c) / 3 * b.v
            vv += b.v
            return vv > 0 ? pv / vv : b.c
        }
    }

    /// Index of the last bar at or before `iso` in an ascending list, or -1.
    public static func anchorIndex(_ dates: [String], _ iso: String) -> Int {
        var best = -1
        for (i, d) in dates.enumerated() {
            if d > iso { break }
            best = i
        }
        return best
    }
}

// MARK: - Index engine

public struct IndexBar: Equatable, Identifiable, Sendable {
    public var d: String
    public var o, h, l, c, v: Double
    /// Dollar volume summed across members.
    public var dv: Double
    public var id: String { d }
    public init(d: String, o: Double, h: Double, l: Double, c: Double, v: Double, dv: Double) {
        self.d = d; self.o = o; self.h = h; self.l = l; self.c = c; self.v = v; self.dv = dv
    }
}

public struct BuiltIndex: Sendable {
    public let bars: [IndexBar]
    public let tickers: [String]
    /// Members dropped because the feed returned nothing for them.
    public let missing: [String]
    /// Each member's return over the whole series, for the breakdown list.
    public let memberReturns: [String: Double]
    /// Average normalised weight per member.
    public let avgWeights: [String: Double]
}

public enum IndexEngine {
    /// Collapse a basket into one instrument chained off a 100 base, on the
    /// intersection of the members' dates (indexEngine.ts buildIndex).
    public static func build(_ def: IndexDef, series: [String: BarSeries]) -> BuiltIndex? {
        var tickers: [String] = [], missing: [String] = [], customW: [Double] = []
        for m in def.members {
            let t = m.t.trimmingCharacters(in: .whitespaces).uppercased()
            if t.isEmpty || tickers.contains(t) || missing.contains(t) { continue }
            guard let s = series[t], s.count > 0 else { missing.append(t); continue }
            tickers.append(t)
            customW.append(max(0, Double(m.w.trimmingCharacters(in: .whitespaces)) ?? 0))
        }
        guard let first = tickers.first, let firstSeries = series[first] else { return nil }

        let posMaps: [[String: Int]] = tickers.map { t in
            let s = series[t]!
            var map: [String: Int] = [:]
            for i in 0 ..< s.count { map[s.d[i]] = i }
            return map
        }
        let aligned = Array(firstSeries.d.prefix(firstSeries.count)).filter { d in posMaps.allSatisfy { $0[d] != nil } }
        guard aligned.count >= 4 else { return nil }

        let memberCloses: [[Double]] = tickers.indices.map { j in
            aligned.map { series[tickers[j]]!.c[posMaps[j][$0]!] }
        }

        var bars: [IndexBar] = []
        var wSums = Array(repeating: 0.0, count: tickers.count)
        var level = 100.0
        for i in 1 ..< aligned.count {
            var ws: [Double] = []
            for j in tickers.indices {
                let p = posMaps[j][aligned[i]]!, s = series[tickers[j]]!
                switch def.weighting {
                case .dollar: ws.append(s.c[p] * s.v[p])
                case .custom: ws.append(customW[j])
                case .equal: ws.append(1)
                }
            }
            var wsum = ws.reduce(0, +)
            if wsum == 0 || !wsum.isFinite {
                ws = ws.map { _ in 1 }
                wsum = Double(ws.count)
            }
            var ro = 0.0, rh = 0.0, rl = 0.0, rc = 0.0, vol = 0.0, dv = 0.0
            for j in tickers.indices {
                let p = posMaps[j][aligned[i]]!, s = series[tickers[j]]!
                let pc = memberCloses[j][i - 1]
                let w = ws[j] / wsum
                wSums[j] += w
                if pc > 0 {
                    ro += w * s.o[p] / pc; rh += w * s.h[p] / pc
                    rl += w * s.l[p] / pc; rc += w * s.c[p] / pc
                } else {
                    ro += w; rh += w; rl += w; rc += w
                }
                vol += s.v[p]
                dv += s.c[p] * s.v[p]
            }
            let o = level * ro, c = level * rc
            bars.append(IndexBar(d: aligned[i], o: o, h: max(level * rh, o, c), l: min(level * rl, o, c), c: c, v: vol, dv: dv))
            level = c
        }

        var rets: [String: Double] = [:], avg: [String: Double] = [:]
        for (j, t) in tickers.enumerated() {
            let cl = memberCloses[j]
            if let a = cl.first, let b = cl.last, a > 0 { rets[t] = b / a - 1 }
            avg[t] = bars.isEmpty ? 0 : wSums[j] / Double(bars.count)
        }
        return BuiltIndex(bars: bars, tickers: tickers, missing: missing, memberReturns: rets, avgWeights: avg)
    }

    /// Roll daily bars into Monday-anchored weeks.
    public static func weekly(_ bars: [IndexBar]) -> [IndexBar] {
        var out: [IndexBar] = []
        var key = ""
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let fmt = DateFormatter()
        fmt.calendar = cal
        fmt.timeZone = cal.timeZone
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        for b in bars {
            guard let dt = fmt.date(from: b.d) else { continue }
            let wd = cal.component(.weekday, from: dt) // 1 = Sunday
            let back = (wd + 5) % 7
            let k = fmt.string(from: cal.date(byAdding: .day, value: -back, to: dt)!)
            if k != key {
                key = k
                out.append(b)
            } else {
                var a = out.removeLast()
                a.d = b.d
                a.h = max(a.h, b.h); a.l = min(a.l, b.l)
                a.c = b.c; a.v += b.v; a.dv += b.dv
                out.append(a)
            }
        }
        return out
    }
}

// MARK: - Support / resistance

public enum SrSide: String, CaseIterable, Sendable {
    case support, resistance
    public var short: String { self == .support ? "S" : "R" }
}

public struct SrPoint: Equatable, Sendable {
    public var support: Double?
    public var resistance: Double?
    public init(support: Double? = nil, resistance: Double? = nil) { self.support = support; self.resistance = resistance }
    public var isEmpty: Bool { support == nil && resistance == nil }
    public subscript(side: SrSide) -> Double? {
        get { side == .support ? support : resistance }
        set { if side == .support { support = newValue } else { resistance = newValue } }
    }

    init(json: JSONValue?) {
        let o = json?.objectValue ?? [:]
        support = o["support"]?.doubleValue.flatMap { $0.isFinite ? Levels.round2($0) : nil }
        resistance = o["resistance"]?.doubleValue.flatMap { $0.isFinite ? Levels.round2($0) : nil }
    }

    var asJSON: JSONValue {
        var o: [String: JSONValue] = [:]
        if let s = support { o["support"] = .number(s) }
        if let r = resistance { o["resistance"] = .number(r) }
        return .object(o)
    }
}

public enum Levels {
    static func round2(_ n: Double) -> Double { (n * 100).rounded() / 100 }

    /// Pull a tapped price onto a nearby bar's high or low.
    public static func snap(_ price: Double, bars: [IndexBar], tolerance: Double) -> Double {
        var best = price, gap = abs(tolerance)
        for b in bars {
            for c in [b.h, b.l] where abs(c - price) < gap {
                gap = abs(c - price); best = c
            }
        }
        return best
    }

    /// Which side a tap meant, judged against the candle it landed on.
    public static func side(for price: Double, bar: IndexBar?) -> SrSide {
        guard let bar else { return .resistance }
        if price >= bar.h { return .resistance }
        if price <= bar.l { return .support }
        return price - bar.l >= bar.h - price ? .resistance : .support
    }
}

// MARK: - Ledger accessors

public extension Ledger {
    var indices: [IndexDef] {
        get { (raw["indices"]?.arrayValue ?? []).compactMap(IndexDef.init(json:)) }
        set { raw["indices"] = .array(newValue.map(\.asJSON)) }
    }

    var chartSettings: ChartSettings {
        get { ChartSettings(json: raw["chartSettings"]) }
        set { raw["chartSettings"] = newValue.pruned(for: indices).asJSON }
    }

    func sr(date: String, key: String) -> SrPoint {
        SrPoint(json: raw["reviews"]?.objectValue?[date]?.objectValue?["sr"]?.objectValue?[key])
    }

    /// Set or clear one side of one day's reading (levels.ts setSr).
    mutating func setSr(date: String, key: String, side: SrSide, price: Double?) {
        var reviews = raw["reviews"]?.objectValue ?? [:]
        var rec = reviews[date]?.objectValue ?? [:]
        var all = rec["sr"]?.objectValue ?? [:]
        var point = SrPoint(json: all[key])
        point[side] = price.flatMap { $0.isFinite ? Levels.round2($0) : nil }
        if point.isEmpty { all[key] = nil } else { all[key] = point.asJSON }
        rec["sr"] = .object(all)
        if rec["date"] == nil { rec["date"] = .string(date) }
        reviews[date] = .object(rec)
        raw["reviews"] = .object(reviews)
    }

    /// Every reading for one instrument, newest day first.
    func srHistory(key: String) -> [(date: String, point: SrPoint)] {
        (raw["reviews"]?.objectValue ?? [:]).keys
            .map { ($0, sr(date: $0, key: key)) }
            .filter { !$0.1.isEmpty }
            .sorted { $0.0 > $1.0 }
    }
}
