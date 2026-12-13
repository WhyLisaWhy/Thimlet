import AppKit
import ApplicationServices
import ThimletCore

enum RuntimeFeature: String, CaseIterable {
    case clearClipboard, fillWindows, minimizeDock, newFinderFile, copyScreenshots, screenshotMarkup
    var title: String {
        switch self {
        case .clearClipboard: return "Automatically clear clipboard"
        case .fillWindows: return "Green button fills and restores windows"
        case .minimizeDock: return "Active Dock icon minimizes its windows"
        case .newFinderFile: return "Option+N creates a file in Finder"
        case .copyScreenshots: return "Copy new screenshots to clipboard"
        case .screenshotMarkup: return "Show screenshot markup tools"
        }
    }
    var detail: String {
        switch self {
        case .clearClipboard: return "Clear 60 seconds after the last copy, and on sleep or lock."
        case .fillWindows: return "Fill the display's usable area; click again to restore. Requires Accessibility."
        case .minimizeDock: return "Only intercept an unmodified click on the already active app. Requires Accessibility."
        case .newFinderFile: return "Ask for a filename in Finder's current folder. Requires Accessibility and Finder Automation."
        case .copyScreenshots: return "Watch the screenshots folder for new macOS-tagged screenshots. Existing files are ignored."
        case .screenshotMarkup: return "Open Markup in the floating screenshot preview. Requires Accessibility."
        }
    }
    var needsAccessibility: Bool { [.fillWindows, .minimizeDock, .newFinderFile, .screenshotMarkup].contains(self) }
}

