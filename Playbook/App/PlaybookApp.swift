import SwiftUI

@main
struct PlaybookApp: App {
    @State private var auth: AuthManager
    @State private var store: LedgerStore
    @State private var coach: CoachModel
    @State private var router = AppRouter()

    init() {
        let auth = AuthManager()
        _auth = State(initialValue: auth)
        _store = State(initialValue: LedgerStore(auth: auth))
        _coach = State(initialValue: CoachModel(auth: auth))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(auth)
                .environment(store)
                .environment(coach)
                .environment(router)
                .preferredColorScheme(.dark)
                .tint(Theme.gold)
        }
    }
}
