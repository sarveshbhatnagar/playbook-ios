import PlaybookKit
import SwiftUI

struct TradeDetailView: View {
    let tradeID: String
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var closing = false
    @State private var confirmDelete = false
    @State private var mark = ""
    @State private var logNote = ""
    @State private var reviewing: ReviewsView.EditorTarget?

    var body: some View {
        if let t = store.ledger.trade(id: tradeID) {
            let pb = store.ledger.playbook(id: t.pbId)
            Screen(title: t.ticker) {
                header(t, pb)
                if t.status == .closed {
                    outcome(t)
                    reviewCard(t)
                }
                planCard(t, pb)
                if t.status == .open, !t.checklist.isEmpty { checklistCard(t) }
                if t.status != .planned { logsCard(t) }
                if !t.notes.isEmpty {
                    Card {
                        SectionLabel("Notes")
                        Text(t.notes).font(Theme.serif(16)).foregroundStyle(Theme.text2)
                    }
                }
                TradeAttachmentsCard(tradeID: t.id)
                actions(t)
            }
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $editing) { TradeEditorView(tradeID: t.id) }
            .sheet(isPresented: $closing) { CloseTradeView(tradeID: t.id) }
            .sheet(item: $reviewing) { r in ReviewEditorView(draft: r.draft) }
            .confirmationDialog(
                "Delete \(t.ticker)?", isPresented: $confirmDelete, titleVisibility: .visible
            ) {
                Button("Delete trade", role: .destructive) {
                    store.update { $0.deleteTrade(id: t.id) }
                    dismiss()
                }
            } message: {
                Text(t.robinhoodKey != nil
                    ? "This trade came from Robinhood. Deleting it means Robinhood won't re-import the position."
                    : t.status == .open ? "Close it instead to keep its history." : "This can't be undone.")
            }
        } else {
            Text("This trade was removed.").foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.bg)
        }
    }

    @ViewBuilder
    private func reviewCard(_ t: Trade) -> some View {
        let mine = store.ledger.tradeReviews.filter { $0.tradeIds.contains(t.id) }
        if mine.isEmpty {
            Button {
                var d = ReviewDraft(tradeId: t.id)
                d.prefill(from: t)
                reviewing = .init(draft: d)
            } label: {
                Label("Review this trade", systemImage: "magnifyingglass")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(Theme.gold)
        } else {
            ForEach(mine) { r in
                NavigationLink { ReviewDetailView(reviewId: r.id) } label: { ReviewCard(review: r) }
                    .buttonStyle(.plain)
            }
        }
    }

    private func header(_ t: Trade, _ pb: Playbook?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(t.ticker).font(Theme.mono(28, weight: .semibold))
                Pill(text: t.status.rawValue, color: t.status == .open ? Theme.gold : t.status == .closed ? Theme.muted : Theme.olive)
                if t.robinhoodKey != nil { Pill(text: "Robinhood", color: Theme.olive) }
            }
            if let pb {
                HStack(spacing: 8) {
                    Pill(text: pb.type.label, color: pb.type.color)
                    Text(pb.name).font(Theme.serif(17)).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private func outcome(_ t: Trade) -> some View {
        Card {
            SectionLabel("Outcome")
            HStack(spacing: 16) {
                if let pl = Numbers.parse(t.pl) {
                    Text(Numbers.money(pl)).font(Theme.mono(24, weight: .semibold))
                        .foregroundStyle(pl >= 0 ? Theme.green : Theme.red)
                }
                if let r = t.r { Text(Numbers.signedR(r)).font(Theme.mono(17)).foregroundStyle(Theme.muted) }
                Spacer()
                GradeBadge(grade: t.grade)
            }
            row("Result", t.wl == "W" ? "Win" : t.wl == "L" ? "Loss" : "—")
            row("Matched playbook", t.matched == "yes" ? "Yes" : t.matched == "no" ? "Drifted" : "—")
            if !t.exitReason.isEmpty { row("Exit", t.exitReason.capitalized) }
            if !t.dd.isEmpty { row("Max drawdown", t.dd) }
            if !t.well.isEmpty { prose("Did well", t.well) }
            if !t.mistake.isEmpty { prose("Mistake", t.mistake) }
            if !t.lesson.isEmpty { prose("Lesson", t.lesson) }
            if !t.exitCheck.isEmpty {
                ForEach(t.exitCheck) { c in
                    Label(c.text, systemImage: c.done ? "checkmark.square" : "square")
                        .font(.subheadline).foregroundStyle(c.done ? Theme.green : Theme.dim)
                }
            }
        }
    }

    private func planCard(_ t: Trade, _ pb: Playbook?) -> some View {
        Card {
            SectionLabel(t.status == .planned ? "The plan" : "Position")
            if !t.entry.isEmpty { row("Entry", Dates.short(t.entry) + (t.status == .closed ? " → " + Dates.short(t.exit) : "")) }
            if !t.risk.isEmpty { row("Risk (1R)", t.risk) }
            if !t.structure.isEmpty { row("Structure", t.structure) }
            if !t.expiry.isEmpty { row("Expiry", t.expiry) }
            if !t.contracts.isEmpty { row("Contracts", t.contracts) }
            if !t.ev.isEmpty { row("EV", t.ev) }
            if !t.stop.isEmpty { prose("Stop", t.stop) }
            if !t.target.isEmpty { prose("Target", t.target) }
            if !t.timeExit.isEmpty { prose("Time exit", t.timeExit) }
        }
    }

    private func checklistCard(_ t: Trade) -> some View {
        Card {
            SectionLabel("Execution checklist")
            ForEach(Array(t.checklist.enumerated()), id: \.offset) { i, c in
                Button {
                    store.update { l in
                        guard var x = l.trade(id: t.id) else { return }
                        var list = x.checklist
                        list[i].done.toggle()
                        x.checklist = list
                        l.upsert(x)
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Label(c.text, systemImage: c.done ? "checkmark.square.fill" : "square")
                        .foregroundStyle(c.done ? Theme.green : Theme.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func logsCard(_ t: Trade) -> some View {
        Card {
            SectionLabel("Daily marks")
            ForEach(Array(t.logs.enumerated().reversed()), id: \.offset) { _, e in
                HStack(alignment: .top, spacing: 10) {
                    Text(Dates.short(e.date)).font(Theme.mono(12)).foregroundStyle(Theme.dim)
                        .frame(width: 52, alignment: .leading)
                    if let n = Numbers.parse(e.mark) {
                        Text(Numbers.money(n)).font(Theme.mono(13, weight: .semibold))
                            .foregroundStyle(n >= 0 ? Theme.green : Theme.red)
                    }
                    if !e.note.isEmpty { Text(e.note).font(.subheadline).foregroundStyle(Theme.text2) }
                    Spacer()
                    if e.isAuto { Pill(text: "RH", color: Theme.olive) }
                }
            }
            if t.status == .open {
                HStack(spacing: 8) {
                    TextField("Mark $", text: $mark)
                        .keyboardType(.numbersAndPunctuation)
                        .frame(width: 90)
                        .onChange(of: mark) { _, v in mark = Numbers.sanitize(v, signed: true) }
                    TextField("Note", text: $logNote)
                    Button("Add") {
                        let m = mark.trimmingCharacters(in: .whitespaces)
                        let n = logNote.trimmingCharacters(in: .whitespaces)
                        guard !m.isEmpty || !n.isEmpty else { return }
                        store.update { l in
                            guard var x = l.trade(id: t.id) else { return }
                            x.logs = x.logs + [TradeLog(date: Dates.iso(), mark: m, note: n)]
                            l.upsert(x)
                        }
                        mark = ""
                        logNote = ""
                    }
                    .font(Theme.mono(14, weight: .semibold))
                }
                .textFieldStyle(.roundedBorder)
            }
        }
    }

    private func actions(_ t: Trade) -> some View {
        VStack(spacing: 10) {
            switch t.status {
            case .planned:
                bigButton("Take it / edit plan", filled: true) { editing = true }
            case .open:
                bigButton("Close trade", filled: true) { closing = true }
                bigButton("Edit", filled: false) { editing = true }
            case .closed:
                bigButton("Edit close", filled: false) { closing = true }
            }
            Button("Delete", role: .destructive) { confirmDelete = true }
                .font(Theme.mono(13)).padding(.top, 6)
        }
    }

    private func bigButton(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title.uppercased())
                .font(Theme.mono(14, weight: .semibold))
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(filled ? Theme.gold : Theme.bg)
                .foregroundStyle(filled ? Theme.bg : Theme.text)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(filled ? Theme.gold : Theme.border2))
                .clipShape(RoundedRectangle(cornerRadius: 3))
        }
        .buttonStyle(.plain)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(Theme.dim)
            Spacer()
            Text(value).font(Theme.mono(14)).foregroundStyle(Theme.text2).multilineTextAlignment(.trailing)
        }
    }

    private func prose(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionLabel(label)
            Text(value).font(Theme.serif(16)).foregroundStyle(Theme.text2)
        }
    }
}

/// Close a position (or edit a closed trade's close): result, process grade,
/// whether it matched the playbook, and what to learn from it.
struct CloseTradeView: View {
    let tradeID: String
    @Environment(LedgerStore.self) private var store
    @Environment(CoachModel.self) private var coach
    @Environment(\.dismiss) private var dismiss

    @State private var exitDate = Date()
    @State private var wl = ""
    @State private var pl = ""
    @State private var rOverride = ""
    @State private var dd = ""
    @State private var matched = ""
    @State private var grade = ""
    @State private var reason = ""
    @State private var exitChecks: Set<Int> = []
    @State private var well = ""
    @State private var mistake = ""
    @State private var lesson = ""
    @State private var seeded = false

    private var trade: Trade? { store.ledger.trade(id: tradeID) }
    private var ready: Bool { !wl.isEmpty && !grade.isEmpty && !matched.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let t = trade {
                        let exitItems = trade.flatMap { store.ledger.playbook(id: $0.pbId) }?.exitChecklist ?? []
                        DatePicker("Exit date", selection: $exitDate, displayedComponents: .date)
                        SectionLabel("Result")
                        ChoiceRow(choices: [
                            Choice(value: "W", label: "WIN", color: Theme.green),
                            Choice(value: "L", label: "LOSS", color: Theme.red),
                        ], selection: $wl)
                        HStack(spacing: 12) {
                            LabeledField(label: "P&L $", placeholder: "+350", text: $pl, keyboard: .numbersAndPunctuation, axis: .horizontal)
                                .onChange(of: pl) { _, v in pl = Numbers.sanitize(v, signed: true) }
                            LabeledField(
                                label: "R",
                                placeholder: Numbers.rMultiple(pl: pl, risk: t.risk).map { String($0) } ?? "auto",
                                text: $rOverride, keyboard: .numbersAndPunctuation, axis: .horizontal
                            )
                            .onChange(of: rOverride) { _, v in rOverride = Numbers.sanitize(v, signed: true) }
                        }
                        LabeledField(label: "Max drawdown", placeholder: "-$120", text: $dd, axis: .horizontal)
                        SectionLabel("Did it match the playbook?")
                        ChoiceRow.yesNo($matched, yes: "✓ Yes", no: "✗ Drifted")
                        SectionLabel("Process grade")
                        ChoiceRow.grades($grade)
                        SectionLabel("Why did it close?")
                        ChoiceRow(choices: [
                            Choice(value: "target", label: "Target", color: Theme.green),
                            Choice(value: "stop", label: "Stop", color: Theme.red),
                            Choice(value: "time", label: "Time", color: Theme.gold),
                            Choice(value: "discretionary", label: "Discr.", color: Theme.orange),
                        ], selection: $reason)
                        if !exitItems.isEmpty {
                            SectionLabel("Exit checklist")
                            ForEach(Array(exitItems.enumerated()), id: \.offset) { i, line in
                                Toggle(line, isOn: Binding(
                                    get: { exitChecks.contains(i) },
                                    set: { if $0 { exitChecks.insert(i) } else { exitChecks.remove(i) } }
                                ))
                            }
                        }
                        LabeledField(label: "What I did well", text: $well)
                        LabeledField(label: "Mistake", text: $mistake)
                        LabeledField(label: "Lesson", text: $lesson)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.bg)
            .navigationTitle("Close \(trade?.ticker ?? "")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!ready)
                }
            }
            .onAppear(perform: seed)
        }
    }

    private func seed() {
        guard !seeded, let t = trade else { return }
        seeded = true
        let marks = t.logs.compactMap { Numbers.parse($0.mark) }
        if t.status == .closed {
            exitDate = Dates.date(t.exit) ?? Date()
            wl = t.wl
            pl = Numbers.parse(t.pl).map { JSONValue.number($0).text } ?? ""
            rOverride = t.r.map { JSONValue.number($0).text } ?? ""
            dd = t.dd
            matched = t.matched
            grade = t.grade
            reason = t.exitReason
            well = t.well
            mistake = t.mistake
            lesson = t.lesson
            for (i, c) in t.exitCheck.enumerated() where c.done { exitChecks.insert(i) }
        } else if let last = marks.last {
            // Start from the last daily mark, like the web's close form.
            pl = JSONValue.number(last).text
            if let worst = marks.min(), worst < 0 { dd = Numbers.money(worst) }
        }
    }

    private func save() {
        guard ready, var t = trade else { return }
        let r = Numbers.parse(rOverride) ?? Numbers.rMultiple(pl: pl, risk: t.risk)
        let items = store.ledger.playbook(id: t.pbId)?.exitChecklist ?? []
        t.status = .closed
        t.set("exit", Dates.iso(exitDate))
        t.set("wl", wl)
        t.set("pl", pl.trimmingCharacters(in: .whitespaces))
        t.set("r", r.map(JSONValue.number) ?? .null)
        t.set("dd", dd.trimmingCharacters(in: .whitespaces))
        t.set("matched", matched)
        t.set("grade", grade)
        t.set("exitReason", reason.isEmpty ? .null : .string(reason))
        t.set("exitCheck", items.enumerated().map { CheckItem(text: $1, done: exitChecks.contains($0)) }.asJSON)
        t.set("well", well.trimmingCharacters(in: .whitespacesAndNewlines))
        t.set("mistake", mistake.trimmingCharacters(in: .whitespacesAndNewlines))
        t.set("lesson", lesson.trimmingCharacters(in: .whitespacesAndNewlines))
        let firstClose = trade?.status != .closed
        store.update { $0.upsert(t) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if firstClose { pushDebrief(t) }
        dismiss()
    }

    /// The debrief the web pushes when a trade closes: against this setup's
    /// rules and history. Doesn't count against the free cap.
    private func pushDebrief(_ t: Trade) {
        let pbName = store.ledger.playbook(id: t.pbId)?.name ?? "none"
        var facts: [String: JSONValue] = [
            "outcome": .string(t.wl), "pl": .string(t.pl), "r": t.raw["r"] ?? .null,
            "maxDrawdown": .string(t.dd), "matchedPlaybook": .string(t.matched),
            "processGrade": .string(t.grade), "didWell": .string(t.well),
            "mistake": .string(t.mistake), "lesson": .string(t.lesson),
        ]
        facts["tradeLogs"] = .array(t.logs.map { l in
            l.isAuto && l.note.isEmpty ? ["date": .string(l.date), "mark": .string(l.mark)] : .object(l.raw)
        })
        let json = (try? JSONEncoder().encode(facts)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        coach.pushProactive(
            "I just closed \(t.ticker) (playbook: \(pbName)): \(json). Debrief it against this playbook's rules and my history with it: what I did right, what drifted, and one thing to change next time."
        )
    }
}
