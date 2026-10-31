import AppKit
import ApplicationServices
import OSLog
import PersonalBoostCore

/// Opt-in Accessibility automation for newly opened Screenshot previews.
/// Does not start Screenshot, open an image, or write an Apple preference.
@MainActor
final class ScreenshotMarkupController {
    private let report: (String) -> Void
    private var running = false
    private var observer: AXObserver?
    private var application: AXUIElement?
    private var processID: pid_t?
    private var startupPreviewProcessID: pid_t?
    private var workspaceTokens: [NSObjectProtocol] = []
    private var initialWindows: [AXUIElement] = []
    private var handledWindows: [AXUIElement] = []
    private var previewGates: [(window: AXUIElement, gate: ScreenshotMarkupGate)] = []
    private var lastDiscoveryAttempt = Date.distantPast
    private var retryGeneration = 0
    private let labels = ScreenshotPreviewLabels()
    private let logger = Logger(subsystem: "local.allen.PersonalBoost", category: "ScreenshotMarkup")

    init(report: @escaping (String) -> Void = { _ in }) { self.report = report }

    func start() {
        guard !running else { return }
        guard AXIsProcessTrusted() else {
            report("Screenshot markup needs Accessibility access. Enable PersonalBoost in System Settings → Privacy & Security → Accessibility, then restart the feature.")
            return
        }
        running = true
        logger.info("Starting screenshot Markup observer")
        let center = NSWorkspace.shared.notificationCenter
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == "com.apple.screencaptureui" else { return }
            DispatchQueue.main.async { [weak self] in self?.attach(to: app, includeExisting: true) }
        })
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, app.processIdentifier == self.processID else { return }
                self.detach()
            }
        })
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.screencaptureui").first {
            // Do not change an unsaved preview already open when enabled.
            startupPreviewProcessID = app.processIdentifier
            attach(to: app, includeExisting: false)
        } else { logger.info("Screenshot preview process is not running yet") }
    }

    func stop() {
        running = false
        startupPreviewProcessID = nil
        for token in workspaceTokens { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        workspaceTokens.removeAll()
        detach()
    }

    /// Screenshot can start as a background UI agent without a Workspace
    /// launch notification. The existing runtime timer supplies this fallback.
    func discoverPreviewProcess() {
        guard running else { return }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.screencaptureui").first else {
            if processID != nil { detach() }
            return
        }
        guard app.processIdentifier != processID, Date().timeIntervalSince(lastDiscoveryAttempt) >= 2 else { return }
        lastDiscoveryAttempt = Date()
        attach(to: app, includeExisting: true)
    }

    deinit {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        for token in workspaceTokens { NSWorkspace.shared.notificationCenter.removeObserver(token) }
    }

    private func attach(to app: NSRunningApplication, includeExisting: Bool) {
        guard running, processID != app.processIdentifier else { return }
        let includeExisting = includeExisting && app.processIdentifier != startupPreviewProcessID
        logger.info("Attaching to screenshot preview process, pid \(app.processIdentifier), includeExisting \(includeExisting)")
        detach()
        let target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.2)
        var created: AXObserver?
        let result = AXObserverCreate(app.processIdentifier, { _, _, _, context in
            guard let context else { return }
            let controller = Unmanaged<ScreenshotMarkupController>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { [weak controller] in controller?.scheduleRetries() }
        }, &created)
        guard result == .success, let created else {
            logger.error("Could not create preview observer: \(result.rawValue)")
            report("Could not observe Screenshot preview windows (Accessibility error \(result.rawValue)).")
            return
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let registered = AXObserverAddNotification(created, target, kAXWindowCreatedNotification as CFString, context)
        guard registered == .success else {
            logger.error("Could not register preview window notifications: \(registered.rawValue)")
            report("Screenshot window notifications are unavailable (Accessibility error \(registered.rawValue)).")
            return
        }
        // Focus can arrive before the preview's toolbar has finished loading.
        _ = AXObserverAddNotification(created, target, kAXFocusedWindowChangedNotification as CFString, context)
        let excludedWindows: [AXUIElement]
        if includeExisting { excludedWindows = [] }
        else {
            guard let existing = windows(of: target) else {
                AXObserverRemoveNotification(created, target, kAXWindowCreatedNotification as CFString)
                AXObserverRemoveNotification(created, target, kAXFocusedWindowChangedNotification as CFString)
                logger.info("Initial preview enumeration was unavailable; preserving existing previews by retrying attachment")
                return
            }
            excludedWindows = existing
        }
        observer = created
        application = target
        processID = app.processIdentifier
        initialWindows = excludedWindows
        logger.info("Preview observer attached; existing windows excluded: \(self.initialWindows.count)")
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        if includeExisting { scheduleRetries() }
    }

    private func detach() {
        retryGeneration += 1
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            if let application {
                AXObserverRemoveNotification(observer, application, kAXWindowCreatedNotification as CFString)
                AXObserverRemoveNotification(observer, application, kAXFocusedWindowChangedNotification as CFString)
            }
        }
        observer = nil
        application = nil
        processID = nil
        initialWindows.removeAll()
        handledWindows.removeAll()
        previewGates.removeAll()
    }

    private func scheduleRetries() {
        guard running, application != nil else { return }
        retryGeneration += 1
        let generation = retryGeneration
        // Bounded retries cover process startup and incomplete accessibility
        // trees, without polling the desktop or retaining screenshot content.
        for delay in [0.0, 0.12, 0.3, 0.6, 1.1, 1.8] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.running, self.retryGeneration == generation else { return }
                self.inspectNewPreviews()
            }
        }
    }

    private func inspectNewPreviews() {
        guard let application, AXIsProcessTrusted() else { return }
        guard let current = windows(of: application) else {
            logger.info("Preview enumeration temporarily unavailable; window exclusions retained")
            return
        }
        logger.debug("Inspecting preview windows: \(current.count)")
        initialWindows.removeAll { previous in !current.contains { CFEqual($0, previous) } }
        handledWindows.removeAll { previous in !current.contains { CFEqual($0, previous) } }
        previewGates.removeAll { previous in !current.contains { CFEqual($0, previous.window) } }
        for window in current {
            guard !initialWindows.contains(where: { CFEqual($0, window) }),
                  !handledWindows.contains(where: { CFEqual($0, window) }),
                  stringAttribute(window, kAXRoleAttribute) == kAXWindowRole as String,
                  let title = stringAttribute(window, kAXTitleAttribute), labels.windowTitles.contains(title) else { continue }
            let controls = previewControls(in: window)
            guard let button = controls.button else {
                logger.info("Recognized new screenshot preview has no recognized Markup button yet")
                continue
            }
            if !previewGates.contains(where: { CFEqual($0.window, window) }) {
                previewGates.append((window, ScreenshotMarkupGate()))
            }
            guard let gateIndex = previewGates.firstIndex(where: { CFEqual($0.window, window) }) else { continue }
            let decision = previewGates[gateIndex].gate.observe(
                buttonValue: (attribute(button, kAXValueAttribute) as? NSNumber)?.doubleValue,
                visibleToolCount: controls.toolCount, now: ProcessInfo.processInfo.systemUptime)
            if decision == .alreadyOpen { handledWindows.append(window); continue }
            guard decision == .open else { continue }
            guard (attribute(button, kAXEnabledAttribute) as? NSNumber)?.boolValue == true else {
                continue
            }
            // Each newly recognized preview is pressed at most once. Existing
            // previews and visible drawing toolbars are left under user control.
            handledWindows.append(window)
            let result = AXUIElementPerformAction(button, kAXPressAction as CFString)
            logger.info("Opening screenshot Markup, AX result \(result.rawValue)")
            if result != .success { report("Could not enable screenshot Markup tools (Accessibility error \(result.rawValue)).") }
            else { report("Screenshot Markup tools opened.") }
        }
    }

    private func previewControls(in window: AXUIElement) -> (button: AXUIElement?, toolCount: Int?) {
        var pending: [(AXUIElement, Int)] = [(window, 0)]
        var visited: [AXUIElement] = []
        var markup: AXUIElement?
        var tools = Set<String>()
        var complete = true
        while let (element, depth) = pending.popLast(), visited.count < 400 {
            guard !visited.contains(where: { CFEqual($0, element) }) else { continue }
            visited.append(element)
            let role = stringAttribute(element, kAXRoleAttribute) ?? ""
            if ["AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton"].contains(role) {
                let names = [stringAttribute(element, kAXDescriptionAttribute), stringAttribute(element, kAXTitleAttribute)].compactMap { $0 }
                if names.contains(where: { labels.markupDescriptions.contains($0) }) { markup = element }
                for (tool, localizedNames) in labels.toolDescriptions where names.contains(where: { localizedNames.contains($0) }) { tools.insert(tool) }
            }
            if let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement], !children.isEmpty {
                if depth < 10 { pending.append(contentsOf: children.map { ($0, depth + 1) }) }
                else { complete = false }
            } else if ["AXWindow", "AXGroup", "AXToolbar"].contains(role) {
                complete = false
            }
        }
        if !pending.isEmpty { complete = false }
        return (markup, tools.count >= 2 || complete ? tools.count : nil)
    }

    private func windows(of application: AXUIElement) -> [AXUIElement]? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &result) == .success else { return nil }
        return result as? [AXUIElement]
    }
    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
    private func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
        attribute(element, name) as? String
    }
}

