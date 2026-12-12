import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Coach, chart images, market bars and Robinhood (rvsblabs/revalent #106).

public struct ChatMessage: Codable, Equatable, Sendable, Identifiable {
    public enum Role: String, Codable, Sendable { case user, assistant }
    public var id = UUID()
    public let role: Role
    public let content: String

    public init(role: Role, content: String) {
        self.role = role
        self.content = content
    }

    enum CodingKeys: String, CodingKey { case role, content }
}

public struct CoachStatus: Decodable, Equatable, Sendable {
    public let configured: Bool
    public let optedIn: Bool
    public let premium: Bool
    public let limit: Int
    /// Messages left today on the free plan; nil means unlimited.
    public let remaining: Int?

    public init(configured: Bool, optedIn: Bool, premium: Bool, limit: Int, remaining: Int?) {
        self.configured = configured
        self.optedIn = optedIn
        self.premium = premium
        self.limit = limit
        self.remaining = remaining
    }
}

public struct CoachAnswer: Decodable, Sendable {
    public let ok: Bool
    public let answer: String?
    public let error: String?
    public let remaining: Int?
    public let limit: Int?

    public init(ok: Bool, answer: String?, error: String?, remaining: Int?, limit: Int?) {
        self.ok = ok
        self.answer = answer
        self.error = error
        self.remaining = remaining
        self.limit = limit
    }

    /// A sentence for the user when `ok` is false.
    public var errorMessage: String {
        switch error {
        case "limit-reached": return "That's today's free coach messages. Premium is unlimited."
        case "not-opted-in": return "Turn the coach on first."
        case "not-configured": return "The coach isn't set up on the server."
        default: return "The coach couldn't answer. Try again."
        }
    }
}

public struct RobinhoodStatus: Decodable, Equatable, Sendable {
    public let configured: Bool
    public let connected: Bool
    public let lastSyncAt: Double?
    public let reconnect: Bool

    public init(configured: Bool, connected: Bool, lastSyncAt: Double?, reconnect: Bool) {
        self.configured = configured; self.connected = connected
        self.lastSyncAt = lastSyncAt; self.reconnect = reconnect
    }
}

public struct RobinhoodActionResponse: Decodable, Sendable {
    public let ok: Bool
    public let error: String?
    public let url: String?
    public let created: Int?
    public let updated: Int?
    public let status: RobinhoodStatus?
}

/// Daily OHLCV, columnar as the server sends it.
public struct BarSeries: Decodable, Equatable, Sendable {
    public let d: [String]
    public let o: [Double]
    public let h: [Double]
    public let l: [Double]
    public let c: [Double]
    public let v: [Double]

    public init(d: [String], o: [Double], h: [Double], l: [Double], c: [Double], v: [Double]) {
        self.d = d; self.o = o; self.h = h; self.l = l; self.c = c; self.v = v
    }

    public var count: Int { min(d.count, o.count, h.count, l.count, c.count, v.count) }

    public var bars: [Bar] {
        (0 ..< count).map { Bar(d: d[$0], o: o[$0], h: h[$0], l: l[$0], c: c[$0], v: v[$0]) }
    }
}

public struct Bar: Equatable, Sendable, Identifiable {
    public let d: String
    public let o, h, l, c, v: Double
    public var id: String { d }
    public init(d: String, o: Double, h: Double, l: Double, c: Double, v: Double) {
        self.d = d; self.o = o; self.h = h; self.l = l; self.c = c; self.v = v
    }
}

public struct BarsResponse: Decodable, Sendable {
    public let ok: Bool
    public let error: String?
    public let series: [String: BarSeries]
    public let errors: [String: String]?
}

public extension APIClient {
    // MARK: coach

    func coachStatus() async throws -> CoachStatus {
        try await send(authorized(URLRequest(url: url("api/mobile/coach"))), as: CoachStatus.self)
    }

    func setCoachConsent(_ optIn: Bool) async throws -> CoachStatus {
        try await postJSON("api/mobile/coach", ["action": .string("consent"), "optIn": .bool(optIn)], as: CoachStatus.self)
    }

    /// A message the user typed. Counts against the free daily cap.
    func askCoach(_ history: [ChatMessage]) async throws -> CoachAnswer {
        let h: [JSONValue] = history.suffix(12).map {
            ["role": .string($0.role.rawValue), "content": .string($0.content)]
        }
        return try await postJSON("api/mobile/coach", ["action": "ask", "history": .array(h)], as: CoachAnswer.self)
    }

    /// The daily read, nudges and debriefs. Doesn't count against the cap.
    func askCoachProactive(_ prompt: String) async throws -> CoachAnswer {
        try await postJSON("api/mobile/coach", ["action": "proactive", "prompt": .string(prompt)], as: CoachAnswer.self)
    }

    // MARK: robinhood

    func robinhoodStatus() async throws -> RobinhoodStatus {
        try await send(authorized(URLRequest(url: url("api/mobile/robinhood"))), as: RobinhoodStatus.self)
    }

    /// "sync", "disconnect" or "connect".
    func robinhood(_ action: String) async throws -> RobinhoodActionResponse {
        try await postJSON("api/mobile/robinhood", ["action": .string(action)], as: RobinhoodActionResponse.self)
    }

    // MARK: images

    func imageData(id: String) async throws -> Data {
        let req = authorized(URLRequest(url: url("playbooks/api/images/\(id)")))
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: req) } catch { throw APIError.offline }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw APIError.signedOut }
        guard (200 ..< 300).contains(code) else { throw APIError.server(code, nil) }
        return data
    }

    /// Upload a chart screenshot (premium). Returns the attachment metadata
    /// to store on the trade: `{ id, name, mime, size, ts }`.
    func uploadImage(_ data: Data, name: String, mime: String) async throws -> [String: JSONValue] {
        let boundary = "pb-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mime)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var req = authorized(URLRequest(url: url("playbooks/api/images")))
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        req.timeoutInterval = 60
        return try await send(req, as: [String: JSONValue].self)
    }

    func deleteImage(id: String) async throws {
        var req = authorized(URLRequest(url: url("playbooks/api/images/\(id)")))
        req.httpMethod = "DELETE"
        _ = try? await session.data(for: req)
    }

    // MARK: market data

    func bars(symbols: [String], limit: Int) async throws -> BarsResponse {
        var c = URLComponents(url: url("api/market/bars"), resolvingAgainstBaseURL: false)!
        c.queryItems = [
            URLQueryItem(name: "symbols", value: symbols.joined(separator: ",")),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        return try await send(authorized(URLRequest(url: c.url!)), as: BarsResponse.self, acceptErrorBody: true)
    }

    // MARK: helpers

    internal func url(_ path: String) -> URL { baseURL.appendingPathComponent(path) }

    internal func postJSON<T: Decodable>(_ path: String, _ body: [String: JSONValue], as: T.Type) async throws -> T {
        var req = authorized(URLRequest(url: url(path)))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        req.timeoutInterval = 90
        return try await send(req, as: T.self, acceptErrorBody: true)
    }
}
