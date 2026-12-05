import ServiceManagement

/// "Launch at login + auto-restart" via a LaunchAgent bundled inside the app
/// (Contents/Library/LaunchAgents/com.toan.applocker.agent.plist).
enum LoginService {
    private static let agent = SMAppService.agent(plistName: "com.toan.applocker.agent.plist")

    static var status: SMAppService.Status { agent.status }

    static var isEnabled: Bool { agent.status == .enabled }

    static var statusText: String {
        switch agent.status {
        case .enabled: return "On — starts at login and restarts if killed."
        case .requiresApproval: return "Needs approval in System Settings → Login Items."
        case .notRegistered: return "Off."
        case .notFound: return "Agent not found. Move App Locker to /Applications and try again."
        @unknown default: return "Unknown status."
        }
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try agent.register()
        } else {
            try agent.unregister()
        }
    }

    static func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
