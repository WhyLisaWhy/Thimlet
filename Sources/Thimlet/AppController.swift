import AppKit
import ApplicationServices
import ServiceManagement
import ThimletCore

@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    let defaults: UserDefaults
    let finder = FinderBridge()
    let preferences = SystemPreferences()
    private(set) var status = "Background features are paused. Enable them in Settings when ready."
    private(set) var isRunning = false
    private var statusItem: NSStatusItem?
    private var settingsWindow: SettingsWindow?
    private var services: ServicesProvider!
    private var runtime: BackgroundRuntime!
    lazy var tools = FileTools { [weak self] in self?.report($0) }
    lazy var clips = ClipStore(defaults)
    lazy var hotKeys = HotKeys(defaults: defaults) { [weak self] in self?.runAction($0) }
    lazy var palette = ActionPalette(app: self)
    lazy var historyWindow = CollectionWindow(history: clips)
    lazy var shelf = CollectionWindow()
    private var divider: NSStatusItem?
    private var frontObserver: NSObjectProtocol?
    private var lastApp: NSRunningApplication?
    var favorites: [String] { defaults.stringArray(forKey: "favoriteActions") ?? ["shelf", "areFilesIdenticalInteractive", "copyPath"] }
    var isBusy: Bool { services?.hasActiveWork == true || tools.busy }
    private var keepAwakeStatusMenu: NSMenu?
    private var keepAwakeAppMenu: NSMenu?
    private(set) lazy var keepAwake = KeepAwakeController(changed: { [weak self] in self?.keepAwakeChanged() })
    private(set) lazy var updates = UpdateController(isBusy: { [weak self] in self?.isBusy ?? false }, changed: { [weak self] in self?.settingsWindow?.refresh() })

    private let trusted: () -> Bool
    init(defaults: UserDefaults = .standard, trusted: @escaping () -> Bool = { AXIsProcessTrusted() }) {
        self.trusted = trusted
        self.defaults = defaults
        super.init()
    }

    var enabledFeatures: Set<RuntimeFeature> { Set(RuntimeFeature.allCases.filter { defaults.bool(forKey: $0.rawValue) }) }
    var screenshotFolder: URL {
        defaults.string(forKey: "screenshotFolder").map { URL(fileURLWithPath: $0, isDirectory: true) } ?? ScreenshotWatcher.defaultFolder
    }
    var hasAccessibility: Bool { trusted() }
    var blockedFeatures: [RuntimeFeature: BackgroundRuntime.Blocker] { runtime?.blocked ?? [:] }
    var runningFeatures: Set<RuntimeFeature> { runtime?.cachedFeatures ?? [] }

    func applicationDidBecomeActive(_ notification: Notification) { refreshPermissions() }

    func refreshPermissions() {
        if isRunning { runtime.refreshPermissions() }
        settingsWindow?.refresh()
    }
    var loginEnabled: Bool { SMAppService.mainApp.status == .enabled }
    var pendingServiceJobs: Int { services?.pendingJobCount ?? 0 }

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: ["historyLimit": 25, "historyMinutes": 60, "excludedApps": "com.1password.1password, com.bitwarden.desktop, com.apple.Passwords"])
        defaults.register(defaults: Dictionary(uniqueKeysWithValues: RuntimeFeature.allCases.map { ($0.rawValue, true) }).merging(["showMenuIcon": false, "backgroundEnabled": false]) { _, new in new })
        runtime = BackgroundRuntime(features: { [weak self] in self?.enabledFeatures ?? [] }, report: { [weak self] in self?.report($0) }, createFinderFile: { [weak self] in self?.createFinderFile() }, pausedForConflict: { [weak self] in self?.runtimePaused() }, trusted: trusted)
        services = ServicesProvider(finder: finder, preferences: preferences, report: { [weak self] in self?.report($0) }, acceptsNewActions: { [weak self] in self?.updates.isPreparingToInstall != true })
        NSApplication.shared.servicesProvider = services
        NSUpdateDynamicServices()
        services.moved = { [weak self] in self?.tools.remember($0) }
        rememberFrontApp()
        frontObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rememberFrontApp() }
        }
        buildMenu(); updateMenuIcon(); configureDivider()
        clips.start()
        let unavailable = hotKeys.start()
        if !unavailable.isEmpty { report("Shortcut unavailable: " + unavailable.joined(separator: ", ")) }
        updates.start()
        let fromLogin = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if defaults.bool(forKey: "backgroundEnabled") { setRunning(true) }
        if !fromLogin { showSettings() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showSettings(); return false }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isBusy else {
            report("Finish the current file actions before quitting.")
            return .terminateCancel
        }
        return .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) { runtime?.stop(); try? keepAwake.stop()
        if let frontObserver { NSWorkspace.shared.notificationCenter.removeObserver(frontObserver) }
        hotKeys.stop(); clips.stop(); removeDivider() }
    func report(_ message: String) { status = message; settingsWindow?.refresh() }
    private func runtimePaused() { isRunning = false; defaults.set(false, forKey: "backgroundEnabled"); rebuildMenus() }
    @objc func showSettings() {
        if settingsWindow == nil { settingsWindow = SettingsWindow(controller: self) }
        settingsWindow?.refresh(); settingsWindow?.showWindow(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
    @objc func showAbout() { showSettings(); settingsWindow?.showAbout() }
    @objc func checkForUpdates() { updates.checkForUpdates() }
    @objc func viewReleases() {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "PBReleasesURL") as? String,
              let url = URL(string: value), url.scheme == "https" else { return }
        NSWorkspace.shared.open(url)
    }
    func setRunning(_ requested: Bool) {
        if requested {
            do {
                try runtime.start(screenshotFolder: screenshotFolder)
                isRunning = true; defaults.set(true, forKey: "backgroundEnabled")
                status = runtime.summary
            } catch {
                isRunning = false; defaults.set(false, forKey: "backgroundEnabled")
                report(error.localizedDescription)
            }
        } else {
            runtime.stop(); isRunning = false; defaults.set(false, forKey: "backgroundEnabled")
            report("Thimlet is paused. Saved system preferences and Services remain available.")
        }
        settingsWindow?.refresh()
        rebuildMenus()
    }
    func changeFeature(_ feature: RuntimeFeature, enabled: Bool) {
        defaults.set(enabled, forKey: feature.rawValue)
        if isRunning { setRunning(true) }
        settingsWindow?.refresh()
    }
    func changeSystem(_ tweak: SystemTweak, enabled: Bool) {
        do { try preferences.apply(key: tweak, enabled: enabled); report("Saved: \(tweak.title). Existing windows may need reopening.") }
        catch { report(error.localizedDescription) }
        settingsWindow?.refresh()
    }
    func setMenuVisible(_ visible: Bool) {
        defaults.set(visible, forKey: "showMenuIcon")
        if !visible { defaults.set(false, forKey: "dividerEnabled"); removeDivider() }
        updateMenuIcon(); settingsWindow?.refresh()
    }
    func startKeepAwake(_ duration: KeepAwakeDuration) {
        do { try keepAwake.start(duration) }
        catch { report(error.localizedDescription) }
    }
    @objc func stopKeepAwake() {
        do { try keepAwake.stop() }
        catch { report(error.localizedDescription) }
    }
    @objc private func startKeepAwakeFromMenu(_ sender: NSMenuItem) {
        if let duration = KeepAwakeDuration(rawValue: sender.tag) { startKeepAwake(duration) }
    }
    private func keepAwakeChanged() {
        settingsWindow?.refreshKeepAwake()
        updateMenuIcon()
        refreshKeepAwakeMenu(keepAwakeStatusMenu)
        refreshKeepAwakeMenu(keepAwakeAppMenu)
    }
    private func makeKeepAwakeMenu() -> NSMenu {
        let menu = NSMenu(title: "Keep Awake")
        menu.addItem(NSMenuItem(title: keepAwake.status, action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        for duration in KeepAwakeDuration.allCases {
            let item = NSMenuItem(title: duration.title, action: #selector(startKeepAwakeFromMenu(_:)), keyEquivalent: "")
            item.tag = duration.rawValue; item.target = self; menu.addItem(item)
        }
        menu.addItem(.separator())
        let stop = NSMenuItem(title: "Stop Keep Awake", action: #selector(stopKeepAwake), keyEquivalent: "")
        stop.target = self; menu.addItem(stop)
        refreshKeepAwakeMenu(menu)
        return menu
    }
    private func refreshKeepAwakeMenu(_ menu: NSMenu?) {
        menu?.items.first?.title = keepAwake.status
        for item in menu?.items ?? [] where item.action == #selector(startKeepAwakeFromMenu(_:)) {
            item.state = keepAwake.isActive && item.tag == keepAwake.duration?.rawValue ? .on : .off
        }
        menu?.items.last?.isEnabled = keepAwake.isActive
    }
    private func updateMenuIcon() {
        if defaults.bool(forKey: "showMenuIcon") || keepAwake.isActive {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                item.button?.image = Brand.symbol()
                let menu = NSMenu()
                populate(menu)
                let settings = NSMenuItem(title: "Thimlet Settings…", action: #selector(showSettings), keyEquivalent: ","); settings.target = self
                menu.addItem(settings); menu.addItem(.separator())
                let awake = NSMenuItem(title: "Keep Awake", action: nil, keyEquivalent: "")
                keepAwakeStatusMenu = makeKeepAwakeMenu(); awake.submenu = keepAwakeStatusMenu
                menu.addItem(awake); menu.addItem(.separator())
                let update = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: ""); update.target = self
                menu.addItem(update)
                menu.addItem(withTitle: "Quit Thimlet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
                item.menu = menu; statusItem = item
            }
            statusItem?.length = keepAwake.isActive ? NSStatusItem.variableLength : NSStatusItem.squareLength
            statusItem?.button?.title = keepAwake.isActive ? (keepAwake.countdown ?? "Awake") : ""
            statusItem?.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            statusItem?.button?.toolTip = keepAwake.isActive ? keepAwake.status : "Thimlet"
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item); statusItem = nil; keepAwakeStatusMenu = nil
        }
    }
    func setLoginEnabled(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            report(enabled ? "Launch at login requested. Check Login Items if macOS requires approval." : "Launch at login is off.")
        } catch { report("Login setting could not be changed: \(error.localizedDescription)") }
        settingsWindow?.refresh()
    }
    func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    private(set) var finderStatus = "not checked"
    func testFinder() {
        do { _ = try finder.currentFolder(); finderStatus = "working"; report("Finder Automation is working.") }
        catch { finderStatus = "unavailable"; report(error.localizedDescription) }
    }
    func chooseScreenshotFolder() {
        let panel = NSOpenPanel(); panel.title = "Choose the folder where macOS saves screenshots"
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = false
        panel.directoryURL = screenshotFolder
        if panel.runModal() == .OK, let url = panel.url {
            defaults.set(url.path, forKey: "screenshotFolder")
            if isRunning { setRunning(true) }
            settingsWindow?.refresh()
        }
    }
    func restoreSystemChanges() {
        do { _ = try preferences.restoreOwnedChanges(); report(preferences.lastRestoreReport) }
        catch { report(error.localizedDescription) }
        settingsWindow?.refresh()
    }
    func createFinderFile() {
        do { try services.run(action: .newTextFileInFinder, urls: []) }
        catch is ServiceCancelled { return }
        catch { report(error.localizedDescription) }
    }
    func runService(_ action: ServiceAction) {
        do {
            if action == .newTextFileInFinder { createFinderFile(); return }
            if [.invertSelectionInFinder, .toggleHiddenFilesInFinder].contains(action) { try services.run(action: action, urls: []); return }
            if [.openURLs, .copyURLs].contains(action) {
                let alert = NSAlert(); alert.messageText = action.title; alert.informativeText = "Enter text containing URLs."
                alert.addButton(withTitle: "Continue"); alert.addButton(withTitle: "Cancel")
                let input = NSTextField(string: ""); input.frame = NSRect(x: 0, y: 0, width: 400, height: 26); alert.accessoryView = input; alert.window.initialFirstResponder = input
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                try services.run(action: action, urls: [], text: input.stringValue); return
            }
            let panel = NSOpenPanel(); panel.title = "\(action.title) — choose items"
            panel.canChooseDirectories = true; panel.canChooseFiles = true; panel.allowsMultipleSelection = true
            guard panel.runModal() == .OK else { return }
            try services.run(action: action, urls: panel.urls)
        } catch is ServiceCancelled { return }
        catch { report(error.localizedDescription) }
    }
    private func buildMenu() {
        let main = NSMenu(); let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        let about = NSMenuItem(title: "About Thimlet", action: #selector(showAbout), keyEquivalent: ""); about.target = self; appMenu.addItem(about)
        let update = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: ""); update.target = self; appMenu.addItem(update)
        appMenu.addItem(.separator())
        populate(appMenu)
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ","); settings.target = self; appMenu.addItem(settings)
        let awake = NSMenuItem(title: "Keep Awake", action: nil, keyEquivalent: "")
        keepAwakeAppMenu = makeKeepAwakeMenu(); awake.submenu = keepAwakeAppMenu; appMenu.addItem(awake)
        let servicesMenu = NSMenu(); let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: ""); servicesItem.submenu = servicesMenu
        appMenu.addItem(servicesItem); NSApplication.shared.servicesMenu = servicesMenu
        appMenu.addItem(.separator()); appMenu.addItem(withTitle: "Quit Thimlet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editRoot = NSMenuItem(); main.addItem(editRoot); let edit = NSMenu(title: "Edit"); editRoot.submenu = edit
        for (title, action, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] { edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key) }
        NSApplication.shared.mainMenu = main
    }
}

