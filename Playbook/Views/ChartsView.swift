import Charts
import PlaybookKit
import SwiftUI

/// The Charts tab: custom index baskets drawn as candles with the web app's
/// indicators, AVWAP anchors and daily support / resistance readings.
@MainActor
@Observable
final class ChartData {
    var series: [String: BarSeries] = [:]
    var loading = false
    var error: String?
    private var fetched: Set<String> = []

    func load(_ tickers: [String], client: APIClient) async {
        let need = tickers.filter { !fetched.contains($0) }
        guard !need.isEmpty else { return }
        if Demo.isOn {
            for t in need { series[t] = Demo.bars(t) }
            fetched.formUnion(need)
            return
        }
        loading = true
        defer { loading = false }
        do {
            let res = try await client.bars(symbols: need, limit: ChartSettings.fetchBars)
            if !res.ok, res.series.isEmpty {
                error = res.error == "market-data-unavailable" ? "Market data is unavailable right now." : "Couldn't load prices."
                return
            }
            error = nil
            for (k, v) in res.series { series[k] = v }
            fetched.formUnion(need)
        } catch {
            self.error = "Couldn't load prices. Pull to retry."
        }
    }

    func retry() { fetched.removeAll() }
}

struct ChartsView: View {
    @Environment(AuthManager.self) private var auth
    @Environment(LedgerStore.self) private var store
    @State private var data = ChartData()
    @State private var editing: IndexDef?
    @State private var selected: Int?
    @State private var customPrice = ""

    private var indices: [IndexDef] { store.ledger.indices }
    private var settings: ChartSettings { store.ledger.chartSettings }
    private var current: IndexDef? {
        indices.first { $0.id == settings.chartId } ?? indices.first
    }

    var body: some View {
        NavigationStack {
            Screen(title: "Charts") {
                if indices.isEmpty {
                    emptyState
                } else if let ix = current {
                    picker(ix)
                    controls
                    chartSection(ix)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { editing = IndexDef(name: "", members: [IndexMember(t: "")]) } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New index")
                }
            }
            .sheet(item: $editing) { def in
                IndexEditorView(def: def, isNew: !indices.contains { $0.id == def.id })
            }
            .task(id: current?.tickers) {
                if let ix = current { await data.load(ix.tickers, client: auth.client) }
            }
            .refreshable {
                data.retry()
                if let ix = current { await data.load(ix.tickers, client: auth.client) }
            }
        }
    }

