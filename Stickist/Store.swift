import Foundation
import Observation

/// Holds everything in memory (a few KB) and keeps it in sync with one JSON file
/// in iCloud Drive. No timers or polling: it saves 0.4s after you stop typing and
/// reloads only when macOS reports the folder changed or the app comes to the front.
@MainActor @Observable
final class Store {
    static let shared = Store()

    private(set) var data = AppData()
    /// Set if the file on disk can't be read. Saving is paused so nothing gets overwritten.
    private(set) var loadError: String?
    let folderURL: URL
    let usesICloud: Bool

    @ObservationIgnored var openProject: ((UUID) -> Void)?
    @ObservationIgnored var openDashboard: (() -> Void)?
    private let fileURL: URL
    @ObservationIgnored private var lastDiskBytes: Data?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var syncing = false
    @ObservationIgnored private var syncAgain = false
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?

    private init() {
        let fm = FileManager.default
        let icloud = fm.homeDirectoryForCurrentUser
            .appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
        if fm.fileExists(atPath: icloud.path) {
            folderURL = icloud.appending(path: "Stickist", directoryHint: .isDirectory)
            usesICloud = true
        } else {
            folderURL = URL.applicationSupportDirectory.appending(path: "Stickist", directoryHint: .isDirectory)
            usesICloud = false
        }
        fileURL = folderURL.appending(path: "stickist.json")
        try? fm.createDirectory(at: folderURL, withIntermediateDirectories: true)

        // First paint from whatever is on disk right now.
        if let bytes = Self.readDisk(fileURL).main {
            do {
                data = try Self.decoder.decode(AppData.self, from: bytes)
                lastDiskBytes = bytes
            } catch {
                loadError = "Couldn't read \(fileURL.lastPathComponent): \(error.localizedDescription)"
            }
        }
    }

    func start() {
        startWatching()
        Reminders.reconcile(data)
        Task { await sync() }
    }

    // MARK: - Lookup

    func project(_ id: UUID) -> Project? { data.projects.first { $0.id == id } }

    // MARK: - Projects

    @discardableResult
    func addProject(named name: String) -> UUID {
        var p = Project(name: name.isEmpty ? "New Project" : name)
        p.color = StickyColor.allCases.filter { $0 != .gray }[data.projects.count % 6]
        p.sections = [ProjectSection(title: "To Do")]
        data.projects.insert(p, at: 0)
        changed()
        return p.id
    }

    func updateProject(_ pid: UUID, _ body: (inout Project) -> Void) {
        guard let i = data.projects.firstIndex(where: { $0.id == pid }) else { return }
        body(&data.projects[i])
        data.projects[i].updatedAt = Date()
        changed()
    }

    func deleteProject(_ pid: UUID) {
        guard let p = project(pid) else { return }
        let now = Date()
        bury(pid, now)
        for s in p.sections {
            bury(s.id, now)
            s.items.forEach { bury($0.id, now) }
        }
        data.projects.removeAll { $0.id == pid }
        changed()
    }

    // MARK: - Sections

    @discardableResult
    func addSection(to pid: UUID) -> UUID {
        let s = ProjectSection()
        updateProject(pid) { $0.sections.append(s) }
        return s.id
    }

    func updateSection(_ pid: UUID, _ sid: UUID, _ body: (inout ProjectSection) -> Void) {
        updateProject(pid) { p in
            guard let j = p.sections.firstIndex(where: { $0.id == sid }) else { return }
            body(&p.sections[j])
            p.sections[j].updatedAt = Date()
        }
    }

    func deleteSection(_ pid: UUID, _ sid: UUID) {
        guard let s = project(pid)?.sections.first(where: { $0.id == sid }) else { return }
        let now = Date()
        bury(sid, now)
        s.items.forEach { bury($0.id, now) }
        updateProject(pid) { $0.sections.removeAll { $0.id == sid } }
    }

    func moveSection(_ pid: UUID, _ sid: UUID, by offset: Int) {
        updateProject(pid) { p in
            guard let j = p.sections.firstIndex(where: { $0.id == sid }) else { return }
            let k = j + offset
            guard p.sections.indices.contains(k) else { return }
            p.sections.swapAt(j, k)
        }
    }

    // MARK: - Items

    /// Adds an empty item at the end of the section, or right after `after`.
    @discardableResult
    func addItem(_ pid: UUID, _ sid: UUID, title: String = "", after: UUID? = nil) -> UUID {
        var item = ChecklistItem()
        item.title = title
        updateSection(pid, sid) { s in
            if let after, let k = s.items.firstIndex(where: { $0.id == after }) {
                s.items.insert(item, at: k + 1)
            } else {
                s.items.append(item)
            }
        }
        return item.id
    }

    func updateItem(_ pid: UUID, _ sid: UUID, _ iid: UUID, _ body: (inout ChecklistItem) -> Void) {
        updateSection(pid, sid) { s in
            guard let k = s.items.firstIndex(where: { $0.id == iid }) else { return }
            body(&s.items[k])
            s.items[k].updatedAt = Date()
        }
    }

    func deleteItem(_ pid: UUID, _ sid: UUID, _ iid: UUID) {
        bury(iid, Date())
        updateSection(pid, sid) { $0.items.removeAll { $0.id == iid } }
    }

    /// Moves an item (from any section of the project) into `sid`, before `before` or at the end.
    func moveItem(_ pid: UUID, _ iid: UUID, to sid: UUID, before: UUID?) {
        guard iid != before else { return }
        updateProject(pid) { p in
            guard let from = p.sections.firstIndex(where: { $0.items.contains { $0.id == iid } }),
                  p.sections.contains(where: { $0.id == sid }) else { return }
            var item = p.sections[from].items.first { $0.id == iid }!
            item.updatedAt = Date()
            p.sections[from].items.removeAll { $0.id == iid }
            p.sections[from].updatedAt = Date()
            let to = p.sections.firstIndex { $0.id == sid }!
            if let before, let k = p.sections[to].items.firstIndex(where: { $0.id == before }) {
                p.sections[to].items.insert(item, at: k)
            } else {
                p.sections[to].items.append(item)
            }
            p.sections[to].updatedAt = Date()
        }
    }

