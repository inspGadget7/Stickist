import SwiftUI
import UserNotifications

@main
struct StickistApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Projects", id: "dashboard") {
            DashboardView().environment(Store.shared)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 300, height: 460)
        .commands {
            CommandGroup(replacing: .newItem) { NewProjectButton() }
            CommandGroup(before: .windowList) { ShowDashboardButton() }
        }

        WindowGroup("Project", id: "project", for: UUID.self) { $id in
            ProjectWindow(projectID: id).environment(Store.shared)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 320, height: 420)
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
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Show Projects") { openWindow(id: "dashboard") }
            .keyboardShortcut("0")
        Divider()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Reminders.configure(delegate: self)
        Store.shared.start()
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
