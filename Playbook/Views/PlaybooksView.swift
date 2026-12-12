import PlaybookKit
import SwiftUI

struct PlaybookRoute: Hashable {
    let id: String
}

struct PlaybooksView: View {
    @Environment(LedgerStore.self) private var store
    @State private var creating = false

    var body: some View {
        NavigationStack {
            Screen(title: "Playbooks") {
                let ledger = store.ledger
                if ledger.playbooks.isEmpty {
                    Card {
                        Text("A playbook is a setup you trade on purpose: when it works, what triggers it, how you get in and out.")
                            .font(Theme.serif(17)).foregroundStyle(Theme.text2)
                        Button("Write your first playbook") { creating = true }
                            .font(Theme.mono(14, weight: .semibold))
                    }
                }
                ForEach(ledger.playbooks) { pb in
                    NavigationLink(value: PlaybookRoute(id: pb.id)) {
                        Card { PlaybookRow(playbook: pb, ledger: ledger) }
                    }
                    .buttonStyle(.plain)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { creating = true } label: { Label("New playbook", systemImage: "plus") }
                }
            }
            .navigationDestination(for: PlaybookRoute.self) { PlaybookDetailView(playbookID: $0.id) }
            .navigationDestination(for: TradeRoute.self) { TradeDetailView(tradeID: $0.id) }
            .sheet(isPresented: $creating) { PlaybookEditorView(playbookID: nil) }
        }
    }
}

struct PlaybookRow: View {
    let playbook: Playbook
    let ledger: Ledger

    var body: some View {
        let closed = ledger.closedTrades.filter { $0.pbId == playbook.id }
        let open = ledger.openTrades.filter { $0.pbId == playbook.id }.count
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Pill(text: playbook.type.label, color: playbook.type.color)
                if !playbook.quality.isEmpty { Pill(text: "Quality \(playbook.quality)", color: Theme.grade(playbook.quality)) }
                if !playbook.riskRating.isEmpty { Pill(text: "\(playbook.riskRating) risk", color: Theme.risk(playbook.riskRating)) }
                Spacer()
            }
            Text(playbook.name).font(Theme.serif(21, weight: .medium)).foregroundStyle(Theme.text)
            if !playbook.field("thesis").isEmpty {
                Text(playbook.field("thesis")).font(Theme.serif(16)).foregroundStyle(Theme.muted).lineLimit(2)
            }
            Text("\(closed.count) closed · \(open) open" + (Grades.average(closed.map(\.grade)).map { " · avg grade \($0)" } ?? ""))
                .font(Theme.mono(11)).foregroundStyle(Theme.dim)
        }
    }
}

struct PlaybookDetailView: View {
    let playbookID: String
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmDelete = false

    var body: some View {
        if let pb = store.ledger.playbook(id: playbookID) {
            Screen(title: pb.name) {
                HStack(spacing: 8) {
                    Pill(text: pb.type.label, color: pb.type.color)
                    if !pb.quality.isEmpty { Pill(text: "Quality \(pb.quality)", color: Theme.grade(pb.quality)) }
                    if !pb.riskRating.isEmpty { Pill(text: "\(pb.riskRating) risk", color: Theme.risk(pb.riskRating)) }
                }
                ForEach(sections(pb), id: \.0) { title, fields in
                    Card {
                        SectionLabel(title)
                        ForEach(fields) { f in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.label).font(.footnote).foregroundStyle(Theme.dim)
                                Text(pb.field(f.key)).font(Theme.serif(17)).foregroundStyle(Theme.text2)
                            }
                        }
                    }
                }
                checklist("Entry checklist", pb.entryChecklist)
                checklist("Execution checklist", pb.checklist)
                checklist("Exit checklist", pb.exitChecklist)
                tradesCard(pb)
                Button("Delete playbook", role: .destructive) { confirmDelete = true }
                    .font(Theme.mono(13)).frame(maxWidth: .infinity).padding(.top, 8)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } }
            }
            .sheet(isPresented: $editing) { PlaybookEditorView(playbookID: pb.id) }
            .confirmationDialog("Delete \(pb.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.update { $0.deletePlaybook(id: pb.id) }
                    dismiss()
                }
            } message: {
                Text("Trades logged against it keep their history.")
            }
        } else {
            Text("This playbook was removed.").foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.bg)
        }
    }

    /// Filled fields grouped under their section headings.
    private func sections(_ pb: Playbook) -> [(String, [PlaybookField])] {
        var out: [(String, [PlaybookField])] = []
        for f in pb.type.fields {
            if let s = f.section { out.append((s, [])) }
            guard !pb.field(f.key).trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if out.isEmpty { out.append(("The setup", [])) }
            out[out.count - 1].1.append(f)
        }
        return out.filter { !$0.1.isEmpty }
    }

    @ViewBuilder
    private func checklist(_ title: String, _ items: [String]) -> some View {
        if !items.isEmpty {
            Card {
                SectionLabel(title)
                ForEach(Array(items.enumerated()), id: \.offset) { _, line in
                    Label(line, systemImage: "square").foregroundStyle(Theme.text2)
                }
            }
        }
    }

    @ViewBuilder
    private func tradesCard(_ pb: Playbook) -> some View {
        let trades = store.ledger.trades.filter { $0.pbId == pb.id }
        if !trades.isEmpty {
            Card {
                SectionLabel("Trades · \(trades.count)")
                ForEach(trades) { t in
                    NavigationLink(value: TradeRoute(id: t.id)) { TradeRow(trade: t, playbook: pb) }
                        .buttonStyle(.plain)
                }
            }
        }
    }
}

