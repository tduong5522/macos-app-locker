# CLAUDE.md — App Locker

Context for Claude Code. The design was agreed with Toan in a claude.ai grilling session; the code
was written there **without compiling** (no Xcode on that side). Your first job: make it build, pass tests, and work.

## About the user
- Toan, frontend engineer (React/TypeScript), new to Swift/macOS dev.
- Explain simply, define new terms, use React/JS analogies when helpful. Casual, fun tone is welcome.

## Commands
```bash
xcodegen                                   # regenerate AppLocker.xcodeproj from project.yml (always after adding/renaming files)
xcodebuild -project AppLocker.xcodeproj -scheme AppLocker -configuration Debug -derivedDataPath build build
xcodebuild -project AppLocker.xcodeproj -scheme AppLocker -destination 'platform=macOS' -derivedDataPath build test
open build/Build/Products/Debug/AppLocker.app
```
If `xcodegen` is missing: `brew install xcodegen`. Never hand-edit the `.xcodeproj`.

## Agreed design (don't change without asking Toan)
- **Stack:** Swift 5 mode + SwiftUI + AppKit, macOS 14+, menu bar only (`LSUIElement`), sandbox OFF, Hardened Runtime ON.
- **Threat model:** casual snoopers + light anti-tamper. Not a defense against admins.
- **Auth:** `LAContext` `.deviceOwnerAuthentication` (Touch ID → Mac password). Never store passwords.
- **Locking:** on NSWorkspace launch/activate of a locked bundle ID → `app.hide()` + full-screen frosted overlay
  (all displays, all Spaces, over full-screen apps) → Touch ID → unhide + activate. Fail/cancel → app stays hidden.
- **Grace:** one global value, default 5 min, per-app unlock. Timer restarts when you *leave* an unlocked app
  (small refinement over "since unlock", so continuous use doesn't trigger a prompt right after switching away).
  Minimum 5 s so a 0-min grace doesn't instantly re-lock.
- **Lock all:** on sleep, display sleep, screen lock (`com.apple.screenIsLocked`), fast user switch, menu "Lock all now".
- **Manager window:** Touch ID gate; re-locks on close, sleep/lock-all, or 60 s in background.
  List rows: icon, name, bundle ID, ON/OFF switch. Add: "+" → Applications picker / running apps, plus drag & drop `.app`.
  Remove: "−", Delete key, context menu; Undo banner 5 s, no confirm dialog.
  Blocklist: Finder, the locker itself, system UI processes. System Settings lockable but not default.
- **Anti-tamper:** Quit from menu needs Touch ID; `applicationShouldTerminate` refuses unless authorized or power-off;
  `SMAppService.agent` LaunchAgent with `KeepAlive.SuccessfulExit = false` (restarts after force quit), also = launch at login.
  Single instance: launchd-launched copy (`XPC_SERVICE_NAME` == agent label) wins over a manual copy.
- **Storage:** UserDefaults (`lockedApps` JSON, `graceMinutes`).
- **Out of scope v1:** idle lock, per-app grace, Endpoint Security, App Store/Developer ID, attempt counter/intruder photo, logs, sync.

## Things to verify first (unknowns from writing blind)
1. Project generates and builds; fix any compiler errors/warnings that matter.
2. `LockPolicyTests` pass.
3. **Overlay vs auth dialog:** during auth the overlay drops from `.screenSaver` to `.floating`.
   Confirm the system Touch ID/password sheet appears above the overlay; adjust levels if not.
4. `NSRunningApplication.hide()` works on other apps unsandboxed; check for a visible flash on launch.
5. Overlay buttons get clicks/keyboard (borderless `OverlayWindow` overrides `canBecomeKey`).
6. `SMAppService.agent` registration with ad-hoc signing vs Personal Team; app must live in /Applications.
   Confirm `XPC_SERVICE_NAME` is set for the agent-launched process (single-instance handoff relies on it).
7. `onDeleteCommand` + `dropDestination` on the List behave as expected.
8. Run through README §5 manual checklist with Toan.
