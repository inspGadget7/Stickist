import SwiftUI
import AppKit

struct SectionView: View {
    let projectID: UUID
    let section: ProjectSection
    let accent: Color
    var focus: FocusState<Field?>.Binding
    var share: ShareContext? = nil
    @Environment(Store.self) private var store
    @State private var newTitle = ""
    @State private var dropTarget = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            header
            if !section.collapsed {
                ForEach(section.items) { item in
                    ItemRow(projectID: projectID, sectionID: section.id, item: item,
                            accent: section.color?.color ?? accent, focus: focus,
                            previousID: previousID(of: item.id), share: share)
                }
                newItemField
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(section.color.map { $0.color.opacity(0.35) } ?? Color.white.opacity(0.22))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(dropTarget ? Color.accentColor : .white.opacity(0.25), lineWidth: dropTarget ? 2 : 1)
        )
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first.flatMap(UUID.init) else { return false }
            store.moveItem(projectID, id, to: section.id, before: nil)
            return true
        } isTargeted: { dropTarget = $0 }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button {
                store.updateSection(projectID, section.id) { $0.collapsed.toggle() }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .rotationEffect(.degrees(section.collapsed ? 0 : 90))
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            TextField("Section name", text: Binding(
                get: { section.title },
                set: { v in store.updateSection(projectID, section.id) { $0.title = v } }))
                .textFieldStyle(.plain)
                .font(.system(size: 12, weight: .bold))
                .focused(focus, equals: .sectionTitle(section.id))
                .onSubmit { focus.wrappedValue = .newItem(section.id) }

            Text("\(section.doneCount)/\(section.items.count)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)

            Menu {
                Menu("Color") {
                    Button("None") { store.updateSection(projectID, section.id) { $0.color = nil } }
                    ForEach(StickyColor.allCases) { c in
                        Button(c.name) { store.updateSection(projectID, section.id) { $0.color = c } }
                    }
                }
                Button("Move Up") { store.moveSection(projectID, section.id, by: -1) }
                Button("Move Down") { store.moveSection(projectID, section.id, by: 1) }
                Button("Uncheck All") {
                    for i in section.items where i.done {
                        store.updateItem(projectID, section.id, i.id) { $0.done = false }
                    }
                }
                Divider()
                Button("Delete Section", role: .destructive) { store.deleteSection(projectID, section.id) }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.bottom, 2)
    }

    private var newItemField: some View {
        HStack(spacing: 6) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 18)
            TextField("Add item", text: $newTitle)
                .textFieldStyle(.plain)
                .focused(focus, equals: .newItem(section.id))
                .onSubmit { commitNewItem(keepTyping: true) }
        }
        .padding(.vertical, 3)
        // Typed text becomes an item even without Return: when you click elsewhere,
        // or switch to another window or app.
        .onChange(of: focus.wrappedValue) { old, now in
            if old == .newItem(section.id), now != old { commitNewItem(keepTyping: false) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            commitNewItem(keepTyping: false)
        }
    }

    private func commitNewItem(keepTyping: Bool) {
        let t = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        newTitle = ""
        guard !t.isEmpty else { return }
        store.addItem(projectID, section.id, title: t)
        if keepTyping { DispatchQueue.main.async { focus.wrappedValue = .newItem(section.id) } }
    }

    private func previousID(of id: UUID) -> UUID? {
        guard let k = section.items.firstIndex(where: { $0.id == id }), k > 0 else { return nil }
        return section.items[k - 1].id
    }
}