struct PlaybookEditorView: View {
    let playbookID: String?
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var type: PlaybookType = .stocksSwing
    @State private var values: [String: String] = [:]
    @State private var quality = ""
    @State private var riskRating = ""
    @State private var entryChecklist = ""
    @State private var checklist = ""
    @State private var exitChecklist = ""
    @State private var seeded = false

    private var existing: Playbook? { playbookID.flatMap { store.ledger.playbook(id: $0) } }
    private var ready: Bool { !(values["name"] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $type) {
                        ForEach(PlaybookType.allCases) { t in
                            Text(t.label + (t.isPremium && !store.premium && existing == nil ? " (premium)" : ""))
                                .tag(t)
                        }
                    }
                    if type.isPremium && !store.premium && existing == nil {
                        Text("Creating options playbooks needs premium. Stock setups are free.")
                            .font(.footnote).foregroundStyle(Theme.orange)
                    }
                }
                ForEach(groups, id: \.0) { title, fields in
                    Section(title) {
                        ForEach(fields) { f in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(f.label).font(.footnote).foregroundStyle(Theme.dim)
                                TextField(f.placeholder, text: binding(f.key), axis: .vertical)
                            }
                        }
                    }
                }
                Section("Rating") {
                    Picker("Setup quality", selection: $quality) {
                        Text("—").tag("")
                        ForEach(Grades.quality, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Risk", selection: $riskRating) {
                        Text("—").tag("")
                        Text("Low").tag("low")
                        Text("Medium").tag("medium")
                        Text("High").tag("high")
                    }
                }
                Section {
                    TextField("One per line", text: $entryChecklist, axis: .vertical).lineLimit(2 ... 8)
                } header: { Text("Entry checklist") } footer: { Text("Checked once, before you enter.") }
                Section {
                    TextField("One per line", text: $checklist, axis: .vertical).lineLimit(2 ... 8)
                } header: { Text("Execution checklist") } footer: { Text("Ticked off while the position is open.") }
                Section {
                    TextField("One per line", text: $exitChecklist, axis: .vertical).lineLimit(2 ... 8)
                } header: { Text("Exit checklist") } footer: { Text("Checked when you close.") }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle(existing == nil ? "New playbook" : "Edit playbook")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing == nil ? "Add" : "Save", action: save)
                        .disabled(!ready || (type.isPremium && !store.premium && existing == nil))
                }
            }
            .onAppear(perform: seed)
        }
    }

    private var groups: [(String, [PlaybookField])] {
        var out: [(String, [PlaybookField])] = []
        for f in type.fields {
            if let s = f.section ?? (out.isEmpty ? "The setup" : nil) { out.append((s, [])) }
            out[out.count - 1].1.append(f)
        }
        return out
    }

    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })
    }

    private func seed() {
        guard !seeded else { return }
        seeded = true
        guard let pb = existing else { return }
        type = pb.type
        for (k, v) in pb.fields { if let s = v.stringValue { values[k] = s } }
        quality = pb.quality
        riskRating = pb.riskRating
        entryChecklist = pb.entryChecklist.joined(separator: "\n")
        checklist = pb.checklist.joined(separator: "\n")
        exitChecklist = pb.exitChecklist.joined(separator: "\n")
    }

    private func lines(_ s: String) -> [String] {
        s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private func save() {
        guard ready else { return }
        var pb = existing ?? Playbook.new(type: type)
        pb.type = type
        for f in type.fields { pb.setField(f.key, (values[f.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) }
        pb.quality = quality
        pb.riskRating = riskRating
        pb.entryChecklist = lines(entryChecklist)
        pb.checklist = lines(checklist)
        pb.exitChecklist = lines(exitChecklist)
        store.update { $0.upsert(pb) }
        dismiss()
    }
}
