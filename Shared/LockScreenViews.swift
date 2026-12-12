import AppIntents
import PlaybookKit
import SwiftUI
import WidgetKit

// Lock Screen widgets. iOS draws these in one tint over the wallpaper, so
// they rely on shape and weight rather than colour.

/// "Log the day": the next unanswered question with its answers as buttons.
/// One tap answers it and the widget moves on; when the day is logged it
/// shows the result and the streak.
struct LogDayLockView: View {
    let s: WidgetSnapshot

    var body: some View {
        if let q = s.nextQuestion {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(q.prompt).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 2)
                    Text(step(q)).font(.system(size: 11, weight: .medium, design: .monospaced)).opacity(0.7)
                }
                HStack(spacing: q.options.count > 2 ? 3 : 5) {
                    ForEach(q.options) { o in
                        Button(intent: LogDayIntent(q.field, o.value)) {
                            Text(o.label)
                                .font(.system(size: q.options.count > 2 ? 14 : 13, weight: .bold, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.22)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .widgetAccentable()
        } else {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("Logged · \(s.today?.grade ?? "") \(s.today?.meddle ?? "")")
                        .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                }
                .widgetAccentable()
                Text("\(s.streak)-day streak").font(.system(size: 13))
                Text(summary).font(.system(size: 12)).opacity(0.75).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func step(_ q: LogQuestion) -> String {
        let order: [DayField] = s.asksValid ? [.valid, .meddle, .grade] : [.meddle, .grade]
        let i = (order.firstIndex(of: q.field) ?? 0) + 1
        return "\(i)/\(order.count)"
    }

    private var summary: String {
        var parts = ["\(s.open.count) open"]
        if s.toReview > 0 { parts.append("\(s.toReview) to review") }
        return parts.joined(separator: " · ")
    }
}

/// "Positions": open positions, the nearest time exit first.
struct PositionsLockView: View {
    let s: WidgetSnapshot

    var body: some View {
        let list = s.byTimeExit
        VStack(alignment: .leading, spacing: 1) {
            if list.isEmpty {
                Text("No open positions").font(.system(size: 13, weight: .semibold))
                if let p = s.planned, p > 0 {
                    Text("\(p) planned").font(.system(size: 12)).opacity(0.75)
                }
            } else {
                ForEach(list.prefix(3)) { p in
                    HStack(spacing: 4) {
                        Text(p.ticker).font(.system(size: 13, weight: .bold, design: .monospaced)).lineLimit(1)
                        if let m = p.mark {
                            Text(m >= 0 ? "+\(Int(m))" : "\(Int(m))").font(.system(size: 11, design: .monospaced)).opacity(0.75)
                        }
                        Spacer(minLength: 2)
                        Text(exit(p)).font(.system(size: 11, weight: urgent(p) ? .bold : .regular, design: .monospaced))
                            .opacity(urgent(p) ? 1 : 0.75)
                    }
                    .widgetAccentable(urgent(p))
                }
                if list.count > 3 {
                    Text("+\(list.count - 3) more").font(.system(size: 11)).opacity(0.6)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func urgent(_ p: WidgetSnapshot.Position) -> Bool { (p.timeExitDays ?? 99) <= 1 }

    private func exit(_ p: WidgetSnapshot.Position) -> String {
        guard let t = p.timeExitDays else { return p.days.map { "\($0)d held" } ?? "" }
        return t < 0 ? "exit passed" : t == 0 ? "exit today" : t == 1 ? "exit tmrw" : "exit \(t)d"
    }
}

/// The round one: the streak inside a ring that fills as today is logged.
struct StreakRingView: View {
    let s: WidgetSnapshot

    var body: some View {
        Gauge(value: s.logProgress) {
            Image(systemName: "flame")
        } currentValueLabel: {
            VStack(spacing: -2) {
                Text("\(s.streak)").font(.system(size: 18, weight: .bold, design: .rounded))
                Image(systemName: s.loggedToday ? "checkmark" : "pencil").font(.system(size: 9, weight: .bold))
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
    }
}
