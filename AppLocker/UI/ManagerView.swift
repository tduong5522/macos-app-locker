import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Session: is the manager unlocked right now?

final class ManagerSession: ObservableObject {
    static let shared = ManagerSession()

    @Published private(set) var isUnlocked = false
    @Published private(set) var isAuthenticating = false
    private var backgroundLock: DispatchWorkItem?
    static let backgroundTimeout: TimeInterval = 60

    /// Set by the window controller: authenticating can steal app activation
    /// (the system Touch ID sheet becomes key), so once it resolves we need
    /// someone to bring our window back — or close it if it was cancelled.
    var onUnlockResult: ((Bool) -> Void)?

    private init() {
        let center = NotificationCenter.default
        // App Locker went to the background → lock the manager after 1 minute.
        center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.scheduleBackgroundLock()
        }
        center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.backgroundLock?.cancel()
        }
    }

    func unlock() {
        guard !isUnlocked, !isAuthenticating else { return }
        isAuthenticating = true
        Task { @MainActor in
            let ok = await AuthService.authenticate(reason: "open App Locker settings")
            self.isAuthenticating = false
            if ok { self.isUnlocked = true }
            self.onUnlockResult?(ok)
        }
    }

    func lock() {
        backgroundLock?.cancel()
        isUnlocked = false
    }

    private func scheduleBackgroundLock() {
        backgroundLock?.cancel()
        guard isUnlocked else { return }
        let work = DispatchWorkItem { [weak self] in self?.lock() }
        backgroundLock = work
        DispatchQueue.main.asyncAfter(deadline: .now() + ManagerSession.backgroundTimeout, execute: work)
    }
}

// MARK: - Window (AppKit, so it never opens by itself at launch)

final class ManagerWindowController: NSObject, NSWindowDelegate {
    static let shared = ManagerWindowController()
    private var window: NSWindow?

    private override init() {
        super.init()
        ManagerSession.shared.onUnlockResult = { [weak self] ok in
            if ok {
                self?.bringToFront()
            } else {
                self?.window?.close()   // cancelled/failed — don't leave a locked husk open
            }
        }
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: ManagerView()))
            w.title = "App Locker"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 500, height: 580))
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        bringToFront()
        ManagerSession.shared.unlock()
    }

    /// `NSApp.activate()` alone isn't reliably enough to jump over an app someone's
    /// been using for a while (e.g. Chrome) — especially for an accessory/menu-bar
    /// app like this one. Briefly raising the window level forces it above every
    /// other app's windows, then we drop back to normal so it isn't stuck "always on top".
    private func bringToFront() {
        guard let window else { return }
        NSApp.activate()
        window.level = .floating
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            window.level = .normal
        }
    }

    func windowWillClose(_ notification: Notification) {
        ManagerSession.shared.lock()   // closing = locked again
    }
}

// MARK: - Color roles
// One small, consistent palette used throughout: indigo/blue for structure,
// green/orange for the unlocked/locked status pair, red for removal, yellow for undo.
private enum Palette {
    static let locked = Color.orange
    static let unlocked = Color.green
    static let accent = Color.indigo
    static let general = Color.blue
    static let destructive = Color.red
    static let undo = Color.yellow
}

// MARK: - Root view

struct ManagerView: View {
    @ObservedObject private var session = ManagerSession.shared

    var body: some View {
        Group {
            if session.isUnlocked {
                ManagerContent()
            } else {
                LockedGate(session: session, onUnlock: { session.unlock() })
            }
        }
        .frame(minWidth: 460, minHeight: 500)
    }
}

