import Charts
import PlaybookKit
import SwiftUI

/// Trade reviews: the backlog of closed trades still owed a review, every
/// saved review, and the repeat offenders across them.
struct ReviewsView: View {
    @Environment(LedgerStore.self) private var store
    @State private var draft: EditorTarget?

    struct EditorTarget: Identifiable {
        let id = UUID()
        let draft: ReviewDraft
    }

    private var reviews: [TradeReview] { store.ledger.tradeReviews.sorted { $0.ts > $1.ts } }

    var body: some View {
        Screen(title: "Reviews") {
            let backlog = store.ledger.unreviewedClosed
            if !backlog.isEmpty {
                SectionLabel("To review · \(backlog.count)")
                ForEach(backlog) { t in
                    Card {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(t.ticker.isEmpty ? "—" : t.ticker).tickerStyle()
                                Text("Closed \(Dates.short(t.exit))").font(.caption).foregroundStyle(Theme.dim)
                            }
                            Spacer()
                            if !t.pl.isEmpty {
                                Text(t.pl).font(Theme.mono(13)).foregroundStyle(t.wl == "L" ? Theme.red : Theme.green)
                            }
                        }
                        HStack {
                            Button("Review") { open(newFor: t) }
                                .buttonStyle(.borderedProminent).tint(Theme.gold).foregroundStyle(Theme.bg)
                            Spacer()
                            Button("Hold out") {
                                store.update { $0.reviewSkips = $0.reviewSkips + [t.id] }
                            }
                            .font(Theme.mono(12)).tint(Theme.dim)
                        }
                    }
                }
            }

            repeats

            SectionLabel(reviews.isEmpty ? "No reviews yet" : "Reviews · \(reviews.count)")
            if reviews.isEmpty && backlog.isEmpty {
                Text("Close a trade, then review it here: pin where it went right or wrong, trace the cause, and feed the fix back into the playbook.")
                    .foregroundStyle(Theme.muted)
            }
            ForEach(reviews) { r in
                NavigationLink { ReviewDetailView(reviewId: r.id) } label: { ReviewCard(review: r) }
                    .buttonStyle(.plain)
            }

            let held = store.ledger.reviewSkips
            if !held.isEmpty {
                SectionLabel("Held out · \(held.count)")
                ForEach(held, id: \.self) { id in
                    HStack {
                        Text(store.ledger.trade(id: id)?.ticker ?? id).tickerStyle()
                        Spacer()
                        Button("Put back") { store.update { $0.reviewSkips = $0.reviewSkips.filter { $0 != id } } }
                            .font(Theme.mono(12)).tint(Theme.gold)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .sheet(item: $draft) { t in ReviewEditorView(draft: t.draft) }
    }

    @ViewBuilder
    private var repeats: some View {
        let mistakes = reviews.filter { $0.verdict == .mistake }
        let byRule = Dictionary(grouping: mistakes, by: \.rule)
            .map { (rule: $0.key, n: $0.value.count, cost: $0.value.reduce(0) { $0 + $1.cost }) }
            .filter { $0.n > 1 }
            .sorted { ($0.n, -$0.cost) > ($1.n, -$1.cost) }
        if !byRule.isEmpty {
            Card {
                SectionLabel("Repeats")
                ForEach(byRule, id: \.rule) { row in
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.rule).foregroundStyle(Theme.text2).lineLimit(2)
                        Spacer()
                        Text("×\(row.n)").font(Theme.mono(12)).foregroundStyle(Theme.orange)
                        if row.cost < 0 {
                            Text(Money.format(row.cost)).font(Theme.mono(12)).foregroundStyle(Theme.red)
                        }
                    }
                }
            }
        }
    }

    private func open(newFor t: Trade) {
        var d = ReviewDraft(tradeId: t.id)
        d.prefill(from: t)
        draft = EditorTarget(draft: d)
    }
}

enum Money {
    static func format(_ n: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: n)) ?? "\(Int(n))"
    }
}

struct ReviewCard: View {
    @Environment(LedgerStore.self) private var store
    let review: TradeReview

