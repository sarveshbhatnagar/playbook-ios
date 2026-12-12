import AuthenticationServices
import SwiftUI
import Foundation
import Observation
import PlaybookKit

/// Holds the API token and runs the sign-in handoff (see lib/mobileAuth.ts
/// in rvsblabs/revalent): open the browser sheet with a PKCE challenge,
/// receive a one-time code on revalentplaybook://auth, trade it for a token.
@MainActor
@Observable
final class AuthManager {
    private(set) var token: String?
    private(set) var email: String?
    var signingIn = false
    var error: String?

    /// Always revalent.ai; the app no longer lets you pick a server.
    let baseURL = APIClient.defaultBaseURL

    init() {
        if !Demo.isOn { SharedKeychain.migrate("token") }
        token = Demo.isOn ? "demo" : SharedKeychain.read("token")
        email = Demo.isOn ? "demo@example.com" : UserDefaults.standard.string(forKey: "email")
        // Older builds let you point the app at another server. A token from
        // there won't work on revalent.ai, so sign out once and forget it.
        if let old = UserDefaults.standard.string(forKey: "apiBaseURL") {
            UserDefaults.standard.removeObject(forKey: "apiBaseURL")
            if !Demo.isOn, URL(string: old) != APIClient.defaultBaseURL { signOut() }
        }
    }

    var isSignedIn: Bool { token != nil }

    var client: APIClient { APIClient(baseURL: baseURL, token: token) }

    func signIn(using session: WebAuthenticationSession) async {
        signingIn = true
        error = nil
        defer { signingIn = false }
        let verifier = PKCE.verifier()
        let state = PKCE.verifier()
        let url = client.authorizeURL(challenge: PKCE.challenge(for: verifier), state: state)
        do {
            let callback = try await session.authenticate(
                using: url,
                callbackURLScheme: APIClient.redirectScheme,
                preferredBrowserSession: .shared
            )
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard items.first(where: { $0.name == "state" })?.value == state,
                  let code = items.first(where: { $0.name == "code" })?.value
            else {
                error = "Sign-in didn't complete. Try again."
                return
            }
            let res = try await client.exchange(code: code, verifier: verifier)
            SharedKeychain.write("token", res.token)
            UserDefaults.standard.set(res.email, forKey: "email")
            token = res.token
            email = res.email
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            // The user closed the sheet.
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func signOut() {
        SharedKeychain.delete("token")
        UserDefaults.standard.removeObject(forKey: "email")
        token = nil
        email = nil
        LedgerCache.clear()
    }
}
