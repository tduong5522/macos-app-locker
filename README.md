# 🔒 App Locker

A tiny macOS menu bar app that locks the apps you choose behind **Touch ID**, with your
**Mac login password** as backup. No Dock icon, no fuss — just a lock icon in your menu bar.

Think of it like a privacy screen for individual apps: pick Messages, Notes, your password
manager, whatever — next time someone picks up your Mac and switches to one of them, they
hit a frosted lock screen and need your fingerprint (or password) to get through.

---

## What it does

- **Lock any app** — Messages, Notes, a journal app, whatever you don't want someone
  casually opening if they pick up your Mac.
- **Touch ID or password** to unlock, same as unlocking your Mac itself.
- **Grace period** — once you've unlocked an app, it stays unlocked for a few minutes
  (default 5) so you're not re-authenticating every time you switch away and back.
- **Locks everything** automatically on sleep, screen lock, or fast user switching —
  or instantly with "Lock all now" from the menu.
- **Anti-tamper basics** — quitting the app itself requires Touch ID, and it can
  auto-restart if force-quit (optional, see [Launch at login](#launch-at-login--auto-restart)).
- **Light/Dark appearance** and a bit of color — not just another gray system utility.

> **Honest limit:** this stops casual snoopers — someone picking up your Mac and poking
> around. It is **not** a defense against someone with admin rights and Terminal skills;
> your real protection against that is FileVault plus a strong login password.

---

## Installing it

There's no signed release yet — you build it yourself from source (it's a small project,
takes under a minute):

```bash
git clone https://github.com/tduong5522/macos-app-locker.git
cd macos-app-locker

brew install xcodegen      # turns project.yml into an Xcode project (one-time)
xcodegen                   # generates AppLocker.xcodeproj

xcodebuild -project AppLocker.xcodeproj -scheme AppLocker -configuration Debug -derivedDataPath build build
```

Then move it where a real app belongs and launch it:

```bash
cp -R build/Build/Products/Debug/AppLocker.app /Applications/
open /Applications/AppLocker.app
```

A 🔒 icon appears in your menu bar — that's App Locker running. (It has `LSUIElement` set,
so by design it never shows up in the Dock or Cmd+Tab — the menu bar icon is the only way in.)

> First time building? See [Development → First-time setup](#first-time-setup) below if
> anything doesn't go smoothly (e.g. you need the full Xcode app installed, not just the
> Command Line Tools).

---

## Using it

### Open the manager

Click the 🔒 in the menu bar → **"Open App Locker…"**. You'll be asked for Touch ID or your
Mac password — that's the manager window itself being locked, same as any app on your list.

### Add an app to lock

Inside the manager window:
- Click **"+"** → **"Choose from Applications…"** (pick one or several — hold ⌘ or ⇧ to
  multi-select) or **"Choose from running apps"**, **or**
- Just **drag a `.app` icon** from Finder straight into the list.

Toggle it **on** (the orange switch) and it's locked from then on.

### Remove an app

Select it and click **"−"**, press **Delete**, or right-click → **Remove**. You get a
5-second **Undo** banner in case you change your mind.

### Day-to-day use

Switch to a locked app (click its Dock icon, Cmd+Tab to it, whatever) → the screen goes
frosted and dark → authenticate with Touch ID or your password → the app comes right back,
exactly as you left it (chats, open tabs, everything intact). Click **"Never mind"** instead
and the app just stays hidden.

### Settings in the manager window