private struct LockedGate: View {
    @ObservedObject var session: ManagerSession
    let onUnlock: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill")
                .font(.system(size: 48))
                .foregroundStyle(
                    LinearGradient(colors: [Palette.accent, Palette.general], startPoint: .top, endPoint: .bottom)
                )
            Text("App Locker is locked").font(.title2.weight(.semibold))
            Text("Use Touch ID or your Mac password to manage locked apps.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            // Disabled the instant authentication starts, so a slow Touch ID
            // read can't be clicked twice and stack two auth prompts.
            if session.isAuthenticating {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Authenticating…")
                }
                .foregroundStyle(.secondary)
                .frame(height: 32)
            } else {
                Button("Unlock", action: onUnlock)
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.accent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Unlocked content

private struct UndoState: Identifiable {
    let id = UUID()
    let removed: [RemovedApp]
    var label: String {
        removed.count == 1 ? "Removed \(removed[0].app.name)" : "Removed \(removed.count) apps"
    }
}

private struct ManagerContent: View {
    @ObservedObject private var settings = SettingsStore.shared
    @State private var selection = Set<String>()
    @State private var undo: UndoState?
    @State private var alertMessage: String?
    @State private var loginEnabled = LoginService.isEnabled
    @State private var loginStatus = LoginService.statusText

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("LOCKED APPS", icon: "lock.shield.fill", color: Palette.accent)

            appList

            HStack(spacing: 6) {
                addMenu
                removeButton
                Spacer()
                Label("Drag apps from Finder into the list", systemImage: "hand.draw.fill")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if let undo {
                undoBanner(undo)
            }

            Divider().padding(.vertical, 4)

            sectionHeader("GENERAL", icon: "gearshape.fill", color: Palette.general)
            generalSection
        }
        .padding(20)
        .alert(alertMessage ?? "", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
    }

    private func sectionHeader(_ title: String, icon: String, color: Color) -> some View {
        Label {
            Text(title).font(.caption.weight(.bold)).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: icon).foregroundStyle(color)
        }
    }

    // List

    private var appList: some View {
        List(selection: $selection) {
            if settings.apps.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "lock.open.laptopcomputer")
                        .font(.system(size: 32))
                        .foregroundStyle(.tertiary)
                    Text("No locked apps yet. Click + or drag an app here.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .listRowSeparator(.hidden)
            }
            ForEach(settings.apps) { app in
                AppRow(app: app, isOn: Binding(
                    get: { app.isEnabled },
                    set: { settings.setEnabled(app.bundleID, $0) }
                ))
                .tag(app.bundleID)
                .contextMenu {
                    Button("Remove", role: .destructive) { remove([app.bundleID]) }
                }
            }
        }
        .frame(minHeight: 220)
        .onDeleteCommand { removeSelected() }   // Delete key
        .dropDestination(for: URL.self) { urls, _ in
            urls.filter { $0.pathExtension == "app" }.forEach { handle(settings.add(url: $0)) }
            return true
        }
    }

    // + menu

    /// Both +/− controls get an identical fixed-size circular background instead of
    /// relying on each control's native chrome, which sizes a Menu and a Button
    /// differently even with the same frame applied to their label.
    private func toolbarIcon(_ systemName: String, tint: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(Circle().fill(tint.gradient))
    }

