import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

/// What GET /api/mobile/ledger returns.
public struct LedgerResponse: Decodable, Sendable {
    public struct Robinhood: Decodable, Sendable {
        public let configured: Bool
        public let connected: Bool
        public let lastSyncAt: Double?
        public let reconnect: Bool
    }

    public let email: String
    public let data: Ledger
    public let premium: Bool
    public let coachConfigured: Bool
    public let coachOptedIn: Bool
    public let robinhood: Robinhood?
}

/// What PATCH /api/mobile/ledger returns.
public struct SaveResponse: Decodable, Sendable {
    public let ok: Bool
    public let error: String?
    /// Ids of new premium playbooks that blocked the save.
    public let gated: [String]?
}

public struct TokenResponse: Decodable, Sendable {
    public let token: String
    public let email: String
    public let expiresAt: Double
}

public enum APIError: Error, Equatable, LocalizedError {
    case signedOut
    case offline
    case server(Int, String?)
    case decoding

    public var errorDescription: String? {
        switch self {
        case .signedOut: return "Your session expired. Sign in again."
        case .offline: return "You're offline. Changes are kept on this phone and saved when you reconnect."
        case let .server(code, msg): return msg.map { "Server error: \($0)" } ?? "Server error (\(code))."
        case .decoding: return "The server sent something the app didn't understand."
        }
    }
}

/// The revalent.ai mobile API (apps/web/src/app/api/mobile in rvsblabs/revalent).
public struct APIClient: Sendable {
    public static let defaultBaseURL = URL(string: "https://revalent.ai")!
    public static let redirectScheme = "revalentplaybook"
    public static let redirectURI = "revalentplaybook://auth"

    public let baseURL: URL
    public let token: String?
    let session: URLSession

    public init(baseURL: URL = APIClient.defaultBaseURL, token: String?, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
    }

    /// The page the sign-in browser sheet opens.
    public func authorizeURL(challenge: String, state: String) -> URL {
        var c = URLComponents(url: baseURL.appendingPathComponent("api/mobile/auth/start"), resolvingAgainstBaseURL: false)!
        c.queryItems = [
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "redirect_uri", value: APIClient.redirectURI),
            // Always let the user pick the account, even when the browser is
            // already signed in to revalent.ai or Google.
            URLQueryItem(name: "prompt", value: "select_account"),
        ]
        return c.url!
    }

    public func exchange(code: String, verifier: String) async throws -> TokenResponse {
        var req = URLRequest(url: baseURL.appendingPathComponent("api/mobile/auth/token"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["code": code, "code_verifier": verifier])
        return try await send(req, as: TokenResponse.self)
    }

    public func fetchLedger() async throws -> LedgerResponse {
        try await send(authorized(URLRequest(url: ledgerURL)), as: LedgerResponse.self)
    }

    public func save(_ patch: LedgerPatch) async throws -> SaveResponse {
        var req = authorized(URLRequest(url: ledgerURL))
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(patch)
        return try await send(req, as: SaveResponse.self, acceptErrorBody: true)
    }

    var ledgerURL: URL { baseURL.appendingPathComponent("api/mobile/ledger") }

    func authorized(_ r: URLRequest) -> URLRequest {
        var r = r
        r.timeoutInterval = 20
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return r
    }

    /// `acceptErrorBody`: a 4xx/5xx whose body still decodes as `T` is
    /// returned rather than thrown (save results carry their own error).
    func send<T: Decodable>(_ req: URLRequest, as: T.Type, acceptErrorBody: Bool = false) async throws -> T {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw APIError.offline
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw APIError.signedOut }
        if (200 ..< 300).contains(code) || acceptErrorBody, let v = try? JSONDecoder().decode(T.self, from: data) {
            return v
        }
        if (200 ..< 300).contains(code) { throw APIError.decoding }
        let msg = (try? JSONDecoder().decode([String: JSONValue].self, from: data))?["error"]?.stringValue
        throw APIError.server(code, msg)
    }
}

/// PKCE (RFC 7636) for the sign-in handoff.
public enum PKCE {
    public static func verifier() -> String {
        var g = SystemRandomNumberGenerator()
        let bytes = (0 ..< 32).map { _ in UInt8.random(in: .min ... .max, using: &g) }
        return base64url(Data(bytes))
    }

    #if canImport(CryptoKit)
    public static func challenge(for verifier: String) -> String {
        base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
    }
    #endif

    public static func base64url(_ d: Data) -> String {
        d.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
