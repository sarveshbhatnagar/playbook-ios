import AuthenticationServices
import PlaybookKit
import SwiftUI

/// Robinhood auto-logging: connect, sync now, disconnect. Connecting runs
/// Robinhood's own sign-in in a browser sheet that returns to the app.
struct RobinhoodView: View {
    @Environment(AuthManager.self) private var auth
    @Environment(LedgerStore.self) private var store
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var status: RobinhoodStatus?
    @State private var busy = false
    @State private var message: String?
    @State private var confirmDisconnect = false

    var body: some View {
        Form {
            Section {
                Text("Robinhood fills are logged as trades automatically, matched to your playbooks, with daily marks while they're open.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            }
            if let s = status {
                Section("Status") {
                    LabeledContent("Connection", value: s.connected ? (s.reconnect ? "Needs reconnecting" : "Connected") : "Not connected")
                    if let t = s.lastSyncAt {
                        LabeledContent("Last sync", value: Date(timeIntervalSince1970: t / 1000).formatted(.relative(presentation: .named)))
                    }
                }
                Section {
                    if !s.configured {
                        Text("Robinhood isn't set up on the server.").foregroundStyle(Theme.dim)
                    } else if !s.connected || s.reconnect {
                        Button(s.reconnect ? "Reconnect Robinhood" : "Connect Robinhood") { Task { await connect() } }
                            .disabled(busy)
                    } else {
                        Button("Sync now") { Task { await sync() } }.disabled(busy)
                        Button("Disconnect", role: .destructive) { confirmDisconnect = true }.disabled(busy)
                    }
                } footer: {
                    if let message { Text(message) }
                }
            } else {
                Section { ProgressView() }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
        .navigationTitle("Robinhood")
        .overlay { if busy { ProgressView().padding().background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8)) } }
        .task { await load() }
        .confirmationDialog("Disconnect Robinhood?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { Task { await run("disconnect") } }
        } message: {
            Text("Trades already logged stay in your ledger.")
        }
    }

    private func load() async {
        if Demo.isOn {
            status = RobinhoodStatus(configured: true, connected: true, lastSyncAt: Date().timeIntervalSince1970 * 1000 - 3_600_000, reconnect: false)
            return
        }
        do { status = try await auth.client.robinhoodStatus() } catch { message = describe(error) }
    }

    private func sync() async {
        guard let res = await run("sync") else { return }
        if res.ok {
            message = "Synced: \(res.created ?? 0) new, \(res.updated ?? 0) updated."
            await store.refresh()
        }
    }

    @discardableResult
    private func run(_ action: String) async -> RobinhoodActionResponse? {
        busy = true
        defer { busy = false }
        do {
            let res = try await auth.client.robinhood(action)
            if let s = res.status { status = s }
            if !res.ok { message = res.error == "reconnect" ? "Robinhood needs you to reconnect." : "That didn't work (\(res.error ?? "error"))." }
            return res
        } catch {
            message = describe(error)
            return nil
        }
    }

    private func connect() async {
        guard let res = await run("connect"), res.ok, let s = res.url, let url = URL(string: s) else { return }
        do {
            let back = try await webAuth.authenticate(using: url, callbackURLScheme: APIClient.redirectScheme, preferredBrowserSession: .shared)
            let ok = URLComponents(url: back, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "status" }?.value == "connected"
            message = ok ? "Connected. Your first sync is running." : "Robinhood didn't connect. Try again."
            await load()
            if ok { await store.refresh() }
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            // Closed the sheet.
        } catch {
            message = describe(error)
        }
    }

    private func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "Something went wrong."
    }
}
