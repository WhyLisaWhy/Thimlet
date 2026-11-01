import AppKit
import ApplicationServices
import ServiceManagement
import PersonalBoostCore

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
    private var comparison: NSWindowController?
    private(set) lazy var updates = UpdateController(isBusy: { [weak self] in self?.services?.hasActiveWork ?? false }, changed: { [weak self] in self?.settingsWindow?.refresh() })

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
    }

    var enabledFeatures: Set<RuntimeFeature> { Set(RuntimeFeature.allCases.filter { defaults.bool(forKey: $0.rawValue) }) }
    var screenshotFolder: URL {
        defaults.string(forKey: "screenshotFolder").map { URL(fileURLWithPath: $0, isDirectory: true) } ?? ScreenshotWatcher.defaultFolder
    }
    var hasAccessibility: Bool { AXIsProcessTrusted() }
    var loginEnabled: Bool { SMAppService.mainApp.status == .enabled }
    var pendingServiceJobs: Int { services?.pendingJobCount ?? 0 }

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: Dictionary(uniqueKeysWithValues: RuntimeFeature.allCases.map { ($0.rawValue, true) }).merging(["showMenuIcon": false, "backgroundEnabled": false]) { _, new in new })
        runtime = BackgroundRuntime(features: { [weak self] in self?.enabledFeatures ?? [] }, report: { [weak self] in self?.report($0) }, createFinderFile: { [weak self] in self?.createFinderFile() }, pausedForConflict: { [weak self] in self?.runtimePaused() })
        services = ServicesProvider(finder: finder, preferences: preferences, report: { [weak self] in self?.report($0) }, acceptsNewActions: { [weak self] in self?.updates.isPreparingToInstall != true })
        NSApplication.shared.servicesProvider = services
        NSUpdateDynamicServices()
        buildMenu(); updateMenuIcon()
        updates.start()
        let fromLogin = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if defaults.bool(forKey: "backgroundEnabled") { setRunning(true) }
        if !fromLogin { showSettings() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showSettings(); return false }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard services?.hasActiveWork != true else {
            report("Finish the current file actions before quitting.")
            return .terminateCancel
        }
        return .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) { runtime?.stop() }
    func report(_ message: String) { status = message; settingsWindow?.refresh() }
    private func runtimePaused() { isRunning = false; defaults.set(false, forKey: "backgroundEnabled"); settingsWindow?.refresh() }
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
            } catch {
                isRunning = false; defaults.set(false, forKey: "backgroundEnabled")
                report(error.localizedDescription)
            }
        } else {
            runtime.stop(); isRunning = false; defaults.set(false, forKey: "backgroundEnabled")
            report("Thimlet is paused. Saved system preferences and Services remain available.")
        }
        settingsWindow?.refresh()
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
    func setMenuVisible(_ visible: Bool) { defaults.set(visible, forKey: "showMenuIcon"); updateMenuIcon() }
    private func updateMenuIcon() {
        if defaults.bool(forKey: "showMenuIcon") {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                item.button?.image = Brand.symbol()
                let menu = NSMenu()
                let settings = NSMenuItem(title: "Thimlet Settings…", action: #selector(showSettings), keyEquivalent: ","); settings.target = self
                menu.addItem(settings); menu.addItem(.separator())
                let update = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: ""); update.target = self
                menu.addItem(update)
                menu.addItem(withTitle: "Quit Thimlet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
                item.menu = menu; statusItem = item
            }
        } else if let item = statusItem { NSStatusBar.system.removeStatusItem(item); statusItem = nil }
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
    func testFinder() {
        do { _ = try finder.currentFolder(); report("Finder Automation is working.") }
        catch { report(error.localizedDescription) }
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
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ","); settings.target = self; appMenu.addItem(settings)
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
        menuItem.action == #selector(checkForUpdates) ? updates.canCheck : true
    }
}
