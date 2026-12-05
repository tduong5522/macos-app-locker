import AppKit
import SwiftUI

final class OverlayModel: ObservableObject {
    @Published var appName = ""
    @Published var icon: NSImage?
    @Published var isAuthenticating = false
    @Published var failed = false
    var onRetry: () -> Void = {}
    var onCancel: () -> Void = {}
}

/// Borderless windows can't take keyboard focus by default — we need it for the buttons.
private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Full-screen frosted lock screen on every display, every Space, over full-screen apps.
final class LockOverlayController {
    let model = OverlayModel()
    private var windows: [NSWindow] = []

    /// Normal level: above everything. During Touch ID we drop lower so the
    /// system Touch ID / password dialog is never hidden behind us.
    private let restingLevel = NSWindow.Level.screenSaver
    private let authLevel = NSWindow.Level.floating

    func show(appName: String, icon: NSImage?) {
        model.appName = appName
        model.icon = icon
        model.failed = false

        if windows.isEmpty { buildWindows() }
        NSApp.activate()
        windows.forEach { $0.orderFrontRegardless() }
        windows.first?.makeKey()
    }

    func hide() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()   // rebuilt next time → follows display changes
        model.isAuthenticating = false
        model.failed = false
    }

    func setAuthenticating(_ value: Bool) {
        model.isAuthenticating = value
        if value { model.failed = false }
        windows.forEach { $0.level = value ? authLevel : restingLevel }
    }

    func showFailed() {
        model.failed = true
    }

    private func buildWindows() {
        let mainScreen = NSScreen.main
        for screen in NSScreen.screens {
            let window = OverlayWindow(
                contentRect: screen.frame, styleMask: [.borderless],
                backing: .buffered, defer: false)
            window.setFrame(screen.frame, display: true)
            window.level = restingLevel
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.isReleasedWhenClosed = false

            let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: screen.frame.size))
            blur.material = .fullScreenUI
            blur.blendingMode = .behindWindow
            blur.state = .active
            blur.autoresizingMask = [.width, .height]

            let isMain = (screen == mainScreen) || (mainScreen == nil && windows.isEmpty)
            let content = NSHostingView(rootView: LockOverlayView(model: model, showControls: isMain))
            content.frame = blur.bounds
            content.autoresizingMask = [.width, .height]
            blur.addSubview(content)

            window.contentView = blur
            if isMain { windows.insert(window, at: 0) } else { windows.append(window) }
        }
    }
}

struct LockOverlayView: View {
    @ObservedObject var model: OverlayModel
    let showControls: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
            if showControls {
                VStack(spacing: 18) {
                    ZStack(alignment: .bottomTrailing) {
                        if let icon = model.icon {
                            Image(nsImage: icon).resizable().frame(width: 96, height: 96)
                        } else {
                            Image(systemName: "app").font(.system(size: 80))
                        }
                        Image(systemName: "lock.fill")
                            .font(.system(size: 26, weight: .bold))
                            .padding(8)
                            .background(.ultraThinMaterial, in: Circle())
                            .offset(x: 10, y: 10)
                    }

                    Text("\(model.appName) is locked")
                        .font(.system(size: 26, weight: .semibold))

                    Group {
                        if model.isAuthenticating {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("Waiting for Touch ID or password…")
                            }
                        } else if model.failed {
                            Text("Not unlocked. Try again?")
                        } else {
                            Text("Use Touch ID or your Mac password to open it.")
                        }
                    }
                    .foregroundStyle(.secondary)

                    HStack(spacing: 12) {
                        Button("Never mind") { model.onCancel() }
                            .keyboardShortcut(.cancelAction)
                        Button("Try again") { model.onRetry() }
                            .keyboardShortcut(.defaultAction)
                            .buttonStyle(.borderedProminent)
                    }
                    .controlSize(.large)
                    .disabled(model.isAuthenticating)
                }
                .foregroundStyle(.white)
                .padding(40)
            }
        }
        .ignoresSafeArea()
    }
}
