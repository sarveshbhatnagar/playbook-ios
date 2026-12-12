import PlaybookKit
import AuthenticationServices
import SwiftUI

struct RootView: View {
    @Environment(AuthManager.self) private var auth
    @Environment(LedgerStore.self) private var store
    @Environment(CoachModel.self) private var coach
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if !auth.isSignedIn {
                SignInView()
            } else if !store.loaded {
                LoadingView()
            } else if Demo.isOn, ["large", "lock"].contains(UserDefaults.standard.string(forKey: "widget") ?? "") {
                WidgetPreviewScreen()
            } else {
                MainTabView()
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .task(id: auth.token) {
            if auth.isSignedIn {
                await store.refresh()
                WidgetSync.applyPending(store)
                await coach.loadStatus()
            } else {
                store.reset()
                coach.reset()
                WidgetSync.clear()
            }
        }
        .onOpenURL { router.open($0) }
        .onChange(of: store.ledger) { _, ledger in
            if store.loaded, auth.isSignedIn { WidgetSync.update(ledger, server: auth.baseURL) }
        }
        .onChange(of: store.ledger.reviews[Dates.iso()]?.isLogged) { _, _ in
            // Logging today cancels today's reminder.
            Task { await Reminders.reschedule(ledger: store.ledger) }
        }
        .onChange(of: scenePhase) { _, phase in
            // Pick up edits made on the web while the app was in the background,
            // and save anything pending before iOS suspends the app.
            switch phase {
            case .active: Task {
                await store.refresh()
                if store.loaded { WidgetSync.applyPending(store) }
                await Reminders.reschedule(ledger: store.ledger)
            }
            case .background:
                if store.loaded, auth.isSignedIn { WidgetSync.update(store.ledger, server: auth.baseURL) }
                Task { await store.flush() }
            default: break
            }
        }
    }
}

struct MainTabView: View {
    @Environment(LedgerStore.self) private var store
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "sun.horizon") }
                .tag(0)
            TradesView()
                .tabItem { Label("Trades", systemImage: "chart.line.uptrend.xyaxis") }
                .badge(store.ledger.openTrades.count)
                .tag(1)
            ChartsView()
                .tabItem { Label("Charts", systemImage: "chart.xyaxis.line") }
                .tag(2)
            PlaybooksView()
                .tabItem { Label("Playbooks", systemImage: "book.closed") }
                .tag(3)
            MoreView()
                .tabItem { Label("More", systemImage: "ellipsis.circle") }
                .badge(store.ledger.unreviewedClosed.count)
                .tag(4)
        }
        // Targets of widget links.
        .sheet(isPresented: $router.newTrade) { TradeEditorView(tradeID: nil) }
        .sheet(isPresented: Binding(get: { router.tradeId != nil }, set: { if !$0 { router.tradeId = nil } })) {
            if let id = router.tradeId {
                NavigationStack {
                    TradeDetailView(tradeID: id)
                        .navigationDestination(for: TradeRoute.self) { TradeDetailView(tradeID: $0.id) }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Done") { router.tradeId = nil } }
                        }
                }
            }
        }
        .sheet(isPresented: $router.coach) { CoachView() }
    }
}

struct LoadingView: View {
    @Environment(LedgerStore.self) private var store

    var body: some View {
        VStack(spacing: 16) {
            if case let .failed(msg) = store.syncState {
                Text(msg).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Button("Try again") { Task { await store.refresh() } }
            } else if store.syncState == .offline {
                Text("You're offline. Connect to load your ledger the first time.")
                    .foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Button("Try again") { Task { await store.refresh() } }
            } else {
                ProgressView()
                Text("LOADING LEDGER").font(Theme.mono(12)).foregroundStyle(Theme.dim)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
    }
}

struct SignInView: View {
    @Environment(AuthManager.self) private var auth
    @Environment(\.webAuthenticationSession) private var webAuth

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer()
            Text("EDGE LEDGER")
                .font(Theme.mono(13, weight: .semibold))
                .tracking(2)
                .foregroundStyle(Theme.gold)
            Text("Process over P&L.")
                .font(Theme.serif(40, weight: .medium))
                .foregroundStyle(Theme.text)
            Text("A one-minute trading journal that grades your process, not your P&L. Same playbooks, trades and reviews as revalent.ai, on your phone.")
                .font(Theme.serif(18))
                .foregroundStyle(Theme.muted)
            Spacer()
            if let error = auth.error {
                Text(error).font(.callout).foregroundStyle(Theme.red)
            }
            Button {
                Task { await auth.signIn(using: webAuth) }
            } label: {
                HStack {
                    if auth.signingIn { ProgressView().tint(Theme.bg) }
                    Text("Sign in with Google").font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Theme.gold)
                .foregroundStyle(Theme.bg)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .disabled(auth.signingIn)
            Text("Signs in through revalent.ai in a secure browser sheet.")
                .font(.footnote)
                .foregroundStyle(Theme.dim)
                .frame(maxWidth: .infinity)
        }
        .padding(28)
        .background(Theme.bg.ignoresSafeArea())
    }
}
