import AppKit
import UniformTypeIdentifiers

/// Plain Markdown export, so your data is never locked in.
@MainActor
enum Exporter {
    static func markdown(_ projects: [Project]) -> String {
        var out = ""
        for p in projects {
            out += "# \(p.name)\n\n"
            for s in p.sections {
                out += "## \(s.title.isEmpty ? "Untitled section" : s.title)\n\n"
                for i in s.items {
                    out += "- [\(i.done ? "x" : " ")] \(i.title)\n"
                    for n in i.notes where !n.text.isEmpty {
                        out += "    - \(n.text.replacingOccurrences(of: "\n", with: " "))\n"
                    }
                    if let at = i.remindAt {
                        out += "    - Reminder: \(at.formatted(date: .abbreviated, time: .shortened))\n"
                    }
                }
                out += "\n"
            }
        }
        return out
    }

    /// Asks where to save, then writes the file.
    static func save(_ projects: [Project], suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = suggestedName + ".md"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? markdown(projects).write(to: url, atomically: true, encoding: .utf8)
    }
}
