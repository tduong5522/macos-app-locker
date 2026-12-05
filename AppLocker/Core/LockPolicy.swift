import Foundation

/// Pure lock/grace logic. No AppKit, no real clock → easy to unit test
/// (pass any `Date` as "now", like jest fake timers).
struct LockPolicy {
    /// How long an app stays unlocked after you unlock it or leave it.
    var gracePeriod: TimeInterval

    /// Even with a 0-minute grace, an app needs a few seconds to come back to
    /// the front after unlocking, otherwise it would re-lock instantly.
    static let minimumGrace: TimeInterval = 5

    private(set) var lastUnlockedOrUsed: [String: Date] = [:]

    init(gracePeriod: TimeInterval) {
        self.gracePeriod = gracePeriod
    }

    private var effectiveGrace: TimeInterval {
        max(gracePeriod, LockPolicy.minimumGrace)
    }

    func isUnlocked(_ bundleID: String, now: Date) -> Bool {
        guard let time = lastUnlockedOrUsed[bundleID] else { return false }
        return now.timeIntervalSince(time) < effectiveGrace
    }

    /// Touch ID passed for this app.
    mutating func markUnlocked(_ bundleID: String, at now: Date) {
        lastUnlockedOrUsed[bundleID] = now
    }

    /// You just left an unlocked app → its grace period restarts from now.
    /// Does nothing for an app that is already locked.
    mutating func touch(_ bundleID: String, at now: Date) {
        if isUnlocked(bundleID, now: now) {
            lastUnlockedOrUsed[bundleID] = now
        }
    }

    mutating func lock(_ bundleID: String) {
        lastUnlockedOrUsed[bundleID] = nil
    }

    mutating func lockAll() {
        lastUnlockedOrUsed.removeAll()
    }
}
