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
    @State private var enabled = Reminders.enabled
    @State private var time = Calendar.current.date(
        bySettingHour: Reminders.minutes / 60, minute: Reminders.minutes % 60, second: 0, of: Date()
    ) ?? Date()
    @State private var denied = false

    var body: some View {
        List {
            Section {
                Toggle("Remind me to log the day", isOn: $enabled)
                    .tint(Theme.gold)
                if enabled {
                    DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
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
        .onChange(of: enabled) { _, on in
            Task {
                if on {
                    let ok = await Reminders.requestAndEnable()
                    if !ok { enabled = false; denied = true }
                } else {
                    Reminders.enabled = false
                }
                await Reminders.reschedule(ledger: store.ledger)
            }
        }
        .onChange(of: time) { _, t in
            let c = Calendar.current.dateComponents([.hour, .minute], from: t)
            Reminders.minutes = (c.hour ?? 16) * 60 + (c.minute ?? 30)
            Task { await Reminders.reschedule(ledger: store.ledger) }
        }
    }
}