@MainActor
final class BackgroundRuntime {
    private let features: () -> Set<RuntimeFeature>
    private let report: (String) -> Void
    private let createFinderFile: () -> Void
    private let pausedForConflict: () -> Void
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var timer: Timer?
    private var conflictTimer: Timer?
    private let clipboard: NSPasteboard
    private let uptime: () -> TimeInterval
    private var clipboardExpiry: ClipboardExpiry
    enum Blocker: String {
        case accessibility = "Accessibility"
        case input = "Keyboard and mouse access"
        case folder = "Screenshots folder"
    }
    private(set) var blocked: [RuntimeFeature: Blocker] = [:]
    private(set) var cachedFeatures: Set<RuntimeFeature> = []
    private let trusted: () -> Bool
    private let inputFeatures: Set<RuntimeFeature> = [.fillWindows, .minimizeDock, .newFinderFile]
    private var lastTrust = false
    private var folder: URL?
    private var requested: Set<RuntimeFeature> = []
    private var modifiedSystemAXTimeout = false
    private let systemWideElement = AXUIElementCreateSystemWide()
    private struct SavedFrame { let element: AXUIElement; let original: CGRect }
    private var savedFrames: [CFHashCode: SavedFrame] = [:]
    private var observers: [NSObjectProtocol] = []
    private var suppressedMouseUp = false
    private var suppressedKeyUp = false
    private var conflictPolicy = RuntimeConflictPolicy()
    private var active: Bool { conflictPolicy.isActive }
    private lazy var screenshots = ScreenshotWatcher(invalidated: { [weak self] in
        self?.cachedFeatures.remove(.copyScreenshots)
        self?.blocked[.copyScreenshots] = .folder
    }, report: report)
    private lazy var markup = ScreenshotMarkupController(report: report)
    init(features: @escaping () -> Set<RuntimeFeature>, report: @escaping (String) -> Void, createFinderFile: @escaping () -> Void, pausedForConflict: @escaping () -> Void,
         trusted: @escaping () -> Bool = { AXIsProcessTrusted() }, clipboard: NSPasteboard = .general, uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.trusted = trusted; self.features = features; self.report = report; self.createFinderFile = createFinderFile
        self.pausedForConflict = pausedForConflict
        self.clipboard = clipboard; self.uptime = uptime
        clipboardExpiry = ClipboardExpiry(changeCount: clipboard.changeCount, now: uptime())
    }
    func start(screenshotFolder: URL) throws {
        stop()
        let enabled = features()
        if !conflictPolicy.start(conflictRunning: !NSRunningApplication.runningApplications(withBundleIdentifier: "com.sindresorhus.Supercharge").isEmpty) {
            throw AppFailure(message: "Supercharge is running. Quit it before enabling Thimlet background features to avoid conflicting controls.")
        }
        requested = enabled
        folder = screenshotFolder
        if enabled.contains(.clearClipboard) { cachedFeatures.insert(.clearClipboard) }
        refreshPermissions()
        clipboardExpiry = ClipboardExpiry(changeCount: clipboard.changeCount, now: uptime())
        // Dedicated predictable fallback conflict check (2s, small tolerance)
        // separate from feature timers; Workspace notifications handle normal launches immediately.
        let conflict = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkConflict(); self?.checkPermissionChange() } }
        conflict.tolerance = 0.2
        conflictTimer = conflict
        RunLoop.main.add(conflict, forMode: .common)
        if enabled.contains(.clearClipboard) || enabled.contains(.screenshotMarkup) {
            let interval: TimeInterval = enabled.contains(.clearClipboard) ? 0.5 : 2.0
            let heartbeat = Timer(timeInterval: interval, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            heartbeat.tolerance = interval * 0.25
            timer = heartbeat
            RunLoop.main.add(heartbeat, forMode: .common)
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.clearForSleep() } })
        observers.append(DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.clearForSleep() } })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      self.conflictPolicy.applicationLaunched(bundle: app.bundleIdentifier) else { return }
                self.stop(); self.pausedForConflict()
                self.report("Thimlet paused because Supercharge launched. Quit one utility before enabling the other.")
            }
        })
    }
    func stop() {
        conflictPolicy.stop(); timer?.invalidate(); timer = nil
        conflictTimer?.invalidate(); conflictTimer = nil
        screenshots.stop(); markup.stop()
        for token in observers { NSWorkspace.shared.notificationCenter.removeObserver(token); DistributedNotificationCenter.default().removeObserver(token) }
        observers.removeAll()
        stopInput()
        cachedFeatures.removeAll()
        blocked.removeAll()
        requested.removeAll()
        folder = nil
    }

    private func checkPermissionChange() {
        guard active, requested.contains(where: { $0.needsAccessibility }),
              trusted() != lastTrust else { return }
        refreshPermissions()
    }

    // Retry only unavailable services. A permission refresh must not reset clipboard
    // expiry, rescan a working folder or interrupt a click already in progress.
    func refreshPermissions() {
        guard active else { return }
        let previous = blocked
        lastTrust = trusted()
        let protected = requested.filter { $0.needsAccessibility }
        if !lastTrust {
            if tap != nil { stopInput() }
            if cachedFeatures.contains(.screenshotMarkup) { markup.stop() }
            cachedFeatures.subtract(protected)
            for feature in protected { blocked[feature] = .accessibility }
        } else {
            let input = requested.intersection(inputFeatures)
            if !input.isEmpty && tap == nil {
                do {
                    try startEventTap(for: input)
                    cachedFeatures.formUnion(input)
                    for feature in input { blocked[feature] = nil }
                } catch {
                    stopInput()
                    for feature in input { blocked[feature] = .input }
                }
            }
            if requested.contains(.screenshotMarkup), !cachedFeatures.contains(.screenshotMarkup) {
                markup.start()
                if markup.running {
                    cachedFeatures.insert(.screenshotMarkup)
                    blocked[.screenshotMarkup] = nil
                } else { blocked[.screenshotMarkup] = .accessibility }
            }
        }
        if requested.contains(.copyScreenshots), !cachedFeatures.contains(.copyScreenshots), let folder {
            do {
                try screenshots.start(folder: folder)
                cachedFeatures.insert(.copyScreenshots)
                blocked[.copyScreenshots] = nil
            } catch { blocked[.copyScreenshots] = .folder }
        }
        if previous != blocked { report(summary) }
    }

    var summary: String {
        if requested.isEmpty { return "Enabled. Select a background feature to start." }
        if blocked.isEmpty { return "Thimlet is running." }
        return "\(cachedFeatures.count) of \(requested.count) background tools running. Check Setup for the rest."
    }

    private func stopInput() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        if modifiedSystemAXTimeout {
            AXUIElementSetMessagingTimeout(systemWideElement, 0)
            modifiedSystemAXTimeout = false
        }
        tap = nil; tapSource = nil; suppressedMouseUp = false; suppressedKeyUp = false
    }
    private func checkConflict() {
        guard active else { return }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.sindresorhus.Supercharge").isEmpty {
            stop(); pausedForConflict()
            report("Thimlet paused because Supercharge launched. Quit one utility before enabling the other.")
        }
    }
    private func tick() {
        guard active else { return }
        if cachedFeatures.contains(.screenshotMarkup) { markup.discoverPreviewProcess() }
        guard cachedFeatures.contains(.clearClipboard) else { return }
        if clipboardExpiry.shouldClear(changeCount: clipboard.changeCount, now: uptime()) { clipboard.clearContents() }
    }
    private func clearForSleep() { if active && cachedFeatures.contains(.clearClipboard) { clipboard.clearContents() } }
    private func startEventTap(for enabled: Set<RuntimeFeature>) throws {
        // Least-privilege event mask: only intercept keystrokes if Option+N is
        // enabled, and only intercept mouse clicks if window/Dock tools are enabled.
        var types: [CGEventType] = []
        let needsMouse = enabled.contains(.fillWindows) || enabled.contains(.minimizeDock)
        if needsMouse {
            types.append(contentsOf: [.leftMouseDown, .leftMouseUp])
        }
        if enabled.contains(.newFinderFile) {
            types.append(contentsOf: [.keyDown, .keyUp])
        }
        guard !types.isEmpty else { return }
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        if needsMouse {
            AXUIElementSetMessagingTimeout(systemWideElement, 0.08)
            modifiedSystemAXTimeout = true
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, pointer in
            guard let pointer else { return Unmanaged.passUnretained(event) }
            return MainActor.assumeIsolated {
                Unmanaged<BackgroundRuntime>.fromOpaque(pointer).takeUnretainedValue().handle(type: type, event: event)
            }
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            throw AppFailure(message: "macOS could not start the keyboard and mouse handler. Check Accessibility and Input Monitoring for Thimlet, then reopen the app.")
        }
        tap = port
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        tapSource = source; CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }
    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap, active { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if type == .leftMouseUp, suppressedMouseUp { suppressedMouseUp = false; return nil }
        if type == .keyUp, event.getIntegerValueField(.keyboardEventKeycode) == 45, suppressedKeyUp { suppressedKeyUp = false; return nil }
        guard active else { return Unmanaged.passUnretained(event) }
        let enabled = cachedFeatures
        let modifiers = event.flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate])
        if type == .keyDown, enabled.contains(.newFinderFile), modifiers == .maskAlternate,
           event.getIntegerValueField(.keyboardEventKeycode) == 45,
           finderIsNotEditingText() {
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { DispatchQueue.main.async { [weak self] in self?.createFinderFile() } }
            suppressedKeyUp = true; return nil
        }
        guard type == .leftMouseDown, modifiers.isEmpty,
              enabled.contains(.fillWindows) || enabled.contains(.minimizeDock) else {
            return Unmanaged.passUnretained(event)
        }
        var found: AXUIElement?
        let point = event.location
        guard AXUIElementCopyElementAtPosition(systemWideElement, Float(point.x), Float(point.y), &found) == .success, let element = found else { return Unmanaged.passUnretained(event) }
        let subrole: String = value(element, kAXSubroleAttribute) ?? ""
        if enabled.contains(.fillWindows), ["AXFullScreenButton", "AXZoomButton"].contains(subrole), let window: AXUIElement = value(element, kAXWindowAttribute) {
            guard canSet(window, kAXPositionAttribute), canSet(window, kAXSizeAttribute) else { return Unmanaged.passUnretained(event) }
            suppressedMouseUp = true
            DispatchQueue.main.async { [weak self] in self?.fillOrRestore(window) }
            return nil
        }
        if enabled.contains(.minimizeDock), subrole == "AXApplicationDockItem", let front = NSWorkspace.shared.frontmostApplication,
           let itemURL: URL = value(element, kAXURLAttribute), itemURL.standardizedFileURL == front.bundleURL?.standardizedFileURL {
            let app = AXUIElementCreateApplication(front.processIdentifier)
            AXUIElementSetMessagingTimeout(app, 0.1)
            let windows: [AXUIElement] = value(app, kAXWindowsAttribute) ?? []
            let visible = windows.filter { (value($0, kAXMinimizedAttribute) as Bool? ?? false) == false && canSet($0, kAXMinimizedAttribute) }
            if !visible.isEmpty {
                suppressedMouseUp = true
                DispatchQueue.main.async { for window in visible { AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) } }
                return nil
            }
        }
        return Unmanaged.passUnretained(event)
    }
    private func value<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success else { return nil }
        return raw as? T
    }
    private func canSet(_ element: AXUIElement, _ attribute: String) -> Bool {
        var result = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, attribute as CFString, &result) == .success && result.boolValue
    }
    private func finderIsNotEditingText() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.apple.finder" else { return false }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.08)
        guard let focused: AXUIElement = value(application, kAXFocusedUIElementAttribute) else { return false }
        return InputPolicy.allowFinderNewFile(bundle: app.bundleIdentifier, focusedRole: value(focused, kAXRoleAttribute),
            focusedSubrole: value(focused, kAXSubroleAttribute), valueIsSettable: canSet(focused, kAXValueAttribute))
    }
    private func frame(_ window: AXUIElement) -> CGRect? {
        guard let rawPosition: AXValue = value(window, kAXPositionAttribute), let rawSize: AXValue = value(window, kAXSizeAttribute) else { return nil }
        var position = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(rawPosition, .cgPoint, &position), AXValueGetValue(rawSize, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }
    func snap(_ layout: Snap, app: NSRunningApplication?) throws {
        guard AXIsProcessTrusted() else { throw ToolError("Allow Accessibility in Setup to arrange windows.") }
        guard let app, !app.isTerminated, let primary = NSScreen.screens.first else { throw ToolError("Choose a window in another app first.") }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.25)
        guard let window: AXUIElement = value(element, kAXFocusedWindowAttribute),
              let current = frame(window), canSet(window, kAXPositionAttribute), canSet(window, kAXSizeAttribute) else {
            throw ToolError("The selected window cannot be moved or resized.")
        }
        let screens = NSScreen.screens.map { WindowGeometry.accessibilityFrame(cocoaFrame: $0.visibleFrame, primaryTop: primary.frame.maxY) }
        guard let index = WindowGeometry.bestScreen(for: current, screens: screens) else { throw ToolError("No display found.") }
        let key = CFHash(window)
        let previous = savedFrames[key].flatMap { CFEqual($0.element, window) ? $0 : nil }
        var target = layout.frame(in: screens[index])
        if layout == .restore {
            guard let previous else { throw ToolError("No original frame saved for this window.") }
            target = WindowGeometry.visibleRestore(previous.original, screens: screens)
        }
        guard applyFrame(target, to: window, screens: screens) else {
            _ = applyFrame(current, to: window, screens: screens)
            throw ToolError("This app restricted the window size or position.")
        }
        if layout == .restore { savedFrames.removeValue(forKey: key) }
        else if previous == nil {
            if savedFrames.count >= 100 { savedFrames.removeAll() }
            savedFrames[key] = SavedFrame(element: window, original: current)
        }
    }

    private func fillOrRestore(_ window: AXUIElement) {
        guard let current = frame(window), let primary = NSScreen.screens.first else { return }
        let key = CFHash(window)
        let target: CGRect
        let restoring = savedFrames[key].flatMap { CFEqual($0.element, window) ? $0 : nil }
        let usableScreens = NSScreen.screens.map { WindowGeometry.accessibilityFrame(cocoaFrame: $0.visibleFrame, primaryTop: primary.frame.maxY) }
        if let saved = restoring {
            target = WindowGeometry.visibleRestore(saved.original, screens: usableScreens)
        }
        else {
            let screens = NSScreen.screens
            let frames = screens.map { WindowGeometry.accessibilityFrame(cocoaFrame: $0.frame, primaryTop: primary.frame.maxY) }
            guard let index = WindowGeometry.bestScreen(for: current, screens: frames) else { return }
            target = WindowGeometry.accessibilityFrame(cocoaFrame: screens[index].visibleFrame, primaryTop: primary.frame.maxY)
        }
        AXUIElementSetMessagingTimeout(window, 0.15)
        guard applyFrame(target, to: window, screens: usableScreens) else {
            _ = applyFrame(current, to: window, screens: usableScreens)
            report("The app restricted this window's size or position. Thimlet could not complete the change.")
            return
        }
        if restoring != nil { savedFrames.removeValue(forKey: key) }
        else { savedFrames[key] = SavedFrame(element: window, original: current) }
        if savedFrames.count > 100 { savedFrames.removeAll() }
    }
    private func applyFrame(_ target: CGRect, to window: AXUIElement, screens: [CGRect]) -> Bool {
        guard let screenIndex = WindowGeometry.bestScreen(for: target, screens: screens) else { return false }
        let screen = screens[screenIndex]
        var size = target.size
        guard let dimensions = AXValueCreate(.cgSize, &size),
              AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions) == .success,
              let resized = frame(window), resized.width <= screen.width + 2, resized.height <= screen.height + 2 else { return false }
        var position = CGPoint(x: min(max(target.minX, screen.minX), screen.maxX - resized.width),
                               y: min(max(target.minY, screen.minY), screen.maxY - resized.height))
        guard let point = AXValueCreate(.cgPoint, &position),
              AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, point) == .success,
              let actual = frame(window) else { return false }
        return actual.minX >= screen.minX - 2 && actual.maxX <= screen.maxX + 2 && actual.minY >= screen.minY - 2 && actual.maxY <= screen.maxY + 2
    }
}
