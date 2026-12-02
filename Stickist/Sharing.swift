import SwiftUI

/// What an item row needs to know on a shared project.
struct ShareContext {
    let me: String
    /// Edits by others after this moment get the "new" dot.
    let seenSince: Date
}

enum People {
    static func initials(_ name: String) -> String {
        let parts = name.split(separator: " ").prefix(2)
        let s = parts.compactMap(\.first).map(String.init).joined()
        return s.isEmpty ? "?" : s.uppercased()
    }

    /// A stable color per person (String.hashValue changes every launch, so add up the letters).
    static func color(_ name: String) -> Color {
        let palette: [Color] = [.blue, .pink, .purple, .orange, .teal, .green, .indigo, .red]
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[sum % palette.count]
    }

    static func displayName(_ name: String, me: String) -> String { name == me ? "You" : name }

    /// "now", "5m", "2h", "Tue", "Oct 3".
    static func short(_ date: Date, now: Date = Date()) -> String {
        let s = now.timeIntervalSince(date)
        if s < 60 { return "now" }
        if s < 3600 { return "\(Int(s / 60))m" }
        if s < 86_400 { return "\(Int(s / 3600))h" }
        if s < 6 * 86_400 { return date.formatted(.dateTime.weekday(.abbreviated)) }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

struct Avatar: View {
    let name: String
    var size: CGFloat = 18

    var body: some View {
        Text(People.initials(name))
            .font(.system(size: size * 0.45, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(People.color(name)))
            .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1.2))
            .help(name)
    }
}

/// The 🕘 popover: who did what, newest first, grouped by day.
struct ActivityView: View {
    let file: SharedProjectFile
    let me: String

    private var days: [(String, [ActivityEvent])] {
        let cal = Calendar.current
        var out: [(String, [ActivityEvent])] = []
        for e in file.activity {
            let label = cal.isDateInToday(e.at) ? "Today"
                : cal.isDateInYesterday(e.at) ? "Yesterday"
                : e.at.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
            if out.last?.0 == label { out[out.count - 1].1.append(e) } else { out.append((label, [e])) }
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Activity").font(.headline)
                Spacer()
                Text(file.project.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding([.horizontal, .top], 12)
            .padding(.bottom, 6)

            if file.activity.isEmpty {
                Text("No changes yet.").foregroundStyle(.secondary).padding(12)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(days, id: \.0) { group in
                            Text(group.0.uppercased())
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.top, 6)
                            ForEach(group.1) { e in row(e) }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
            }
        }
        .frame(width: 280)
        .frame(maxHeight: 380)
    }

    private func row(_ e: ActivityEvent) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Avatar(name: e.who, size: 16).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
            Text("\(Text(People.displayName(e.who, me: me)).bold()) \(e.verb) \(Text("“\(e.target)”").italic())")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Text(People.short(e.at)).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Stickist → Settings: the name other people see.
struct SettingsView: View {
    @AppStorage("displayName") private var displayName = ""
    @AppStorage("showMenuBar") private var showMenuBar = true

    var body: some View {
        Form {
            TextField("Your name", text: $displayName, prompt: Text(NSFullUserName()))
            Text("Shown to people you share projects with. Use the same name on all your Macs.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle("Show Stickist in the menu bar", isOn: $showMenuBar)
            Text("Press ⌃⌥N anywhere to add a task without leaving what you're doing.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 380)
    }
}
