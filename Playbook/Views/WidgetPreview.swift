import PlaybookKit
import SwiftUI

/// The widgets drawn inside the app with demo data, at their iPhone sizes,
/// so CI can screenshot them (`-demo -widget large` / `-widget lock`).
struct WidgetPreviewScreen: View {
    @Environment(LedgerStore.self) private var store
    private let lock = UserDefaults.standard.string(forKey: "widget") == "lock"

    var body: some View {
        if lock { lockScreen } else { large }
    }

    // MARK: Lock Screen

    private var lockScreen: some View {
        let base = WidgetSnapshot(ledger: store.ledger)
        let steps: [(String, WidgetSnapshot)] = [
            ("Log the day · first question", base),
            ("…after \"Yes\" and \"Held\"", answered(base, [("valid", "yes"), ("meddle", "held")])),
            ("…once logged", answered(base, [("valid", "yes"), ("meddle", "held"), ("grade", "A")])),
        ]
        return ScrollView {
            VStack(spacing: 18) {
                Text("12:41").font(.system(size: 84, weight: .semibold, design: .rounded)).padding(.top, 30)
                HStack(spacing: 14) {
                    lockTile(StreakRingView(s: base), w: 72, h: 72)
                    lockTile(StreakRingView(s: steps[1].1), w: 72, h: 72)
                    lockTile(StreakRingView(s: steps[2].1), w: 72, h: 72)
                }
                Text("Streak ring: empty → 2 of 3 answered → logged").font(.caption2).opacity(0.7)
                ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                    VStack(spacing: 4) {
                        Text(step.0).font(.caption2).opacity(0.7)
                        lockTile(LogDayLockView(s: step.1), w: 170, h: 72)
                    }
                }
                VStack(spacing: 4) {
                    Text("Open positions").font(.caption2).opacity(0.7)
                    lockTile(PositionsLockView(s: base), w: 170, h: 72)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(hex: 0x1D2A4A), Color(hex: 0x3A2440)], startPoint: .top, endPoint: .bottom))
    }

    private func answered(_ s: WidgetSnapshot, _ answers: [(String, String)]) -> WidgetSnapshot {
        var s = s
        for a in answers { s.apply(WidgetLogEntry(date: s.date, field: DayField(rawValue: a.0)!, value: a.1)) }
        return s
    }

    private func lockTile<V: View>(_ v: V, w: CGFloat, h: CGFloat) -> some View {
        v.frame(width: w, height: h)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
    }

    // MARK: Home Screen

    private var large: some View {
        VStack(spacing: 24) {
            Text("Large widget").font(Theme.mono(12)).foregroundStyle(Theme.dim)
            card(WidgetSnapshot(ledger: store.ledger))
            Text("After logging").font(Theme.mono(12)).foregroundStyle(Theme.dim)
            card(logged)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x2B2A33))
    }

    private var logged: WidgetSnapshot {
        var s = WidgetSnapshot(ledger: store.ledger)
        for e in [("valid", "yes"), ("meddle", "held"), ("grade", "A")] {
            s.apply(WidgetLogEntry(date: s.date, field: DayField(rawValue: e.0)!, value: e.1))
        }
        return s
    }

    private func card(_ s: WidgetSnapshot) -> some View {
        LargeWidgetView(s: s)
            .padding(16)
            .frame(width: 338, height: 354)
            .background(WPalette.bg, in: RoundedRectangle(cornerRadius: 22))
            .environment(\.colorScheme, .dark)
    }
}
