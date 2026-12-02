import SwiftUI
import UserNotifications

@main
struct StickistApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage("showMenuBar") private var showMenuBar = true

    var body: some Scene {
        Window("Projects", id: "dashboard") {
            DashboardView().environment(Store.shared)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 300, height: 460)
        .commands {
            CommandGroup(replacing: .newItem) {
                NewProjectButton()
                Button("Quick Add Task…   ⌃⌥N") { QuickAddPanel.shared.show() }
            }
            CommandGroup(replacing: .importExport) {
                Button("Export All Projects as Markdown…") {
                    Exporter.save(Store.shared.projects, suggestedName: "Stickist Export")
                }
            }
            // In the Stickist menu (next to the Apple menu) and in the Window menu.
            CommandGroup(after: .appInfo) { ShowDashboardButton(shortcut: true) }
            CommandGroup(before: .windowList) { ShowDashboardButton(shortcut: false) }
        }

        WindowGroup("Project", id: "project", for: UUID.self) { $id in
            ProjectWindow(projectID: id).environment(Store.shared)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 320, height: 420)

        Settings { SettingsView() }

        MenuBarExtra("Stickist", systemImage: "checklist", isInserted: $showMenuBar) {
            MenuBarContent().environment(Store.shared)
        }
    }
}

private struct NewProjectButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("New Project") {
            openWindow(id: "project", value: Store.shared.addProject(named: "New Project"))
        }
        .keyboardShortcut("n")
    }
}

private struct ShowDashboardButton: View {
    let shortcut: Bool
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Divider()
        Button("Show All Projects") { openWindow(id: "dashboard") }
            .keyboardShortcut(shortcut ? KeyboardShortcut("0") : nil)
        Divider()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var quickAddHotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Reminders.configure(delegate: self)
        Store.shared.start()
        quickAddHotKey = HotKey.quickAdd { QuickAddPanel.shared.show() }
    }

    // Clicking the Dock icon with no windows open brings back the Projects window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, let open = Store.shared.openDashboard {
            open()
            return false
        }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await Store.shared.sync() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Store.shared.flushNow()
    }

    // Show reminders even while Stickist is in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let project = (info["project"] as? String).flatMap(UUID.init)
        let item = (info["item"] as? String).flatMap(UUID.init)
        let action = response.actionIdentifier
        Task { @MainActor in
            if action == Reminders.markDoneAction, let item {
                Store.shared.markDone(itemID: item)
            } else if let project {
                NSApp.activate()
                Store.shared.openProject?(project)
            }
        }
        completionHandler()
    }
}
