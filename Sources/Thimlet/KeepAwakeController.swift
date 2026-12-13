import AppKit
import IOKit.pwr_mgt

enum KeepAwakeDuration: Int, CaseIterable {
    case thirtyMinutes, oneHour, twoHours, untilStopped

    var title: String {
        switch self {
        case .thirtyMinutes: return "30 minutes"
        case .oneHour: return "1 hour"
        case .twoHours: return "2 hours"
        case .untilStopped: return "Until stopped"
        }
    }
    var seconds: TimeInterval? {
        switch self {
        case .thirtyMinutes: return 1800
        case .oneHour: return 3600
        case .twoHours: return 7200
        case .untilStopped: return nil
        }
    }
}

@MainActor
final class KeepAwakeController {
    private let now: () -> TimeInterval
    private let changed: () -> Void
    private var assertionID: IOPMAssertionID?
    private var deadline: TimeInterval?
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var failure: String?
    private(set) var duration: KeepAwakeDuration?

    init(now: (() -> TimeInterval)? = nil, changed: @escaping () -> Void = {}) {
        let origin = ContinuousClock.now
        self.now = now ?? {
            let elapsed = origin.duration(to: .now).components
            return Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        }
        self.changed = changed
    }

    deinit {
        timer?.invalidate()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        if let assertionID { IOPMAssertionRelease(assertionID) }
    }

    var isActive: Bool { assertionID != nil }
    var countdown: String? {
        guard isActive, let deadline else { return nil }
        let seconds = Int(ceil(max(0, deadline - now())))
        if seconds >= 3600 { return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
    var status: String {
        if let failure { return failure }
        guard isActive else { return "Off — your Mac follows its normal sleep settings." }
        if let countdown { return "Keeping your Mac awake — \(countdown) remaining." }
        return "Keeping your Mac awake until stopped."
    }

    func start(_ duration: KeepAwakeDuration) throws {
        try stop()
        var identifier: IOPMAssertionID = 0
        // A native timeout is a safety limit even if the UI thread is delayed.
        let result = IOPMAssertionCreateWithDescription(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            "Thimlet Keep Awake" as CFString, nil, nil, nil,
            duration.seconds ?? 0, kIOPMAssertionTimeoutActionRelease as CFString, &identifier)
        guard result == kIOReturnSuccess else { throw PowerError(action: "start", code: result) }
        assertionID = identifier
        self.duration = duration
        deadline = duration.seconds.map { now() + $0 }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        changed()
    }

    func stop() throws {
        if let assertionID {
            let result = IOPMAssertionRelease(assertionID)
            // The OS safety timeout may already have released it while we slept.
            if result != kIOReturnSuccess && IOPMAssertionCopyProperties(assertionID)?.takeRetainedValue() != nil {
                throw PowerError(action: "stop", code: result)
            }
        }
        assertionID = nil
        duration = nil
        deadline = nil
        failure = nil
        timer?.invalidate(); timer = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        changed()
    }

    func refresh() {
        guard isActive else { return }
        if let deadline, now() >= deadline {
            do { try stop() }
            catch { failure = error.localizedDescription; changed() }
        } else { changed() }
    }

    private struct PowerError: LocalizedError {
        let action: String
        let code: IOReturn
        var errorDescription: String? { "Could not \(action) Keep Awake (macOS power error \(code))." }
    }
}
