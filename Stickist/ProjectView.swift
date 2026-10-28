import SwiftUI

enum Field: Hashable {
    case item(UUID), note(UUID), newItem(UUID), sectionTitle(UUID)
}

/// One project's sticky window.
struct ProjectWindow: View {
    let projectID: UUID?
    @Environment(Store.self) private var store

    var body: some View {
        if let id = projectID, let project = store.project(id) {
            ProjectView(project: project)
        } else {
            ContentUnavailableView("Project not found", systemImage: "questionmark.folder",
                                   description: Text("It may have been deleted on another Mac."))
                .frame(minWidth: 240, minHeight: 160)
        }
    }
}

struct ProjectView: View {
    let project: Project
    @Environment(Store.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var handle = WindowHandle()
    @State private var collapsed = false
    @State private var showAppearance = false
    @State private var showActivity = false
    /// Edits by others after this get a dot. Set from the last time this window was opened.
    @State private var seenSince = Date.distantFuture
    @AppStorage private var floating: Bool
    @FocusState private var focus: Field?

    private let stripHeight: CGFloat = 32

    init(project: Project) {
        self.project = project
        _floating = AppStorage(wrappedValue: false, "floating.\(project.id.uuidString)")
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !collapsed {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(project.sections) { section in
                            SectionView(projectID: project.id, section: section,
                                        accent: project.color.color, focus: $focus, share: shareContext)
                        }
                        Button {
                            let sid = store.addSection(to: project.id)
                            DispatchQueue.main.async { focus = .sectionTitle(sid) }
                        } label: {
                            Label("Add section", systemImage: "plus")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 4)
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 12)
                }
                // Clicking empty space ends editing (and saves a half-typed item).
                .background { Color.clear.contentShape(Rectangle()).onTapGesture { focus = nil } }
            }
        }
        .environment(\.colorScheme, project.tint > 0.35 ? .light : colorSchemeFromSystem)
        .frame(minWidth: 240, minHeight: collapsed ? stripHeight : 160)
        .containerBackground(for: .window) {
            GlassBackdrop(tint: project.color.color, strength: project.tint)
        }
        .background(WindowAccessor(handle: handle,
                                   autosaveName: "project.\(project.id.uuidString)",
                                   floating: floating))
        .navigationTitle(project.name)
        .onAppear {
            if store.openDashboard == nil { store.openDashboard = { openWindow(id: "dashboard") } }
            let key = "seen.\(project.id.uuidString)"
            let last = UserDefaults.standard.double(forKey: key)
            seenSince = last > 0 ? Date(timeIntervalSince1970: last) : Date()
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key)
        }
    }

    @Environment(\.colorScheme) private var colorSchemeFromSystem

    private var shareContext: ShareContext? {
        store.isShared(project.id) ? ShareContext(me: store.myName, seenSince: seenSince) : nil
    }

    private var header: some View {
        HStack(spacing: 8) {
            TextField("Project name", text: Binding(
                get: { project.name },
                set: { v in store.updateProject(project.id) { $0.name = v } }))
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .fixedSize()

            Spacer(minLength: 8)

            if let file = store.sharedFile(project.id) {
                let people = file.people
                HStack(spacing: -5) {
                    ForEach(people.prefix(2), id: \.self) { Avatar(name: $0, size: 18) }
                    if people.count > 2 {
                        Text("+\(people.count - 2)").font(.caption2).foregroundStyle(.secondary).padding(.leading, 7)
                    }
                }
            }

            Text("\(project.doneCount)/\(project.totalCount)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            if let file = store.sharedFile(project.id) {
                Button { showActivity.toggle() } label: { Image(systemName: "clock") }
                    .help("Activity")
                    .popover(isPresented: $showActivity, arrowEdge: .bottom) {
                        ActivityView(file: file, me: store.myName)
                    }
            }

            Button { openWindow(id: "dashboard") } label: { Image(systemName: "square.grid.2x2") }
                .help("Show all projects (⌘0)")

            Button { floating.toggle() } label: {
                Image(systemName: floating ? "pin.fill" : "pin")
            }
            .help(floating ? "Stop floating on top" : "Float on top of other windows")

            Button { showAppearance.toggle() } label: { Image(systemName: "paintpalette") }
                .help("Color and glass")
                .popover(isPresented: $showAppearance, arrowEdge: .bottom) { appearance }
        }
        .buttonStyle(.borderless)
        .padding(.leading, 76)
        .padding(.trailing, 10)
        .frame(height: stripHeight)
        .background(
            Color.clear.contentShape(Rectangle())
                .gesture(WindowDragGesture())
                .onTapGesture(count: 2) {
                    // Resize in the order that keeps SwiftUI's min height from fighting the animation.
                    if collapsed {
                        handle.toggleCollapse(stripHeight: stripHeight)
                        collapsed = false
                    } else {
                        collapsed = true
                        handle.toggleCollapse(stripHeight: stripHeight)
                    }
                }
                .help("Drag to move · double-click to roll up")
        )
    }

    private var appearance: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Color").font(.caption).foregroundStyle(.secondary)
            ColorDots(selected: project.color) { c in
                if let c { store.updateProject(project.id) { $0.color = c } }
            }
            Text("Glass ↔ Solid").font(.caption).foregroundStyle(.secondary)
            Slider(value: Binding(
                get: { project.tint },
                set: { v in store.updateProject(project.id) { $0.tint = v } }), in: 0...1)
            Toggle("Float on top", isOn: $floating)
        }
        .padding(14)
        .frame(width: 220)
    }
}
