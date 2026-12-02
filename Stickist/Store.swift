import Foundation
import Observation

/// A shared project: its own file inside a folder shared through iCloud Drive.
struct SharedProject {
    var folder: URL
    var file: SharedProjectFile
    var lastDiskBytes: Data?
    var fileURL: URL { folder.appending(path: SharedProjectFile.fileName) }
}

/// Holds everything in memory (a few KB) and keeps it in sync with small JSON files
/// in iCloud Drive: one for your private projects, one per shared project.
/// No timers or polling: it saves 0.4s after you stop typing and reloads only when
/// macOS reports a folder changed or the app comes to the front.
@MainActor @Observable
final class Store {
    static let shared = Store()

    private(set) var data = AppData()
    private(set) var sharedProjects: [SharedProject] = []
    /// Set if the file on disk can't be read. Saving is paused so nothing gets overwritten.
    private(set) var loadError: String?
    let folderURL: URL
    let iCloudRoot: URL?
    var usesICloud: Bool { iCloudRoot != nil }

    @ObservationIgnored var openProject: ((UUID) -> Void)?
    @ObservationIgnored var openDashboard: (() -> Void)?
    private let fileURL: URL
    @ObservationIgnored private var lastDiskBytes: Data?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var syncing = false
    @ObservationIgnored private var syncAgain = false
    @ObservationIgnored private var watchers: [URL: DispatchSourceFileSystemObject] = [:]

    /// The name shown to the people you share with. Set in Stickist → Settings.
    var myName: String {
        let n = UserDefaults.standard.string(forKey: "displayName")?.trimmingCharacters(in: .whitespaces) ?? ""
        return n.isEmpty ? NSFullUserName() : n
    }

