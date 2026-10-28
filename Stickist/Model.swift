import Foundation

// Plain value types, saved as one small JSON file. Every field decodes with a
// default so older files keep loading after new fields are added.

enum StickyColor: String, Codable, CaseIterable, Identifiable {
    case yellow, orange, pink, purple, blue, green, gray
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
}

struct ItemNote: Codable, Identifiable, Hashable {
    var id = UUID()
    var text = ""
}

struct ChecklistItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var title = ""
    var done = false
    var notes: [ItemNote] = []
    var remindAt: Date?
    var updatedAt = Date()

    init() {}

    /// All notes as one block of text (used for reminder notifications).
    var noteText: String {
        notes.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, done, notes, note, remindAt, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        if let list = try c.decodeIfPresent([ItemNote].self, forKey: .notes) {
            notes = list
        } else if let single = try c.decodeIfPresent(String.self, forKey: .note), !single.isEmpty {
            notes = [ItemNote(text: single)]   // files from the one-note version
        }
        remindAt = try c.decodeIfPresent(Date.self, forKey: .remindAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(done, forKey: .done)
        try c.encode(notes, forKey: .notes)
        try c.encode(noteText, forKey: .note)   // so an older copy of the app on the other Mac still sees them
        try c.encodeIfPresent(remindAt, forKey: .remindAt)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

struct ProjectSection: Codable, Identifiable, Hashable {
    var id = UUID()
    var title = ""
    var color: StickyColor?
    var collapsed = false
    var items: [ChecklistItem] = []
    var updatedAt = Date()

    init(title: String = "") { self.title = title }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        color = try? c.decodeIfPresent(StickyColor.self, forKey: .color)
        collapsed = try c.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false
        items = try c.decodeIfPresent([ChecklistItem].self, forKey: .items) ?? []
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
    }

    var doneCount: Int { items.filter(\.done).count }
}

struct Project: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = "New Project"
    var color: StickyColor = .yellow
    /// 0 = clear glass, 1 = solid sticky note.
    var tint: Double = 0.45
    var archived = false
    var sections: [ProjectSection] = []
    var createdAt = Date()
    var updatedAt = Date()

    init(name: String) { self.name = name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Untitled"
        color = (try? c.decodeIfPresent(StickyColor.self, forKey: .color)) ?? .yellow
        tint = try c.decodeIfPresent(Double.self, forKey: .tint) ?? 0.45
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        sections = try c.decodeIfPresent([ProjectSection].self, forKey: .sections) ?? []
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
    }

    var totalCount: Int { sections.reduce(0) { $0 + $1.items.count } }
    var doneCount: Int { sections.reduce(0) { $0 + $1.doneCount } }
    var progress: Double { totalCount == 0 ? 0 : Double(doneCount) / Double(totalCount) }
    var nextItem: ChecklistItem? {
        sections.lazy.flatMap(\.items).first { !$0.done && !$0.title.isEmpty }
    }
}

struct AppData: Codable {
    var version = 1
    var projects: [Project] = []
    /// Deleted ids -> deletion time, so a delete on one Mac wins over a stale copy on the other.
    var tombstones: [String: Date] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        projects = try c.decodeIfPresent([Project].self, forKey: .projects) ?? []
        tombstones = try c.decodeIfPresent([String: Date].self, forKey: .tombstones) ?? [:]
    }
}

// MARK: - Merging two copies (this Mac vs. the file iCloud brought in)

protocol Mergeable: Identifiable where ID == UUID {
    var updatedAt: Date { get }
}
extension ChecklistItem: Mergeable {}
extension ProjectSection: Mergeable {}
extension Project: Mergeable {}

enum Merge {
    static func data(local: AppData, remote: AppData) -> AppData {
        var out = AppData()
        out.tombstones = local.tombstones.merging(remote.tombstones) { max($0, $1) }
        let cutoff = Date().addingTimeInterval(-60 * 24 * 3600)
        out.tombstones = out.tombstones.filter { $0.value > cutoff }
        let dead = out.tombstones
        out.projects = list(local.projects, remote.projects, localFirst: true, dead) { l, r in
            project(l, r, dead)
        }
        return out
    }

    static func project(_ l: Project, _ r: Project, _ dead: [String: Date]) -> Project {
        let localNewer = l.updatedAt >= r.updatedAt
        var p = localNewer ? l : r
        p.sections = list(l.sections, r.sections, localFirst: localNewer, dead) { ls, rs in
            section(ls, rs, dead)
        }
        return p
    }

    static func section(_ l: ProjectSection, _ r: ProjectSection, _ dead: [String: Date]) -> ProjectSection {
        let localNewer = l.updatedAt >= r.updatedAt
        var s = localNewer ? l : r
        s.items = list(l.items, r.items, localFirst: localNewer, dead) { li, ri in
            li.updatedAt >= ri.updatedAt ? li : ri
        }
        return s
    }

    /// Union by id. Order follows whichever parent was edited last; anything only the
    /// other side has is appended. Ids deleted after their last edit are dropped.
    static func list<T: Mergeable>(_ local: [T], _ remote: [T], localFirst: Bool,
                                   _ dead: [String: Date], merge: (T, T) -> T) -> [T] {
        let l = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let r = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<UUID>()
        var out: [T] = []
        for x in (localFirst ? local + remote : remote + local) where seen.insert(x.id).inserted {
            let merged: T
            if let a = l[x.id], let b = r[x.id] { merged = merge(a, b) } else { merged = x }
            if let t = dead[x.id.uuidString], t >= merged.updatedAt { continue }
            out.append(merged)
        }
        return out
    }
}
