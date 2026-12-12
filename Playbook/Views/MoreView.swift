import PlaybookKit
import SwiftUI

struct MoreView: View {
    @Environment(AuthManager.self) private var auth
    @Environment(LedgerStore.self) private var store
    // `-open reviews` on launch pushes Reviews (used for screenshots).
    @State private var openReviews = UserDefaults.standard.string(forKey: "open") == "reviews"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { ReviewsView() } label: {
                        HStack {
                            Label("Reviews · \(store.ledger.tradeReviews.count)", systemImage: "magnifyingglass")
                            Spacer()
                            let owed = store.ledger.unreviewedClosed.count
                            if owed > 0 {
                                Text("\(owed) to review").font(Theme.mono(11)).foregroundStyle(Theme.orange)
                            }
                        }
                    }
                    NavigationLink { StatsView() } label: {
                        Label("Stats", systemImage: "chart.bar")
                    }
                    NavigationLink { LearningsView() } label: {
                        Label("Learnings · \(store.ledger.learnings.count)", systemImage: "lightbulb")
                    }
                    NavigationLink { JournalView() } label: {
                        Label("Journal · \(store.ledger.notes.count)", systemImage: "text.book.closed")
                    }
                }
                Section {
                    NavigationLink { ReminderSettingsView() } label: {
                        Label("Daily reminder", systemImage: "bell")
                    }
                    NavigationLink { RobinhoodView() } label: {
                        Label("Robinhood", systemImage: "link")
                    }
                    Link(destination: auth.baseURL.appendingPathComponent("playbooks")) {
                        Label("Open on the web", systemImage: "safari")
                    }
                }
                Section("Account") {
                    LabeledContent("Signed in as", value: auth.email ?? "—")
                    LabeledContent("Plan", value: store.premium ? "Premium" : "Free")
                    LabeledContent("Sync", value: syncText)
                    Button("Sync now") { Task { await store.refresh() } }
                    Button("Sign out", role: .destructive) {
                        Task {
                            await store.flush()
                            auth.signOut()
                            store.reset()
                        }
                    }
                }
                Section {
                    NavigationLink("Server") { ServerSettingsView() }
                } footer: {
                    Text("Playbook \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("More")
            .navigationDestination(isPresented: $openReviews) { ReviewsView() }
        }
    }

    private var syncText: String {
        switch store.syncState {
        case .saving: return "Saving…"
        case .offline: return store.hasUnsavedChanges ? "Offline, changes waiting" : "Offline"
        case let .failed(m): return "Failed: \(m)"
        default: return store.hasUnsavedChanges ? "Changes waiting" : "Up to date"
        }
    }
}

struct LearningsView: View {
    @Environment(LedgerStore.self) private var store
    @Environment(CoachModel.self) private var coach
    @State private var text = ""
    @State private var tag = Learning.presetTags[0]
    @State private var filter = ""

    var body: some View {
        Screen(title: "Learnings") {
            let all = store.ledger.learnings.sorted { ($0.pinned ? 1 : 0, $0.ts) > ($1.pinned ? 1 : 0, $1.ts) }
            insightsCard
            Card {
                SectionLabel("New learning")
                TextField("A rule you want to remember", text: $text, axis: .vertical)
                    .font(Theme.serif(17)).lineLimit(2 ... 6)
                Picker("Topic", selection: $tag) {
                    ForEach(Learning.presetTags, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
                Button("Save learning") {
                    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { return }
                    store.update { $0.learnings = $0.learnings + [Learning.new(text: t, tag: tag)] }
                    text = ""
                }
                .font(Theme.mono(14, weight: .semibold))
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            let tags = Array(Set(all.map(\.tag))).sorted()
            if tags.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        filterChip("All · \(all.count)", "")
                        ForEach(tags, id: \.self) { t in filterChip(t, t) }
                    }
                }
            }
            ForEach(all.filter { filter.isEmpty || $0.tag == filter }) { l in
                Card {
                    HStack {
                        Pill(text: l.tag, color: Theme.olive)
                        Text(Dates.short(l.date)).font(Theme.mono(11)).foregroundStyle(Theme.dim)
                        Spacer()
                        Button {
                            store.update { ledger in
                                ledger.learnings = ledger.learnings.map { x in
                                    var x = x
                                    if x.id == l.id { x.pinned.toggle() }
                                    return x
                                }
                            }
                        } label: {
                            Image(systemName: l.pinned ? "pin.fill" : "pin").foregroundStyle(l.pinned ? Theme.gold : Theme.dim)
                        }
                        .accessibilityLabel(l.pinned ? "Unpin" : "Pin")
                    }
                    Text(l.text).font(Theme.serif(17)).foregroundStyle(Theme.text2)
                }
                .contextMenu {
                    Button("Delete", role: .destructive) {
                        store.update { $0.learnings = $0.learnings.filter { $0.id != l.id } }
                    }
                }
            }
        }
    }