    private init() {
        let fm = FileManager.default
        let icloud = fm.homeDirectoryForCurrentUser
            .appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
        if fm.fileExists(atPath: icloud.path) {
            iCloudRoot = icloud
            folderURL = icloud.appending(path: "Stickist", directoryHint: .isDirectory)
        } else {
            iCloudRoot = nil
            folderURL = URL.applicationSupportDirectory.appending(path: "Stickist", directoryHint: .isDirectory)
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
        findSharedProjects()
    }

    func start() {
        watch(folderURL)
        if let iCloudRoot { watch(iCloudRoot) }   // a newly accepted share appears here
        Reminders.reconcile(projects)
        Task { await sync() }
    }

    // MARK: - Lookup

    /// Private and shared projects together, as the Projects window lists them.
    var projects: [Project] {
        let shared = sharedProjects.map(\.file.project)
        let sharedIDs = Set(shared.map(\.id))
        return data.projects.filter { !sharedIDs.contains($0.id) } + shared
    }

    func project(_ id: UUID) -> Project? { projects.first { $0.id == id } }

    func isShared(_ id: UUID) -> Bool { sharedProjects.contains { $0.file.project.id == id } }

    func sharedFile(_ id: UUID) -> SharedProjectFile? {
        sharedProjects.first { $0.file.project.id == id }?.file
    }

    func sharedFolder(_ id: UUID) -> URL? {
        sharedProjects.first { $0.file.project.id == id }?.folder
    }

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

    /// Every edit goes through here. On a shared project it also records who did what.
    func updateProject(_ pid: UUID, _ body: (inout Project) -> Void) {
        if let k = sharedProjects.firstIndex(where: { $0.file.project.id == pid }) {
            let before = sharedProjects[k].file.project
            body(&sharedProjects[k].file.project)
            sharedProjects[k].file.project.updatedAt = Date()
            let after = sharedProjects[k].file.project
            Activity.record(Activity.changes(from: before, to: after), by: myName,
                            into: &sharedProjects[k].file.activity)
            changed()
            return
        }
        guard let i = data.projects.firstIndex(where: { $0.id == pid }) else { return }
        body(&data.projects[i])
        data.projects[i].updatedAt = Date()
        changed()
    }

    func deleteProject(_ pid: UUID) {
        if let folder = sharedFolder(pid) {
            // Moving the shared folder to the Trash takes you off the share
            // (or, for the owner, stops sharing it).
            try? FileManager.default.trashItem(at: folder, resultingItemURL: nil)
            unwatch(folder)
            sharedProjects.removeAll { $0.folder == folder }
            Reminders.reconcile(projects)
            return
        }
        guard let p = project(pid) else { return }
        bury([pid] + p.sections.map(\.id) + p.sections.flatMap { $0.items.map(\.id) }, in: pid)
        data.projects.removeAll { $0.id == pid }
        changed()
    }

    /// Brings a shared project back into your private list and moves its shared folder
    /// to the Trash (for the owner that ends the share; for others it leaves it).
    func makePrivate(_ pid: UUID) {
        guard let entry = sharedProjects.first(where: { $0.file.project.id == pid }) else { return }
        var p = entry.file.project
        p.updatedAt = Date()   // newer than the tombstone left when it was shared, so it comes back on both Macs
        data.tombstones.removeValue(forKey: pid.uuidString)
        data.projects.removeAll { $0.id == pid }
        data.projects.insert(p, at: 0)
        try? FileManager.default.trashItem(at: entry.folder, resultingItemURL: nil)
        unwatch(entry.folder)
        sharedProjects.removeAll { $0.folder == entry.folder }
        changed()
    }

    /// Moves a private project into its own iCloud Drive folder, ready to share in Finder.
    /// Returns the folder.
    func shareProject(_ pid: UUID) throws -> URL {
        guard let root = iCloudRoot else { throw ShareError.noICloud }
        guard let p = data.projects.first(where: { $0.id == pid }) else { throw ShareError.notFound }
        let fm = FileManager.default
        let base = "Stickist · " + p.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        var folder = root.appending(path: base, directoryHint: .isDirectory)
        var n = 2
        while fm.fileExists(atPath: folder.path) {
            folder = root.appending(path: "\(base) \(n)", directoryHint: .isDirectory)
            n += 1
        }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        var file = SharedProjectFile(project: p)
        Activity.record([("shared", p.name, p.id)], by: myName, into: &file.activity)
        let bytes = try Self.encoder.encode(file)
        guard Self.coordinatedWrite(bytes, to: folder.appending(path: SharedProjectFile.fileName),
                                    backupDir: nil, resolveConflicts: false) else { throw ShareError.writeFailed }

        sharedProjects.append(SharedProject(folder: folder, file: file, lastDiskBytes: bytes))
        watch(folder)
        // It now lives in the shared folder, so it leaves your private list (on both Macs).
        data.tombstones[pid.uuidString] = Date()
        data.projects.removeAll { $0.id == pid }
        changed()
        return folder
    }

    enum ShareError: LocalizedError {
        case noICloud, notFound, writeFailed
        var errorDescription: String? {
            switch self {
            case .noICloud: "iCloud Drive is turned off on this Mac. Turn it on in System Settings → Apple Account → iCloud."
            case .notFound: "That project couldn't be found."
            case .writeFailed: "Couldn't create the shared folder in iCloud Drive."
            }
        }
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
        bury([sid] + s.items.map(\.id), in: pid)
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
        item.editedBy = myName
        let now = Date()
        ChecklistItem.fields.forEach { item.fieldTimes[$0] = now }
        updateSection(pid, sid) { s in
            if let after, let k = s.items.firstIndex(where: { $0.id == after }) {
                s.items.insert(item, at: k + 1)
            } else {
                s.items.append(item)
            }
        }
        return item.id
    }

    /// Adds many items in one change (a pasted list), at the end or right after `after`.
    @discardableResult
    func addItems(_ pid: UUID, _ sid: UUID, _ lines: [PastedList.Line], after: UUID? = nil) -> [UUID] {
        let now = Date()
        let me = myName
        let items: [ChecklistItem] = lines.map { line in
            var item = ChecklistItem()
            item.title = line.title
            item.done = line.done
            item.editedBy = me
            ChecklistItem.fields.forEach { item.fieldTimes[$0] = now }
            return item
        }
        updateSection(pid, sid) { s in
            if let after, let k = s.items.firstIndex(where: { $0.id == after }) {
                s.items.insert(contentsOf: items, at: k + 1)
            } else {
                s.items.append(contentsOf: items)
            }
        }
        return items.map(\.id)
    }

    func updateItem(_ pid: UUID, _ sid: UUID, _ iid: UUID, _ body: (inout ChecklistItem) -> Void) {
        let me = myName
        updateSection(pid, sid) { s in
            guard let k = s.items.firstIndex(where: { $0.id == iid }) else { return }
            let old = s.items[k]
            let now = Date()
            body(&s.items[k])
            s.items[k].stampChanges(from: old, at: now)
            s.items[k].updatedAt = now
            s.items[k].editedBy = me
        }
    }

    func deleteItem(_ pid: UUID, _ sid: UUID, _ iid: UUID) {
        bury([iid], in: pid)
        updateSection(pid, sid) { $0.items.removeAll { $0.id == iid } }
    }

    /// Moves an item (from any section of the project) into `sid`, before `before` or at the end.
    func moveItem(_ pid: UUID, _ iid: UUID, to sid: UUID, before: UUID?) {
        guard iid != before else { return }
        let me = myName
        updateProject(pid) { p in
            guard let from = p.sections.firstIndex(where: { $0.items.contains { $0.id == iid } }),
                  p.sections.contains(where: { $0.id == sid }) else { return }
            var item = p.sections[from].items.first { $0.id == iid }!
            item.updatedAt = Date()
            item.editedBy = me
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
        for p in projects {
            for s in p.sections where s.items.contains(where: { $0.id == itemID }) {
                updateItem(p.id, s.id, itemID) { $0.done = true }
                return
            }
        }
    }

    // MARK: - Saving & syncing

    private func bury(_ ids: [UUID], in pid: UUID) {
        let now = Date()
        if let k = sharedProjects.firstIndex(where: { $0.file.project.id == pid }) {
            ids.forEach { sharedProjects[k].file.tombstones[$0.uuidString] = now }
        } else {
            ids.forEach { data.tombstones[$0.uuidString] = now }
        }
    }

    private func changed() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    /// Read every file, merge in what the other Mac or person wrote, write back if different.
    func sync() async {
        if syncing { syncAgain = true; return }
        syncing = true
        defer { syncing = false }
        repeat {
            syncAgain = false
            findSharedProjects()
            await syncPrivate()
            for folder in sharedProjects.map(\.folder) { await syncShared(folder) }
        } while syncAgain
        Reminders.reconcile(projects)
    }

    private func syncPrivate() async {
        let url = fileURL
        let disk = await Task.detached { Self.readDisk(url) }.value
        guard apply(disk), let out = bytesToWrite(over: disk) else { return }
        let backups = folderURL.appending(path: "Backups", directoryHint: .isDirectory)
        let ok = await Task.detached {
            Self.coordinatedWrite(out, to: url, backupDir: backups, resolveConflicts: !disk.conflicts.isEmpty)
        }.value
        if ok { lastDiskBytes = out }
    }

    private func syncShared(_ folder: URL) async {
        let url = folder.appending(path: SharedProjectFile.fileName)
        let disk = await Task.detached { Self.readDisk(url) }.value
        guard !disk.failed, let k = sharedProjects.firstIndex(where: { $0.folder == folder }) else { return }
        var entry = sharedProjects[k]
        for extra in disk.conflicts {
            if let other = try? Self.decoder.decode(SharedProjectFile.self, from: extra) {
                entry.file = Merge.shared(local: entry.file, remote: other)
            }
        }
        if let main = disk.main, main != entry.lastDiskBytes {
            // Unreadable (e.g. written by a newer version): leave it alone rather than overwrite.
            guard let remote = try? Self.decoder.decode(SharedProjectFile.self, from: main) else { return }
            entry.file = Merge.shared(local: entry.file, remote: remote)
            entry.lastDiskBytes = main
        }
        sharedProjects[k] = entry
        // Never recreate a shared file that isn't there yet; iCloud may still be downloading it.
        guard disk.main != nil, let out = try? Self.encoder.encode(entry.file),
              out != disk.main || !disk.conflicts.isEmpty else { return }
        let ok = await Task.detached {
            Self.coordinatedWrite(out, to: url, backupDir: nil, resolveConflicts: !disk.conflicts.isEmpty)
        }.value
        if ok, let j = sharedProjects.firstIndex(where: { $0.folder == folder }) {
            sharedProjects[j].lastDiskBytes = out
        }
    }

    /// Blocking save for app quit.
    func flushNow() {
        saveTask?.cancel()
        let disk = Self.readDisk(fileURL)
        if apply(disk), let out = bytesToWrite(over: disk),
           Self.coordinatedWrite(out, to: fileURL, backupDir: folderURL.appending(path: "Backups"),
                                 resolveConflicts: !disk.conflicts.isEmpty) {
            lastDiskBytes = out
        }
        for entry in sharedProjects {
            guard let out = try? Self.encoder.encode(entry.file), out != entry.lastDiskBytes else { continue }
            // Merge first so a last-second edit from someone else isn't lost.
            var file = entry.file
            if let main = Self.readDisk(entry.fileURL).main, main != entry.lastDiskBytes,
               let remote = try? Self.decoder.decode(SharedProjectFile.self, from: main) {
                file = Merge.shared(local: file, remote: remote)
            }
            if let merged = try? Self.encoder.encode(file) {
                _ = Self.coordinatedWrite(merged, to: entry.fileURL, backupDir: nil, resolveConflicts: false)
            }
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

    /// Looks at the top level of iCloud Drive for shared project folders: ones you
    /// shared, and ones others shared with you (they appear there once accepted).
    /// One directory listing, so it's cheap to run on every sync.
    private func findSharedProjects() {
        guard let root = iCloudRoot else { return }
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                   options: [.skipsHiddenFiles])) ?? []
        var present = Set<URL>()
        for folder in folders where (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            let file = folder.appending(path: SharedProjectFile.fileName)
            let placeholder = folder.appending(path: ".\(SharedProjectFile.fileName).icloud")
            if fm.fileExists(atPath: placeholder.path) { try? fm.startDownloadingUbiquitousItem(at: file) }
            guard fm.fileExists(atPath: file.path) else { continue }
            present.insert(folder.standardizedFileURL)
            guard !sharedProjects.contains(where: { $0.folder.standardizedFileURL == folder.standardizedFileURL }),
                  let bytes = Self.readDisk(file).main,
                  let decoded = try? Self.decoder.decode(SharedProjectFile.self, from: bytes),
                  !sharedProjects.contains(where: { $0.file.project.id == decoded.project.id }) else { continue }
            sharedProjects.append(SharedProject(folder: folder, file: decoded, lastDiskBytes: bytes))
            watch(folder)
        }
        // Folders that were removed or un-shared drop off the list.
        for gone in sharedProjects where !present.contains(gone.folder.standardizedFileURL) {
            unwatch(gone.folder)
        }
        sharedProjects.removeAll { !present.contains($0.folder.standardizedFileURL) }
    }

    private func watch(_ folder: URL) {
        guard watchers[folder] == nil else { return }
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                                                            eventMask: [.write, .rename, .delete],
                                                            queue: .main)
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.changedOnDisk() }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        watchers[folder] = src
    }

    private func unwatch(_ folder: URL) {
        watchers.removeValue(forKey: folder)?.cancel()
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

    nonisolated private static func coordinatedWrite(_ bytes: Data, to url: URL, backupDir: URL?,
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
        if ok, let backupDir { dailyBackup(bytes, in: backupDir) }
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
