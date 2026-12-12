import PlaybookKit
import SwiftUI

struct TradeRoute: Hashable {
    let id: String
}

struct TodayView: View {
    @Environment(LedgerStore.self) private var store
    @Environment(CoachModel.self) private var coach
    @State private var editingDate: String?
    @State private var noteText = ""

    private static let quotes = [
        "A losing trade you managed well is still a win.",
        "One minute of honesty beats an hour of charts.",
        "Grade the process, not the money.",
        "Did you trade your playbook — or your feelings?",
        "The journal is the edge.",
    ]

    var body: some View {
        NavigationStack {
            Screen(title: "Today") {
                let today = Dates.iso()
                let ledger = store.ledger
                header(ledger: ledger)
                morningRead(today: today)

                if let rec = ledger.reviews[today], rec.isLogged, editingDate == nil {
                    doneCard(rec)
                } else {
                    DailyReviewForm(date: editingDate ?? today, onDone: { editingDate = nil })
                        .id(editingDate ?? today)
                }

                openPositions(ledger.openTrades)
                notesCard(today: today, notes: ledger.notes)
                recentReviews(ledger.reviews, today: today)
            }
            .navigationDestination(for: TradeRoute.self) { TradeDetailView(tradeID: $0.id) }
            .task(id: coach.available) { await coach.refreshDailyRead(store: store) }
        }
    }

    /// The coach's morning read, once a day (cached in the ledger).
    @ViewBuilder
    private func morningRead(today: String) -> some View {
        if coach.available {
            Card {
                HStack {
                    SectionLabel("Coach · morning read")
                    Spacer()
                    if coach.dailyPending {
                        ProgressView().controlSize(.small)
                    } else {
                        Button {
                            Task { await coach.refreshDailyRead(store: store, force: true) }
                        } label: { Image(systemName: "arrow.clockwise") }
                            .accessibilityLabel("Refresh the morning read")
                    }
                }
                if let read = store.ledger.coachDaily, read.date == today {
                    Text(read.text).font(Theme.serif(17)).foregroundStyle(Theme.text2)
                } else if coach.dailyFailed {
                    Text("The coach couldn't load today's read. Tap refresh to try again.")
                        .font(.subheadline).foregroundStyle(Theme.dim)
                } else {
                    Text("Reading your ledger…").font(.subheadline).foregroundStyle(Theme.dim)
                }
            }
        }
    }

