import AppIntents

/// "Add a task in Stickist": works from Spotlight, Shortcuts and Siri.
struct AddTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Add Task"
    static var description = IntentDescription("Adds a task to a Stickist project. A date at the end, like “tomorrow 3pm”, becomes a reminder.")

    @Parameter(title: "Task")
    var task: String

    @Parameter(title: "Project", description: "Part of the project's name. Leave empty for your first project.")
    var project: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let name = Store.shared.quickAdd(task, projectNamed: project) else {
            return .result(dialog: "Create a project in Stickist first.")
        }
        return .result(dialog: "Added to \(name).")
    }
}

/// Opens Stickist's Projects window.
struct ShowProjectsIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Projects"
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Store.shared.openDashboard?()
        return .result()
    }
}

struct StickistShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddTaskIntent(),
                    phrases: ["Add a task in \(.applicationName)", "Add to \(.applicationName)"],
                    shortTitle: "Add Task",
                    systemImageName: "plus.circle")
        AppShortcut(intent: ShowProjectsIntent(),
                    phrases: ["Show my \(.applicationName) projects"],
                    shortTitle: "Show Projects",
                    systemImageName: "square.grid.2x2")
    }
}