    private var addMenu: some View {
        // Menu's own label rendering drops custom backgrounds on this macOS build,
        // so draw the real icon ourselves and overlay an invisible, still-clickable
        // Menu on top — guarantees pixel-identical styling with removeButton.
        toolbarIcon("plus", tint: Palette.general)
            .overlay(
                Menu {
                    Button("Choose from Applications…") { pickFromApplications() }
                    Menu("Choose from running apps") {
                        let running = settings.runningCandidates()
                        if running.isEmpty {
                            Text("No other apps running")
                        }
                        ForEach(running, id: \.processIdentifier) { app in
                            Button(app.localizedName ?? app.bundleIdentifier ?? "Unknown") {
                                handle(settings.add(running: app))
                            }
                        }
                    }
                } label: {
                    Color.clear
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
            )
            .help("Add an app to lock")
    }

    private var removeButton: some View {
        Button {
            removeSelected()
        } label: {
            toolbarIcon("minus", tint: selection.isEmpty ? .secondary : Palette.destructive)
        }
        .buttonStyle(.borderless)
        .disabled(selection.isEmpty)
        .help("Remove selected app")
    }

    // General

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Appearance", systemImage: "circle.lefthalf.filled")
                    .foregroundStyle(Palette.accent)
                Spacer()
                Picker("", selection: $settings.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            HStack {
                Label("Grace period", systemImage: "timer")
                    .foregroundStyle(Palette.general)
                Spacer()
                Stepper(value: $settings.graceMinutes, in: 0...120) {
                    Text("\(settings.graceMinutes) min")
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .frame(minWidth: 52, alignment: .trailing)
                }
                .fixedSize()
            }
            .help("How long an app stays unlocked after you unlock it or leave it")

            VStack(alignment: .leading, spacing: 4) {
                Toggle(isOn: Binding(
                    get: { loginEnabled },
                    set: { setLogin($0) }
                )) {
                    Label("Launch at login + auto-restart", systemImage: "arrow.clockwise.circle.fill")
                }
                .tint(Palette.unlocked)
                HStack {
                    Text(loginStatus).font(.caption).foregroundStyle(.secondary)
                    if LoginService.status == .requiresApproval {
                        Button("Open Login Items") { LoginService.openLoginItemsSettings() }
                            .controlSize(.small)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label("Notification privacy", systemImage: "bell.slash.fill")
                        .foregroundStyle(Palette.locked)
                    Spacer()
                    Button("Open Notification Settings…") { NotificationSettingsLink.open() }
                        .controlSize(.small)
                }
                Text("App Locker can't block another app's notifications — only macOS can. Turn off previews there for anything on your locked list.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                LockController.shared.lockAll()
            } label: {
                Label("Lock all now", systemImage: "lock.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.locked)
            .controlSize(.large)
        }
    }

    private func undoBanner(_ state: UndoState) -> some View {
        HStack {
            Image(systemName: "arrow.uturn.backward.circle.fill").foregroundStyle(Palette.undo)
            Text(state.label)
            Spacer()
            Button("Undo") {
                settings.restore(state.removed)
                undo = nil
            }
            .tint(Palette.undo)
        }
        .padding(10)
        .background(Palette.undo.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
        .transition(.opacity)
    }

    // Actions

    private func removeSelected() {
        remove(selection)
    }

    private func remove(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let removed = settings.remove(ids)
        selection.subtract(ids)
        guard !removed.isEmpty else { return }
        let state = UndoState(removed: removed)
        withAnimation { undo = state }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            if undo?.id == state.id { withAnimation { undo = nil } }
        }
    }

    private func pickFromApplications() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Lock"
        if panel.runModal() == .OK {
            panel.urls.forEach { handle(settings.add(url: $0)) }
        }
    }

    private func handle(_ result: SettingsStore.AddResult) {
        switch result {
        case .added: break
        case .alreadyAdded(let name): alertMessage = "\(name) is already in the list."
        case .blocked(let name): alertMessage = "\(name) can't be locked — it would break your Mac or App Locker itself."
        case .invalid: alertMessage = "That doesn't look like an app."
        }
    }

    private func setLogin(_ enabled: Bool) {
        do {
            try LoginService.setEnabled(enabled)
        } catch {
            alertMessage = "Couldn't change Launch at login: \(error.localizedDescription)"
        }
        loginEnabled = LoginService.isEnabled
        loginStatus = LoginService.statusText
    }
}

private struct AppRow: View {
    let app: LockedApp
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill((isOn ? Palette.locked : Palette.unlocked).opacity(0.15))
                    .frame(width: 36, height: 36)
                Image(nsImage: SettingsStore.icon(for: app))
                    .resizable()
                    .frame(width: 26, height: 26)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name)
                HStack(spacing: 4) {
                    Image(systemName: isOn ? "lock.fill" : "lock.open.fill")
                        .font(.caption2)
                        .foregroundStyle(isOn ? Palette.locked : Palette.unlocked)
                    Text(app.bundleID).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            LockSwitch(isOn: $isOn)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.4)))
        .opacity(app.isEnabled ? 1 : 0.6)
    }
}

/// Hand-drawn switch: the native `.switch` style's knob doesn't reliably reach
/// the track's edge at `.small` size with a custom `.tint` on this macOS build,
/// so position the knob ourselves instead of trusting system metrics.
private struct LockSwitch: View {
    @Binding var isOn: Bool
    private let width: CGFloat = 38
    private let height: CGFloat = 22
    private let inset: CGFloat = 2

    var body: some View {
        let knobDiameter = height - inset * 2
        let travel = (width - knobDiameter) / 2 - inset

        Capsule()
            .fill(isOn ? Palette.locked : Color.gray.opacity(0.35))
            .frame(width: width, height: height)
            .overlay(
                Circle()
                    .fill(.white)
                    .frame(width: knobDiameter, height: knobDiameter)
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    .offset(x: isOn ? travel : -travel)
            )
            .animation(.easeInOut(duration: 0.15), value: isOn)
            .contentShape(Capsule())
            .onTapGesture { isOn.toggle() }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(isOn ? "On" : "Off")
    }
}
