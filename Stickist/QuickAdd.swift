import SwiftUI
import AppKit
import Carbon.HIToolbox

extension Store {
    /// Adds a task from one line of text ("Call Sam tomorrow 3pm") to a project's first section.
    /// A date at the end becomes a reminder. Returns the project's name, or nil if there's no project.
    @discardableResult
    func quickAdd(_ text: String, to pid: UUID? = nil, projectNamed name: String? = nil) -> String? {
        let parsed = QuickDate.parse(text)
        guard !parsed.title.isEmpty else { return nil }
        let open = projects.filter { !$0.archived }
        let target = pid.flatMap { id in open.first { $0.id == id } }
            ?? name.flatMap { n in open.first { $0.name.localizedCaseInsensitiveContains(n) } }
            ?? open.first
        guard let p = target else { return nil }
        let sid = p.sections.first?.id ?? addSection(to: p.id)
        let iid = addItem(p.id, sid, title: parsed.title)
        if let date = parsed.date { updateItem(p.id, sid, iid) { $0.remindAt = date } }
        return p.name
    }
}

/// The floating capture box summoned by the global hotkey. It floats over everything,
/// including full-screen apps, and disappears after adding.
@MainActor
final class QuickAddPanel {
    static let shared = QuickAddPanel()
    private var panel: NSPanel?

    func show() {
        if panel == nil {
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 110),
                            styleMask: [.titled, .closable, .fullSizeContentView],
                            backing: .buffered, defer: false)
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.isFloatingPanel = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.isReleasedWhenClosed = false
            p.hidesOnDeactivate = false
            p.isMovableByWindowBackground = true
            p.contentView = NSHostingView(rootView: QuickAddView(onDone: { [weak self] in self?.hide() })
                .environment(Store.shared))
            panel = p
        }
        panel?.center()
        NSApp.activate()
        panel?.makeKeyAndOrderFront(nil)
    }

    func hide() { panel?.orderOut(nil) }
}

struct QuickAddView: View {
    var onDone: () -> Void
    @Environment(Store.self) private var store
    @State private var text = ""
    @AppStorage("quickAdd.project") private var projectID = ""
    @FocusState private var focused: Bool

    private var projects: [Project] { store.projects.filter { !$0.archived } }
    private var preview: Date? { QuickDate.parse(text).date }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(.tint)
                TextField("Add a task… try “Call Sam tomorrow 3pm”", text: $text)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit(add)
            }
            HStack(spacing: 8) {
                Picker("Project", selection: $projectID) {
                    ForEach(projects) { Text($0.name).tag($0.id.uuidString) }
                }
                .labelsHidden()
                .fixedSize()
                if let preview {
                    Label(preview.formatted(date: .abbreviated, time: .shortened), systemImage: "bell")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("↩ add   esc close").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .frame(width: 460)
        .onExitCommand(perform: onDone)
        .onAppear(perform: prepare)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in prepare() }
    }

    private func prepare() {
        if !projects.contains(where: { $0.id.uuidString == projectID }) {
            projectID = projects.first?.id.uuidString ?? ""
        }
        focused = true
    }

    private func add() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { onDone(); return }
        store.quickAdd(t, to: UUID(uuidString: projectID))
        text = ""
        onDone()
    }
}

/// A system-wide keyboard shortcut (Carbon's hot keys need no accessibility permission).
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { hotKey.action() }
            return noErr
        }, 1, &spec, me, &handler)
        let id = EventHotKeyID(signature: OSType(0x5354_4B54), id: 1)   // "STKT"
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }

    /// ⌃⌥N: rarely taken by other apps.
    static func quickAdd(_ action: @escaping () -> Void) -> HotKey {
        HotKey(keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(controlKey | optionKey), action: action)
    }
}

/// The menu bar icon's menu.
struct MenuBarContent: View {
    @Environment(Store.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Quick Add…  ⌃⌥N") { QuickAddPanel.shared.show() }
        Divider()
        ForEach(store.projects.filter { !$0.archived }) { p in
            Button("\(p.name)  \(p.doneCount)/\(p.totalCount)") {
                NSApp.activate()
                openWindow(id: "project", value: p.id)
            }
        }
        Divider()
        Button("Show All Projects") {
            NSApp.activate()
            openWindow(id: "dashboard")
        }
        Divider()
        Button("Quit Stickist") { NSApp.terminate(nil) }
    }
}
