import Foundation

/// The coach's read of a week of notes (keyPoints.ts).
public struct KeyPoint: Equatable, Sendable {
    public let head: String
    public let body: String
}

public enum KeyPoints {
    public static let windowMs: Double = 8 * 864e5
    public static let maxPoints = 4

    public static func prompt(_ body: String) -> String {
        "These are my free-form notes to self from the past week:\n\(body)\n\n" +
            "Pull out the 3-4 things in these notes worth looking into: recurring themes, " +
            "contradictions between what I write and what I do, and anything I flagged but " +
            "never acted on. One line each, no preamble, no numbering, one point per line, " +
            "start each with a short bold-worthy phrase then a dash then the point."
    }

    /// Forgiving parse: strips bullets and numbering, splits "head — body".
    public static func parse(_ raw: String) -> [KeyPoint] {
        raw.split(separator: "\n").map {
            String($0).replacingOccurrences(of: #"^[-•*\d.\s]+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
        .filter { !$0.isEmpty }
        .prefix(maxPoints)
        .map { line -> KeyPoint in
            let sep = line.range(of: " — ") ?? line.range(of: " - ")
            if let sep, line.distance(from: line.startIndex, to: sep.lowerBound) > 0,
               line.distance(from: line.startIndex, to: sep.lowerBound) < 60 {
                return KeyPoint(
                    head: String(line[..<sep.lowerBound]).replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces),
                    body: String(line[sep.upperBound...]).replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
                )
            }
            return KeyPoint(head: "", body: line.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces))
        }
        .filter { !$0.head.isEmpty || !$0.body.isEmpty }
    }

    public static func notesInWindow(_ notes: [Note], now: Date = Date()) -> [Note] {
        let ms = now.timeIntervalSince1970 * 1000
        return notes.filter { ms - $0.ts < windowMs }.sorted { $0.ts < $1.ts }
    }

    public static func signature(_ notes: [Note]) -> String { notes.map(\.id).joined(separator: ",") }

    public static func formatForPrompt(_ notes: [Note]) -> String {
        notes.map { "\($0.date): \($0.text)" }.joined(separator: "\n")
    }
}

public extension Ledger {
    /// Cached coach read of the week's notes: `{ date, sig, text }`.
    var coachNotes: (date: String, sig: String, text: String)? {
        get {
            guard let o = raw["coachNotes"]?.objectValue, let t = o["text"]?.stringValue else { return nil }
            return (o["date"]?.stringValue ?? "", o["sig"]?.stringValue ?? "", t)
        }
        set {
            raw["coachNotes"] = newValue.map { .object(["date": .string($0.date), "sig": .string($0.sig), "text": .string($0.text)]) } ?? .null
        }
    }
}
