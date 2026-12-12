import Foundation

/// Number handling shared with the web client (parseNum, fmtMoney, computeR…).
public enum Numbers {
    /// "$1,200", "+350", " -2.5 " → number; anything else → nil.
    public static func parse(_ s: String?) -> Double? {
        guard let s, !s.isEmpty else { return nil }
        let cleaned = s.filter { !"$,+ \t\n".contains($0) }
        guard !cleaned.isEmpty else { return nil }
        // parseFloat semantics: the longest numeric prefix.
        var prefix = ""
        for (i, ch) in cleaned.enumerated() {
            if ch.isNumber || ch == "." || (ch == "-" && i == 0) || ((ch == "e" || ch == "E") && !prefix.isEmpty) {
                prefix.append(ch)
            } else {
                break
            }
        }
        while let last = prefix.last, !last.isNumber { prefix.removeLast() }
        return Double(prefix)
    }

    /// "+$1,200" / "-$350".
    public static func money(_ n: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        f.locale = Locale(identifier: "en_US")
        let body = f.string(from: NSNumber(value: abs(n.rounded()))) ?? String(Int(abs(n.rounded())))
        return (n >= 0 ? "+$" : "-$") + body
    }

    /// "$1,200" for the stored risk field.
    public static func dollars(_ n: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 2
        f.locale = Locale(identifier: "en_US")
        return "$" + (f.string(from: NSNumber(value: n)) ?? String(n))
    }

    /// Planned dollar risk, or nil when the risk is a percentage or missing.
    public static func riskDollars(_ risk: String) -> Double? {
        if risk.isEmpty || risk.contains("%") { return nil }
        guard let n = parse(risk), n > 0 else { return nil }
        return n
    }

    /// P&L over planned risk, to two places.
    public static func rMultiple(pl: String, risk: String) -> Double? {
        guard let r = riskDollars(risk), let p = parse(pl) else { return nil }
        return ((p / r) * 100).rounded() / 100
    }

    /// Keep only characters that form a number (sanitizeNum).
    public static func sanitize(_ raw: String, signed: Bool) -> String {
        var c = raw.filter { $0.isNumber || $0 == "." || (signed && $0 == "-") }
        if signed {
            let neg = c.hasPrefix("-")
            c.removeAll { $0 == "-" }
            if neg { c = "-" + c }
        }
        let parts = c.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count > 2 { c = parts[0] + "." + parts[1...].joined() }
        return c
    }

    public static func signedR(_ r: Double) -> String {
        (r >= 0 ? "+" : "") + String(format: "%.2f", r) + "R"
    }
}

/// Dates are local calendar days as "YYYY-MM-DD", like the web's todayISO().
public enum Dates {
    static var calendar: Calendar { Calendar(identifier: .gregorian) }

    public static func iso(_ d: Date = Date()) -> String {
        let c = calendar.dateComponents(in: TimeZone.current, from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func date(_ iso: String) -> Date? {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var c = DateComponents()
        c.year = p[0]; c.month = p[1]; c.day = p[2]
        c.timeZone = TimeZone.current
        return calendar.date(from: c)
    }

    /// "Dec 12".
    public static func short(_ iso: String) -> String {
        guard let d = date(iso) else { return "—" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMM d"
        return f.string(from: d)
    }

    /// Whole days from a to b, nil if b is before a.
    public static func daysBetween(_ a: String, _ b: String) -> Int? {
        guard let da = date(a), let db = date(b) else { return nil }
        let n = calendar.dateComponents([.day], from: da, to: db).day ?? 0
        return n < 0 ? nil : n
    }
}
