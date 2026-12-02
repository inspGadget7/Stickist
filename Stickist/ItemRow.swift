import SwiftUI

/// One checklist line: checkbox, title, any number of side notes and an optional timed reminder.
/// Return adds the next item below; Delete on an empty item removes it.
struct ItemRow: View {
    let projectID: UUID
    let sectionID: UUID
    let item: ChecklistItem
    let accent: Color
    var focus: FocusState<Field?>.Binding
    let previousID: UUID?
    var share: ShareContext? = nil
    @Environment(Store.self) private var store
    @State private var hovering = false
    @State private var showReminder = false
    @State private var pendingPaste: PastedList.Pending?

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
                TextField("New item", text: titleBinding, axis: .vertical)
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

                ForEach(item.notes) { note in
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("•").font(.caption).foregroundStyle(.tertiary)
                        TextField("Note", text: noteBinding(note.id), axis: .vertical)
                            .textFieldStyle(.plain)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .focused(focus, equals: .note(note.id))
                            .onSubmit {
                                // Return adds another note; Return on an empty one finishes.
                                if note.text.trimmingCharacters(in: .whitespaces).isEmpty {
                                    removeNote(note.id)
                                } else {
                                    addNote(after: note.id)
                                }
                            }
                            .onKeyPress(.escape) {
                                if note.text.isEmpty { removeNote(note.id) } else { focus.wrappedValue = .item(item.id) }
                                return .handled
                            }
                            .onKeyPress(.delete) {
                                guard note.text.isEmpty else { return .ignored }
                                removeNote(note.id)
                                return .handled
                            }
                        if hovering {
                            Button { removeNote(note.id) } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.borderless)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                                .help("Remove this note")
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

            if !hovering, isNewFromSomeoneElse, let who = item.editedBy {
                Circle().fill(People.color(who)).frame(width: 7, height: 7)
                    .help("Changed by \(who)")
            }

            if hovering {
                HStack(spacing: 4) {
                    if share != nil, let who = item.editedBy {
                        Text("\(People.displayName(who, me: share!.me)) · \(People.short(item.updatedAt))")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(People.color(who))
                            .padding(.trailing, 2)
                    }
                    Button { addNote(after: nil) } label: { Image(systemName: "note.text.badge.plus") }
                        .help("Add a note")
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
            // Notes opened by accident disappear as soon as you click away from them empty.
            let blank = item.notes.filter { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard !blank.isEmpty else { return }
            let stillEditing = blank.contains { now == .note($0.id) }
            if !stillEditing {
                let ids = Set(blank.map(\.id))
                update { $0.notes.removeAll { ids.contains($0.id) } }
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
        .confirmationDialog("Paste \(pendingPaste?.lines.count ?? 0) lines",
                            isPresented: Binding(get: { pendingPaste != nil },
                                                 set: { if !$0, let p = pendingPaste { update { $0.title = p.typedBefore }; pendingPaste = nil } }),
                            titleVisibility: .visible) {
            if let p = pendingPaste {
                Button("Add \(p.lines.count) Items") {
                    pendingPaste = nil
                    splitPaste(p)
                }
                Button("Keep as One Item") {
                    pendingPaste = nil
                    update { $0.title = p.text }
                }
                Button("Cancel", role: .cancel) {
                    pendingPaste = nil
                    update { $0.title = p.typedBefore }
                }
            }
        } message: {
            Text("Add each line as its own item, or keep everything as one item?")
        }
        .contextMenu {
            Button(item.done ? "Mark Not Done" : "Mark Done") { update { $0.done.toggle() } }
            Button("Add Note") { addNote(after: nil) }
            if !item.notes.isEmpty { Button("Remove All Notes") { update { $0.notes = [] } } }
            Button(item.remindAt == nil ? "Remind Me…" : "Change Reminder…") { showReminder = true }
            if item.remindAt != nil { Button("Clear Reminder") { update { $0.remindAt = nil } } }
            Divider()
            Button("Delete", role: .destructive) { store.deleteItem(projectID, sectionID, item.id) }
        }
    }

    private var isNewFromSomeoneElse: Bool {
        guard let share, let who = item.editedBy else { return false }
        return who != share.me && item.updatedAt > share.seenSince
    }

    private func update(_ body: (inout ChecklistItem) -> Void) {
        store.updateItem(projectID, sectionID, item.id, body)
    }

    /// Like binding(\.title), but a pasted multi-line list asks whether to split it into items.
    /// The paste shows in the field until you choose, so the field never gets out of step.
    private var titleBinding: Binding<String> {
        Binding(get: { item.title }, set: { v in
            if pendingPaste == nil, let p = PastedList.pasted(old: item.title, new: v) {
                pendingPaste = PastedList.Pending(text: v, lines: p.lines, typedBefore: item.title)
            }
            update { $0.title = v }
        })
    }

    /// "Add N Items": an empty task takes the first line; the rest go right below it.
    private func splitPaste(_ p: PastedList.Pending) {
        var lines = p.lines
        let original = p.typedBefore.trimmingCharacters(in: .whitespaces)
        if original.isEmpty, let first = lines.first {
            update { $0.title = first.title; $0.done = first.done }
            lines.removeFirst()
        } else {
            update { $0.title = p.typedBefore }
        }
        store.addItems(projectID, sectionID, lines, after: item.id)
    }

    private func binding(_ key: WritableKeyPath<ChecklistItem, String>) -> Binding<String> {
        Binding(get: { item[keyPath: key] },
                set: { v in update { $0[keyPath: key] = v } })
    }

    private func addBelow() {
        let id = store.addItem(projectID, sectionID, after: item.id)
        DispatchQueue.main.async { focus.wrappedValue = .item(id) }
    }

    private func noteBinding(_ id: UUID) -> Binding<String> {
        Binding(get: { item.notes.first { $0.id == id }?.text ?? "" },
                set: { v in update { i in
                    if let k = i.notes.firstIndex(where: { $0.id == id }) { i.notes[k].text = v }
                } })
    }

    /// Adds an empty note (at the end, or right after `after`) and puts the cursor in it.
    private func addNote(after: UUID?) {
        let note = ItemNote()
        update { i in
            if let after, let k = i.notes.firstIndex(where: { $0.id == after }) {
                i.notes.insert(note, at: k + 1)
            } else {
                i.notes.append(note)
            }
        }
        DispatchQueue.main.async { focus.wrappedValue = .note(note.id) }
    }

    private func removeNote(_ id: UUID) {
        let k = item.notes.firstIndex { $0.id == id }
        update { $0.notes.removeAll { $0.id == id } }
        // Cursor goes to the note above, or back to the task.
        if let k, k > 0 { focus.wrappedValue = .note(item.notes[k - 1].id) } else { focus.wrappedValue = .item(item.id) }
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
