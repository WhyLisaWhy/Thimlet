import AppKit
import ThimletCore
import IOKit.pwr_mgt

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
    @MainActor static func main() {
        let app = NSApplication.shared
        // AppKit status items need a native application event loop. Swift's
        // async-main drain can exit while a UI check is awaiting its next step.
        Task { @MainActor in
            do { try await run(); print("ALL ISOLATED UI CHECKS PASSED"); exit(0) }
            catch { fputs("FAIL: \(error)\n", stderr); exit(1) }
        }
        app.run()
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
        let domain = "Thimlet-UIChecks-\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer {
            defaults.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: directory)
        }
        defaults.register(defaults: ["screenshotFolder": directory.path])
        try expect(defaults.persistentDomain(forName: domain) == nil, "Profile was not fresh")
        let controller = AppController(defaults: defaults, trusted: { false })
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
        try expect(brandIcon?.image != nil, "Settings is missing the Thimlet brand icon")
        try expect(views(root).compactMap { ($0 as? NSTextField)?.stringValue }.contains("Everyday tools for your Mac."), "Settings is missing the brand tagline")
        if ProcessInfo.processInfo.environment["THIMLET_BENCHMARK"] == "1" {
            func sample() throws -> rusage_info_v4 {
                var value = rusage_info_v4()
                let code = withUnsafeMutablePointer(to: &value) { p in
                    p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                        proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
                    }
                }
                guard code == 0 else { throw ToolError("Could not sample process resource use.") }
                return value
            }
            settings.orderOut(nil)
            try await Task.sleep(nanoseconds: 1_000_000_000)
            let before = try sample(), cpu = clock(), begin = ProcessInfo.processInfo.systemUptime
            try await Task.sleep(nanoseconds: 10_000_000_000)
            let after = try sample(), elapsed = ProcessInfo.processInfo.systemUptime - begin
            let percent = Double(clock() - cpu) * 100 / Double(CLOCKS_PER_SEC) / elapsed
            print(String(format: "BENCH idle %.2fs • CPU %.3f%% • resident %.1f MiB • footprint %.1f MiB", elapsed, percent, Double(after.ri_resident_size)/1048576, Double(after.ri_phys_footprint)/1048576))
            print("BENCH package wakes \(after.ri_pkg_idle_wkups - before.ri_pkg_idle_wkups), interrupt wakes \(after.ri_interrupt_wkups - before.ri_interrupt_wkups), billed energy delta \(after.ri_billed_energy - before.ri_billed_energy)")
            let scanFolder = directory.appendingPathComponent("scan", isDirectory: true)
            try await Task.detached {
                try FileManager.default.createDirectory(at: scanFolder, withIntermediateDirectories: false)
                for i in 0..<2000 {
                    let content = String(format: "%06d", i % 1000)
                    try Data(content.utf8).write(to: scanFolder.appendingPathComponent(String(i)))
                }
                let now = ProcessInfo.processInfo.systemUptime
                let result = try FolderScan.duplicates([scanFolder])
                guard result.groups.count == 1000 && result.failures.isEmpty else { throw ToolError("Incomplete benchmark") }
                print(String(format: "BENCH 2000 files • 1000 duplicate groups • %.3fs", ProcessInfo.processInfo.systemUptime - now))
            }.value
            settings.makeKeyAndOrderFront(nil)
        }
        guard let awakePage = tabs.tabViewItems.first(where: { $0.label == "Keep Awake" }) else { throw UICheckFailure(description: "Keep Awake section missing") }
        tabs.selectTabViewItem(awakePage)
        guard let awakeDuration = views(root).compactMap({ $0 as? NSPopUpButton }).first(where: { $0.identifier?.rawValue == "keepAwakeDuration" }),
              let startAwake = views(root).compactMap({ $0 as? NSButton }).first(where: { $0.identifier?.rawValue == "startKeepAwake" }),
              let stopAwake = views(root).compactMap({ $0 as? NSButton }).first(where: { $0.identifier?.rawValue == "stopKeepAwake" }),
              let awakeStatus = views(root).compactMap({ $0 as? NSTextField }).first(where: { $0.identifier?.rawValue == "keepAwakeStatus" }),
              let awakeMenu = app.mainMenu?.items.first?.submenu?.items.first(where: { $0.title == "Keep Awake" })?.submenu else {
            throw UICheckFailure(description: "Timed Keep Awake controls are missing from Settings")
        }
        try expect(!stopAwake.isEnabled && !controller.keepAwake.isActive, "Fresh launch enabled Keep Awake")
        for (index, duration) in [(0, KeepAwakeDuration.thirtyMinutes), (1, .oneHour), (2, .twoHours), (3, .untilStopped)] {
            awakeDuration.selectItem(at: index)
            startAwake.performClick(nil)
            try expect(controller.keepAwake.isActive && controller.keepAwake.duration == duration, "Settings started the wrong Keep Awake duration")
            try expect(!controller.isRunning && stopAwake.isEnabled, "Keep Awake depended on the background master switch")
            try expect(awakeMenu.items.first?.title == awakeStatus.stringValue, "Settings and menu status disagreed")
        }
        stopAwake.performClick(nil)
        try expect(!controller.keepAwake.isActive && !stopAwake.isEnabled, "Settings Stop did not end Keep Awake")
        guard let hourItem = awakeMenu.items.firstIndex(where: { $0.title == "1 hour" }),
              let menuStop = awakeMenu.items.firstIndex(where: { $0.title == "Stop Keep Awake" }) else {
            throw UICheckFailure(description: "Keep Awake menu actions missing")
        }
        awakeMenu.performActionForItem(at: hourItem)
        try expect(awakeDuration.indexOfSelectedItem == 1, "Menu start left Settings on an obsolete duration")
        awakeDuration.selectItem(at: 3)
        let initialStatus = awakeStatus.stringValue
        try await Task.sleep(nanoseconds: 1_200_000_000)
        try expect(controller.keepAwake.isActive && controller.keepAwake.duration == .oneHour && awakeStatus.stringValue != initialStatus, "Menu Start or live countdown failed")
        try expect(awakeDuration.indexOfSelectedItem == 3, "Countdown refresh overwrote the user's pending duration choice")
        try expect(!defaults.bool(forKey: "showMenuIcon"), "Temporary countdown icon changed its saved preference")
        awakeMenu.performActionForItem(at: menuStop)
        try expect(!controller.keepAwake.isActive && !stopAwake.isEnabled, "Menu Stop did not update Settings")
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
            if tabs.tabViewItems[index].label == "About & Updates" {
                try expect(strings.contains(where: { $0.contains("Thimlet " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String)) }), "Settings did not display bundle version")
            }
            if tabs.tabViewItems[index].label == "Setup" {
                try expect(strings.contains(where: { $0.contains("Accessibility:") }), "Permission status missing")
            }

        }
        try expect(defaults.persistentDomain(forName: domain) == nil, "First launch wrote saved settings without user input")
        try expect(tabs.tabViewItems.count == 13, "Missing sidebar pages")
        let sidebar = views(root).compactMap { $0 as? NSButton }
        for item in tabs.tabViewItems {
            guard let button = sidebar.first(where: { $0.title == item.label }) else { throw UICheckFailure(description: "Missing navigation to \(item.label)") }
            button.performClick(nil)
            try expect(tabs.selectedTabViewItem?.label == item.label, "Sidebar failed to navigate")
        }
        guard let search = views(root).compactMap({ $0 as? NSSearchField }).first else {
            throw UICheckFailure(description: "Settings search is missing")
        }
        search.stringValue = "SHA-256"
        search.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: search))
        try expect(["File Tools", "Services"].contains(tabs.selectedTabViewItem?.label ?? ""), "Settings search did not find the hash tools")
        search.stringValue = ""
        search.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: search))
        func capture(_ view: NSView, _ name: String) throws {
            guard let destination = ProcessInfo.processInfo.environment["THIMLET_CAPTURE_DIR"] else { return }
            let output = URL(fileURLWithPath: destination)
            view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                throw UICheckFailure(description: "Failed to render \(name)")
            }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else {
                throw UICheckFailure(description: "Failed to encode \(name)")
            }
            try png.write(to: output.appendingPathComponent(name + ".png"))
        }
        if let destination = ProcessInfo.processInfo.environment["THIMLET_CAPTURE_DIR"] {
            let output = URL(fileURLWithPath: destination)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            for (index, page) in tabs.tabViewItems.enumerated() {
                settings.appearance = NSAppearance(named: index == 3 || index == 7 ? .darkAqua : .aqua)
                tabs.selectTabViewItem(page)
                try await Task.sleep(nanoseconds: 100_000_000)
                if page.label != "Screenshots" { try capture(root, "page-\(index)") }
            }
            settings.setContentSize(NSSize(width: 785, height: 615))
            tabs.selectTabViewItem(withIdentifier: "Shortcuts")
            try await Task.sleep(nanoseconds: 150_000_000)
            try capture(root, "compact")
            for (i, query) in ["", "co", "copy", "copy p", "copy path"].enumerated() {
                controller.palette.open(query)
                controller.palette.window?.appearance = NSAppearance(named: .aqua)
                try await Task.sleep(nanoseconds: 150_000_000)
                try capture(controller.palette.window!.contentView!, "search-\(i)")
            }
            controller.palette.close()
        }
        try expect(!controller.diagnostics().contains(directory.path) && !controller.diagnostics().contains(NSUserName() + "/"), "Diagnostics contained an account path")
        try expect(Set(QuickAction.all.map(\.id)).count == QuickAction.all.count, "Duplicate action IDs")
        try expect(QuickAction.filtered("copy path", favorites: []).first?.id == "copyPath", "Palette search failed")
        controller.toggleFavorite("convert")
        try expect(controller.favorites.contains("convert"), "Favorite was not saved")
        controller.shelf.add([directory,directory])
        try expect(controller.shelf.urls == [directory], "Shelf did not deduplicate references")
        controller.shelf.clear()
        try expect(FileManager.default.fileExists(atPath: directory.path), "Shelf modified files")
        let board = NSPasteboard(name: .init(domain))
        defer { board.releaseGlobally() }
        let history = ClipStore(defaults, board: board)
        func put(_ value: String) { board.clearContents(); board.setString(value, forType: .string) }
        put("disabled"); history.poll(front: "fixture")
        try expect(history.entries.isEmpty, "History was on by default")
        defaults.set(true, forKey: "historyEnabled")
        defaults.set("test.excluded", forKey: "excludedApps")
        put("secret"); history.poll(front: "test.excluded")
        put("concealed"); board.setString("1", forType: .init("org.nspasteboard.ConcealedType")); history.poll(front: "fixture")
        try expect(history.entries.isEmpty, "Recorded private clipboard data")
        put("ordinary"); history.poll(front: "fixture")
        try expect(history.entries.first?.title == "ordinary", "Text was not captured")
        board.clearContents(); board.setData(Brand.icon(size: 16).tiffRepresentation!, forType: .tiff)
        history.poll(front: "fixture"); try expect(history.entries.first?.type == .tiff, "No image history")
        history.restore(1); try expect(board.string(forType: .string) == "ordinary", "Restore failed")
        history.poll(front: "fixture", now: Date().addingTimeInterval(3700))
        try expect(history.entries.isEmpty, "History did not expire")
        print("PASS: sidebar navigation, settings search, actions, favorites, shelf, sanitized diagnostics and private clipboard fixtures")

        if ProcessInfo.processInfo.environment["THIMLET_TEST_HOTKEY"] == "1" {
            try controller.hotKeys.assign("palette", "⌃⌥⌘9")
            var blocked = false
            do { try controller.hotKeys.assign("shelf", "⌃⌥⌘9") } catch { blocked = true }
            try expect(blocked, "Accepted duplicate global hotkey")
            try controller.hotKeys.assign("palette", nil)
            try expect(controller.hotKeys.bindings.isEmpty, "Shortcut remained after unregistering")
            defaults.removeObject(forKey: "hotKeys")
            print("PASS: native hotkey registration, collision rejection and removal")
        }

        guard let master = views(root).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Enable Thimlet" }) else {
            throw UICheckFailure(description: "Missing master switch")
        }
        // Never start the general clipboard timer during the UI test.
        defaults.set(false, forKey: RuntimeFeature.clearClipboard.rawValue)
        defaults.set(directory.appendingPathComponent("pendingFolder").path, forKey: "screenshotFolder")
        master.performClick(nil)
        try expect(master.state == .on && defaults.bool(forKey: "backgroundEnabled"), "Blocked tools lost the user’s enabled preference")
        try expect(controller.blockedFeatures[.newFinderFile] == .accessibility && controller.blockedFeatures[.copyScreenshots] == .folder, "Missing per-feature reasons")
        guard let review = views(root).compactMap({ $0 as? NSButton }).first(where: { $0.title == "Review Permissions" }) else {
            throw UICheckFailure(description: "Missing recovery button")
        }
        review.performClick(nil)
        try expect(tabs.selectedTabViewItem?.label == "Setup", "Recovery button missed Setup")
        try capture(root, "permission-recovery")
        try FileManager.default.createDirectory(at: controller.screenshotFolder, withIntermediateDirectories: false)
        controller.applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
        try expect(controller.runningFeatures == [.copyScreenshots] && controller.blockedFeatures.count == 4, "Folder retry failed or another tool was incorrectly enabled")
        master.performClick(nil)
        controller.refreshPermissions()
        try expect(!controller.isRunning && controller.runningFeatures.isEmpty && controller.blockedFeatures.isEmpty && review.isHidden, "Manual pause was lost")
        print("PASS: blocked master switch, Setup navigation, automatic folder recovery and manual pause")

        controller.startKeepAwake(.untilStopped)
        controller.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        try expect(!controller.keepAwake.isActive, "App termination left Keep Awake active")
        print("PASS: real Settings/menu Keep Awake actions, live countdown, independent master switch, unchanged icon preference, and termination cleanup")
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