    var body: some View {
        Card {
            HStack {
                Pill(text: review.verdict == .clean ? "Clean" : "Mistake", color: review.verdict == .clean ? Theme.green : Theme.red)
                Text(review.tradeIds.compactMap { store.ledger.trade(id: $0)?.ticker }.joined(separator: " · "))
                    .tickerStyle()
                Spacer()
                if review.cost < 0 {
                    Text(Money.format(review.cost)).font(Theme.mono(12)).foregroundStyle(Theme.red)
                }
            }
            Text(review.rule).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text2)
            if !review.text.isEmpty {
                Text(review.text).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(3)
            }
            Text("\(Dates.short(review.from)) – \(Dates.short(review.to)) · \(review.pins.count) pin\(review.pins.count == 1 ? "" : "s")")
                .font(Theme.mono(11)).foregroundStyle(Theme.dim)
        }
    }
}

// MARK: - Detail

struct ReviewDetailView: View {
    @Environment(AuthManager.self) private var auth
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let reviewId: String
    @State private var data = ChartData()
    @State private var editing: ReviewsView.EditorTarget?
    @State private var confirmDelete = false

    var body: some View {
        Group {
            if let r = store.ledger.tradeReviews.first(where: { $0.id == reviewId }) {
                content(r)
            } else {
                Text("This review was deleted.").foregroundStyle(Theme.muted)
            }
        }
        .background(Theme.bg)
        .sheet(item: $editing) { t in ReviewEditorView(draft: t.draft) }
    }

    private func content(_ r: TradeReview) -> some View {
        let snap = ReviewSnapshot(review: r, ledger: store.ledger, series: data.series)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ReviewCard(review: r)
                if !snap.bars.isEmpty {
                    SnapshotChart(bars: snap.bars, pins: r.pins, marks: snap.marks, anchors: snap.anchors, onTap: nil)
                } else if data.loading {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
                if r.verdict == .mistake, r.whys.contains(where: { !$0.isEmpty }) {
                    Card {
                        SectionLabel("Five whys")
                        ForEach(Array(r.whys.enumerated()).filter { !$0.element.isEmpty }, id: \.offset) { i, w in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ReviewLogic.whyQuestion(r.whys, i)).font(.caption).foregroundStyle(Theme.dim)
                                Text(w).foregroundStyle(Theme.text2)
                            }
                        }
                    }
                }
                if !r.fix.isEmpty {
                    Card {
                        SectionLabel("Fix")
                        Text(r.fix).foregroundStyle(Theme.text2)
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Edit") { editing = .init(draft: ReviewDraft(review: r)) }
                    Button("Delete", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .confirmationDialog("Delete this review?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                store.update { $0.deleteReview(id: r.id) }
                dismiss()
            }
        } message: {
            Text("A fix or learning it added stays where it is.")
        }
        .task(id: snap.tickers) { await data.load(snap.tickers, client: auth.client) }
    }
}

/// What a review's frozen picture is drawn from.
struct ReviewSnapshot {
    let tickers: [String]
    let bars: [IndexBar]
    let marks: [String: String]
    let anchors: [String]

    init(review r: TradeReview, ledger: Ledger, series: [String: BarSeries]) {
        let full = ReviewSeries.bars(trade: ledger.trade(id: r.chartTradeId), source: r.source, ixId: r.sourceIxId, ledger: ledger, series: series)
        tickers = ReviewSeries.tickers(trade: ledger.trade(id: r.chartTradeId), source: r.source, ixId: r.sourceIxId, ledger: ledger)
        bars = full.filter { $0.d >= r.from && $0.d <= r.to }
        marks = ReviewSeries.marks(r.tradeIds.compactMap { ledger.trade(id: $0) }, dates: bars.map(\.d))
        anchors = (r.anchors ?? []).filter { $0 <= r.to }
    }
}

enum ReviewSeries {
    /// The symbol a trade's ticker field names ("NVDA 140C" → NVDA).
    static func symbol(_ t: Trade?) -> String? {
        guard let t else { return nil }
        let s = t.ticker.split(separator: " ").first.map { String($0).uppercased() } ?? ""
        return s.isEmpty ? nil : s
    }

