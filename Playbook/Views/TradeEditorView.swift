import PlaybookKit
import SwiftUI

/// Plan a trade, take one now, or edit a planned/open trade's own fields.
struct TradeEditorView: View {
    let tradeID: String?
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var pbId = ""
    @State private var ticker = ""
    @State private var entryDate = Date()
    @State private var risk = ""
    @State private var structure = ""
    @State private var expiry = ""
    @State private var contracts = ""
    @State private var ev = ""
    @State private var stop = ""
    @State private var target = ""
    @State private var timeExit = ""
    @State private var notes = ""
    @State private var checks: Set<Int> = []
    @State private var seeded = false

    private var existing: Trade? { tradeID.flatMap { store.ledger.trade(id: $0) } }
    private var playbook: Playbook? { store.ledger.playbook(id: pbId.isEmpty ? nil : pbId) }
    private var isOptions: Bool { playbook?.type.isOptions ?? false }
    private var riskNum: Double? {
        guard !risk.contains("%"), let n = Numbers.parse(risk), n > 0 else { return nil }
        return n
    }
    private var ready: Bool { !ticker.trimmingCharacters(in: .whitespaces).isEmpty && riskNum != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Setup") {
                    Picker("Playbook", selection: $pbId) {
                        Text("None").tag("")
                        ForEach(store.ledger.playbooks) { Text($0.name).tag($0.id) }
                    }
                    .onChange(of: pbId) { _, _ in applyPlaybookDefaults() }
                    if let pb = playbook, !pb.field("trigger").isEmpty {
                        LabeledContent("Trigger") { Text(pb.field("trigger")).foregroundStyle(Theme.muted) }
                    }
                    TextField("Ticker", text: $ticker)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(Theme.mono(17, weight: .semibold))
                }
                Section("Size") {
                    DatePicker("Entry", selection: $entryDate, displayedComponents: .date)
                    HStack {
                        Text("Risk (1R) $")
                        TextField("e.g. 200", text: $risk)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .onChange(of: risk) { _, v in risk = Numbers.sanitize(v, signed: false) }
                    }
                    TextField(isOptions ? "Structure, e.g. 2x 450/445 put spread" : "Structure, e.g. 100 shares", text: $structure)
                    if isOptions {
                        TextField("Expiry, e.g. 2027-01-15", text: $expiry)
                        TextField("Contracts", text: $contracts).keyboardType(.numberPad)
                    }
                    TextField("Expected value (optional)", text: $ev)
                }
                Section("Exit plan") {
                    TextField("Stop / invalidation", text: $stop, axis: .vertical)
                    TextField("Profit target", text: $target, axis: .vertical)
                    TextField("Time exit", text: $timeExit, axis: .vertical)
                }
                if let pb = playbook, !pb.entryChecklist.isEmpty, existing?.status != .open {
                    Section("Entry checklist") {
                        ForEach(Array(pb.entryChecklist.enumerated()), id: \.offset) { i, line in
                            Toggle(line, isOn: Binding(
                                get: { checks.contains(i) },
                                set: { if $0 { checks.insert(i) } else { checks.remove(i) } }
                            ))
                        }
                    }
                }
                Section("Notes") {
                    TextField("Why this trade, what you see", text: $notes, axis: .vertical)
                        .lineLimit(3 ... 8)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle(existing == nil ? "New trade" : "Edit \(existing?.ticker ?? "trade")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItemGroup(placement: .bottomBar) {
                    if existing?.status == .open {
                        Button("Save changes") { commit(.open) }.disabled(!ready)
                    } else {
                        Button("Save plan") { commit(.planned) }.disabled(!ready)
                        Spacer()
                        Button { commit(.open) } label: { Text("Take it now").bold() }.disabled(!ready)
                    }
                }
            }
            .onAppear(perform: seed)
        }
    }

    private func seed() {
        guard !seeded else { return }
        seeded = true
        guard let t = existing else { return }
        pbId = t.pbId ?? ""
        ticker = t.ticker
        entryDate = Dates.date(t.entry) ?? Date()
        risk = Numbers.parse(t.risk).map { JSONValue.number($0).text } ?? ""
        structure = t.structure
        expiry = t.expiry
        contracts = t.contracts
        ev = t.ev
        stop = t.stop
        target = t.target
        timeExit = t.timeExit
        notes = t.notes
        for (i, c) in t.entryCheck.enumerated() where c.done { checks.insert(i) }
    }

    /// Picking a playbook fills empty exit fields from it (pbExitDefaults).
    private func applyPlaybookDefaults() {
        guard seeded, let pb = playbook else { return }
        if stop.isEmpty { stop = pb.field("stop") }
        if target.isEmpty { target = pb.field("target") }
        if timeExit.isEmpty { timeExit = pb.field("timeExit") }
        checks = []
    }

    private func commit(_ status: TradeStatus) {
        guard ready, let riskNum else { return }
        let pb = playbook
        var t = existing ?? Trade(raw: ["id": .string(Trade.newID())])
        let wasOpen = existing?.status == .open
        t.pbId = pb?.id
        t.set("ticker", ticker.trimmingCharacters(in: .whitespaces).uppercased())
        t.set("entry", Dates.iso(entryDate))
        t.set("expiry", isOptions ? expiry : "")
        t.set("contracts", isOptions ? contracts.trimmingCharacters(in: .whitespaces) : "")
        t.set("structure", structure.trimmingCharacters(in: .whitespaces))
        t.set("risk", Numbers.dollars(riskNum))
        t.set("ev", ev.trimmingCharacters(in: .whitespaces))
        t.set("stop", stop.trimmingCharacters(in: .whitespacesAndNewlines))
        t.set("target", target.trimmingCharacters(in: .whitespacesAndNewlines))
        t.set("timeExit", timeExit.trimmingCharacters(in: .whitespacesAndNewlines))
        t.set("notes", notes.trimmingCharacters(in: .whitespacesAndNewlines))
        if t.raw["images"] == nil { t.set("images", .array([])) }
        if !wasOpen {
            let items = pb?.entryChecklist ?? []
            t.set("entryCheck", items.enumerated().map { CheckItem(text: $1, done: checks.contains($0)) }.asJSON)
        }
        // Taking a plan snapshots it, so the open card can show plan → actual.
        if let old = existing, old.status == .planned, status == .open {
            t.set("plan", .object([
                "entry": .string(old.entry), "expiry": .string(old.expiry),
                "contracts": .string(old.contracts), "structure": .string(old.structure),
                "risk": .string(old.risk), "ev": .string(old.ev),
            ]))
        }
        // The execution checklist is snapshotted once, when the trade opens.
        if status == .open && !wasOpen {
            t.checklist = (pb?.checklist ?? []).map { CheckItem(text: $0) }
        }
        t.status = status
        store.update { $0.upsert(t) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}
