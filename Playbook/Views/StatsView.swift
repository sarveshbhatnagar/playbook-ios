import Charts
import PlaybookKit
import SwiftUI

struct StatsView: View {
    @Environment(LedgerStore.self) private var store

    var body: some View {
        NavigationStack {
            Screen(title: "Stats") {
                let s = LedgerStats(ledger: store.ledger)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    tile("Streak", "\(s.streak)d", Theme.gold, "consecutive days reviewed")
                    tile("Held rate", pct(s.heldRate), (s.heldRate ?? 0) >= 0.7 ? Theme.green : Theme.orange, "days without meddling")
                    tile("Record", s.wins + s.losses > 0 ? "\(s.wins)–\(s.losses)" : "—", Theme.text,
                         s.avgR.map { "avg \(Numbers.signedR($0)) per trade" } ?? "wins–losses")
                    tile("Playbook match", pct(s.matchRate), (s.matchRate ?? 0) >= 0.7 ? Theme.green : Theme.orange, "trades that followed the plan")
                }
                if let total = s.totalPL {
                    Card {
                        SectionLabel("Total P&L")
                        Text(Numbers.money(total)).font(Theme.mono(28, weight: .semibold))
                            .foregroundStyle(total >= 0 ? Theme.green : Theme.red)
                    }
                }
                equityCurve
                if !s.byPlaybook.isEmpty {
                    Card {
                        SectionLabel("By playbook")
                        ForEach(s.byPlaybook) { row in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(row.name).font(Theme.serif(17)).foregroundStyle(Theme.text)
                                    Spacer()
                                    GradeBadge(grade: row.avgGrade ?? "")
                                }
                                Text([
                                    "\(row.wins)–\(row.losses)",
                                    row.avgR.map { "avg " + Numbers.signedR($0) } ?? "",
                                    row.totalPL.map(Numbers.money) ?? "",
                                    row.matchRate.map { "match " + pct($0) } ?? "",
                                ].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(Theme.mono(12)).foregroundStyle(Theme.muted)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
    }

    /// Cumulative R over closed trades, oldest first.
    @ViewBuilder private var equityCurve: some View {
        let closed = store.ledger.closedTrades.filter { $0.r != nil }.sorted { $0.exit < $1.exit }
        if closed.count >= 2 {
            let points = closed.enumerated().reduce(into: [(Int, Double)]()) { acc, e in
                acc.append((e.offset + 1, (acc.last?.1 ?? 0) + (e.element.r ?? 0)))
            }
            Card {
                SectionLabel("Cumulative R")
                Chart(points, id: \.0) { p in
                    LineMark(x: .value("Trade", p.0), y: .value("R", p.1))
                        .foregroundStyle(Theme.gold)
                    AreaMark(x: .value("Trade", p.0), y: .value("R", p.1))
                        .foregroundStyle(Theme.gold.opacity(0.12))
                }
                .chartXAxis(.hidden)
                .frame(height: 160)
            }
        }
    }

    private func pct(_ v: Double?) -> String {
        v.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
    }

    private func tile(_ label: String, _ value: String, _ color: Color, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(label)
            Text(value).font(Theme.serif(30, weight: .medium)).foregroundStyle(color)
            Text(sub).font(.caption).foregroundStyle(Theme.dim).lineLimit(2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
        .background(Theme.panel)
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.border))
    }
}