    static func tickers(trade: Trade?, source: ReviewSource, ixId: String?, ledger: Ledger) -> [String] {
        if source == .index, let ix = ledger.indices.first(where: { $0.id == ixId }) { return ix.tickers }
        return symbol(trade).map { [$0] } ?? []
    }

    static func bars(trade: Trade?, source: ReviewSource, ixId: String?, ledger: Ledger, series: [String: BarSeries]) -> [IndexBar] {
        if source == .index, let ix = ledger.indices.first(where: { $0.id == ixId }) {
            return IndexEngine.build(ix, series: series)?.bars ?? []
        }
        guard let sym = symbol(trade), let s = series[sym] else { return [] }
        return s.bars.map { IndexBar(d: $0.d, o: $0.o, h: $0.h, l: $0.l, c: $0.c, v: $0.v, dv: $0.c * $0.v) }
    }

    /// IN / OUT markers, snapped onto sessions (a weekend entry draws on Monday).
    static func marks(_ trades: [Trade], dates: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for t in trades {
            let sp = ReviewLogic.span(t)
            if !sp.entry.isEmpty, let d = dates.first(where: { $0 >= sp.entry }) { out[d] = "IN" }
            if let e = sp.exit, let d = dates.last(where: { $0 <= e }) { out[d] = out[d] == "IN" ? "IN/OUT" : "OUT" }
        }
        return out
    }
}

// MARK: - Snapshot chart

struct SnapshotChart: View {
    let bars: [IndexBar]
    let pins: [String]
    let marks: [String: String]
    var anchors: [String] = []
    let onTap: ((String) -> Void)?

