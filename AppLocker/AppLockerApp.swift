import SwiftUI

@main
struct AppLockerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // The 🔒 icon in the menu bar. The manager window is an AppKit window
        // (ManagerWindowController) so it never auto-opens at launch.
        MenuBarExtra("App Locker", systemImage: "lock.fill") {
            MenuBarContent()
        }
    }
}
