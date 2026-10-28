import Foundation
import UserNotifications

/// Timed reminders are handed to macOS, which fires them even if Stickist is closed.
/// The app never runs a timer of its own.
enum Reminders {
    static let category = "ITEM_REMINDER"
    static let markDoneAction = "MARK_DONE"
    private static var lastSignature = ""

    static func configure(delegate: UNUserNotificationCenterDelegate) {
        let center = UNUserNotificationCenter.current()
        center.delegate = delegate
        let done = UNNotificationAction(identifier: markDoneAction, title: "Mark Done")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: category, actions: [done], intentIdentifiers: [])
        ])
    }

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Makes the scheduled notifications match the data. Cheap no-op when nothing changed.
    @MainActor
    static func reconcile(_ projects: [Project]) {
        let now = Date()
        var wanted: [(Project, ProjectSection, ChecklistItem, Date)] = []
        for p in projects where !p.archived {
            for s in p.sections {
                for i in s.items {
                    if !i.done, let at = i.remindAt, at > now { wanted.append((p, s, i, at)) }
                }
            }
        }
        let signature = wanted.map { "\($0.2.id)\($0.3.timeIntervalSince1970)\($0.2.title)\($0.2.noteText)" }.joined()
        guard signature != lastSignature else { return }
        lastSignature = signature

        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        if !wanted.isEmpty { requestPermission() }
        for (p, s, i, at) in wanted {
            let content = UNMutableNotificationContent()
            content.title = i.title.isEmpty ? "Reminder" : i.title
            content.subtitle = s.title.isEmpty ? p.name : "\(p.name) · \(s.title)"
            content.body = i.noteText
            content.sound = .default
            content.categoryIdentifier = category
            content.userInfo = ["project": p.id.uuidString, "item": i.id.uuidString]
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: at)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            center.add(UNNotificationRequest(identifier: i.id.uuidString, content: content, trigger: trigger))
        }
    }

    // Quick picks for the reminder popover.
    static func quickPicks(from now: Date = Date()) -> [(String, Date)] {
        let cal = Calendar.current
        var picks: [(String, Date)] = [("In 1 hour", now.addingTimeInterval(3600))]
        if let evening = cal.date(bySettingHour: 18, minute: 0, second: 0, of: now), evening > now.addingTimeInterval(1800) {
            picks.append(("This evening (6 PM)", evening))
        }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: now),
           let nine = cal.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) {
            picks.append(("Tomorrow (9 AM)", nine))
        }
        if let monday = cal.nextDate(after: now, matching: DateComponents(hour: 9, weekday: 2), matchingPolicy: .nextTime) {
            picks.append(("Next Monday (9 AM)", monday))
        }
        return picks
    }
}
