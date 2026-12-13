import AppKit
import IOKit.pwr_mgt

private struct KeepAwakeCheckFailure: Error, CustomStringConvertible { let description: String }

@main struct KeepAwakeChecks {
    @MainActor static func main() {
        do { try run(); print("ALL KEEP AWAKE CHECKS PASSED") }
        catch { fputs("FAIL: \(error)\n", stderr); exit(1) }
    }

    @MainActor static func run() throws {
        func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
            if try !condition() { throw KeepAwakeCheckFailure(description: message) }
        }
        func assertions() throws -> [[String: Any]] {
            var raw: Unmanaged<CFDictionary>?
            guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess, let raw else {
                throw KeepAwakeCheckFailure(description: "Could not inspect real power assertions")
            }
            let processes = raw.takeRetainedValue() as NSDictionary
            let owned = processes[NSNumber(value: getpid())] as? [[String: Any]] ?? []
            return owned.filter { ($0[kIOPMAssertionNameKey] as? String) == "Thimlet Keep Awake" }
        }
        _ = NSApplication.shared
        var now: TimeInterval = 100
        let session = KeepAwakeController(now: { now })
        defer { try? session.stop() }
        try expect(!session.isActive && (try assertions()).isEmpty, "Fresh session prevented sleep")

        // Wrong duration, assertion type, or missing timeout/release must fail here.
        for (duration, seconds, countdown) in [
            (KeepAwakeDuration.thirtyMinutes, 1800.0, "30:00"),
            (.oneHour, 3600.0, "1:00:00"),
            (.twoHours, 7200.0, "2:00:00")
        ] {
            now = 100
            try session.start(duration)
            let owned = try assertions()
            try expect(session.isActive && owned.count == 1, "Start did not own exactly one power assertion")
            try expect(owned.first?[kIOPMAssertionTypeKey] as? String == "PreventUserIdleSystemSleep", "Keep Awake prevented display sleep instead of only idle system sleep")
            try expect((owned.first?[kIOPMAssertionLevelKey] as? NSNumber)?.intValue == 255, "Power assertion was not enabled")
            try expect((owned.first?[kIOPMAssertionTimeoutKey] as? NSNumber)?.doubleValue == seconds, "Native timeout did not match the selected duration")
            try expect(owned.first?[kIOPMAssertionTimeoutActionKey] as? String == "TimeoutActionRelease", "Native timeout would leave an owned assertion")
            try expect(session.countdown == countdown, "Initial countdown was incorrect")
            now = 100 + seconds - 0.2
            session.refresh()
            try expect(session.isActive && session.countdown == "0:01", "Countdown ended before the deadline")
            now = 100 + seconds
            session.refresh()
            try expect(!session.isActive && (try assertions()).isEmpty, "Deadline did not release the real assertion")
        }
        print("PASS: all timed durations, real idle-system-only assertions, native safety timeouts, countdown boundaries, and expiry cleanup")

        now = 100
        try session.start(.thirtyMinutes)
        let old = (try assertions()).first?["AssertionId"] as? NSNumber
        try session.start(.oneHour)
        let replacement = try assertions()
        try expect(replacement.count == 1 && replacement.first?["AssertionId"] as? NSNumber != old, "Restart leaked or reused an obsolete assertion")
        try session.start(.untilStopped)
        now += 10 * 365 * 24 * 60 * 60
        session.refresh()
        try expect(session.isActive && session.countdown == nil && (try assertions()).count == 1, "Until stopped expired automatically")
        try session.stop()
        try session.stop()
        try expect(!session.isActive && (try assertions()).isEmpty, "Stop did not release the assertion")
        print("PASS: replacing a session, until-stopped behavior, and repeated Stop leave no leaked assertion")

        for mode in [RunLoop.Mode.modalPanel, .eventTracking] {
            now = 100
            try session.start(.thirtyMinutes)
            now = 1900
            let deadline = Date().addingTimeInterval(1.6)
            while session.isActive && Date() < deadline {
                _ = RunLoop.main.run(mode: mode, before: Date().addingTimeInterval(0.02))
            }
            try expect(!session.isActive && (try assertions()).isEmpty, "Real timer did not expire in \(mode.rawValue)")
        }
        print("PASS: real expiry timer runs during menus and modal panels")

        now = 100
        try session.start(.thirtyMinutes)
        guard let identifier = (try assertions()).first?["AssertionId"] as? NSNumber else {
            throw KeepAwakeCheckFailure(description: "No real assertion ID available")
        }
        // Simulate the OS releasing its safety timeout before a delayed UI callback.
        try expect(IOPMAssertionRelease(identifier.uint32Value) == kIOReturnSuccess, "Could not simulate native timeout release")
        now = 1900
        session.refresh()
        try expect(!session.isActive && (try assertions()).isEmpty, "Already-released native assertion left stale active state")

        var disposable: KeepAwakeController? = KeepAwakeController()
        try disposable?.start(.untilStopped)
        disposable = nil
        try expect((try assertions()).isEmpty, "Controller lifetime leaked a power assertion")
        print("PASS: delayed timeout cleanup and controller lifetime release native resources")
    }
}
