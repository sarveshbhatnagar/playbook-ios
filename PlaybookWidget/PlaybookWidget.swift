import PlaybookKit
import SwiftUI
import WidgetKit

// The Home Screen and Lock Screen widget: streak, whether today is logged,
// open positions and trades waiting for a review. Reads the snapshot the app
// writes to the shared App Group container; it never talks to the network.

private enum Palette {
    static let bg = Color(red: 0x14 / 255, green: 0x12 / 255, blue: 0x0E / 255)
    static let gold = Color(red: 0xE8 / 255, green: 0xC1 / 255, blue: 0x5A / 255)
    static let text = Color(red: 0xED / 255, green: 0xE7 / 255, blue: 0xD9 / 255)
    static let dim = Color(red: 0x8C / 255, green: 0x83 / 255, blue: 0x71 / 255)
    static let green = Color(red: 0x8F / 255, green: 0xB5 / 255, blue: 0x73 / 255)
    static let orange = Color(red: 0xD9 / 255, green: 0x9A / 255, blue: 0x5F / 255)
}

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct Provider: TimelineProvider {
    private func load(_ now: Date = Date()) -> WidgetSnapshot? {
        guard let group = WidgetSnapshot.appGroup else { return nil }
        return WidgetSnapshot.read(group: group)?.asOf(now)
    }

    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: Date(), snapshot: context.isPreview ? (load() ?? .placeholder) : load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        // Redraw just after midnight, when "logged today" resets. The app
        // reloads the widget itself whenever the ledger changes.
        let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 1), matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: [
            SnapshotEntry(date: now, snapshot: load(now)),
            SnapshotEntry(date: midnight, snapshot: load(midnight)),
        ], policy: .after(midnight)))
    }
}

struct PlaybookWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        Group {
            if let s = entry.snapshot {
                switch family {
                case .accessoryCircular: StreakRingView(s: s)
                case .accessoryRectangular: rectangular(s)
                case .accessoryInline: Text("\(s.streak)d streak · \(s.loggedToday ? "logged" : "log today")")
                case .systemSmall: small(s)
                case .systemLarge: LargeWidgetView(s: s)
                default: medium(s)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Playbook").font(.headline).foregroundStyle(Palette.gold)
                    Text("Open the app to sign in.").font(.caption).foregroundStyle(Palette.dim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .containerBackground(for: .widget) { Palette.bg }
    }

    private func status(_ s: WidgetSnapshot) -> some View {
        HStack(spacing: 4) {
            Image(systemName: s.loggedToday ? "checkmark.circle.fill" : "circle.dashed")
            Text(s.loggedToday ? "Logged" : "Log today")
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(s.loggedToday ? Palette.green : Palette.orange)
    }

    private func streak(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(s.streak)")
                .font(.system(size: 38, weight: .semibold, design: .serif))
                .foregroundStyle(Palette.gold)
                .contentTransition(.numericText())
            Text("day streak").font(.caption2.monospaced()).foregroundStyle(Palette.dim)
        }
    }

    private func small(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            streak(s)
            Spacer(minLength: 0)
            status(s)
            HStack(spacing: 8) {
                Label("\(s.open.count)", systemImage: "chart.line.uptrend.xyaxis")
                if s.toReview > 0 { Label("\(s.toReview)", systemImage: "magnifyingglass") }
            }
            .font(.caption2.monospaced())
            .foregroundStyle(Palette.text)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func medium(_ s: WidgetSnapshot) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                streak(s)
                Spacer(minLength: 0)
                status(s)
                if s.toReview > 0 {
                    Text("\(s.toReview) to review").font(.caption2.monospaced()).foregroundStyle(Palette.orange)
                }
            }
            .frame(width: 96, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                Text(s.open.isEmpty ? "NO OPEN POSITIONS" : "OPEN · \(s.open.count)")
                    .font(.caption2.monospaced()).tracking(1).foregroundStyle(Palette.dim)
                if s.open.isEmpty, let read = s.morningRead {
                    Text(read).font(.caption).foregroundStyle(Palette.text).lineLimit(5)
                }
                ForEach(s.open.prefix(3)) { p in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack {
                            Text(p.ticker).font(.subheadline.monospaced().weight(.semibold)).foregroundStyle(Palette.text)
                            Spacer()
                            if let d = p.days { Text("\(d)d").font(.caption2.monospaced()).foregroundStyle(Palette.dim) }
                        }
                        Text(p.stop.isEmpty ? p.playbook : "Stop \(p.stop)")
                            .font(.caption2).foregroundStyle(Palette.dim).lineLimit(1)
                    }
                }
                if s.open.count > 3 {
                    Text("+\(s.open.count - 3) more").font(.caption2).foregroundStyle(Palette.dim)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func rectangular(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(s.streak)-day streak").font(.headline)
            Text(s.loggedToday ? "Today logged" : "Log today").font(.caption)
            Text("\(s.open.count) open\(s.toReview > 0 ? " · \(s.toReview) to review" : "")").font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PlaybookWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PlaybookWidget", provider: Provider()) { entry in
            PlaybookWidgetView(entry: entry)
        }
        .configurationDisplayName("Playbook")
        .description("Your streak, today's log and open positions. The large size logs the day in a tap.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// Lock Screen: answer today's log one question at a time.
struct LogDayLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LogDayLockWidget", provider: Provider()) { entry in
            Group {
                if let s = entry.snapshot { LogDayLockView(s: s) } else { Text("Open Playbook to sign in.").font(.caption) }
            }
            .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Log the day")
        .description("Answer today's log from the Lock Screen, one tap per question.")
        .supportedFamilies([.accessoryRectangular])
    }
}

/// Lock Screen: open positions, nearest time exit first.
struct PositionsLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PositionsLockWidget", provider: Provider()) { entry in
            Group {
                if let s = entry.snapshot { PositionsLockView(s: s) } else { Text("Open Playbook to sign in.").font(.caption) }
            }
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(URL(string: "revalentplaybook://trade"))
        }
        .configurationDisplayName("Open positions")
        .description("Your open positions, the nearest time exit first.")
        .supportedFamilies([.accessoryRectangular])
    }
}

@main
struct PlaybookWidgets: WidgetBundle {
    var body: some Widget {
        PlaybookWidget()
        LogDayLockWidget()
        PositionsLockWidget()
    }
}

#Preview(as: .systemLarge) {
    PlaybookWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .placeholder)
}
