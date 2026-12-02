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
    /// Display name of whoever changed it last (shown on shared projects).
    var editedBy: String?
    /// When each field ("title", "done", "notes", "remind") last changed, so two people
    /// editing different things on the same item at once both keep their change.
    var fieldTimes: [String: Date] = [:]

    static let fields = ["title", "done", "notes", "remind"]

    /// Stamps the fields that differ from `old`.
    mutating func stampChanges(from old: ChecklistItem, at now: Date) {
        if title != old.title { fieldTimes["title"] = now }
        if done != old.done { fieldTimes["done"] = now }
        if notes != old.notes { fieldTimes["notes"] = now }
        if remindAt != old.remindAt { fieldTimes["remind"] = now }
    }

    init() {}

    /// All notes as one block of text (used for reminder notifications).
    var noteText: String {
        notes.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, done, notes, note, remindAt, updatedAt, editedBy, fieldTimes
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
        editedBy = try c.decodeIfPresent(String.self, forKey: .editedBy)
        fieldTimes = try c.decodeIfPresent([String: Date].self, forKey: .fieldTimes) ?? [:]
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
        try c.encodeIfPresent(editedBy, forKey: .editedBy)
        try c.encode(fieldTimes, forKey: .fieldTimes)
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

// MARK: - Shared projects

/// One shared project, stored as its own file inside a folder shared through iCloud Drive.
struct SharedProjectFile: Codable {
    static let fileName = "stickist-project.json"
    static let maxActivity = 200

    var version = 1
    var project: Project
    var tombstones: [String: Date] = [:]
    var activity: [ActivityEvent] = []

    init(project: Project) { self.project = project }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        project = try c.decode(Project.self, forKey: .project)
        tombstones = try c.decodeIfPresent([String: Date].self, forKey: .tombstones) ?? [:]
        activity = try c.decodeIfPresent([ActivityEvent].self, forKey: .activity) ?? []
    }

    /// Everyone who has touched the project, most recent first.
    var people: [String] {
        var seen = Set<String>()
        var out: [String] = []
        let editors = project.sections.flatMap(\.items).sorted { $0.updatedAt > $1.updatedAt }.compactMap(\.editedBy)
        for name in activity.map(\.who) + editors where seen.insert(name).inserted { out.append(name) }
        return out
    }
}

/// "Maria checked “Order parts”". `subject` is the item or section it's about.
struct ActivityEvent: Codable, Identifiable, Hashable {
    var id = UUID()
    var at = Date()
    var who: String
    var verb: String
    var target: String
    var subject: UUID?
}

