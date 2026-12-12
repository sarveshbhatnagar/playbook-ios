import Foundation
import PlaybookKit
import SwiftUI
import UserNotifications

/// A local "log your day" reminder. Scheduled as one-off notifications for
/// the next week rather than one repeating one, so a day that's already
/// logged gets no nag. Rescheduled whenever the app becomes active or the
/// ledger changes.
@MainActor
enum Reminders {
    static let enabledKey = "reminder.enabled"
    static let minutesKey = "reminder.minutes"
    private static let prefix = "daily-log-"

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// Minutes after midnight; defaults to 4:30 pm, after the close.
    static var minutes: Int {
        get { UserDefaults.standard.object(forKey: minutesKey) as? Int ?? 16 * 60 + 30 }
        set { UserDefaults.standard.set(newValue, forKey: minutesKey) }
    }

    static func requestAndEnable() async -> Bool {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        enabled = granted
        return granted
    }

    static func reschedule(ledger: Ledger) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard enabled, !Demo.isOn else { return }

        let cal = Calendar.current
        let now = Date()
        let open = ledger.openTrades.count
        for offset in 0 ..< 7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: now) else { continue }
            let wd = cal.component(.weekday, from: day)
            if wd == 1 || wd == 7 { continue } // markets are shut
            let iso = Dates.iso(day)
            if ledger.reviews[iso]?.isLogged == true { continue }
            var comps = cal.dateComponents([.year, .month, .day], from: day)
            comps.hour = minutes / 60
            comps.minute = minutes % 60
            guard let fire = cal.date(from: comps), fire > now else { continue }

            let content = UNMutableNotificationContent()
            content.title = "Log today"
            content.body = open > 0
                ? "\(open) open position\(open == 1 ? "" : "s"). Still valid? Did you hold or tinker?"
                : "Grade the day and note what you're watching."
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: prefix + iso, content: content, trigger: trigger))
        }
    }
}

struct ReminderSettingsView: View {
    @Environment(LedgerStore.self) private var store
    // Read straight from UserDefaults on every render. Plain @State seeded in
    // init went stale: the More list builds this view before it is pushed,
    // so coming back showed the old time (4:30) instead of the saved one.
    @AppStorage(Reminders.enabledKey) private var enabled = false
    @AppStorage(Reminders.minutesKey) private var minutes = 16 * 60 + 30
    @State private var denied = false

    private var isOn: Binding<Bool> {
        Binding(
            get: { enabled },
            set: { on in
                enabled = on
                Task {
                    if on, !(await Reminders.requestAndEnable()) {
                        enabled = false
                        denied = true
                    }
                    await Reminders.reschedule(ledger: store.ledger)
                }
            }
        )
    }

    private var time: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(
                    bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()
                ) ?? Date()
            },
            set: { t in
                let c = Calendar.current.dateComponents([.hour, .minute], from: t)
                let new = (c.hour ?? 16) * 60 + (c.minute ?? 30)
                guard new != minutes else { return }
                minutes = new
                Task { await Reminders.reschedule(ledger: store.ledger) }
            }
        )
    }

    var body: some View {
        List {
            Section {
                Toggle("Remind me to log the day", isOn: isOn)
                    .tint(Theme.gold)
                if enabled {
                    DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                }
            } footer: {
                Text(denied
                    ? "Notifications are off for Playbook. Turn them on in Settings › Notifications."
                    : "Weekdays only, and skipped once the day is logged.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
        .navigationTitle("Daily reminder")
    }
}
