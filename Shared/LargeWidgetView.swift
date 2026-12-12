import AppIntents
import PlaybookKit
import SwiftUI
import WidgetKit

/// The large widget: your day at a glance and the daily log in one tap per
/// answer. Top to bottom: streak and the week's grades, today's log (buttons
/// until it's done, then the summary and the coach's morning read), open
/// positions with time-exit warnings, and shortcuts into the app.
struct LargeWidgetView: View {
    let s: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            Divider().overlay(WPalette.line)
            if s.loggedToday { loggedSummary } else { logButtons }
            Divider().overlay(WPalette.line)
            positions
            Spacer(minLength: 0)
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: header

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(s.streak)")
                        .font(.system(size: 30, weight: .semibold, design: .serif))
                        .foregroundStyle(WPalette.gold)
                        .contentTransition(.numericText())
                    Text("day streak").font(.caption2.monospaced()).foregroundStyle(WPalette.dim)
                }
            }
            Spacer(minLength: 4)
            weekDots
        }
    }

    private var weekDots: some View {
        let week = s.week ?? []
        let cal = Calendar.current
        let days = (0 ..< week.count).map { i in
            cal.date(byAdding: .day, value: i - (week.count - 1), to: Date()) ?? Date()
        }
        return HStack(spacing: 5) {
            ForEach(Array(week.enumerated()), id: \.offset) { i, g in
                VStack(spacing: 2) {
                    ZStack {
                        Circle()
                            .fill(g.isEmpty ? Color.clear : WPalette.grade(g))
                            .overlay(Circle().stroke(g.isEmpty ? WPalette.line : .clear, lineWidth: 1))
                        Text(g).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(WPalette.bg)
                    }
                    .frame(width: 17, height: 17)
                    Text(String(days[i].formatted(.dateTime.weekday(.narrow))))
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(i == week.count - 1 ? WPalette.text : WPalette.dim)
                }
            }
        }
    }

    // MARK: today

    private var logButtons: some View {
        let d = s.today ?? .init()
        return VStack(alignment: .leading, spacing: 7) {
            Text("LOG TODAY").font(.caption2.monospaced()).tracking(1).foregroundStyle(WPalette.orange)
            if s.asksValid {
                row("Still valid?") {
                    chip("Yes", .valid, "yes", d.valid)
                    chip("No", .valid, "no", d.valid)
                }
            }
            row("Held or tinkered?") {
                chip("Held", .meddle, "held", d.meddle)
                chip("Tinkered", .meddle, "tinkered", d.meddle)
            }
            row("Grade") {
                ForEach(["A", "B", "C", "D", "F"], id: \.self) { g in
                    chip(g, .grade, g, d.grade, color: WPalette.grade(g), compact: true)
                }
            }
        }
    }

    private func row<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.caption).foregroundStyle(WPalette.text2)
                .frame(width: 104, alignment: .leading)
                .lineLimit(1).minimumScaleFactor(0.8)
            content()
        }
    }

    private func chip(_ title: String, _ field: DayField, _ value: String, _ current: String,
                      color: Color = WPalette.gold, compact: Bool = false) -> some View {
        let on = current == value
        return Button(intent: LogDayIntent(field, value)) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .frame(maxWidth: compact ? .infinity : nil)
                .padding(.horizontal, compact ? 0 : 10)
                .frame(height: 24)
                .foregroundStyle(on ? WPalette.bg : color)
                .background(on ? color : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(color.opacity(on ? 0 : 0.55), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var loggedSummary: some View {
        let d = s.today ?? .init()
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(WPalette.green)
                Text("Logged").font(.caption.weight(.semibold)).foregroundStyle(WPalette.green)
                Text("·").foregroundStyle(WPalette.dim)
                Text(d.grade).font(.caption.monospaced().weight(.bold)).foregroundStyle(WPalette.grade(d.grade))
                Text(d.meddle).font(.caption.monospaced()).foregroundStyle(WPalette.text2)
                if d.valid == "no" { Text("· invalid").font(.caption.monospaced()).foregroundStyle(WPalette.red) }
            }
            if let read = s.morningRead {
                Text(read).font(.caption).foregroundStyle(WPalette.text).lineLimit(3)
            } else if let w = s.watching {
                Text("Watching: \(w)").font(.caption).foregroundStyle(WPalette.text2).lineLimit(2)
            }
        }
    }

    // MARK: positions

    @ViewBuilder
    private var positions: some View {
        let room = s.loggedToday ? 4 : (s.asksValid ? 2 : 3)
        if s.open.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("NO OPEN POSITIONS").font(.caption2.monospaced()).tracking(1).foregroundStyle(WPalette.dim)
                if !s.loggedToday, let read = s.morningRead {
                    Text(read).font(.caption).foregroundStyle(WPalette.text).lineLimit(3)
                } else if let p = s.planned, p > 0 {
                    Text("\(p) planned trade\(p == 1 ? "" : "s") waiting for a trigger.")
                        .font(.caption).foregroundStyle(WPalette.text2)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("OPEN · \(s.open.count)").font(.caption2.monospaced()).tracking(1).foregroundStyle(WPalette.dim)
                    Spacer()
                    if let urgent = s.open.compactMap(\.timeExitDays).filter({ $0 <= 1 }).min() {
                        Text(urgent < 0 ? "time exit passed" : urgent == 0 ? "time exit today" : "time exit tomorrow")
                            .font(.caption2.monospaced()).foregroundStyle(urgent <= 0 ? WPalette.red : WPalette.orange)
                    }
                }
                ForEach(s.open.prefix(room)) { p in
                    Link(destination: URL(string: "revalentplaybook://trade/\(p.id)")!) { position(p) }
                }
                if s.open.count > room {
                    Text("+\(s.open.count - room) more").font(.caption2).foregroundStyle(WPalette.dim)
                }
                if s.open.count < room, let w = s.watching {
                    Text("Watching: \(w)").font(.caption2).foregroundStyle(WPalette.text2).lineLimit(2)
                        .padding(.top, 2)
                }
            }
        }
    }

    private func position(_ p: WidgetSnapshot.Position) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(p.ticker).font(.subheadline.monospaced().weight(.semibold)).foregroundStyle(WPalette.text)
                    if let d = p.days { Text("\(d)d").font(.caption2.monospaced()).foregroundStyle(WPalette.dim) }
                    if let m = p.mark {
                        Text(m >= 0 ? "+\(Int(m))" : "\(Int(m))")
                            .font(.caption2.monospaced()).foregroundStyle(m >= 0 ? WPalette.green : WPalette.red)
                    }
                }
                Text(levels(p)).font(.caption2).foregroundStyle(WPalette.dim).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let t = p.timeExitDays {
                Text(t < 0 ? "exit passed" : t == 0 ? "exit today" : "exit \(t)d")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .foregroundStyle(t <= 0 ? WPalette.bg : t <= 2 ? WPalette.orange : WPalette.dim)
                    .background(t <= 0 ? WPalette.red : Color.clear, in: Capsule())
                    .overlay(Capsule().stroke(t <= 0 ? .clear : (t <= 2 ? WPalette.orange : WPalette.line), lineWidth: 1))
            }
        }
    }

    private func levels(_ p: WidgetSnapshot.Position) -> String {
        var parts: [String] = []
        // A stop written as a number gets a label; one written in words reads on its own.
        func labelled(_ v: String, _ label: String) -> String {
            v.first.map { $0.isNumber || $0 == "$" } == true ? "\(label) \(v)" : v
        }
        if !p.stop.isEmpty { parts.append(labelled(p.stop, "stop")) }
        if let t = p.target, !t.isEmpty { parts.append(labelled(t, "target")) }
        return parts.isEmpty ? p.playbook : parts.joined(separator: " · ")
    }

    // MARK: footer

    private var footer: some View {
        HStack(spacing: 8) {
            shortcut("New trade", "plus", "revalentplaybook://trade/new", WPalette.gold)
            shortcut(s.toReview > 0 ? "Review \(s.toReview)" : "Reviews", "magnifyingglass", "revalentplaybook://reviews",
                     s.toReview > 0 ? WPalette.orange : WPalette.dim)
            shortcut("Coach", "sparkles", "revalentplaybook://coach", WPalette.dim)
        }
    }

    private func shortcut(_ title: String, _ icon: String, _ url: String, _ color: Color) -> some View {
        Link(destination: URL(string: url)!) {
            Label(title, systemImage: icon)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .foregroundStyle(color)
                .background(WPalette.panel, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

enum WPalette {
    static let bg = Color(red: 0x14 / 255, green: 0x12 / 255, blue: 0x0E / 255)
    static let panel = Color(red: 0x22 / 255, green: 0x1E / 255, blue: 0x16 / 255)
    static let line = Color(red: 0x3A / 255, green: 0x33 / 255, blue: 0x20 / 255)
    static let gold = Color(red: 0xE8 / 255, green: 0xC1 / 255, blue: 0x5A / 255)
    static let text = Color(red: 0xED / 255, green: 0xE7 / 255, blue: 0xD9 / 255)
    static let text2 = Color(red: 0xD8 / 255, green: 0xD0 / 255, blue: 0xBE / 255)
    static let dim = Color(red: 0x8C / 255, green: 0x83 / 255, blue: 0x71 / 255)
    static let green = Color(red: 0x8F / 255, green: 0xB5 / 255, blue: 0x73 / 255)
    static let orange = Color(red: 0xD9 / 255, green: 0x9A / 255, blue: 0x5F / 255)
    static let red = Color(red: 0xD9 / 255, green: 0x69 / 255, blue: 0x5F / 255)

    static func grade(_ g: String) -> Color {
        switch g {
        case "A": return green
        case "B": return Color(red: 0xB4 / 255, green: 0xC1 / 255, blue: 0x73 / 255)
        case "C": return gold
        case "D": return orange
        case "F": return red
        default: return dim
        }
    }
}
