import AppKit
import PersonalBoostCore

private struct UICheckFailure: Error, CustomStringConvertible { let description: String }

private final class ReadProbe: @unchecked Sendable {
    let started = (0..<4).map { _ in DispatchSemaphore(value: 0) }
    let release = (0..<4).map { _ in DispatchSemaphore(value: 0) }
    let finished = (0..<4).map { _ in DispatchSemaphore(value: 0) }
    private let lock = NSLock()
    private var calls = 0
    private var cancellations = Set<Int>()

    func compare(_ urls: [URL]) throws -> ComparisonOutcome {
        lock.lock(); let index = calls; calls += 1; lock.unlock()
        guard index < started.count else { throw UICheckFailure(description: "Unexpected extra worker") }
        defer { finished[index].signal() }
        var checkpoints = 0
        do {
            return try FileOperations.identicalGroups(in: urls) {
                checkpoints += 1
                if checkpoints == 4 {
                    self.started[index].signal()
                    guard self.release[index].wait(timeout: .now() + 10) == .success else {
                        throw UICheckFailure(description: "Read barrier timed out")
                    }
                }
                try Task.checkCancellation()
            }
        } catch is CancellationError {
            lock.lock(); cancellations.insert(index); lock.unlock()
            throw CancellationError()
        }
    }
    func cancelled(_ index: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return cancellations.contains(index)
    }
}

@main struct UIChecks {
    @MainActor static func main() async {
        do { try await run(); print("ALL ISOLATED UI CHECKS PASSED") }
        catch { fputs("FAIL: \(error)\n", stderr); exit(1) }
    }

    @MainActor static func run() async throws {
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
            if !condition() { throw UICheckFailure(description: message) }
        }
        func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
        func wait(_ signal: DispatchSemaphore) async throws {
            let arrived = await withCheckedContinuation { continuation in
                DispatchQueue.global().async { continuation.resume(returning: signal.wait(timeout: .now() + 10) == .success) }
            }
            try expect(arrived, "Comparison worker did not reach its read barrier")
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let domain = "PersonalBoost-UIChecks-\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer {
            defaults.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: directory)
        }
        defaults.register(defaults: ["screenshotFolder": directory.path])
        try expect(defaults.persistentDomain(forName: domain) == nil, "Profile was not fresh")
        let controller = AppController(defaults: defaults)
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        defer { controller.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)) }
        try expect(!controller.isRunning && !defaults.bool(forKey: "backgroundEnabled"), "Fresh launch enabled background features")
        try expect(!controller.loginEnabled, "Isolated app unexpectedly enabled login startup")
        try expect(controller.enabledFeatures == Set(RuntimeFeature.allCases), "Feature defaults no longer match the documented opt-in master control")
        guard let settings = app.windows.first(where: { $0.title == "Thimlet" }),
              let root = settings.contentView,
              let tabs = views(root).compactMap({ $0 as? NSTabView }).first else {
            throw UICheckFailure(description: "First launch did not show native Settings")
        }
        let brandIcon = views(root).compactMap { $0 as? NSImageView }.first { $0.identifier?.rawValue == "brandIcon" }
        try expect(brandIcon?.image != nil, "Settings is missing the PersonalBoost brand icon")
        try expect(views(root).compactMap { ($0 as? NSTextField)?.stringValue }.contains("Everyday tools for your Mac."), "Settings is missing the brand tagline")
        guard let about = tabs.tabViewItems.first(where: { $0.label == "About & Updates" }) else {
            throw UICheckFailure(description: "Built-in update controls are missing")
        }
        tabs.selectTabViewItem(about)
        let updateButtons = views(root).compactMap { $0 as? NSButton }
        try expect(updateButtons.contains(where: { $0.title == "Check for Updates…" }), "Update check action missing")
        try expect(updateButtons.first(where: { $0.title == "Automatically check for updates" })?.state == .off, "Automatic update checks must start disabled")
        for index in tabs.tabViewItems.indices {
            tabs.selectTabViewItem(at: index)
            settings.contentView?.layoutSubtreeIfNeeded()
            let strings = views(root).compactMap { ($0 as? NSTextField)?.stringValue }
            try expect(!strings.contains(where: { $0.contains("Already on in your current setup") || $0.contains("original setup") }), "Settings assumed a personal configuration")
            if index == 3 {
                try expect(strings.contains(where: { $0.contains("Thimlet " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String)) }), "Settings did not display bundle version")
            }
            if index == 2 {
                try expect(strings.contains(where: { $0.contains("Accessibility:") }), "Permission status missing")
            }

        }
        try expect(defaults.persistentDomain(forName: domain) == nil, "First launch wrote saved settings without user input")
        settings.close()
        print("PASS: isolated fresh-profile Settings, opt-in runtime/login, permissions, version, and unchanged saved preferences")

        var busy = true
        var installs = 0
        let updateGate = UpdateController(isBusy: { busy }, changed: {})
        try expect(updateGate.postponeInstallation { installs += 1 }, "Update did not defer while file work was active")
        try expect(updateGate.isPreparingToInstall, "New file actions were not frozen before restart")
        try await Task.sleep(nanoseconds: 350_000_000)
        try expect(installs == 0, "Update resumed before file work finished")
        busy = false
        try await Task.sleep(nanoseconds: 550_000_000)
        try expect(installs == 1, "Deferred update did not resume exactly once when idle")
        print("PASS: update restart waits for active work, freezes new actions, and resumes once")

        let file = directory.appendingPathComponent("comparison.bin")
        try Data(repeating: 0xA5, count: 8 * 1024 * 1024).write(to: file)
        let probe = ReadProbe()
        var closed = 0
        let comparison = ComparisonWindowController(urls: [file], compare: { try probe.compare($0) }) { _ in closed += 1 }
        comparison.showWindow(nil)
        guard let content = comparison.window?.contentView,
              let text = views(content).compactMap({ $0 as? NSTextView }).first,
              let again = views(content).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Compare Again" }),
              let clear = views(content).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Remove All" }) else {
            throw UICheckFailure(description: "Comparison controls missing")
        }
        try await wait(probe.started[0])
        again.performClick(nil)
        try await wait(probe.started[1])
        again.performClick(nil)
        try await wait(probe.started[2])
        clear.performClick(nil)
        try expect(text.string.isEmpty, "Remove All left an obsolete report")
        for index in 0..<3 { probe.release[index].signal() }
        for index in 0..<3 {
            try await wait(probe.finished[index])
            try expect(probe.cancelled(index), "Compare Again/Remove All did not cancel active reader \(index)")
        }
        await Task.yield()
        try expect(text.string.isEmpty, "An obsolete worker replaced cleared output")
        comparison.close()
        let closing = ComparisonWindowController(urls: [file], compare: { try probe.compare($0) }) { _ in closed += 1 }
        closing.showWindow(nil)
        try await wait(probe.started[3])
        closing.close()
        probe.release[3].signal()
        try await wait(probe.finished[3])
        try expect(probe.cancelled(3) && closed == 2, "Closing the native window did not stop its active reader")
        print("PASS: native Compare Again twice, Remove All, and window close cancel active real-file readers; cleared results stay empty")
    }
}