    var body: some View {
        let n = bars.count
        let w = max(2, 300 / CGFloat(max(n, 1)) * 0.65)
        let lo = bars.map(\.l).min() ?? 0, hi = bars.map(\.h).max() ?? 1
        let pad = max((hi - lo) * 0.12, 0.01)
        Chart {
            ForEach(Array(bars.enumerated()), id: \.offset) { i, b in
                let color = b.c >= b.o ? Theme.green : Theme.red
                if pins.contains(b.d) {
                    RectangleMark(x: .value("Bar", i), yStart: .value("Lo", lo - pad), yEnd: .value("Hi", hi + pad), width: .fixed(w + 6))
                        .foregroundStyle(Theme.gold.opacity(0.18))
                }
                RuleMark(x: .value("Bar", i), yStart: .value("Low", b.l), yEnd: .value("High", b.h))
                    .foregroundStyle(color)
                RectangleMark(x: .value("Bar", i), yStart: .value("Open", min(b.o, b.c)), yEnd: .value("Close", max(b.o, b.c) + 0.0001), width: .fixed(w))
                    .foregroundStyle(color)
                if let m = marks[b.d] {
                    PointMark(x: .value("Bar", i), y: .value("Mark", lo - pad * 0.6))
                        .symbol(.triangle).symbolSize(30)
                        .foregroundStyle(Theme.gold)
                        .annotation(position: .bottom, spacing: 2) {
                            Text(m).font(Theme.mono(8, weight: .bold)).foregroundStyle(Theme.gold)
                        }
                }
            }
            ForEach(Array(pins.compactMap { p in bars.firstIndex { $0.d == p } }.enumerated()), id: \.offset) { k, i in
                PointMark(x: .value("Bar", i), y: .value("Pin", hi + pad * 0.6))
                    .symbolSize(0)
                    .annotation(position: .overlay) {
                        Text("\(k + 1)")
                            .font(Theme.mono(9, weight: .bold)).foregroundStyle(Theme.bg)
                            .frame(width: 16, height: 16).background(Theme.gold, in: Circle())
                    }
            }
        }
        .chartXScale(domain: -0.5 ... Double(max(n, 1)) - 0.5)
        .chartYScale(domain: (lo - pad) ... (hi + pad))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisValueLabel {
                    if let x = v.as(Int.self), bars.indices.contains(x) {
                        Text(Dates.short(bars[x].d)).font(Theme.mono(9)).foregroundStyle(Theme.dim)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine().foregroundStyle(Theme.border)
                AxisValueLabel {
                    if let y = v.as(Double.self) { Text(String(format: "%.1f", y)).font(Theme.mono(9)).foregroundStyle(Theme.dim) }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { loc in
                        guard let onTap, let plot = proxy.plotFrame,
                              let v: Double = proxy.value(atX: loc.x - geo[plot].origin.x) else { return }
                        let i = min(max(Int(v.rounded()), 0), n - 1)
                        if bars.indices.contains(i) {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onTap(bars[i].d)
                        }
                    }
            }
        }
        .frame(height: 240)
        .padding(12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Editor

struct ReviewEditorView: View {
    @Environment(AuthManager.self) private var auth
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var draft: ReviewDraft
    @State private var data = ChartData()
    @State private var confirmDiscard = false
    @State private var userPickedSource = false
    private let original: ReviewDraft

    init(draft: ReviewDraft) {
        _draft = State(initialValue: draft)
        original = draft
    }

    private var ledger: Ledger { store.ledger }
    private var chartTrade: Trade? { ledger.trade(id: draft.chartTradeId) }
    private var playbook: Playbook? { ledger.playbook(id: chartTrade?.pbId) }
    private var trades: [Trade] { draft.tradeIds.compactMap { ledger.trade(id: $0) } }

    /// Everything the chart and the cost need: the displayed series plus each trade's own symbol.
    private var neededTickers: [String] {
        var t = ReviewSeries.tickers(trade: chartTrade, source: draft.source, ixId: draft.sourceIxId, ledger: ledger)
        for tr in trades { if let s = ReviewSeries.symbol(tr), !t.contains(s) { t.append(s) } }
        return t
    }

    private var fullBars: [IndexBar] {
        ReviewSeries.bars(trade: chartTrade, source: draft.source, ixId: draft.sourceIxId, ledger: ledger, series: data.series)
    }

    private var cost: Double {
        ReviewLogic.cost(pins: draft.pins, trades: trades) { t in
            ReviewSeries.symbol(t).flatMap { data.series[$0]?.bars } ?? []
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    tradesSection
                    verdictSection
                    chartSection
                    writeUpSection
                    if draft.verdict == .mistake { whysSection }
                    if draft.verdict != nil { fixSection }
                    if let b = draft.blocker {
                        Text(b).font(.footnote).foregroundStyle(Theme.orange)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.bg)
            .navigationTitle(draft.editOf == nil ? "Review \(chartTrade?.ticker ?? "")" : "Edit review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if draft != original { confirmDiscard = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(draft.blocker != nil)
                }
            }
            .confirmationDialog("Discard this review?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
            }
            .interactiveDismissDisabled(draft != original)
            .onAppear { pickSource(hasBars: true) }
            .task(id: neededTickers) {
                await data.load(neededTickers, client: auth.client)
                // The traded symbol came back empty (a basket name, a typo, an
                // option code): fall back to a basket named like it, as the web does.
                if data.error == nil, let sym = ReviewSeries.symbol(chartTrade), data.series[sym] == nil {
                    pickSource(hasBars: false)
                }
            }
            .onChange(of: fullBars.count) { _, _ in reframe() }
            .onChange(of: draft.pad) { _, _ in reframe(force: true) }
        }
    }

    // MARK: sections

    private var tradesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Trades")
            let candidates = ledger.closedTrades.filter { t in
                draft.tradeIds.contains(t.id) || !ledger.tradeReviews.contains { $0.tradeIds.contains(t.id) && $0.id != draft.editOf?.id }
            }.prefix(30)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(candidates)) { t in
                        let on = draft.tradeIds.contains(t.id)
                        Button {
                            if on {
                                guard draft.tradeIds.count > 1 else { return }
                                draft.tradeIds.removeAll { $0 == t.id }
                                if draft.chartTradeId == t.id { draft.chartTradeId = draft.tradeIds[0] }
                            } else {
                                draft.tradeIds.append(t.id)
                            }
                            reframe(force: true)
                        } label: {
                            Text(t.ticker.isEmpty ? "—" : t.ticker)
                                .font(Theme.mono(12, weight: .semibold))
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .foregroundStyle(on ? Theme.bg : Theme.text2)
                                .background(on ? Theme.gold : Theme.panel, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Text("Tick every trade the same lapse happened on.").font(.caption).foregroundStyle(Theme.dim)
        }
    }

    private var verdictSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("How did it go?")
            HStack(spacing: 8) {
                verdictButton(.clean, "Clean", "Traded to plan", Theme.green)
                verdictButton(.mistake, "Mistake", "Something broke", Theme.red)
            }
        }
    }

    private func verdictButton(_ v: Verdict, _ title: String, _ sub: String, _ color: Color) -> some View {
        let on = draft.verdict == v
        return Button { draft.verdict = v } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(sub).font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .foregroundStyle(on ? Theme.bg : color)
            .background(on ? color : Theme.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(color.opacity(0.5)))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var chartSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel("Pin the moment")
                Spacer()
                if !ledger.indices.isEmpty {
                    Menu {
                        if !ReviewLogic.tickerIsBasket(chartTrade?.ticker ?? "", indices: ledger.indices) {
                            Button("\(ReviewSeries.symbol(chartTrade) ?? "Traded symbol") (traded)") {
                                choose(.symbol, nil)
                            }
                        }
                        ForEach(ledger.indices) { ix in
                            Button(ix.name) { choose(.index, ix.id) }
                        }
                    } label: {
                        Text(sourceLabel).font(Theme.mono(11)).foregroundStyle(Theme.gold)
                    }
                }
            }
            Picker("Window", selection: $draft.pad) {
                ForEach(ReviewLogic.padOptions, id: \.pad) { Text($0.label).tag($0.pad) }
            }
            .pickerStyle(.segmented)
            let visible = fullBars.filter { $0.d >= draft.from && $0.d <= draft.to }
            if !visible.isEmpty {
                SnapshotChart(bars: visible, pins: draft.pins, marks: ReviewSeries.marks(trades, dates: visible.map(\.d))) { d in
                    draft.togglePin(d)
                }
                HStack {
                    Text(draft.pins.isEmpty ? "Tap a bar to pin it." : "\(draft.pins.count) pinned · tap again to unpin")
                        .font(.caption).foregroundStyle(Theme.dim)
                    Spacer()
                    if draft.verdict == .mistake, cost < 0 {
                        Text("Cost vs stop \(Money.format(cost))").font(Theme.mono(11)).foregroundStyle(Theme.red)
                    }
                }
            } else if data.loading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            } else {
                Card {
                    Text(data.error ?? (ledger.indices.isEmpty || draft.source == .index
                        ? "No price history for \(sourceLabel) around this trade."
                        : "No price history for \(sourceLabel). If it's one of your baskets, pick it above and the app will remember."))
                        .foregroundStyle(Theme.muted)
                    Toggle("Describe it in words instead", isOn: $draft.noChart).tint(Theme.gold)
                }
            }
        }
    }

    private var sourceLabel: String {
        if draft.source == .index, let ix = ledger.indices.first(where: { $0.id == draft.sourceIxId }) { return ix.name }
        return ReviewSeries.symbol(chartTrade) ?? "symbol"
    }

    private var writeUpSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("What happened")
            editor($draft.text, placeholder: draft.verdict == .clean ? "What did you do right?" : "What went wrong, at the pinned bars?")
            Menu {
                if draft.verdict == .clean { Button(TradeReview.tradedToPlan) { draft.rule = TradeReview.tradedToPlan } }
                ForEach(ReviewLogic.ruleGroups(playbook), id: \.label) { g in
                    Section(g.label) {
                        ForEach(g.rules, id: \.self) { r in Button(r) { draft.rule = r } }
                    }
                }
                Button(TradeReview.notInPlaybook) { draft.rule = TradeReview.notInPlaybook }
            } label: {
                HStack {
                    Text(draft.verdict == .clean ? "Rule kept" : "Rule broken").font(.caption).foregroundStyle(Theme.dim)
                    Spacer()
                    Text(draft.rule ?? (draft.verdict == .clean ? TradeReview.tradedToPlan : "Choose…"))
                        .foregroundStyle(Theme.gold).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(Theme.dim)
                }
                .padding(12)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private var whysSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Five whys")
            ForEach(0 ..< TradeReview.whyCount, id: \.self) { i in
                let locked = ReviewLogic.whyLocked(draft.whys, i)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(i + 1). \(ReviewLogic.whyQuestion(draft.whys, i))")
                        .font(.caption).foregroundStyle(locked ? Theme.dim.opacity(0.5) : Theme.muted)
                    TextField("Because…", text: $draft.whys[i], axis: .vertical)
                        .disabled(locked)
                        .padding(10)
                        .background(Theme.panel.opacity(locked ? 0.4 : 1), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private var fixSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(draft.verdict == .clean ? "Worth keeping" : "The fix")
            editor($draft.fix, placeholder: "One rule that would have prevented it")
            if playbook != nil {
                Toggle("Add the fix to \(playbook?.name ?? "the playbook")'s checklist", isOn: $draft.addRule)
                    .tint(Theme.gold)
                    .disabled(draft.fix.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if draft.verdict == .mistake {
                Toggle("Promote the root cause to Learnings", isOn: $draft.promote)
                    .tint(Theme.gold)
                    .disabled(ReviewLogic.rootCause(draft.whys).isEmpty)
            }
        }
        .foregroundStyle(Theme.text2)
    }

    private func editor(_ text: Binding<String>, placeholder: String) -> some View {
        TextField(placeholder, text: Binding(
            get: { text.wrappedValue },
            set: { text.wrappedValue = String($0.prefix(TradeReview.maxText)) }
        ), axis: .vertical)
            .lineLimit(3 ... 8)
            .padding(12)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: actions

    /// A new review starts on the series the web would pick. Runs again once
    /// we know the traded symbol has no bars, but never overrides a choice
    /// the user made in this editor or a review being edited.
    private func pickSource(hasBars: Bool) {
        guard draft.editOf == nil, !userPickedSource, draft.source == .symbol, let t = chartTrade else { return }
        let src = ReviewLogic.defaultSource(ticker: t.ticker, indices: ledger.indices,
                                            remembered: ledger.chartSettings.sourceMap, hasBars: hasBars)
        guard src.source == .index else { return }
        draft.source = .index
        draft.sourceIxId = src.ixId
        reframe(force: true)
    }

    /// Switch the chart's series, remember it for this ticker, and reframe.
    private func choose(_ source: ReviewSource, _ ixId: String?) {
        userPickedSource = true
        draft.source = source
        draft.sourceIxId = ixId
        if let t = chartTrade {
            store.update { l in
                var s = l.chartSettings
                s.sourceMap = ReviewLogic.rememberSource(s.sourceMap, ticker: t.ticker, ixId: source == .index ? ixId : nil)
                l.chartSettings = s
            }
        }
        reframe(force: true)
    }

    /// Frame the window around the selected trades once bars arrive (or the
    /// padding / trades change). An edit keeps its frozen window until asked.
    private func reframe(force: Bool = false) {
        let dates = fullBars.map(\.d)
        guard !dates.isEmpty else { return }
        if !force, !draft.from.isEmpty, !draft.to.isEmpty { return }
        let w = ReviewLogic.window(dates, trades: trades, pad: draft.pad)
        draft.from = w.from
        draft.to = w.to
        draft.pins = draft.pins.filter { $0 >= w.from && $0 <= w.to }
    }

    private func save() {
        let s = ledger.chartSettings
        var inds: [String: JSONValue] = [:]
        for (k, v) in s.inds { inds[k] = .object(["on": .bool(v.on), "p": .number(Double(v.p))]) }
        let anchors = draft.source == .index ? (s.anchors[draft.sourceIxId ?? ""] ?? []).filter { $0 <= draft.to }.sorted() : []
        let d = draft
        let c = cost
        store.update { $0.saveReview(d, cost: c, anchors: anchors, inds: .object(inds)) }
        dismiss()
    }
}
