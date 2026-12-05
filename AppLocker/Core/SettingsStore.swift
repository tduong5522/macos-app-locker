import AppKit
import Combine

struct LockedApp: Codable, Identifiable, Hashable {
    var id: String { bundleID }
    let bundleID: String
    var name: String
    var path: String?
    var isEnabled: Bool
}

struct RemovedApp {
    let index: Int
    let app: LockedApp
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    /// nil tells AppKit "stop overriding, follow the system setting again".
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// Saves settings in UserDefaults (the Mac version of localStorage).
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    enum AddResult: Equatable {
        case added(String)
        case alreadyAdded(String)
        case blocked(String)
        case invalid
    }

    /// Apps that must never be locked (would break the Mac or the locker itself).
    static let blocklist: Set<String> = [
        "com.apple.finder",
        "com.apple.loginwindow",
        "com.apple.dock",
        "com.apple.systemuiserver",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.Spotlight",
        "com.apple.SecurityAgent",
        "com.apple.LocalAuthentication.UIAgent",
        "com.apple.coreautha",
        Bundle.main.bundleIdentifier ?? "com.toan.applocker",
    ]

    private let defaults = UserDefaults.standard
    private let appsKey = "lockedApps"
    private let graceKey = "graceMinutes"
    private let appearanceKey = "appearanceMode"

    @Published var apps: [LockedApp] { didSet { saveApps() } }
    @Published var graceMinutes: Int { didSet { defaults.set(graceMinutes, forKey: graceKey) } }
    @Published var appearanceMode: AppearanceMode {
        didSet {
            defaults.set(appearanceMode.rawValue, forKey: appearanceKey)
            NSApp.appearance = appearanceMode.nsAppearance
        }
    }

    var gracePeriod: TimeInterval { TimeInterval(max(graceMinutes, 0) * 60) }

    private init() {
        if let data = defaults.data(forKey: appsKey),
           let decoded = try? JSONDecoder().decode([LockedApp].self, from: data) {
            apps = decoded
        } else {
            apps = []
        }
        graceMinutes = defaults.object(forKey: graceKey) as? Int ?? 5
        appearanceMode = AppearanceMode(rawValue: defaults.string(forKey: appearanceKey) ?? "") ?? .system
        NSApp.appearance = appearanceMode.nsAppearance
    }

    private func saveApps() {
        if let data = try? JSONEncoder().encode(apps) {
            defaults.set(data, forKey: appsKey)
        }
    }

    // MARK: - Queries

    func isLocked(_ bundleID: String) -> Bool {
        apps.contains { $0.bundleID == bundleID && $0.isEnabled }
    }

    // MARK: - Add

    func add(url: URL) -> AddResult {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return .invalid }
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        return add(bundleID: id, name: name, path: url.path)
    }

    func add(running app: NSRunningApplication) -> AddResult {
        guard let id = app.bundleIdentifier else { return .invalid }
        return add(bundleID: id, name: app.localizedName ?? id, path: app.bundleURL?.path)
    }

    private func add(bundleID: String, name: String, path: String?) -> AddResult {
        if SettingsStore.blocklist.contains(bundleID) { return .blocked(name) }
        if apps.contains(where: { $0.bundleID == bundleID }) { return .alreadyAdded(name) }
        apps.append(LockedApp(bundleID: bundleID, name: name, path: path, isEnabled: true))
        apps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return .added(name)
    }

    // MARK: - Edit / remove / undo

    func setEnabled(_ bundleID: String, _ enabled: Bool) {
        guard let i = apps.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        apps[i].isEnabled = enabled
    }

    func remove(_ bundleIDs: Set<String>) -> [RemovedApp] {
        let removed = apps.enumerated()
            .filter { bundleIDs.contains($0.element.bundleID) }
            .map { RemovedApp(index: $0.offset, app: $0.element) }
        apps.removeAll { bundleIDs.contains($0.bundleID) }
        return removed
    }

    func restore(_ removed: [RemovedApp]) {
        var list = apps
        for item in removed.sorted(by: { $0.index < $1.index })
        where !list.contains(where: { $0.bundleID == item.app.bundleID }) {
            list.insert(item.app, at: min(item.index, list.count))
        }
        apps = list
    }

    // MARK: - Helpers for the UI

    static func icon(for app: LockedApp) -> NSImage {
        if let path = app.path, FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
    }

    /// Regular (Dock) apps that are running and not already in the list.
    func runningCandidates() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .filter { app in
                guard let id = app.bundleIdentifier else { return false }
                return !SettingsStore.blocklist.contains(id) && !apps.contains { $0.bundleID == id }
            }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }
}
