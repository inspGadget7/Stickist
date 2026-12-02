import SwiftUI
import AppKit

/// The central window: every project with its progress. Click one to open its sticky.
struct DashboardView: View {
    @Environment(Store.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var newName = ""
    @State private var showArchived = false
    @State private var pendingDelete: Project?
    @State private var pendingPrivate: Project?
    @State private var justShared: URL?
    @State private var shareError: String?

    private var visible: [Project] {
        store.projects.filter { $0.archived == showArchived }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(showArchived ? "Archived" : "Projects").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { showArchived.toggle() } label: {
                    Image(systemName: showArchived ? "tray.full.fill" : "archivebox")
                }
                .buttonStyle(.borderless)
                .help(showArchived ? "Show active projects" : "Show archived projects")
            }
            .padding(.leading, 76).padding(.trailing, 12)
            .frame(height: 32)
            .background(Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()))

            if let err = store.loadError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.red)
                    .padding(8)
                    .onTapGesture { NSWorkspace.shared.activateFileViewerSelecting([store.folderURL]) }
                    .help("Click to show the file in Finder")
            }

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(visible) { p in
                        ProjectCard(project: p, shared: store.isShared(p.id))
                            .onTapGesture { openWindow(id: "project", value: p.id) }
                            .contextMenu { menu(for: p) }
                    }
                    if visible.isEmpty {
                        Text(showArchived ? "Nothing archived." : "No projects yet.\nType a name below to start one.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                            .padding(.top, 40)
                    }
                }
                .padding(12)
            }

            if !showArchived {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill").foregroundStyle(.secondary)
                    TextField("New project…", text: $newName)
                        .textFieldStyle(.plain)
                        .onSubmit(createProject)
                }
                .padding(10)
                .background(.white.opacity(0.08))
            }
        }
        .frame(minWidth: 260, minHeight: 300)
        .containerBackground(for: .window) { GlassBackdrop(tint: StickyColor.gray.color, strength: 0.05) }
        .onAppear {
            store.openProject = { openWindow(id: "project", value: $0) }
            store.openDashboard = { openWindow(id: "dashboard") }
        }
        .confirmationDialog("Delete “\(pendingDelete?.name ?? "")”?",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button(pendingDelete.map { store.isShared($0.id) } == true ? "Remove Shared Project" : "Delete Project",
                   role: .destructive) {
                if let p = pendingDelete { store.deleteProject(p.id) }
            }
        } message: {
            if let p = pendingDelete, store.isShared(p.id) {
                Text("Its folder goes to the Trash. If you shared it, this stops sharing for everyone; if someone shared it with you, you leave the share.")
            } else {
                Text("This removes it from both Macs. Daily backups are kept in the Stickist folder in iCloud Drive.")
            }
        }
        .confirmationDialog("Make “\(pendingPrivate?.name ?? "")” private?",
                            isPresented: Binding(get: { pendingPrivate != nil }, set: { if !$0 { pendingPrivate = nil } })) {
            Button("Make Private") {
                if let p = pendingPrivate { store.makePrivate(p.id) }
            }
        } message: {
            Text("You keep everything as one of your own projects. The shared folder goes to the Trash: if you shared it, others lose access; if it was shared with you, you leave the share.")
        }
        .alert("Invite people", isPresented: Binding(get: { justShared != nil }, set: { if !$0 { justShared = nil } })) {
            Button("Show in Finder") {
                if let f = justShared { NSWorkspace.shared.activateFileViewerSelecting([f]) }
            }
            Button("Later", role: .cancel) {}
        } message: {
            Text("""
            The project now lives in the iCloud Drive folder “\(justShared?.lastPathComponent ?? "")”.

            To invite someone: in Finder, right-click that folder → Share… → choose Collaborate, \
            set “Can make changes”, and send the invite. They need Stickist on their Mac; the \
            project appears in their Projects window once they accept.
            """)
        }
        .alert("Couldn't share", isPresented: Binding(get: { shareError != nil }, set: { if !$0 { shareError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(shareError ?? "")
        }
    }

    private func createProject() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let id = store.addProject(named: name)
        newName = ""
        openWindow(id: "project", value: id)
    }

    @ViewBuilder
    private func menu(for p: Project) -> some View {
        Button("Open") { openWindow(id: "project", value: p.id) }
        Menu("Color") {
            ForEach(StickyColor.allCases) { c in
                Button(c.name) { store.updateProject(p.id) { $0.color = c } }
            }
        }
        Button(p.archived ? "Unarchive" : "Archive") { store.updateProject(p.id) { $0.archived.toggle() } }
        Button("Export as Markdown…") { Exporter.save([p], suggestedName: p.name) }
        Divider()
        if let folder = store.sharedFolder(p.id) {
            Button("Invite People…") {
                NSWorkspace.shared.activateFileViewerSelecting([folder])
                justShared = folder
            }
            Button("Show Shared Folder in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            Button("Make Private…") { pendingPrivate = p }
        } else if store.usesICloud {
            Button("Share…") {
                do { justShared = try store.shareProject(p.id) } catch { shareError = error.localizedDescription }
            }
        }
        Divider()
        Button("Delete…", role: .destructive) { pendingDelete = p }
    }
}

struct ProjectCard: View {
    let project: Project
    var shared = false

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3).fill(project.color.color).frame(width: 6)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(project.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if shared {
                        Image(systemName: "person.2.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                            .help("Shared project")
                    }
                    Spacer()
                    Text("\(project.doneCount)/\(project.totalCount)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                ProgressView(value: project.progress)
                    .progressViewStyle(.linear)
                    .tint(project.color.color)
                    .controlSize(.small)
                if let next = project.nextItem {
                    Text("Next: \(next.title)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else if project.totalCount > 0 {
                    Text("All done 🎉").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .contentShape(Rectangle())
    }
}
