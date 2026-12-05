import XCTest

/// Fake clock: we pass `Date`s directly instead of waiting real minutes
/// (same idea as jest.useFakeTimers()).
final class LockPolicyTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private let fiveMin: TimeInterval = 300

    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    func testLockedByDefault() {
        let p = LockPolicy(gracePeriod: fiveMin)
        XCTAssertFalse(p.isUnlocked("telegram", now: t0))
    }

    func testUnlockedInsideGrace() {
        var p = LockPolicy(gracePeriod: fiveMin)
        p.markUnlocked("telegram", at: t0)
        XCTAssertTrue(p.isUnlocked("telegram", now: at(180)))   // 3 min
    }

    func testLockedAfterGrace() {
        var p = LockPolicy(gracePeriod: fiveMin)
        p.markUnlocked("telegram", at: t0)
        XCTAssertFalse(p.isUnlocked("telegram", now: at(360)))  // 6 min
    }

    func testExactlyAtGraceIsLocked() {
        var p = LockPolicy(gracePeriod: fiveMin)
        p.markUnlocked("telegram", at: t0)
        XCTAssertFalse(p.isUnlocked("telegram", now: at(300)))
    }

    func testUnlockIsPerApp() {
        var p = LockPolicy(gracePeriod: fiveMin)
        p.markUnlocked("telegram", at: t0)
        XCTAssertFalse(p.isUnlocked("slack", now: at(10)))
    }

    func testLockAll() {
        var p = LockPolicy(gracePeriod: fiveMin)
        p.markUnlocked("telegram", at: t0)
        p.markUnlocked("slack", at: t0)
        p.lockAll()
        XCTAssertFalse(p.isUnlocked("telegram", now: at(1)))
        XCTAssertFalse(p.isUnlocked("slack", now: at(1)))
    }

    func testLockSingleApp() {
        var p = LockPolicy(gracePeriod: fiveMin)
        p.markUnlocked("telegram", at: t0)
        p.markUnlocked("slack", at: t0)
        p.lock("telegram")
        XCTAssertFalse(p.isUnlocked("telegram", now: at(1)))
        XCTAssertTrue(p.isUnlocked("slack", now: at(1)))
    }

    func testLeavingAppRestartsGrace() {
        var p = LockPolicy(gracePeriod: fiveMin)
        p.markUnlocked("telegram", at: t0)
        p.touch("telegram", at: at(240))                         // used it for 4 min, then left
        XCTAssertTrue(p.isUnlocked("telegram", now: at(480)))   // 4 min after leaving
        XCTAssertFalse(p.isUnlocked("telegram", now: at(541)))  // 5+ min after leaving
    }

    func testTouchDoesNotUnlockALockedApp() {
        var p = LockPolicy(gracePeriod: fiveMin)
        p.touch("telegram", at: t0)
        XCTAssertFalse(p.isUnlocked("telegram", now: t0))
    }

    func testTouchAfterExpiryDoesNotRevive() {
        var p = LockPolicy(gracePeriod: fiveMin)
        p.markUnlocked("telegram", at: t0)
        p.touch("telegram", at: at(400))
        XCTAssertFalse(p.isUnlocked("telegram", now: at(401)))
    }

    func testZeroGraceStillAllowsComingBackRightAfterUnlock() {
        var p = LockPolicy(gracePeriod: 0)
        p.markUnlocked("telegram", at: t0)
        XCTAssertTrue(p.isUnlocked("telegram", now: at(1)))
        XCTAssertFalse(p.isUnlocked("telegram", now: at(LockPolicy.minimumGrace)))
    }
}