    private var emptyState: some View {
        Card {
            Text("Chart a basket")
                .font(Theme.serif(20, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text("An index collapses a few tickers into one instrument, chained off 100. Add one ticker to chart a single stock.")
                .foregroundStyle(Theme.muted)
            Button("Create an index") { editing = IndexDef(name: "", members: [IndexMember(t: "")]) }
                .buttonStyle(.borderedProminent)
                .tint(Theme.gold)
                .foregroundStyle(Theme.bg)
        }
    }

    // MARK: header

    private func picker(_ ix: IndexDef) -> some View {
        HStack {
            Menu {
                ForEach(indices) { d in
                    Button {
                        selected = nil
                        store.update { $0.chartSettings.chartId = d.id }
                    } label: {
                        if d.id == ix.id { Label(d.name.isEmpty ? "Untitled" : d.name, systemImage: "checkmark") }
                        else { Text(d.name.isEmpty ? "Untitled" : d.name) }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(ix.name.isEmpty ? "Untitled" : ix.name)
                        .font(Theme.serif(22, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Image(systemName: "chevron.down").font(.caption).foregroundStyle(Theme.dim)
                }
            }
            Spacer()
            Button("Edit") { editing = ix }
                .font(Theme.mono(12))
                .tint(Theme.gold)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Picker("Range", selection: Binding(
                    get: { settings.range },
                    set: { r in store.update { $0.chartSettings.range = r } }
                )) {
                    ForEach(ChartSettings.ranges, id: \.val) { Text($0.val).tag($0.val) }
                }
                .pickerStyle(.segmented)
                Picker("Timeframe", selection: Binding(
                    get: { settings.tf },
                    set: { tf in selected = nil; store.update { $0.chartSettings.tf = tf } }
                )) {
                    Text("D").tag(ChartTimeframe.D)
                    Text("W").tag(ChartTimeframe.W)
                }
                .pickerStyle(.segmented)
                .frame(width: 80)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(IndicatorStyle.all, id: \.key) { ind in
                        indicatorChip(ind)
                    }
                }
            }
        }
    }

    private func indicatorChip(_ ind: IndicatorStyle) -> some View {
        let s = settings.indicator(ind.key)
        return Menu {
            Button(s.on ? "Hide" : "Show") {
                store.update { $0.chartSettings.inds[ind.key] = IndicatorSetting(on: !s.on, p: s.p) }
            }
            if ind.hasPeriod {
                Menu("Period") {
                    ForEach(ind.periods, id: \.self) { p in
                        Button {
                            store.update { $0.chartSettings.inds[ind.key] = IndicatorSetting(on: true, p: p) }
                        } label: {
                            if p == s.p { Label("\(p)", systemImage: "checkmark") } else { Text("\(p)") }
                        }
                    }
                }
            }
        } label: {
            Text(ind.hasPeriod ? "\(ind.label) \(s.p)" : ind.label)
                .font(Theme.mono(11, weight: .semibold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .foregroundStyle(s.on ? Theme.bg : ind.color)
                .background(s.on ? ind.color : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(ind.color.opacity(0.6), lineWidth: 1))
        } primaryAction: {
            store.update { $0.chartSettings.inds[ind.key] = IndicatorSetting(on: !s.on, p: s.p) }
        }
    }

    // MARK: chart

    @ViewBuilder
    private func chartSection(_ ix: IndexDef) -> some View {
        if let built = IndexEngine.build(ix, series: data.series) {
            let model = ChartModel(built: built, settings: settings, ledger: store.ledger, key: ix.srKey, ixId: ix.id)
            CandleChart(model: model, selected: $selected)
            if settings.indicator("rsi").on { RSIChart(model: model, selected: selected) }
            if settings.indicator("macd").on { MACDChart(model: model, selected: selected) }
            if let i = selected, model.bars.indices.contains(i) {
                barCard(model, i, ix)
            } else {
                Text("Drag across the chart to read a bar, anchor an AVWAP or record support and resistance.")
                    .font(.footnote).foregroundStyle(Theme.dim)
            }
            levelsHistory(ix)
            members(built, ix)
        } else if data.loading {
            ProgressView().frame(maxWidth: .infinity, minHeight: 240)
        } else if let err = data.error {
            Card { Text(err).foregroundStyle(Theme.muted) }
        } else if ix.tickers.isEmpty {
            Card { Text("Add a ticker to this index to chart it.").foregroundStyle(Theme.muted) }
        } else {
            Card { Text("Not enough shared price history to chart this basket yet.").foregroundStyle(Theme.muted) }
        }
    }

    private func barCard(_ m: ChartModel, _ i: Int, _ ix: IndexDef) -> some View {
        let b = m.bars[i]
        let sr = store.ledger.sr(date: b.d, key: ix.srKey)
        let anchors = settings.anchors[ix.id] ?? []
        let anchored = anchors.contains(b.d)
        return Card {
            HStack {
                Text(Dates.short(b.d)).font(Theme.mono(13, weight: .semibold)).foregroundStyle(Theme.text)
                Spacer()
                let chg = i > 0 ? b.c / m.bars[i - 1].c - 1 : 0
                Text(String(format: "%+.2f%%", chg * 100))
                    .font(Theme.mono(13)).foregroundStyle(chg >= 0 ? Theme.green : Theme.red)
            }
            HStack {
                ForEach([("O", b.o), ("H", b.h), ("L", b.l), ("C", b.c)], id: \.0) { k, v in
                    VStack(alignment: .leading) {
                        Text(k).font(Theme.mono(10)).foregroundStyle(Theme.dim)
                        Text(String(format: "%.2f", v)).font(Theme.mono(12)).foregroundStyle(Theme.text2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Divider().overlay(Theme.border)
            Button {
                store.update { l in
                    var s = l.chartSettings
                    var list = s.anchors[ix.id] ?? []
                    if anchored { list.removeAll { $0 == b.d } } else { list.append(b.d) }
                    s.anchors[ix.id] = list.isEmpty ? nil : list
                    l.chartSettings = s
                }
            } label: {
                Label(anchored ? "Remove AVWAP anchor" : "Anchor AVWAP here", systemImage: "scope")
            }
            .disabled(!anchored && anchors.count >= ChartSettings.maxAnchors)
            .tint(Theme.gold)

            SectionLabel("Levels on \(Dates.short(b.d))")
            HStack(spacing: 8) {
                srButton("Support", price: b.l, side: .support, current: sr.support, date: b.d, key: ix.srKey)
                srButton("Resistance", price: b.h, side: .resistance, current: sr.resistance, date: b.d, key: ix.srKey)
            }
            HStack {
                TextField("Custom price", text: $customPrice)
                    .keyboardType(.decimalPad)
                    .font(Theme.mono(13))
                    .padding(8)
                    .background(Theme.bg, in: RoundedRectangle(cornerRadius: 6))
                Button("Set") {
                    guard let p = Double(customPrice.replacingOccurrences(of: ",", with: ".")), p.isFinite else { return }
                    let side = Levels.side(for: p, bar: b)
                    store.update { $0.setSr(date: b.d, key: ix.srKey, side: side, price: p) }
                    customPrice = ""
                }
                .disabled(Double(customPrice.replacingOccurrences(of: ",", with: ".")) == nil)
                .tint(Theme.gold)
            }
            Text("A custom price goes to support if it's below the bar, resistance if above.")
                .font(.caption).foregroundStyle(Theme.dim)
        }
    }

    private func srButton(_ title: String, price: Double, side: SrSide, current: Double?, date: String, key: String) -> some View {
        let color = side == .support ? Theme.green : Theme.red
        return Button {
            store.update { $0.setSr(date: date, key: key, side: side, price: current == nil ? price : nil) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(current == nil ? "Set \(title.lowercased())" : "Clear \(title.lowercased())")
                    .font(Theme.mono(11, weight: .semibold))
                Text(String(format: "%.2f", current ?? price)).font(Theme.mono(13))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .foregroundStyle(current == nil ? color : Theme.bg)
            .background(current == nil ? Color.clear : color, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.6)))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func levelsHistory(_ ix: IndexDef) -> some View {
        let all = store.ledger.srHistory(key: ix.srKey)
        if !all.isEmpty {
            Card {
                SectionLabel("Every reading · \(all.count) day\(all.count == 1 ? "" : "s")")
                ForEach(all.prefix(12), id: \.date) { e in
                    HStack {
                        Text(Dates.short(e.date)).font(Theme.mono(12)).foregroundStyle(Theme.dim)
                        Spacer()
                        if let r = e.point.resistance {
                            Text("R \(String(format: "%.2f", r))").font(Theme.mono(12)).foregroundStyle(Theme.red)
                        }
                        if let s = e.point.support {
                            Text("S \(String(format: "%.2f", s))").font(Theme.mono(12)).foregroundStyle(Theme.green)
                        }
                    }
                }
            }
        }
    }

    private func members(_ built: BuiltIndex, _ ix: IndexDef) -> some View {
        Card {
            SectionLabel("\(ix.weighting.label) · \(built.tickers.count) member\(built.tickers.count == 1 ? "" : "s")")
            ForEach(built.tickers.sorted { (built.memberReturns[$0] ?? 0) > (built.memberReturns[$1] ?? 0) }, id: \.self) { t in
                HStack {
                    Text(t).tickerStyle()
                    Spacer()
                    Text(String(format: "%.0f%%", (built.avgWeights[t] ?? 0) * 100))
                        .font(Theme.mono(12)).foregroundStyle(Theme.dim)
                    let r = built.memberReturns[t] ?? 0
                    Text(String(format: "%+.1f%%", r * 100))
                        .font(Theme.mono(12)).foregroundStyle(r >= 0 ? Theme.green : Theme.red)
                        .frame(width: 70, alignment: .trailing)
                }
            }
            if !built.missing.isEmpty {
                Text("No data for \(built.missing.joined(separator: ", ")).")
                    .font(.caption).foregroundStyle(Theme.orange)
            }
        }
    }
}

// MARK: - Chart model

struct IndicatorStyle {
    let key: String
    let label: String
    let color: Color
    let hasPeriod: Bool
    var periods: [Int] = []

    static let all: [IndicatorStyle] = [
        .init(key: "sma1", label: "SMA", color: Theme.gold, hasPeriod: true, periods: [10, 20, 50, 100, 200]),
        .init(key: "sma2", label: "SMA", color: Theme.olive, hasPeriod: true, periods: [20, 50, 100, 150, 200]),
        .init(key: "ema", label: "EMA", color: Color(hex: 0x7FA6C9), hasPeriod: true, periods: [8, 9, 12, 21, 26, 50]),
        .init(key: "vwap", label: "VWAP", color: Color(hex: 0xA48BC9), hasPeriod: false),
        .init(key: "bb", label: "BANDS", color: Color(hex: 0x8C95A3), hasPeriod: true, periods: [10, 20, 50]),
        .init(key: "rsi", label: "RSI", color: Theme.orange, hasPeriod: true, periods: [7, 9, 14, 21]),
        .init(key: "macd", label: "MACD", color: Theme.red, hasPeriod: false),
    ]

    static func color(_ key: String) -> Color { all.first { $0.key == key }?.color ?? Theme.gold }
}

struct LinePoint: Identifiable {
    let x: Int
    let y: Double
    var id: Int { x }
}

struct BandPoint: Identifiable {
    let x: Int
    let u: Double
    let l: Double
    var id: Int { x }
}

struct Overlay: Identifiable {
    let id: String
    let color: Color
    let points: [LinePoint]
    var dashed = false
}

/// Everything the charts draw, computed once from the full series and then
/// cut to the visible window so long overlays are already warmed up.
struct ChartModel {
    let bars: [IndexBar]
    let overlays: [Overlay]
    let band: [BandPoint]
    let rsi: [LinePoint]
    let macd: (m: [LinePoint], sig: [LinePoint], hist: [LinePoint])
    let support: [LinePoint]
    let resistance: [LinePoint]
    let volRank: [Double]
    let volWidth: Bool
    let volBright: Bool

    init(built: BuiltIndex, settings: ChartSettings, ledger: Ledger, key: String, ixId: String) {
        let full = settings.tf == .W ? IndexEngine.weekly(built.bars) : built.bars
        let want = settings.tf == .W ? max(4, settings.rangeBars / 5) : settings.rangeBars
        let start = max(0, full.count - want)
        bars = Array(full[start...])
        volWidth = settings.volWidth
        volBright = settings.volBright
        let closes = full.map(\.c)

        func cut(_ arr: [Double?]) -> [LinePoint] {
            arr.enumerated().compactMap { i, v in
                guard i >= start, let v, v.isFinite else { return nil }
                return LinePoint(x: i - start, y: v)
            }
        }

        var ov: [Overlay] = []
        for k in ["sma1", "sma2"] where settings.indicator(k).on && settings.indicator(k).p > 0 {
            ov.append(Overlay(id: k, color: IndicatorStyle.color(k), points: cut(Indicators.sma(closes, settings.indicator(k).p))))
        }
        if settings.indicator("ema").on, settings.indicator("ema").p > 0 {
            ov.append(Overlay(id: "ema", color: IndicatorStyle.color("ema"), points: cut(Indicators.ema(closes, settings.indicator("ema").p))))
        }
        if settings.indicator("vwap").on {
            ov.append(Overlay(id: "vwap", color: IndicatorStyle.color("vwap"), points: cut(Indicators.vwap(full, from: start))))
        }
        let anchorColors = [Color(hex: 0xA48BC9), Color(hex: 0xE3A76F), Color(hex: 0x6FBFA8)]
        for (n, a) in (settings.anchors[ixId] ?? []).enumerated() {
            let i = Indicators.anchorIndex(full.map(\.d), a)
            if i >= 0 {
                ov.append(Overlay(id: "avwap-\(a)", color: anchorColors[n % 3], points: cut(Indicators.vwap(full, from: i)), dashed: true))
            }
        }
        overlays = ov

        if settings.indicator("bb").on, settings.indicator("bb").p > 1 {
            band = Indicators.bollinger(closes, settings.indicator("bb").p).enumerated().compactMap { i, b in
                guard i >= start, let b else { return nil }
                return BandPoint(x: i - start, u: b.u, l: b.l)
            }
        } else { band = [] }

        let rp = settings.indicator("rsi").p
        rsi = rp > 0 ? cut(Indicators.rsi(closes, rp)) : []
        let md = Indicators.macd(closes)
        macd = (cut(md.m), cut(md.sig), cut(md.hist))

        var sup: [LinePoint] = [], res: [LinePoint] = []
        for (i, b) in bars.enumerated() {
            let p = ledger.sr(date: b.d, key: key)
            if let s = p.support { sup.append(LinePoint(x: i, y: s)) }
            if let r = p.resistance { res.append(LinePoint(x: i, y: r)) }
        }
        support = sup
        resistance = res

        let sortedVol = bars.map(\.v).sorted()
        volRank = bars.map { b in
            guard sortedVol.count > 1, let idx = sortedVol.firstIndex(of: b.v) else { return 0.5 }
            return Double(idx) / Double(sortedVol.count - 1)
        }
    }

    var yDomain: ClosedRange<Double> {
        var lo = bars.map(\.l).min() ?? 0, hi = bars.map(\.h).max() ?? 1
        for p in support + resistance { lo = min(lo, p.y); hi = max(hi, p.y) }
        let pad = max((hi - lo) * 0.06, 0.01)
        return (lo - pad) ... (hi + pad)
    }

    func label(_ x: Int) -> String {
        bars.indices.contains(x) ? Dates.short(bars[x].d) : ""
    }
}

// MARK: - Charts

private struct CandleChart: View {
    let model: ChartModel
    @Binding var selected: Int?

    var body: some View {
        let n = model.bars.count
        let barWidth = max(1, 330 / CGFloat(max(n, 1)))
        Chart {
            ForEach(model.band) { b in
                AreaMark(x: .value("Bar", b.x), yStart: .value("Lower", b.l), yEnd: .value("Upper", b.u))
                    .foregroundStyle(Color(hex: 0x8C95A3).opacity(0.12))
            }
            ForEach(Array(model.bars.enumerated()), id: \.offset) { i, b in
                let up = b.c >= b.o
                let color = up ? Theme.green : Theme.red
                let bright = model.volBright ? 0.45 + 0.55 * model.volRank[i] : 1
                RuleMark(x: .value("Bar", i), yStart: .value("Low", b.l), yEnd: .value("High", b.h))
                    .foregroundStyle(color.opacity(bright))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                RectangleMark(
                    x: .value("Bar", i),
                    yStart: .value("Open", min(b.o, b.c)),
                    yEnd: .value("Close", max(b.o, b.c) == min(b.o, b.c) ? max(b.o, b.c) + 0.0001 : max(b.o, b.c)),
                    width: .fixed(barWidth * (model.volWidth ? 0.45 + 0.4 * model.volRank[i] : 0.7))
                )
                .foregroundStyle(color.opacity(bright))
            }
            ForEach(model.overlays) { o in
                ForEach(o.points) { p in
                    LineMark(x: .value("Bar", p.x), y: .value("Value", p.y), series: .value("Line", o.id))
                        .foregroundStyle(o.color)
                        .lineStyle(StrokeStyle(lineWidth: 1.4, dash: o.dashed ? [4, 3] : []))
                }
            }
            ForEach(model.support) { p in
                LineMark(x: .value("Bar", p.x), y: .value("Value", p.y), series: .value("Line", "support"))
                    .foregroundStyle(Theme.green.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                PointMark(x: .value("Bar", p.x), y: .value("Value", p.y))
                    .foregroundStyle(Theme.green).symbolSize(28)
            }
            ForEach(model.resistance) { p in
                LineMark(x: .value("Bar", p.x), y: .value("Value", p.y), series: .value("Line", "resistance"))
                    .foregroundStyle(Theme.red.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                PointMark(x: .value("Bar", p.x), y: .value("Value", p.y))
                    .foregroundStyle(Theme.red).symbolSize(28)
            }
            if let s = selected {
                RuleMark(x: .value("Bar", s))
                    .foregroundStyle(Theme.gold.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .chartXScale(domain: -0.5 ... Double(max(n, 1)) - 0.5)
        .chartYScale(domain: model.yDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisGridLine().foregroundStyle(Theme.border)
                AxisValueLabel {
                    if let x = v.as(Int.self) { Text(model.label(x)).font(Theme.mono(9)).foregroundStyle(Theme.dim) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 5)) { v in
                AxisGridLine().foregroundStyle(Theme.border)
                AxisValueLabel {
                    if let y = v.as(Double.self) { Text(String(format: "%.1f", y)).font(Theme.mono(9)).foregroundStyle(Theme.dim) }
                }
            }
        }
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { g in
                                guard let plot = proxy.plotFrame else { return }
                                let x = g.location.x - geo[plot].origin.x
                                if let v: Double = proxy.value(atX: x) {
                                    let i = Int(v.rounded())
                                    let clamped = min(max(i, 0), n - 1)
                                    if clamped != selected {
                                        selected = clamped
                                        UISelectionFeedbackGenerator().selectionChanged()
                                    }
                                }
                            }
                    )
            }
        }
        .frame(height: 320)
        .padding(.vertical, 4)
    }
}

private struct RSIChart: View {
    let model: ChartModel
    let selected: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionLabel("RSI")
                Spacer()
                if let s = selected, let v = model.rsi.first(where: { $0.x == s })?.y {
                    Text(String(format: "%.1f", v)).font(Theme.mono(11)).foregroundStyle(Theme.orange)
                }
            }
            Chart {
                RuleMark(y: .value("Overbought", 70)).foregroundStyle(Theme.border2).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                RuleMark(y: .value("Oversold", 30)).foregroundStyle(Theme.border2).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                ForEach(model.rsi) { p in
                    LineMark(x: .value("Bar", p.x), y: .value("RSI", p.y)).foregroundStyle(Theme.orange)
                }
                if let s = selected { RuleMark(x: .value("Bar", s)).foregroundStyle(Theme.gold.opacity(0.4)) }
            }
            .chartXScale(domain: -0.5 ... Double(max(model.bars.count, 1)) - 0.5)
            .chartYScale(domain: 0 ... 100)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .trailing, values: [30, 70]) { v in
                    AxisValueLabel { if let y = v.as(Int.self) { Text("\(y)").font(Theme.mono(9)).foregroundStyle(Theme.dim) } }
                }
            }
            .frame(height: 80)
        }
    }
}

private struct MACDChart: View {
    let model: ChartModel
    let selected: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel("MACD 12 26 9")
            Chart {
                ForEach(model.macd.hist) { p in
                    BarMark(x: .value("Bar", p.x), y: .value("Hist", p.y), width: .fixed(max(1, 200 / CGFloat(max(model.bars.count, 1)))))
                        .foregroundStyle((p.y >= 0 ? Theme.green : Theme.red).opacity(0.6))
                }
                ForEach(model.macd.m) { p in
                    LineMark(x: .value("Bar", p.x), y: .value("MACD", p.y), series: .value("Line", "m")).foregroundStyle(Theme.red)
                }
                ForEach(model.macd.sig) { p in
                    LineMark(x: .value("Bar", p.x), y: .value("Signal", p.y), series: .value("Line", "sig")).foregroundStyle(Theme.gold)
                }
                if let s = selected { RuleMark(x: .value("Bar", s)).foregroundStyle(Theme.gold.opacity(0.4)) }
            }
            .chartXScale(domain: -0.5 ... Double(max(model.bars.count, 1)) - 0.5)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 80)
        }
    }
}

// MARK: - Index editor

struct IndexEditorView: View {
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var def: IndexDef
    let isNew: Bool
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("e.g. Semis", text: $def.name)
                }
                Section("Weighting") {
                    Picker("Weighting", selection: $def.weighting) {
                        ForEach(IndexWeighting.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    ForEach(def.members.indices, id: \.self) { i in
                        HStack {
                            TextField("Ticker", text: $def.members[i].t)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .font(Theme.mono(14))
                            if def.weighting == .custom {
                                TextField("Weight", text: $def.members[i].w)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 80)
                            }
                        }
                    }
                    .onDelete { def.members.remove(atOffsets: $0) }
                    Button("Add ticker") { def.members.append(IndexMember(t: "", w: "")) }
                } header: {
                    Text("Members")
                } footer: {
                    Text("One ticker charts that stock on its own, rebased to 100.")
                }
                if !isNew {
                    Section {
                        Button("Delete index", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(isNew ? "New index" : "Edit index")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(def.tickers.isEmpty)
                }
            }
            .confirmationDialog("Delete this index?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.update { l in
                        l.indices.removeAll { $0.id == def.id }
                        l.chartSettings = l.chartSettings
                    }
                    dismiss()
                }
            }
        }
    }

    private func save() {
        var clean = def
        clean.members = clean.members
            .map { IndexMember(t: $0.t.trimmingCharacters(in: .whitespaces).uppercased(), w: $0.w) }
            .filter { !$0.t.isEmpty }
        if clean.name.trimmingCharacters(in: .whitespaces).isEmpty { clean.name = clean.tickers.prefix(3).joined(separator: " · ") }
        store.update { l in
            var list = l.indices
            if let i = list.firstIndex(where: { $0.id == clean.id }) { list[i] = clean } else { list.append(clean) }
            l.indices = list
            var s = l.chartSettings
            s.chartId = clean.id
            l.chartSettings = s
        }
        dismiss()
    }
}