    /// Used by the "Mark Done" button on a reminder notification.
    func markDone(itemID: UUID) {
        for p in data.projects {
            for s in p.sections where s.items.contains(where: { $0.id == itemID }) {
                updateItem(p.id, s.id, itemID) { $0.done = true }
                return
            }
        }
    }

    // MARK: - Saving & syncing

    private func bury(_ id: UUID, _ when: Date) { data.tombstones[id.uuidString] = when }

    private func changed() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    /// Read the file, merge in anything the other Mac wrote, write back if different.
    func sync() async {
        if syncing { syncAgain = true; return }
        syncing = true
        defer { syncing = false }
        repeat {
            syncAgain = false
            let url = fileURL
            let disk = await Task.detached { Self.readDisk(url) }.value
            guard apply(disk), let out = bytesToWrite(over: disk) else { continue }
            let backups = folderURL.appending(path: "Backups", directoryHint: .isDirectory)
            let ok = await Task.detached {
                Self.coordinatedWrite(out, to: url, backupDir: backups, resolveConflicts: !disk.conflicts.isEmpty)
            }.value
            if ok { lastDiskBytes = out }
        } while syncAgain
        Reminders.reconcile(data)
    }

    /// Blocking save for app quit.
    func flushNow() {
        saveTask?.cancel()
        let disk = Self.readDisk(fileURL)
        guard apply(disk), let out = bytesToWrite(over: disk) else { return }
        if Self.coordinatedWrite(out, to: fileURL, backupDir: folderURL.appending(path: "Backups"),
                                 resolveConflicts: !disk.conflicts.isEmpty) {
            lastDiskBytes = out
        }
    }

    /// Merges disk contents (and any iCloud conflict copies) into memory.
    /// Returns false if the file can't be read, which pauses saving.
    private func apply(_ disk: DiskState) -> Bool {
        if disk.failed {
            loadError = "Couldn't open \(fileURL.lastPathComponent) in iCloud Drive. Saving is paused; it will retry automatically."
            return false
        }
        for extra in disk.conflicts {
            if let other = try? Self.decoder.decode(AppData.self, from: extra) {
                data = Merge.data(local: data, remote: other)
            }
        }
        guard let main = disk.main, main != lastDiskBytes else { loadError = nil; return true }
        do {
            let remote = try Self.decoder.decode(AppData.self, from: main)
            data = Merge.data(local: data, remote: remote)
            lastDiskBytes = main
            loadError = nil
            return true
        } catch {
            loadError = "Couldn't read \(fileURL.lastPathComponent): \(error.localizedDescription). Saving is paused so nothing gets overwritten."
            return false
        }
    }

    private func bytesToWrite(over disk: DiskState) -> Data? {
        // Never create an empty file: on a new Mac iCloud may still be downloading the real one.
        if disk.main == nil && data.projects.isEmpty && data.tombstones.isEmpty { return nil }
        guard let out = try? Self.encoder.encode(data), out != disk.main || !disk.conflicts.isEmpty else { return nil }
        return out
    }

    private func startWatching() {
        let fd = open(folderURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                                                            eventMask: [.write, .rename, .delete],
                                                            queue: .main)
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.changedOnDisk() }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        watcher = src
    }

    private func changedOnDisk() {
        Task { await sync() }
    }

    // MARK: - File IO (off the main thread)

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    struct DiskState: Sendable {
        var main: Data?
        var conflicts: [Data] = []
        var failed = false
    }

    nonisolated private static func readDisk(_ url: URL) -> DiskState {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            // iCloud "Optimize Mac Storage" may have evicted it; ask for it back.
            try? fm.startDownloadingUbiquitousItem(at: url)
            return DiskState(main: nil)
        }
        var state = DiskState(main: nil)
        var coordError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { u in
            do { state.main = try Data(contentsOf: u) } catch { state.failed = true }
            for v in NSFileVersion.unresolvedConflictVersionsOfItem(at: u) ?? [] {
                if let d = try? Data(contentsOf: v.url) { state.conflicts.append(d) }
            }
        }
        if coordError != nil { state.failed = true }
        return state
    }

    nonisolated private static func coordinatedWrite(_ bytes: Data, to url: URL, backupDir: URL,
                                                     resolveConflicts: Bool) -> Bool {
        var ok = false
        var coordError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { u in
            ok = (try? bytes.write(to: u, options: .atomic)) != nil
            if ok && resolveConflicts {
                // Their contents were merged above, so the copies can go.
                for v in NSFileVersion.unresolvedConflictVersionsOfItem(at: u) ?? [] { v.isResolved = true }
                try? NSFileVersion.removeOtherVersionsOfItem(at: u)
            }
        }
        if ok { dailyBackup(bytes, in: backupDir) }
        return ok
    }

    /// One copy per day, last 14 kept.
    nonisolated private static func dailyBackup(_ bytes: Data, in dir: URL) {
        let fm = FileManager.default
        let day = Date().formatted(.iso8601.year().month().day())
        let file = dir.appending(path: "stickist-\(day).json")
        guard !fm.fileExists(atPath: file.path) else { return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? bytes.write(to: file, options: .atomic)
        let old = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasPrefix("stickist-") }.sorted().dropLast(14)
        old.forEach { try? fm.removeItem(at: dir.appending(path: $0)) }
    }
}
