import PlaybookKit
import SwiftUI

/// The large widget drawn inside the app with demo data, at its iPhone size,
/// so CI can screenshot it (`-demo -widget large`). Debug builds only.
struct WidgetPreviewScreen: View {
    @Environment(LedgerStore.self) private var store

    var body: some View {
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