extension AppController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(checkForUpdates) { return updates.canCheck }
        if menuItem.action == #selector(stopKeepAwake) { return keepAwake.isActive }
        return true
    }
}

extension AppController {
    private func rememberFrontApp() {
        guard let front = NSWorkspace.shared.frontmostApplication, front != .current,
              front.activationPolicy == .regular else { return }
        lastApp = front
    }
    func toggleFavorite(_ id: String) {
        var values = favorites
        if let i = values.firstIndex(of: id) { values.remove(at: i) } else { values.append(id) }
        defaults.set(values, forKey: "favoriteActions")
        rebuildMenus()
    }
    func rebuildMenus() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem); self.statusItem = nil }
        buildMenu(); updateMenuIcon(); settingsWindow?.refresh()
    }
    private func populate(_ menu: NSMenu) {
        func append(_ action: QuickAction, to target: NSMenu) {
            let label = action.id == "pause" ? (isRunning ? "Pause Background Features" : "Enable Background Features") : action.title
            let suffix = hotKeys.bindings[action.id].map { "    " + $0 } ?? ""
            let item = NSMenuItem(title: label + suffix, action: #selector(runMenuAction(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = action.id; target.addItem(item)
        }
        if !favorites.contains("palette"), let palette = QuickAction.all.first(where: { $0.id == "palette" }) { append(palette, to: menu) }
        menu.addItem(.separator())
        for id in favorites {
            if let item = QuickAction.all.first(where: { $0.id == id }) { append(item, to: menu) }
        }
        if !favorites.isEmpty { menu.addItem(.separator()) }
        for category in ["File Tools", "Windows", "Clipboard", "Screenshots", "Services"] {
            let submenu = NSMenu(title: category)
            for item in QuickAction.all where item.category == category { append(item, to: submenu) }
            let item = NSMenuItem(title: category == "Services" ? "File & Text Actions" : category, action: nil, keyEquivalent: "")
            item.submenu = submenu; menu.addItem(item)
        }
        if divider != nil {
            let show = NSMenuItem(title: "Show or Hide Extra Icons", action: #selector(toggleDivider), keyEquivalent: "")
            show.target = self; menu.addItem(show)
        }
        menu.addItem(.separator())
        if !favorites.contains("pause"), let pause = QuickAction.all.first(where: { $0.id == "pause" }) { append(pause, to: menu) }
    }
    @objc private func runMenuAction(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { runAction(id) }
    }
    func runAction(_ id: String) {
        guard !updates.isPreparingToInstall else { report("An update is about to install."); return }
        rememberFrontApp()
        if id.hasPrefix("snap."), let snap = Snap(rawValue: String(id.dropFirst(5))) {
            do { try runtime.snap(snap, app: lastApp); report("Window arranged • " + snap.title) }
            catch { showSettings(); report(error.localizedDescription) }
            return
        }
        switch id {
        case "palette": palette.open()
        case "awake": startKeepAwake(.oneHour)
        case "stop": stopKeepAwake()
        case "pause": setRunning(!isRunning)
        case "screenshots": NSWorkspace.shared.open(screenshotFolder)
        case "history":
            if defaults.bool(forKey: "historyEnabled") { NSApp.activate(ignoringOtherApps: true); historyWindow.showWindow(nil) }
            else { showSettings(); settingsWindow?.navigate("Clipboard") }
        case "shelf": NSApp.activate(ignoringOtherApps: true); shelf.showWindow(nil)
        case "rename", "convert", "duplicates", "undo":
            NSApp.activate(ignoringOtherApps: true); tools.run(id)
        default:
            if let action = ServiceAction(rawValue: id) { NSApp.activate(ignoringOtherApps: true); runService(action) }
        }
    }
    func configureDivider() {
        removeDivider()
        if defaults.bool(forKey: "dividerEnabled") {
            setMenuVisible(true)
            let item = NSStatusBar.system.statusItem(withLength: 22)
            item.button?.title = "‹"; item.button?.toolTip = "Command-drag this divider to the right of icons to hide. Click to toggle."
            item.button?.target = self; item.button?.action = #selector(toggleDivider); divider = item
        }
        rebuildMenus()
    }
    private func removeDivider() {
        if let divider { NSStatusBar.system.removeStatusItem(divider); self.divider = nil }
    }
    @objc func toggleDivider() {
        guard let divider else { return }
        let hiding = divider.length < 100
        divider.button?.title = hiding ? "›" : "‹"
        divider.length = hiding ? 10_000 : 22
    }
    func diagnostics() -> String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development"
        return """
        Thimlet \(version)
        macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        Accessibility granted: \(hasAccessibility)
        Background enabled: \(isRunning)
        Running tools: \(runningFeatures.count)
        Blocked tools: \(blockedFeatures.count)
        Enabled background tools: \(enabledFeatures.count)
        Automatic updates: \(updates.automaticChecks)
        Active file work: \(isBusy)
        """
    }
    @objc func saveDiagnostics() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "Thimlet-diagnostics.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try Data(diagnostics().utf8).write(to: url, options: .withoutOverwriting); report("Diagnostics exported.") }
        catch { report(error.localizedDescription) }
    }
}
