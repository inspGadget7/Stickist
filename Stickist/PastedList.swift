import AppKit

/// Turns pasted multi-line text into checklist items: one item per non-empty line,
/// with list markers ("- ", "• ", "1. ", "[ ] ") removed and "[x]" lines checked.
enum PastedList {
    struct Line: Equatable {
        var title: String
        var done = false
    }

    /// A paste waiting for "Add N Items" / "Keep as One Item".
    struct Pending {
        var text: String        // everything pasted, line breaks included
        var lines: [Line]
        var typedBefore: String // what was in the field before the paste
    }

    /// The lines of `text`, or nil if it isn't a list (fewer than two non-empty lines).
    static func lines(_ text: String) -> [Line]? {
        let marker = try? NSRegularExpression(pattern: #"^(?:[-*•‣◦]\s+)?(?:\[([ xX])\]\s+)?(?:\d{1,3}[.)]\s+)?"#)
        let result: [Line] = text.components(separatedBy: .newlines).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }
            let ns = NSRange(line.startIndex..., in: line)
            guard let m = marker?.firstMatch(in: line, range: ns), let r = Range(m.range, in: line) else {
                return Line(title: line)
            }
            let done = Range(m.range(at: 1), in: line).map { line[$0].lowercased() == "x" } ?? false
            let title = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            return title.isEmpty ? nil : Line(title: title, done: done)
        }
        return result.count >= 2 ? result : nil
    }

    /// If a text field's value just changed because a multi-line list was pasted into it,
    /// returns the pasted list. Checks the clipboard, since a single-line field may have
    /// already turned the line breaks into spaces.
    static func pasted(old: String, new: String) -> (text: String, lines: [Line])? {
        let inserted = new.count - old.count
        guard inserted >= 3,
              let clip = NSPasteboard.general.string(forType: .string),
              clip.contains(where: \.isNewline),
              let lines = lines(clip) else { return nil }
        // Typing never adds this much at once, so this change was the paste.
        let pastedLength = clip.trimmingCharacters(in: .whitespacesAndNewlines).count
        guard Double(inserted) >= Double(pastedLength) * 0.8 else { return nil }
        return (clip.trimmingCharacters(in: .whitespacesAndNewlines), lines)
    }
}