    private var insightsCard: some View {
        Card {
            HStack {
                SectionLabel("The rules that matter")
                Spacer()
                if coach.distilling { ProgressView().controlSize(.small) }
            }
            if let ins = store.ledger.learnInsights {
                Text(ins.text).font(Theme.serif(16)).foregroundStyle(Theme.text2)
            } else {
                Text("The coach reads your learnings and trade lessons and boils them down to 3-5 rules.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            }
            if let e = coach.distillError { Text(e).font(.caption).foregroundStyle(Theme.orange) }
            Button(store.ledger.learnInsights == nil ? "Distill my learnings" : "Refresh") {
                Task { await coach.distillLearnings(store: store) }
            }
            .font(Theme.mono(13, weight: .semibold))
            .tint(Theme.gold)
            .disabled(coach.distilling)
            if coach.status?.premium == false, let rem = coach.status?.remaining {
                Text("Uses one of today's coach questions · \(rem) left").font(.caption2).foregroundStyle(Theme.dim)
            }
        }
    }

    private func filterChip(_ label: String, _ value: String) -> some View {
        Button(label) { filter = value }
            .font(Theme.mono(12))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(filter == value ? Theme.gold : Theme.panel)
            .foregroundStyle(filter == value ? Theme.bg : Theme.muted)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .buttonStyle(.plain)
    }
}

struct JournalView: View {
    @Environment(LedgerStore.self) private var store
    @Environment(CoachModel.self) private var coach

    var body: some View {
        Screen(title: "Journal") {
            weekRead
            let byDate = Dictionary(grouping: store.ledger.notes, by: \.date)
            if byDate.isEmpty {
                Text("Notes you add on the Today tab show up here.").foregroundStyle(Theme.muted)
            }
            ForEach(byDate.keys.sorted(by: >), id: \.self) { d in
                Card {
                    SectionLabel(Dates.short(d))
                    ForEach(byDate[d]!.sorted { $0.ts > $1.ts }) { n in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(n.text).font(Theme.serif(16)).foregroundStyle(Theme.text2)
                            ForEach(n.images) { img in
                                AuthedImage(id: img.id).frame(height: 160)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                        }
                            .contextMenu {
                                Button("Delete", role: .destructive) {
                                    store.update { $0.notes = $0.notes.filter { $0.id != n.id } }
                                }
                            }
                    }
                }
            }
        }
    }
}

/// Point the app at another server, e.g. a local dev build of revalent.
extension JournalView {
    @ViewBuilder
    var weekRead: some View {
        let recent = KeyPoints.notesInWindow(store.ledger.notes)
        if coach.available, !recent.isEmpty {
            Card {
                HStack {
                    SectionLabel("Coach · \(recent.count) note\(recent.count == 1 ? "" : "s") · last 7 days")
                    Spacer()
                    if coach.notesPending { ProgressView().controlSize(.small) }
                }
                let points = KeyPoints.parse(store.ledger.coachNotes?.text ?? "")
                if points.isEmpty, !coach.notesPending {
                    Text(coach.notesFailed ? "The coach couldn't read your notes." : "Not read yet.")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                }
                ForEach(Array(points.enumerated()), id: \.offset) { _, p in
                    VStack(alignment: .leading, spacing: 2) {
                        if !p.head.isEmpty { Text(p.head).font(Theme.mono(12, weight: .semibold)).foregroundStyle(Theme.gold) }
                        Text(p.body).foregroundStyle(Theme.text2)
                    }
                }
                Button(coach.notesFailed ? "Retry" : "Refresh") { Task { await coach.refreshNotesRead(store: store, force: true) } }
                    .font(Theme.mono(12)).tint(Theme.gold).disabled(coach.notesPending)
            }
            .task { await coach.refreshNotesRead(store: store) }
        }
    }
}

struct ServerSettingsView: View {
    @Environment(AuthManager.self) private var auth
    @Environment(LedgerStore.self) private var store
    @State private var url = ""

    var body: some View {
        Form {
            Section {
                TextField("https://revalent.ai", text: $url)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } footer: {
                Text("Changing the server signs you out.")
            }
            Button("Use this server") {
                guard let u = URL(string: url.trimmingCharacters(in: .whitespaces)), u.scheme != nil else { return }
                auth.signOut()
                store.reset()
                auth.baseURL = u
            }
            Button("Reset to revalent.ai") {
                auth.signOut()
                store.reset()
                auth.baseURL = APIClient.defaultBaseURL
                url = APIClient.defaultBaseURL.absoluteString
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
        .navigationTitle("Server")
        .onAppear { url = auth.baseURL.absoluteString }
    }
}
