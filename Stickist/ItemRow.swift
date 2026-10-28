import SwiftUI

/// One checklist line: checkbox, title, optional side note and optional timed reminder.
/// Return adds the next item below; Delete on an empty item removes it.
struct ItemRow: View {
    let projectID: UUID
    let sectionID: UUID
    let item: ChecklistItem
    let accent: Color
    var focus: FocusState<Field?>.Binding
    let previousID: UUID?
    @Environment(Store.self) private var store
    @State private var hovering = false
    @State private var showReminder = false
    @State private var editingNote = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { update { $0.done.toggle() } }
            } label: {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(item.done ? AnyShapeStyle(accent.mix(with: .black, by: 0.25)) : AnyShapeStyle(.secondary))
                    .frame(width: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                TextField("New item", text: binding(\.title), axis: .vertical)
                    .textFieldStyle(.plain)
                    .strikethrough(item.done)
                    .foregroundStyle(item.done ? .secondary : .primary)
                    .focused(focus, equals: .item(item.id))
                    .onSubmit(addBelow)
                    .onKeyPress(.delete) {
                        guard item.title.isEmpty else { return .ignored }
                        store.deleteItem(projectID, sectionID, item.id)
                        focus.wrappedValue = previousID.map(Field.item) ?? .newItem(sectionID)
                        return .handled
                    }

                if editingNote || !item.note.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        TextField("Note", text: binding(\.note), axis: .vertical)
                            .textFieldStyle(.plain)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .focused(focus, equals: .note(item.id))
                            .onSubmit { focus.wrappedValue = .item(item.id) }
                            .onKeyPress(.escape) { removeNote(); return .handled }
                            .onKeyPress(.delete) {
                                guard item.note.isEmpty else { return .ignored }
                                removeNote()
                                return .handled
                            }
                        if hovering {
                            Button { removeNote() } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.borderless)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                                .help("Remove note")
                        }
                    }
                }

                if let at = item.remindAt {
                    Button { showReminder = true } label: {
                        Label(at.formatted(.relative(presentation: .named)) + " · " +
                              at.formatted(date: .abbreviated, time: .shortened),
                              systemImage: "bell.fill")
                            .font(.caption2)
                            .foregroundStyle(at < Date() && !item.done ? Color.red : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 0)

            if hovering {
                HStack(spacing: 4) {
                    Button { startNote() } label: { Image(systemName: "note.text") }
                        .help("Add a side note")
                    Button { showReminder = true } label: { Image(systemName: "bell") }
                        .help("Remind me")
                    Button { store.deleteItem(projectID, sectionID, item.id) } label: { Image(systemName: "trash") }
                        .help("Delete item")
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onChange(of: focus.wrappedValue) { _, now in
            // A note opened by accident disappears as soon as you click away from it empty.
            if editingNote, now != .note(item.id),
               item.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                editingNote = false
                if !item.note.isEmpty { update { $0.note = "" } }
            }
        }
        .draggable(item.id.uuidString) {
            Text(item.title.isEmpty ? "Item" : item.title).padding(6).background(.regularMaterial, in: .rect(cornerRadius: 6))
        }
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first.flatMap(UUID.init) else { return false }
            store.moveItem(projectID, id, to: sectionID, before: item.id)
            return true
        }
        .popover(isPresented: $showReminder, arrowEdge: .trailing) {
            ReminderPicker(current: item.remindAt) { date in
                update { $0.remindAt = date }
                showReminder = false
            }
        }
        .contextMenu {
            Button(item.done ? "Mark Not Done" : "Mark Done") { update { $0.done.toggle() } }
            Button(item.note.isEmpty ? "Add Note" : "Edit Note") { startNote() }
            if !item.note.isEmpty { Button("Remove Note") { removeNote() } }
            Button(item.remindAt == nil ? "Remind Me…" : "Change Reminder…") { showReminder = true }
            if item.remindAt != nil { Button("Clear Reminder") { update { $0.remindAt = nil } } }
            Divider()
            Button("Delete", role: .destructive) { store.deleteItem(projectID, sectionID, item.id) }
        }
    }

    private func update(_ body: (inout ChecklistItem) -> Void) {
        store.updateItem(projectID, sectionID, item.id, body)
    }

    private func binding(_ key: WritableKeyPath<ChecklistItem, String>) -> Binding<String> {
        Binding(get: { item[keyPath: key] },
                set: { v in update { $0[keyPath: key] = v } })
    }

    private func addBelow() {
        let id = store.addItem(projectID, sectionID, after: item.id)
        DispatchQueue.main.async { focus.wrappedValue = .item(id) }
    }

    private func startNote() {
        editingNote = true
        DispatchQueue.main.async { focus.wrappedValue = .note(item.id) }
    }

    private func removeNote() {
        editingNote = false
        if !item.note.isEmpty { update { $0.note = "" } }
        focus.wrappedValue = .item(item.id)
    }
}

struct ReminderPicker: View {
    let current: Date?
    let onSet: (Date?) -> Void
    @State private var date: Date

    init(current: Date?, onSet: @escaping (Date?) -> Void) {
        self.current = current
        self.onSet = onSet
        _date = State(initialValue: current ?? Date().addingTimeInterval(3600))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Remind me").font(.headline)
            ForEach(Reminders.quickPicks(), id: \.0) { pick in
                Button(pick.0) { onSet(pick.1) }
                    .buttonStyle(.link)
            }
            Divider()
            DatePicker("At", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.stepperField)
            HStack {
                if current != nil {
                    Button("Clear", role: .destructive) { onSet(nil) }
                }
                Spacer()
                Button("Set") { onSet(date) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(width: 250)
        .onAppear { Reminders.requestPermission() }
    }
}
