import AppKit

/// App Locker can't control another app's notifications — there's no public API
/// for that — so this just opens the one place that actually can: System Settings'
/// own per-app Notifications pane (turn off previews/banners for a locked app there).
enum NotificationSettingsLink {
    static func open() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") else { return }
        NSWorkspace.shared.open(url)
    }
}