| Setting | What it does |
|---|---|
| **Appearance** | Force Light or Dark regardless of your system setting, or leave it on System |
| **Grace period** | How many minutes an unlocked app stays unlocked before it needs Touch ID again |
| **Launch at login + auto-restart** | See [below](#launch-at-login--auto-restart) |
| **Notification privacy** | Opens System Settings → Notifications directly — App Locker can't block another app's notification previews itself (no API for that), so turn off previews there for anything you lock |
| **Lock all now** | Instantly re-locks everything, no need to wait for sleep/screen-lock |

### Launch at login + auto-restart

This toggle makes App Locker start automatically when you log in, **and** restart itself
within a few seconds if someone force-quits it. For it to work reliably:

1. The app needs to live in **`/Applications`** (not run straight from Xcode's build folder).
2. macOS may ask you to approve it once in **System Settings → General → Login Items**.

If it says "Agent not found", that's the #1 cause — move it to `/Applications` first.

---

## Development

The rest of this README is for building, testing, and modifying App Locker itself.

### First-time setup

```bash
# 1. Install XcodeGen (turns project.yml into an Xcode project)
brew install xcodegen

# 2. Generate the project
cd macos-app-locker
xcodegen

# 3. Open it
open AppLocker.xcodeproj
```

In Xcode press **▶️ Run** (scheme `AppLocker`, destination `My Mac`).

> Added or renamed a file? Just run `xcodegen` again. Never edit the `.xcodeproj` by hand — it's generated (and git-ignored).
>
> Building needs the **full Xcode app**, not just the Command Line Tools — `xcodebuild` and `XCTest` only ship inside Xcode.app. If `xcode-select -p` points at `/Library/Developer/CommandLineTools`, install Xcode from the App Store, then run `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`.

### Build from Terminal (or let Claude Code do it)

```bash
xcodegen
xcodebuild -project AppLocker.xcodeproj -scheme AppLocker -configuration Debug -derivedDataPath build build
open build/Build/Products/Debug/AppLocker.app

# unit tests
xcodebuild -project AppLocker.xcodeproj -scheme AppLocker -destination 'platform=macOS' -derivedDataPath build test
```

---

## Signing & "Launch at login + auto-restart" (dev notes)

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

## How it works (technical)

| Event | What happens |
|---|---|
| A locked app **opens** or **comes to the front** | App is hidden → frosted lock screen on every display → Touch ID |
| Touch ID ✅ | Lock screen gone, app comes back (chats/tabs intact) |
| Touch ID ❌ / **Never mind** | App stays hidden |
| You **leave** an unlocked app | Its grace period (default 5 min) restarts from that moment |
| Mac **sleeps** / **screen locks** / **Lock all now** | Everything locks, locked apps get hidden |
| App **quits** | Next launch needs Touch ID |

**Anti-tamper:** Quit from the menu needs Touch ID · normal "Quit" from Activity Monitor, or a plain `kill`/`pkill`, is refused · Force Quit (`kill -9`) → the LaunchAgent restarts it (when enabled) · tip: lock **Activity Monitor** too.

---

## Project layout

```
project.yml                    XcodeGen config
Config/
  Info.plist                   LSUIElement = YES (no Dock icon)
  AppLocker.entitlements       sandbox off
  com.toan.applocker.agent.plist   KeepAlive LaunchAgent (copied into the .app)
AppLocker/
  AppLockerApp.swift           @main + MenuBarExtra
  AppDelegate.swift            startup, block unauthorized quit, single instance, SIGTERM guard
  Assets.xcassets/             app icon
  Core/
    LockPolicy.swift           pure grace-period logic (unit tested)
    AppMonitor.swift           NSWorkspace launch/activate/sleep/screen-lock events
    LockController.swift       hide app → overlay → Touch ID → unhide
    AuthService.swift          LAContext .deviceOwnerAuthentication
    SettingsStore.swift        UserDefaults: locked apps + grace minutes + appearance, blocklist
    LoginService.swift         SMAppService agent
    NotificationSettingsLink.swift   opens System Settings → Notifications
  UI/
    LockOverlay.swift          full-screen lock screen windows
    ManagerView.swift          manager window, Touch ID gate, list/add/remove
    MenuBarView.swift          menu bar items
AppLockerTests/
  LockPolicyTests.swift        fake-clock tests
```

---

## Manual test checklist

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
- [ ] 12. `kill <pid>` / `pkill AppLocker` from Terminal does **not** quit it; `kill -9` does

## Not in v1

Idle lock · per-app grace · Endpoint Security · App Store / Developer ID release · failed-attempt counter / intruder photo · unlock logs · iCloud sync
