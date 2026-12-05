# 🔒 App Locker

A tiny macOS menu bar app that locks the apps you choose behind **Touch ID**, with your **Mac login password** as backup.
Swift + SwiftUI, macOS 14+, no Dock icon.

---

## 1. First-time setup

```bash
# 1. Install XcodeGen (turns project.yml into an Xcode project)
brew install xcodegen

# 2. Generate the project
cd ~/personal/AppLocker
xcodegen

# 3. Open it
open AppLocker.xcodeproj
```

In Xcode press **▶️ Run** (scheme `AppLocker`, destination `My Mac`).
A 🔒 appears in the menu bar → **Open App Locker…** → Touch ID → add apps.

> Added or renamed a file? Just run `xcodegen` again. Never edit the `.xcodeproj` by hand — it's generated (and git-ignored).

### Build from Terminal (or let Claude Code do it)

```bash
xcodegen
xcodebuild -project AppLocker.xcodeproj -scheme AppLocker -configuration Debug -derivedDataPath build build
open build/Build/Products/Debug/AppLocker.app

# unit tests
xcodebuild -project AppLocker.xcodeproj -scheme AppLocker -destination 'platform=macOS' -derivedDataPath build test
```

---

## 2. Signing & "Launch at login + auto-restart"

The project builds out of the box with **Sign to Run Locally** (ad-hoc, no Apple account).
That's enough for locking apps.

The **Launch at login + auto-restart** toggle uses `SMAppService` + a bundled LaunchAgent. It works best when:

1. The app is signed with your **Personal Team**: in `project.yml` set
   `CODE_SIGN_STYLE: Automatic`, `DEVELOPMENT_TEAM: <your team ID>`, remove `CODE_SIGN_IDENTITY: "-"`, then run `xcodegen`.
   (Team ID: Xcode → Settings → Accounts → your Apple ID.)
2. The built `AppLocker.app` is copied to **/Applications** and launched from there (not from Xcode's build folder).
3. You approve it if macOS asks: **System Settings → General → Login Items**.

If the toggle fails anyway, plan B: copy `Config/com.toan.applocker.agent.plist` to `~/Library/LaunchAgents/`,
replace `BundleProgram` with `Program` = `/Applications/AppLocker.app/Contents/MacOS/AppLocker`, then
`launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.toan.applocker.agent.plist`.

---

## 3. How it works

| Event | What happens |
|---|---|
| A locked app **opens** or **comes to the front** | App is hidden → frosted lock screen on every display → Touch ID |
| Touch ID ✅ | Lock screen gone, app comes back (chats/tabs intact) |
| Touch ID ❌ / **Never mind** | App stays hidden |
| You **leave** an unlocked app | Its grace period (default 5 min) restarts from that moment |
| Mac **sleeps** / **screen locks** / **Lock all now** | Everything locks, locked apps get hidden |
| App **quits** | Next launch needs Touch ID |

**Manager window** (🔒 → Open App Locker…): needs Touch ID, re-locks when closed, on sleep, or after 1 min in the background.
Add apps with **+** (Applications folder or running apps) or drag `.app` files in. Remove with **−**, Delete key or right-click (Undo for 5 s).
Switches pause a lock without removing the app. Finder, the locker itself and system processes can't be locked.

**Anti-tamper:** Quit from the menu needs Touch ID · normal "Quit" from Activity Monitor is refused ·
Force Quit → the LaunchAgent restarts it (when enabled) · tip: lock **Activity Monitor** too.

> Honest limit: this stops casual snoopers. Someone with admin rights + Terminal skills can still disable it.
> Your real protection against that is **FileVault** + a strong login password.

---

## 4. Project layout

```
project.yml                    XcodeGen config
Config/
  Info.plist                   LSUIElement = YES (no Dock icon)
  AppLocker.entitlements       sandbox off
  com.toan.applocker.agent.plist   KeepAlive LaunchAgent (copied into the .app)
AppLocker/
  AppLockerApp.swift           @main + MenuBarExtra
  AppDelegate.swift            startup, block unauthorized quit, single instance
  Core/
    LockPolicy.swift           pure grace-period logic (unit tested)
    AppMonitor.swift           NSWorkspace launch/activate/sleep/screen-lock events
    LockController.swift       hide app → overlay → Touch ID → unhide
    AuthService.swift          LAContext .deviceOwnerAuthentication
    SettingsStore.swift        UserDefaults: locked apps + grace minutes, blocklist
    LoginService.swift         SMAppService agent
  UI/
    LockOverlay.swift          full-screen lock screen windows
    ManagerView.swift          manager window, Touch ID gate, list/add/remove
    MenuBarView.swift          menu bar items
AppLockerTests/
  LockPolicyTests.swift        fake-clock tests
```

---

## 5. Manual test checklist

- [ ] 1. Open a locked app → Touch ID prompt
- [ ] 2. Cmd+Tab back within the grace period → no prompt; after it → prompt
- [ ] 3. Close + open the lid → everything locked
- [ ] 4. Force Quit App Locker in Activity Monitor → comes back in a few seconds (agent enabled)
- [ ] 5. Menu → Quit… → needs Touch ID
- [ ] 6. "Never mind" → app stays hidden
- [ ] 7. External monitor + a full-screen app → both covered
- [ ] 8. Lid closed + external keyboard (no Touch ID) → password fallback works
- [ ] 9. Manager re-locks after 1 min in the background
- [ ] 10. Try adding Finder → "can't be locked" message
- [ ] 11. The Touch ID / password dialog appears **on top of** the lock screen (not hidden behind it)

## 6. Not in v1

Idle lock · per-app grace · Endpoint Security · App Store / Developer ID release · failed-attempt counter / intruder photo · unlock logs · iCloud sync
