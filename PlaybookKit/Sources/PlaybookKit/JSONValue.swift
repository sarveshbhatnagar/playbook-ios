import Foundation

/// Any JSON value. The ledger's inner shapes are owned by the web client and
/// grow new fields over time, so the app keeps every item as raw JSON and
/// reads and writes the fields it knows through typed accessors. Unknown
/// fields always survive a round trip.
public enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public var stringValue: String? {
        if case let .string(s) = self { return s }
        return nil
    }

    public var doubleValue: Double? {
        if case let .number(n) = self { return n }
        return nil
    }

    public var boolValue: Bool? {
        if case let .bool(b) = self { return b }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case let .array(a) = self { return a }
        return nil
    }

    public var objectValue: [String: JSONValue]? {
        if case let .object(o) = self { return o }
        return nil
    }

    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    /// The value as text the way the web shows it: strings as-is, numbers
    /// without a trailing ".0", everything else empty.
    public var text: String {
        switch self {
        case let .string(s): return s
        case let .number(n): return JSONValue.format(n)
        case let .bool(b): return b ? "true" : "false"
        default: return ""
        }
    }

    static func format(_ n: Double) -> String {
        if n.isFinite, n == n.rounded(), abs(n) < 1e15 { return String(Int64(n)) }
        return String(n)
    }

    public subscript(key: String) -> JSONValue? {
        objectValue?[key]
    }
}

extension JSONValue: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let a = try? c.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? c.decode([String: JSONValue].self) {
            self = .object(o)
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not JSON")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case let .bool(b): try c.encode(b)
        case let .number(n):
            if n.isFinite, n == n.rounded(), abs(n) < 9.007_199_254_740_992e15 {
                try c.encode(Int64(n))
            } else {
                try c.encode(n)
            }
        case let .string(s): try c.encode(s)
        case let .array(a): try c.encode(a)
        case let .object(o): try c.encode(o)
        }
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByFloatLiteral, ExpressibleByBooleanLiteral, ExpressibleByNilLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral
{
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(nilLiteral: ()) { self = .null }
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, b in b }))
    }
}

/// An item stored as a JSON object, with typed access to the fields the app
/// knows. Setting a field never drops the others.
public protocol JSONRecord {
    var raw: [String: JSONValue] { get set }
    init(raw: [String: JSONValue])
}

public extension JSONRecord {
    func string(_ key: String) -> String {
        raw[key]?.text ?? ""
    }

    func optionalString(_ key: String) -> String? {
        guard let v = raw[key], !v.isNull else { return nil }
        let s = v.text
        return s.isEmpty ? nil : s
    }

    mutating func set(_ key: String, _ value: String) {
        raw[key] = .string(value)
    }

    mutating func set(_ key: String, _ value: JSONValue) {
        raw[key] = value
    }

    var asJSON: JSONValue { .object(raw) }

    static func list(_ value: JSONValue?) -> [Self] {
        (value?.arrayValue ?? []).compactMap { $0.objectValue.map(Self.init(raw:)) }
    }
}

public extension Array where Element: JSONRecord {
    var asJSON: JSONValue { .array(map(\.asJSON)) }
}
