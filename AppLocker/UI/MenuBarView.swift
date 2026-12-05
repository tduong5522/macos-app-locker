import SwiftUI

struct MenuBarContent: View {
    var body: some View {
        Button("Open App Locker…") {
            ManagerWindowController.shared.show()
        }
        .keyboardShortcut(",")

        Button("Lock all now") {
            LockController.shared.lockAll()
        }
        .keyboardShortcut("l")

        Divider()

        Button("Quit App Locker…") {
            AppDelegate.quitWithAuth()
        }
        .keyboardShortcut("q")
    }
}