    private func header(ledger: Ledger) -> some View {
        let streak = Grades.streak(reviews: ledger.reviews)
        let quote = Self.quotes[Calendar.current.component(.day, from: Date()) % Self.quotes.count]
        return VStack(alignment: .leading, spacing: 8) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).month().day()).uppercased())
                .font(Theme.mono(12)).tracking(1.2).foregroundStyle(Theme.dim)
            HStack(alignment: .firstTextBaseline) {
                Text("\(streak)d").font(Theme.serif(34, weight: .medium)).foregroundStyle(Theme.gold)
                Text("streak").font(Theme.serif(17)).foregroundStyle(Theme.muted)
            }
            Text(quote).font(Theme.serif(16).italic()).foregroundStyle(Theme.muted)
        }
    }

    private func doneCard(_ r: DailyReview) -> some View {
        Card {
            HStack {
                SectionLabel("Today's review · logged")
                Spacer()
                Button("Edit") { editingDate = Dates.iso() }.font(Theme.mono(13))
            }
            HStack(spacing: 14) {
                GradeBadge(grade: r.grade)
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.meddle == "held" ? "Held, no meddling" : "Tinkered")
                        .foregroundStyle(r.meddle == "held" ? Theme.green : Theme.red)
                    Text(r.valid == "yes" ? "Positions still valid" : "A position is invalid")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                    if let reg = r.regime.flatMap(Regime.init(rawValue:)) {
                        Text(reg.label).font(.subheadline).foregroundStyle(Theme.muted)
                    }
                }
            }
            if !r.watching.isEmpty {
                Text("Watching: \(r.watching)").font(Theme.serif(16)).foregroundStyle(Theme.text2)
            }
        }
    }

    @ViewBuilder
    private func openPositions(_ open: [Trade]) -> some View {
        if !open.isEmpty {
            Card {
                SectionLabel("Open positions · \(open.count)")
                ForEach(open) { t in
                    NavigationLink(value: TradeRoute(id: t.id)) {
                        TradeRow(trade: t, playbook: store.ledger.playbook(id: t.pbId))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func notesCard(today: String, notes: [Note]) -> some View {
        let todays = notes.filter { $0.date == today }.sorted { $0.ts > $1.ts }
        return Card {
            SectionLabel("Journal")
            HStack(alignment: .bottom, spacing: 8) {
                TextField("What did you notice today?", text: $noteText, axis: .vertical)
                    .font(Theme.serif(17))
                    .lineLimit(1 ... 5)
                    .padding(10)
                    .background(Theme.bg)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.border, lineWidth: 1))
                Button {
                    let text = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    store.update { $0.notes = $0.notes + [Note.new(text: text)] }
                    noteText = ""
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
                }
                .disabled(noteText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ForEach(todays) { n in
                VStack(alignment: .leading, spacing: 2) {
                    Text(Date(timeIntervalSince1970: n.ts / 1000).formatted(date: .omitted, time: .shortened))
                        .font(Theme.mono(11)).foregroundStyle(Theme.dim)
                    Text(n.text).font(Theme.serif(16)).foregroundStyle(Theme.text2)
                }
            }
        }
    }

    @ViewBuilder
    private func recentReviews(_ reviews: [String: DailyReview], today: String) -> some View {
        let dates = reviews.keys.filter { reviews[$0]?.isLogged == true }.sorted(by: >).prefix(7)
        if !dates.isEmpty {
            Card {
                SectionLabel("Last \(dates.count) reviews")
                ForEach(Array(dates), id: \.self) { d in
                    let r = reviews[d]!
                    Button {
                        // Editing a past day is premium on the web; today's is free.
                        if d == today || store.premium { editingDate = d }
                    } label: {
                        HStack(spacing: 12) {
                            Text(Dates.short(d)).font(Theme.mono(13)).foregroundStyle(Theme.muted)
                                .frame(width: 56, alignment: .leading)
                            GradeBadge(grade: r.grade)
                            Text(r.meddle == "held" ? "held" : "tinkered")
                                .foregroundStyle(r.meddle == "held" ? Theme.green : Theme.red)
                            Spacer()
                            if !r.watching.isEmpty {
                                Text(r.watching).lineLimit(1).font(.footnote).foregroundStyle(Theme.dim)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// The daily log: positions valid? meddled? process grade, regime, watching.
struct DailyReviewForm: View {
    let date: String
    var onDone: () -> Void
    @Environment(LedgerStore.self) private var store
    @Environment(CoachModel.self) private var coach
    @State private var valid = ""
    @State private var meddle = ""
    @State private var grade = ""
    @State private var regime = ""
    @State private var watching = ""
    @State private var seeded = false

    var body: some View {
        let isToday = date == Dates.iso()
        // With nothing open there's nothing to invalidate (same as the web).
        let askValid = !store.ledger.openTrades.isEmpty || !isToday
        let validEff = valid.isEmpty ? (askValid ? "" : "yes") : valid
        let ready = !validEff.isEmpty && !meddle.isEmpty && !grade.isEmpty

        Card {
            HStack {
                SectionLabel(isToday ? "Daily review" : "Editing \(Dates.short(date))")
                Spacer()
                if !isToday { Button("Cancel", action: onDone).font(Theme.mono(13)) }
            }
            if askValid {
                Text("Are my open positions still valid?").font(Theme.serif(17))
                ChoiceRow.yesNo($valid)
            }
            Text("Did I meddle?").font(Theme.serif(17))
            ChoiceRow(choices: [
                Choice(value: "held", label: "Held", color: Theme.green),
                Choice(value: "tinkered", label: "Tinkered", color: Theme.red),
            ], selection: $meddle)
            Text("Process grade").font(Theme.serif(17))
            ChoiceRow.grades($grade)
            Text("Market regime").font(Theme.serif(17))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Regime.allCases) { r in
                        let on = regime == r.rawValue
                        Button(r.label) { regime = on ? "" : r.rawValue }
                            .font(Theme.mono(13))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(on ? Theme.gold : Theme.bg)
                            .foregroundStyle(on ? Theme.bg : Theme.muted)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(on ? Theme.gold : Theme.border))
                            .buttonStyle(.plain)
                    }
                }
            }
            LabeledField(label: "Watching tomorrow", placeholder: "Levels, setups, names", text: $watching)
            Button {
                store.update {
                    $0.saveDailyReview(
                        date: date, valid: validEff, meddle: meddle, grade: grade,
                        regime: Regime(rawValue: regime), watching: watching
                    )
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                // Same nudge as the web: only for today's own review, and only
                // when the process signal is bad.
                if isToday && (meddle == "tinkered" || grade == "D" || grade == "F") {
                    let w = watching.trimmingCharacters(in: .whitespacesAndNewlines)
                    coach.pushProactive(
                        "I just logged today's daily review: positions valid=\(validEff), meddle=\(meddle), process grade=\(grade)\(w.isEmpty ? "" : ", watching: \"\(w)\"")." +
                            " Call out the pattern this fits in my recent reviews and give me one concrete thing to hold myself to tomorrow."
                    )
                }
                onDone()
            } label: {
                Text("LOG THE DAY")
                    .font(Theme.mono(14, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(ready ? Theme.gold : Theme.border)
                    .foregroundStyle(ready ? Theme.bg : Theme.dim)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            .buttonStyle(.plain)
            .disabled(!ready)
        }
        .onAppear {
            guard !seeded else { return }
            seeded = true
            if let r = store.ledger.reviews[date] {
                valid = r.valid
                meddle = r.meddle
                grade = r.grade
                regime = r.regime ?? ""
                watching = r.watching
            }
        }
    }
}