/// Read-only labels from Apple's installed Screenshot preview resource, rather
/// than guessed translations or matching arbitrary buttons in other apps.
private struct ScreenshotPreviewLabels {
    var windowTitles: Set<String> = ["Screenshot"]
    var markupDescriptions: Set<String> = ["markup", "Markup"]
    var toolDescriptions: [String: Set<String>] = ["Sketch": ["Sketch"], "Draw": ["Draw"], "Shapes": ["Shapes"], "Crop": ["Crop"], "Shape Style": ["Shape Style"]]
    init() {
        let url = URL(fileURLWithPath: "/System/Library/CoreServices/screencaptureui.app/Contents/Resources/ScreenshotAnnotationWindowController.loctable")
        guard let data = try? Data(contentsOf: url),
              let table = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else { return }
        for language in table.values {
            guard let strings = language as? [String: String] else { continue }
            for key in ["Wb5-b5-F40.title", "NHs-v7-cjH.title"] {
                if let title = strings[key] { windowTitles.insert(title) }
            }
            if let label = strings["KqC-Fi-bPq.ibExternalAccessibilityDescription"] { markupDescriptions.insert(label) }
        }
        let toolbar = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/AnnotationKit.framework/Versions/A/Resources/AKToolbarViewController.loctable")
        if let data = try? Data(contentsOf: toolbar),
           let table = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] {
            for case let strings as [String: String] in table.values {
                for tool in toolDescriptions.keys {
                    if let name = strings[tool] { toolDescriptions[tool, default: []].insert(name) }
                }
            }
        }
    }
}
