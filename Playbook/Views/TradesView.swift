import PlaybookKit
import SwiftUI

struct TradesView: View {
    @Environment(LedgerStore.self) private var store
    @State private var segment: TradeStatus = .open
    @State private var showNew = false

    var body: some View {
        NavigationStack {
            Screen(title: "Trades") {
                let ledger = store.ledger
                Picker("Status", selection: $segment) {
                    Text("Open · \(ledger.openTrades.count)").tag(TradeStatus.open)
                    Text("Planned · \(ledger.plannedTrades.count)").tag(TradeStatus.planned)
                    Text("Closed · \(ledger.closedTrades.count)").tag(TradeStatus.closed)
                }
                .pickerStyle(.segmented)

                let list: [Trade] = switch segment {
                case .open: ledger.openTrades.sorted { $0.entry > $1.entry }
                case .planned: ledger.plannedTrades
                case .closed: ledger.closedTrades
                }
                if list.isEmpty {
                    Text(emptyText)
                        .font(Theme.serif(17)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity).padding(.vertical, 40)
                } else {
                    ForEach(list) { t in
                        NavigationLink(value: TradeRoute(id: t.id)) {
                            Card { TradeRow(trade: t, playbook: ledger.playbook(id: t.pbId)) }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showNew = true } label: { Label("New trade", systemImage: "plus") }
                }
            }
            .navigationDestination(for: TradeRoute.self) { TradeDetailView(tradeID: $0.id) }
            .sheet(isPresented: $showNew) { TradeEditorView(tradeID: nil) }
        }
    }

    private var emptyText: String {
        switch segment {
        case .open: return "No open positions."
        case .planned: return "No plans. Tap + to plan a trade before you take it."
        case .closed: return "No closed trades yet."
        }
    }
}

struct TradeRow: View {
    let trade: Trade
    let playbook: Playbook?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(trade.ticker.isEmpty ? "—" : trade.ticker).tickerStyle()
                    if trade.robinhoodKey != nil { Pill(text: "RH", color: Theme.olive) }
                }
                Text(playbook?.name ?? "No playbook")
                    .font(Theme.serif(15)).foregroundStyle(Theme.muted).lineLimit(1)
                Text(subtitle).font(Theme.mono(11)).foregroundStyle(Theme.dim)
            }
            Spacer()
            trailing
        }
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        switch trade.status {
        case .planned: return trade.risk.isEmpty ? "PLAN" : "PLAN · RISK \(trade.risk)"
        case .open:
            let days = Dates.daysBetween(trade.entry, Dates.iso()).map { "\($0)D" } ?? ""
            return ["OPEN \(Dates.short(trade.entry))", days, trade.risk.isEmpty ? "" : "1R \(trade.risk)"]
                .filter { !$0.isEmpty }.joined(separator: " · ")
        case .closed:
            return "\(Dates.short(trade.entry)) → \(Dates.short(trade.exit))"
        }
    }

    @ViewBuilder private var trailing: some View {
        switch trade.status {
        case .closed:
            VStack(alignment: .trailing, spacing: 4) {
                if let pl = Numbers.parse(trade.pl) {
                    Text(Numbers.money(pl)).font(Theme.mono(15, weight: .semibold))
                        .foregroundStyle(pl >= 0 ? Theme.green : Theme.red)
                }
                HStack(spacing: 6) {
                    if let r = trade.r { Text(Numbers.signedR(r)).font(Theme.mono(12)).foregroundStyle(Theme.muted) }
                    GradeBadge(grade: trade.grade)
                }
            }
        case .open:
            if let mark = trade.logs.last(where: { Numbers.parse($0.mark) != nil }), let n = Numbers.parse(mark.mark) {
                Text(Numbers.money(n)).font(Theme.mono(15, weight: .semibold))
                    .foregroundStyle(n >= 0 ? Theme.green : Theme.red)
            }
        case .planned:
            EmptyView()
        }
    }
}
