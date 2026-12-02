import Foundation

/// Reads a date typed at the end of a task, like "Call Sam tomorrow 3pm", "Send invoice fri",
/// "Check oven in 20 min" or "Standup at 9:30". Deliberately narrow: it only looks at the end
/// of the text and only understands a few clear phrases, so it never guesses wrong.
enum QuickDate {
    static func parse(_ input: String, now: Date = Date(), calendar: Calendar = .current) -> (title: String, date: Date?) {
        let original = input.trimmingCharacters(in: .whitespaces)
        var rest = original

        // "in 20 min", "in 2 hours", "in 3 days"
        if let m = trailing(#"(?:^|\s)in\s+(\d{1,3})\s*(minutes?|mins?|m|hours?|hrs?|h|days?|d)$"#, in: rest),
           let n = Int(m.groups[0] ?? ""), let unit = m.groups[1]?.lowercased() {
            let title = clean(String(rest[..<m.range.lowerBound]))
            guard !title.isEmpty else { return (original, nil) }
            let seconds: Double = unit.hasPrefix("d") ? 86_400 : unit.hasPrefix("h") ? 3600 : 60
            return (title, now.addingTimeInterval(Double(n) * seconds))
        }

        // A time at the end: "3pm", "at 3:30pm", "at 15:00", "noon"
        var time: (hour: Int, minute: Int)?
        if let m = trailing(#"(?:^|\s)(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)$"#, in: rest),
           var h = Int(m.groups[0] ?? ""), h >= 1, h <= 12 {
            let minute = Int(m.groups[1] ?? "0") ?? 0
            let pm = m.groups[2]?.lowercased() == "pm"
            if h == 12 { h = 0 }
            time = (pm ? h + 12 : h, minute)
            rest = String(rest[..<m.range.lowerBound])
        } else if let m = trailing(#"(?:^|\s)at\s+(\d{1,2}):(\d{2})$"#, in: rest),
                  let h = Int(m.groups[0] ?? ""), let minute = Int(m.groups[1] ?? ""), h < 24, minute < 60 {
            time = (h, minute)
            rest = String(rest[..<m.range.lowerBound])
        } else if let m = trailing(#"(?:^|\s)(?:at\s+)?noon$"#, in: rest) {
            time = (12, 0)
            rest = String(rest[..<m.range.lowerBound])
        }

        // A day at the end: "today", "tonight", "tomorrow", "friday", "next mon"
        var day: Date?
        var tonight = false
        let today = calendar.startOfDay(for: now)
        if let m = trailing(#"(?:^|\s)(today|tonight|tomorrow|tmrw|(?:next\s+)?(?:monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thurs|thur|thu|friday|fri|saturday|sat|sunday|sun))$"#, in: rest),
           let word = m.groups[0]?.lowercased() {
            switch word {
            case "today": day = today
            case "tonight": day = today; tonight = true
            case "tomorrow", "tmrw": day = calendar.date(byAdding: .day, value: 1, to: today)
            default:
                let name = word.replacingOccurrences(of: "next", with: "").trimmingCharacters(in: .whitespaces)
                let weekdays = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
                if let i = weekdays.firstIndex(where: { name.hasPrefix($0) }) {
                    day = calendar.nextDate(after: today, matching: DateComponents(weekday: i + 1), matchingPolicy: .nextTime)
                }
            }
            if day != nil { rest = String(rest[..<m.range.lowerBound]) }
        }

        guard day != nil || time != nil else { return (original, nil) }
        var title = clean(rest)
        guard !title.isEmpty else { return (original, nil) }
        // "Plan for Monday": the day is part of the wording, so keep it in the title too.
        if title.lowercased().hasSuffix(" for") { title = original }

        var date: Date?
        switch (day, time) {
        case let (d?, t?):
            date = calendar.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: d)
        case let (d?, nil):
            if tonight {
                date = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: d)
            } else if calendar.isDate(d, inSameDayAs: now) {
                // "today" with no time: 5 PM, or an hour from now if that's already gone.
                let five = calendar.date(bySettingHour: 17, minute: 0, second: 0, of: d)!
                date = five > now ? five : now.addingTimeInterval(3600)
            } else {
                date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: d)
            }
        case let (nil, t?):
            // Just a time: today, or tomorrow if it has passed.
            if let d = calendar.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: now) {
                date = d > now ? d : calendar.date(byAdding: .day, value: 1, to: d)
            }
        default:
            break
        }
        guard let date, date > now else { return (original, nil) }
        return (title, date)
    }

    /// Drops a dangling "on" / "by" / "at" left over from "Call Sam on friday".
    private static func clean(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespaces)
        for word in [" on", " by", " at"] where t.lowercased().hasSuffix(word) {
            t = String(t.dropLast(word.count)).trimmingCharacters(in: .whitespaces)
        }
        return t
    }

    private static func trailing(_ pattern: String, in s: String) -> (range: Range<String.Index>, groups: [String?])? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range, in: s) else { return nil }
        let groups: [String?] = (1..<max(m.numberOfRanges, 1)).map { i in
            Range(m.range(at: i), in: s).map { String(s[$0]) }
        }
        return (r, groups)
    }
}