enum Activity {
    /// Describes what changed between two versions of a project, as (verb, target, subject).
    static func changes(from a: Project, to b: Project) -> [(String, String, UUID?)] {
        var out: [(String, String, UUID?)] = []
        if a.name != b.name { out.append(("renamed the project to", b.name, b.id)) }

        let oldSections = Dictionary(a.sections.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        let newSections = Dictionary(b.sections.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        for s in b.sections {
            if let old = oldSections[s.id] {
                if old.title != s.title, !s.title.isEmpty {
                    out.append((old.title.isEmpty ? "added section" : "renamed a section to", s.title, s.id))
                }
            } else if !s.title.isEmpty {
                out.append(("added section", s.title, s.id))
            }
        }
        for s in a.sections where newSections[s.id] == nil && !s.title.isEmpty {
            out.append(("deleted section", s.title, s.id))
        }

        func index(_ p: Project) -> [UUID: (ChecklistItem, UUID)] {
            var d: [UUID: (ChecklistItem, UUID)] = [:]
            for s in p.sections { for i in s.items { d[i.id] = (i, s.id) } }
            return d
        }
        let before = index(a), after = index(b)
        var added: [(String, UUID, UUID)] = []   // title, item, section
        for (id, (item, sid)) in after {
            let name = item.title
            guard let prior = before[id] else {
                if !name.isEmpty { added.append((name, id, sid)) }
                continue
            }
            let (old, oldSid) = prior
            if old.title != name, !name.isEmpty { out.append((old.title.isEmpty ? "added" : "renamed", name, id)) }
            if old.done != item.done { out.append((item.done ? "checked" : "unchecked", name, id)) }
            if old.notes != item.notes { out.append(("edited notes on", name, id)) }
            if old.remindAt != item.remindAt {
                let verb = item.remindAt == nil ? "cleared the reminder on" : old.remindAt == nil ? "set a reminder on" : "changed the reminder on"
                out.append((verb, name, id))
            }
            if oldSid != sid, let s = newSections[sid] {
                out.append(("moved", "\(name)” to “\(s.title)", id))
            }
        }
        for (id, (item, _)) in before where after[id] == nil && !item.title.isEmpty {
            out.append(("deleted", item.title, id))
        }
        // A pasted list is one entry ("added 263 items to Dealers"), not hundreds.
        if added.count > 3 {
            for (sid, group) in Dictionary(grouping: added, by: { $0.2 }) {
                let section = newSections[sid]?.title ?? ""
                out.append(("added \(group.count) items to", section.isEmpty ? b.name : section, sid))
            }
        } else {
            for (title, id, _) in added { out.append(("added", title, id)) }
        }
        return out.filter { !$0.1.isEmpty }
    }

    /// Adds events, folding repeats (typing a title, toggling twice) from the same person
    /// on the same thing within two minutes into one entry.
    static func record(_ changes: [(String, String, UUID?)], by who: String, into log: inout [ActivityEvent]) {
        let now = Date()
        for (verb, target, subject) in changes {
            if let k = log.prefix(10).firstIndex(where: {
                $0.who == who && $0.subject == subject && now.timeIntervalSince($0.at) < 120 &&
                ($0.verb == verb || ($0.verb == "added" && verb == "renamed") ||
                 ($0.verb == "checked" && verb == "unchecked") || ($0.verb == "unchecked" && verb == "checked"))
            }) {
                var e = log.remove(at: k)
                if e.verb != "added" { e.verb = verb }
                e.target = target
                e.at = now
                log.insert(e, at: 0)
            } else {
                log.insert(ActivityEvent(who: who, verb: verb, target: target, subject: subject), at: 0)
            }
        }
        if log.count > SharedProjectFile.maxActivity { log.removeLast(log.count - SharedProjectFile.maxActivity) }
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

    static func shared(local: SharedProjectFile, remote: SharedProjectFile) -> SharedProjectFile {
        var out = local
        out.tombstones = local.tombstones.merging(remote.tombstones) { max($0, $1) }
        out.project = project(local.project, remote.project, out.tombstones)
        var byID: [UUID: ActivityEvent] = [:]
        for e in local.activity + remote.activity {
            if let have = byID[e.id], have.at >= e.at { continue }
            byID[e.id] = e
        }
        out.activity = Array(byID.values.sorted { $0.at > $1.at }.prefix(SharedProjectFile.maxActivity))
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
        s.items = list(l.items, r.items, localFirst: localNewer, dead) { li, ri in item(li, ri) }
        return s
    }

    /// Field by field: each of title / checked / notes / reminder comes from whichever side
    /// changed it last. Both people checking the same item simply leaves it checked.
    static func item(_ l: ChecklistItem, _ r: ChecklistItem) -> ChecklistItem {
        var out = l.updatedAt >= r.updatedAt ? l : r
        func localWins(_ f: String) -> Bool {
            (l.fieldTimes[f] ?? .distantPast) >= (r.fieldTimes[f] ?? .distantPast)
        }
        if l.fieldTimes.isEmpty && r.fieldTimes.isEmpty { return out }   // files from older versions
        out.title = localWins("title") ? l.title : r.title
        out.done = localWins("done") ? l.done : r.done
        out.notes = localWins("notes") ? l.notes : r.notes
        out.remindAt = localWins("remind") ? l.remindAt : r.remindAt
        out.fieldTimes = l.fieldTimes.merging(r.fieldTimes) { max($0, $1) }
        out.updatedAt = max(l.updatedAt, r.updatedAt)
        return out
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
