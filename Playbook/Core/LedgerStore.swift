import Foundation
import Observation
import PlaybookKit

/// The ledger on this phone and its sync with the server.
///
/// `ledger` is what the UI shows and edits; `base` is the last version the
/// server acknowledged. A save sends only the top-level keys that differ
/// (the same patch the web sends), so an edit here never overwrites keys
/// the phone didn't touch. Both are cached on disk, so the app opens
/// offline and unsaved edits survive a restart.
@MainActor
@Observable
final class LedgerStore {
    enum SyncState: Equatable {
        case idle, loading, saving, saved, offline
        case failed(String)
    }

    private(set) var ledger = Ledger()
    private var base = Ledger()
    private(set) var loaded = false
    private(set) var syncState: SyncState = .idle
    private(set) var premium = false
    private(set) var robinhoodConnected = false
    /// A message for the user that isn't about connectivity (e.g. premium).
    var notice: String?

    private let auth: AuthManager
    private var saveTask: Task<Void, Never>?
    private var saving = false

    init(auth: AuthManager) {
        self.auth = auth
        if Demo.isOn {
            ledger = Demo.ledger
            base = ledger
            premium = true
            loaded = true
            return
        }
        if let cached = LedgerCache.load(), cached.email == auth.email {
            ledger = cached.ledger
            base = cached.base
            premium = cached.premium
            loaded = true
        }
    }

    var hasUnsavedChanges: Bool { ledger != base }

    // MARK: editing

    /// Apply an edit, cache it, and save it shortly after.
    func update(_ change: (inout Ledger) -> Void) {
        var next = ledger
        change(&next)
        guard next != ledger else { return }
        ledger = next
        persist()
        scheduleSave()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    // MARK: sync

    /// Load from the server. Local edits not yet saved are replayed on top
    /// of what the server sends, then saved.
    func refresh() async {
        guard auth.isSignedIn, !Demo.isOn else { return }
        if !loaded { syncState = .loading }
        if hasUnsavedChanges { await flush() }
        do {
            let res = try await auth.client.fetchLedger()
            let pending = LedgerPatch.diff(from: base, to: ledger)
            base = res.data
            ledger = pending?.applied(to: res.data) ?? res.data
            premium = res.premium
            robinhoodConnected = res.robinhood?.connected ?? false
            loaded = true
            syncState = .idle
            persist()
            if pending != nil { scheduleSave() }
        } catch {
            handle(error)
        }
    }

    /// Send whatever differs from the acknowledged version.
    func flush() async {
        guard auth.isSignedIn, !saving, !Demo.isOn else { return }
        guard let patch = LedgerPatch.diff(from: base, to: ledger) else {
            if syncState == .saving { syncState = .saved }
            return
        }
        saving = true
        syncState = .saving
        defer { saving = false }
        do {
            let res = try await auth.client.save(patch)
            if res.ok {
                base = patch.applied(to: base)
                syncState = .saved
                persist()
                // Edits made while this save was in flight go next.
                if hasUnsavedChanges { scheduleSave() }
            } else if res.error == "premium-required", let gated = res.gated {
                // Hold back just the playbooks premium blocks; save the rest.
                let blocked = Set(gated)
                ledger.playbooks = ledger.playbooks.filter { !blocked.contains($0.id) }
                notice = "Options playbooks need premium. That setup wasn't saved."
                persist()
                scheduleSave()
            } else {
                syncState = .failed(res.error ?? "save-failed")
            }
        } catch {
            handle(error)
        }
    }

    private func handle(_ error: Error) {
        switch error as? APIError {
        case .signedOut:
            auth.signOut()
            reset()
        case .offline:
            syncState = .offline
        default:
            syncState = .failed((error as? LocalizedError)?.errorDescription ?? "Something went wrong.")
        }
    }

    func reset() {
        saveTask?.cancel()
        ledger = Ledger()
        base = Ledger()
        loaded = false
        premium = false
        syncState = .idle
    }

    private func persist() {
        guard !Demo.isOn else { return }
        LedgerCache.save(.init(email: auth.email, ledger: ledger, base: base, premium: premium))
    }
}

/// The on-disk copy of the ledger and its acknowledged base.
struct LedgerCache: Codable {
    var email: String?
    var ledger: Ledger
    var base: Ledger
    var premium: Bool

    private static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ledger-cache.json")
    }

    static func load() -> LedgerCache? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LedgerCache.self, from: data)
    }

    static func save(_ cache: LedgerCache) {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    static func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
