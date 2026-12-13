import AppKit
import ThimletCore

private final class SettingsCanvas: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }
}

private final class SidebarButton: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        if state == .on || isHighlighted {
            NSColor.controlAccentColor.withAlphaComponent(state == .on ? 0.19 : 0.09).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        }
        let color: NSColor = state == .on ? .controlAccentColor : .labelColor
        if let symbol = image?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium)) {
            let size = symbol.size
            let rect = NSRect(x: 19 - size.width / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
            symbol.withSymbolConfiguration(.init(paletteColors: [color]))?.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let font = NSFont.systemFont(ofSize: 13, weight: state == .on ? .semibold : .regular)
        let text = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        text.draw(at: .init(x: 36, y: (bounds.height - text.size().height) / 2))
    }
}

private final class FlippedDocumentView: NSView { override var isFlipped: Bool { true } }

@MainActor
final class SettingsWindow: NSWindowController, NSSearchFieldDelegate, NSTabViewDelegate {
    private let search = NSSearchField()
    private let noResults = NSTextField(labelWithString: "No matching settings")
    private var nav: [String: NSButton] = [:]
    private var groups: [String: NSStackView] = [:]
    private var searchIndex: [String: String] = [:]
    private let history = NSButton(checkboxWithTitle: "Remember copied text and images", target: nil, action: nil)
    private let divider = NSButton(checkboxWithTitle: "Organize menu bar icons", target: nil, action: nil)
    private let limit = NSPopUpButton()
    private let minutes = NSPopUpButton()
    private let excluded = NSTextField()
    private let commands = NSPopUpButton()
    private let key = NSPopUpButton()
    private let modifiers = NSPopUpButton()
    private let binding = NSTextField(labelWithString: "")
    private let favorite = NSButton(title: "Add Favorite", target: nil, action: nil)
    private let pins = NSTextField(wrappingLabelWithString: "")
    private let guide = NSStackView()
    private let heading = NSTextField(labelWithString: "Overview")
    private let pageOrder = ["Overview","Favorites","Finder","Windows","Clipboard","Screenshots","Keep Awake","File Tools","Services","Shortcuts","Setup","General","About & Updates"]
    private let symbols = ["house","star","folder","macwindow","doc.on.clipboard","camera","cup.and.saucer","folder.badge.gearshape","square.grid.2x2","keyboard","lock.shield","gearshape","info.circle"]

    private unowned let controller: AppController
    private var featureStates: [RuntimeFeature: NSTextField] = [:]
    private let attention = NSButton(title: "Review Permissions", target: nil, action: nil)
    private var featureButtons: [RuntimeFeature: NSButton] = [:]
    private var systemButtons: [SystemTweak: NSButton] = [:]
    private var systemDescriptions: [SystemTweak: NSTextField] = [:]
    private let master = NSButton(checkboxWithTitle: "Enable Thimlet", target: nil, action: nil)
    private let icon = NSButton(checkboxWithTitle: "Show menu bar icon", target: nil, action: nil)
    private let login = NSButton(checkboxWithTitle: "Launch Thimlet at login", target: nil, action: nil)
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let permissionLabel = NSTextField(wrappingLabelWithString: "")
    private let folderLabel = NSTextField(wrappingLabelWithString: "")
    private let actionPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let tabs = NSTabView()
    private let updateStatus = NSTextField(wrappingLabelWithString: "")
    private let checkUpdates = NSButton(title: "Check for Updates…", target: nil, action: nil)
    private let automaticUpdates = NSButton(checkboxWithTitle: "Automatically check for updates", target: nil, action: nil)
    private let keepAwakeDuration = NSPopUpButton(frame: .zero, pullsDown: false)
    private let keepAwakeStatus = NSTextField(wrappingLabelWithString: "")
    private let startAwake = NSButton(title: "Start", target: nil, action: nil)
    private let stopAwake = NSButton(title: "Stop", target: nil, action: nil)
    private var displayedKeepAwakeDuration: KeepAwakeDuration?

    init(controller: AppController) {
        self.controller = controller
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 665), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Thimlet"; window.minSize = NSSize(width: 785, height: 635); window.center()
        super.init(window: window)
        window.isReleasedWhenClosed = false
        makeShell(window)
        for title in pageOrder {
            let item = page()
            groups[title] = item.stack
            addTab(tabs, title: title, view: item.scroll)
        }
        let overview = groups["Overview"]!
        guide.orientation = .vertical; guide.alignment = .leading; guide.spacing = 10
        overview.addArrangedSubview(guide); guide.widthAnchor.constraint(equalTo: overview.widthAnchor).isActive = true
        section("Welcome to Thimlet", in: guide)
        addDescription("Start with a file action. Background tools, clipboard history and login startup are optional.", to: guide)
        guide.addArrangedSubview(NSStackView(views: [jump("1. Try Services", "Services"), jump("2. Check permissions", "Setup"), jump("3. Pin tools", "Favorites")]))
        guide.addArrangedSubview(NSButton(title: "Finish Setup", target: self, action: #selector(finishGuide)))
        section("Quick access", in: overview)
        overview.addArrangedSubview(NSStackView(views: [command("palette"), command("shelf"), jump("Set Shortcuts", "Shortcuts")]))
        addDescription("Search all actions with the keyboard. Use ↑ and ↓ to move, Return to run, and Escape to close.", to: overview)
        section("Background tools", in: overview)
        addDescription("Choose features in Finder, Windows, Clipboard and Screenshots before enabling Thimlet. System preferences and Keep Awake work independently.", to: overview)
        overview.addArrangedSubview(NSStackView(views: [jump("Windows", "Windows"), jump("Clipboard", "Clipboard"), jump("Keep Awake", "Keep Awake")]))
        section("Menu bar", in: overview)
        overview.addArrangedSubview(jump("Show or manage the menu bar icon", "General"))
        let awake = groups["Keep Awake"]!
        section("Keep Awake", in: awake)
        keepAwakeDuration.identifier = NSUserInterfaceItemIdentifier("keepAwakeDuration")
        for duration in KeepAwakeDuration.allCases { keepAwakeDuration.addItem(withTitle: duration.title) }
        startAwake.identifier = NSUserInterfaceItemIdentifier("startKeepAwake")
        stopAwake.identifier = NSUserInterfaceItemIdentifier("stopKeepAwake")
        startAwake.target = self; startAwake.action = #selector(startKeepAwake)
        stopAwake.target = controller; stopAwake.action = #selector(AppController.stopKeepAwake)
        let awakeControls = NSStackView(views: [keepAwakeDuration, startAwake, stopAwake]); awakeControls.spacing = 8
        awake.addArrangedSubview(awakeControls)
        keepAwakeStatus.identifier = NSUserInterfaceItemIdentifier("keepAwakeStatus")
        keepAwakeStatus.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        awake.addArrangedSubview(keepAwakeStatus)
        keepAwakeStatus.widthAnchor.constraint(equalTo: awake.widthAnchor).isActive = true
        addDescription("Runs separately from background features. Your display can turn off and your Mac can still lock. Closing the lid or choosing Sleep still works. Stops when you quit Thimlet.", to: awake)
        addDescription("The menu bar shows the countdown and Stop action while active, even if the icon is normally hidden.", to: awake)
        let categories: [RuntimeFeature:String] = [.newFinderFile:"Finder", .fillWindows:"Windows", .minimizeDock:"Windows", .copyScreenshots:"Screenshots", .screenshotMarkup:"Screenshots", .clearClipboard:"Clipboard"]
        for title in ["Finder","Windows","Clipboard","Screenshots"] { section("Background features", in: groups[title]!) }
        for feature in RuntimeFeature.allCases {
            let button = NSButton(checkboxWithTitle: feature.title, target: self, action: #selector(toggleFeature(_:)))
            button.identifier = NSUserInterfaceItemIdentifier(feature.rawValue); featureButtons[feature] = button
            let stack = groups[categories[feature]!]!
            stack.addArrangedSubview(button); addDescription(feature.detail, to: stack)
            let state = addDescription("Paused", to: stack)
            state.identifier = .init("state." + feature.rawValue)
            featureStates[feature] = state
        }
        let windows = groups["Windows"]!
        section("Snap the last active window", in: windows)
        addDescription("Requires Accessibility. Use the menu bar or a shortcut while working in another app. Some apps restrict resizing.", to: windows)
        for row in [[Snap.left, .right, .restore], [.firstThird, .middleThird, .lastThird], [.topLeft, .topRight], [.bottomLeft, .bottomRight]] {
            windows.addArrangedSubview(NSStackView(views: row.map { command("snap." + $0.rawValue) }))
        }
        let finderPage = groups["Finder"]!
        section("System preferences", in: finderPage)
        for tweak in [SystemTweak.hiddenFiles, .dockDelay, .hideMessages] {
            let button = NSButton(checkboxWithTitle: tweak.title, target: self, action: #selector(toggleSystem(_:)))
            button.identifier = NSUserInterfaceItemIdentifier(tweak.rawValue); systemButtons[tweak] = button
            finderPage.addArrangedSubview(button)
            let text: String
            switch tweak {
            case .hiddenFiles: text = "Keep hidden files visible in Finder."
            case .dockDelay: text = "Reveal the auto-hidden Dock without an extra delay. Auto-hide itself stays unchanged."
            default: text = "Hide Messages in the system Share menu. Mail and AirDrop stay as configured."
            }
            systemDescriptions[tweak] = addDescription(text, to: finderPage)
        }
        let restore = NSButton(title: "Restore system changes made by Thimlet", target: self, action: #selector(restoreSystem)); finderPage.addArrangedSubview(restore)

        let servicePage = groups["Services"]!
        section("36 file and text actions", in: servicePage)
        addDescription("Find these under Thimlet in macOS Services. You can also choose an action below and select disposable or personal files yourself. No action runs automatically.", to: servicePage)
        for action in ServiceAction.allCases { actionPicker.addItem(withTitle: action.title) }
        servicePage.addArrangedSubview(actionPicker)
        servicePage.addArrangedSubview(NSButton(title: "Run selected action…", target: self, action: #selector(runService)))
        addDescription("Copy and move actions refuse existing destinations. Cross-volume moves report a safe failure; copy and verify instead. Combine copies into the chosen folder and preserves the originals.", to: servicePage)
        servicePage.addArrangedSubview(NSButton(title: "Search Services…", target: self, action: #selector(searchServices)))
        section("Available actions", in: servicePage)
        for action in ServiceAction.allCases { servicePage.addArrangedSubview(label("•  " + action.title)) }

        let setup = groups["Setup"]!
        section("Permissions", in: setup); setup.addArrangedSubview(permissionLabel)
        permissionLabel.widthAnchor.constraint(equalTo: setup.widthAnchor).isActive = true
        setup.addArrangedSubview(NSButton(title: "Open Accessibility Settings", target: self, action: #selector(openAccessibility)))
        setup.addArrangedSubview(NSButton(title: "Open Input Monitoring", target: self, action: #selector(openInput)))
        setup.addArrangedSubview(NSButton(title: "Choose screenshots folder…", target: self, action: #selector(chooseFolder)))
        setup.addArrangedSubview(NSButton(title: "Check Finder Automation", target: self, action: #selector(checkFinder)))
        setup.addArrangedSubview(NSButton(title: "Refresh permission status", target: self, action: #selector(refreshClicked)))
        addDescription("If Accessibility already looks enabled after an update, remove the old entry and add the current Thimlet.app. Return here to retry automatically. Check Input Monitoring only if keyboard or mouse access fails. Finder asks for Automation when first used.", to: setup)
        let shots = groups["Screenshots"]!
        section("Screenshots folder", in: shots); shots.addArrangedSubview(folderLabel)
        folderLabel.widthAnchor.constraint(equalTo: shots.widthAnchor).isActive = true
        shots.addArrangedSubview(NSButton(title: "Choose screenshots folder…", target: self, action: #selector(chooseFolder)))
        shots.addArrangedSubview(command("screenshots"))
        let general = groups["General"]!
        section("App", in: general)
        icon.target = self; icon.action = #selector(toggleIcon); general.addArrangedSubview(icon)
        login.target = self; login.action = #selector(toggleLogin); general.addArrangedSubview(login)
        addDescription("With the icon hidden, reopen Thimlet from Finder to return to Settings. Launch at login is optional.", to: general)
        buildTools()
        let about = groups["About & Updates"]!
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development"
        section("Thimlet \(version)\(version.hasPrefix("0.") ? " Preview" : "")", in: about)
        addDescription("File actions, everyday shortcuts, and optional controls in one small Mac utility.", to: about)
        section("Updates", in: about)
        checkUpdates.target = controller; checkUpdates.action = #selector(AppController.checkForUpdates)
        about.addArrangedSubview(checkUpdates)
        automaticUpdates.target = self; automaticUpdates.action = #selector(toggleAutomaticUpdates)
        about.addArrangedSubview(automaticUpdates)
        about.addArrangedSubview(updateStatus)
        updateStatus.font = .systemFont(ofSize: 12); updateStatus.textColor = .secondaryLabelColor
        updateStatus.widthAnchor.constraint(equalTo: about.widthAnchor).isActive = true
        addDescription("Update checks connect to GitHub. Downloads are verified before installation, and Thimlet waits for active file actions before restarting. No analytics or account is required.", to: about)
        addDescription("For manual downloads and release notes, choose View releases on GitHub…", to: about)
        about.addArrangedSubview(NSButton(title: "View releases on GitHub…", target: controller, action: #selector(AppController.viewReleases)))
        section("Made to be useful. Free to use.", in: about)
        addDescription("Copyright © 2026 WhyLisaWhy and contributors. Licensed under GNU GPLv3. You may use, modify, share, and sell Thimlet. Distributed versions must provide corresponding source under GPLv3. Your own files and work remain yours. No warranty is provided.", to: about)
        let legal = NSStackView(views: [NSButton(title: "License", target: self, action: #selector(openLicense)), NSButton(title: "Third-party notices", target: self, action: #selector(openNotices))]); legal.spacing = 8
        about.addArrangedSubview(legal)
        for title in pageOrder where title != "About & Updates" {
            let reset = NSButton(title: title == "Overview" ? "Show Setup Guide" : "Reset " + title, target: self, action: #selector(resetPage(_:)))
            reset.identifier = .init(title)
            if ["Services","File Tools","Setup"].contains(title) { continue }
            groups[title]?.addArrangedSubview(reset)
        }
        tabs.delegate = self; navigate("Overview")
        buildSearchIndex()
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    private func label(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text); label.font = .systemFont(ofSize: 13); return label
    }
    @discardableResult
    private func addDescription(_ text: String, to stack: NSStackView) -> NSTextField {
        let description = label(text); description.font = .systemFont(ofSize: 13); description.textColor = .secondaryLabelColor
        stack.addArrangedSubview(description); description.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return description
    }
    private func section(_ text: String, in stack: NSStackView) {
        let heading = label(text); heading.font = .systemFont(ofSize: 17, weight: .semibold)
        stack.addArrangedSubview(heading); stack.setCustomSpacing(8, after: heading)
    }
    private func page() -> (scroll: NSScrollView, stack: NSStackView) {
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        let doc = FlippedDocumentView(); doc.translatesAutoresizingMaskIntoConstraints = false; scroll.documentView = doc
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 12; stack.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        NSLayoutConstraint.activate([
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: doc.topAnchor, constant: 18), stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -18), stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -18)
        ])
        return (scroll, stack)
    }
    private func addTab(_ tabs: NSTabView, title: String, view: NSView) {
        let item = NSTabViewItem(identifier: title); item.label = title; item.view = view; tabs.addTabViewItem(item)
    }
    func refresh() {
        guide.isHidden = controller.defaults.bool(forKey: "setupComplete")
        groups["Overview"]?.arrangedSubviews.last?.isHidden = !guide.isHidden
        divider.state = controller.defaults.bool(forKey: "dividerEnabled") ? .on : .off
        history.state = controller.defaults.bool(forKey: "historyEnabled") ? .on : .off
        if excluded.currentEditor() == nil { excluded.stringValue = controller.defaults.string(forKey: "excludedApps") ?? "" }
        limit.selectItem(withTitle: String(controller.defaults.integer(forKey: "historyLimit")))
        minutes.selectItem(withTitle: String(controller.defaults.integer(forKey: "historyMinutes")))
        refreshCommand()
        refreshKeepAwake()
        checkUpdates.isEnabled = controller.updates.canCheck
        automaticUpdates.state = controller.updates.automaticChecks ? .on : .off
        automaticUpdates.isEnabled = controller.updates.isConfigured
        updateStatus.stringValue = controller.updates.status
        master.state = controller.isRunning ? .on : .off
        statusLabel.stringValue = controller.status + (controller.pendingServiceJobs > 0 ? "  File jobs pending: \(controller.pendingServiceJobs)." : "")
        let blocked = controller.blockedFeatures
        attention.isHidden = blocked.isEmpty || tabs.selectedTabViewItem?.label == "Setup"
        statusLabel.textColor = !blocked.isEmpty ? .labelColor : controller.isRunning ? .systemGreen : .secondaryLabelColor
        for (feature, label) in featureStates {
            if let issue = blocked[feature] {
                label.stringValue = "Needs " + issue.rawValue + " • See Setup"
            } else if controller.runningFeatures.contains(feature) {
                label.stringValue = feature == .newFinderFile ? "Shortcut active • Finder Automation: " + controller.finderStatus : "Running"
            } else {
                label.stringValue = controller.enabledFeatures.contains(feature) ? "Paused" : "Off"
            }
            label.textColor = blocked[feature] == nil ? .secondaryLabelColor : .labelColor
        }
        for (feature, button) in featureButtons { button.state = controller.defaults.bool(forKey: feature.rawValue) ? .on : .off }
        for (tweak, button) in systemButtons {
            let state = controller.preferences.currentState(for: tweak); button.state = state.isEnabled == true ? .on : .off; button.isEnabled = state.isAvailable
            if !state.isAvailable { systemDescriptions[tweak]?.stringValue = state.unavailableReason ?? "This setting is unavailable on this Mac." }
        }
        icon.state = controller.defaults.bool(forKey: "showMenuIcon") ? .on : .off
        login.state = controller.loginEnabled ? .on : .off
        let access = controller.hasAccessibility ? "allowed" : "needed for window, Dock, Finder shortcut and Markup tools"
        let input = CGPreflightListenEventAccess() ? "allowed" : "not granted"
        permissionLabel.stringValue = "Accessibility: \(access)\nInput Monitoring: \(input)\nFinder Automation: \(controller.finderStatus)"
        if !blocked.isEmpty {
            let details = RuntimeFeature.allCases.compactMap { feature in
                blocked[feature].map { feature.title + " — needs " + $0.rawValue }
            }
            permissionLabel.stringValue += "\n\n" + details.joined(separator: "\n")
        }
        folderLabel.stringValue = controller.screenshotFolder.path
        buildSearchIndex()
    }
    func refreshKeepAwake() {
        let currentDuration = controller.keepAwake.duration
        if currentDuration != displayedKeepAwakeDuration {
            if let currentDuration { keepAwakeDuration.selectItem(at: currentDuration.rawValue) }
            displayedKeepAwakeDuration = currentDuration
        }
        keepAwakeStatus.stringValue = controller.keepAwake.status
        keepAwakeStatus.textColor = controller.keepAwake.isActive ? .systemGreen : .secondaryLabelColor
        stopAwake.isEnabled = controller.keepAwake.isActive
        startAwake.title = controller.keepAwake.isActive ? "Restart" : "Start"
    }
    @objc private func startKeepAwake() {
        if let duration = KeepAwakeDuration(rawValue: keepAwakeDuration.indexOfSelectedItem) { controller.startKeepAwake(duration) }
    }
    func navigate(_ title: String) {
        tabs.selectTabViewItem(withIdentifier: title)
        markSelected(title)
    }
    func showAbout() { navigate("About & Updates") }
    @objc private func toggleAutomaticUpdates() { controller.updates.setAutomaticChecks(automaticUpdates.state == .on) }
    @objc private func openLicense() { openResource("LICENSE") }
    @objc private func openNotices() { openResource("Sparkle-LICENSE.txt") }
    private func openResource(_ name: String) {
        if let url = Bundle.main.resourceURL?.appendingPathComponent(name) { NSWorkspace.shared.open(url) }
    }
    @objc private func toggleMaster() { controller.setRunning(master.state == .on) }
    @objc private func toggleFeature(_ sender: NSButton) { if let raw = sender.identifier?.rawValue, let feature = RuntimeFeature(rawValue: raw) { controller.changeFeature(feature, enabled: sender.state == .on) } }
    @objc private func toggleSystem(_ sender: NSButton) { if let raw = sender.identifier?.rawValue, let tweak = SystemTweak(rawValue: raw) { controller.changeSystem(tweak, enabled: sender.state == .on) } }
    @objc private func toggleIcon() { controller.setMenuVisible(icon.state == .on) }
    @objc private func toggleLogin() { controller.setLoginEnabled(login.state == .on) }
    @objc private func restoreSystem() { controller.restoreSystemChanges() }
    @objc private func openInput() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }
    @objc private func reviewPermissions() {
        search.stringValue = ""
        filter()
        navigate("Setup")
    }
    @objc private func openAccessibility() { controller.openAccessibility() }
    @objc private func checkFinder() { controller.testFinder(); refresh() }
    @objc private func refreshClicked() { controller.preferences.invalidateCache(); controller.refreshPermissions() }
    @objc private func chooseFolder() { controller.chooseScreenshotFolder() }
    @objc private func runService() {
        let index = actionPicker.indexOfSelectedItem
        if ServiceAction.allCases.indices.contains(index) { controller.runService(ServiceAction.allCases[index]) }
    }
}

extension SettingsWindow {
    private func makeShell(_ window: NSWindow) {
        let root = SettingsCanvas(); window.contentView = root
        let material = NSVisualEffectView(); material.material = .sidebar; material.state = .active
        let side = NSStackView(); side.orientation = .vertical; side.alignment = .leading; side.spacing = 5
        let mark = NSImageView(image: Brand.icon(size: 46)); mark.identifier = .init("brandIcon")
        mark.setAccessibilityLabel("Thimlet app icon")
        let title = NSTextField(labelWithString: "Thimlet"); title.font = .systemFont(ofSize: 23, weight: .semibold)
        let wordmark = NSStackView(views: [mark, title]); wordmark.spacing = 10
        side.addArrangedSubview(wordmark)
        let tagline = label(Brand.tagline); tagline.font = .systemFont(ofSize: 12); tagline.textColor = .secondaryLabelColor
        side.addArrangedSubview(tagline); side.setCustomSpacing(15, after: tagline)
        search.placeholderString = "Search settings"; search.delegate = self; search.identifier = .init("settingsSearch")
        side.addArrangedSubview(search); side.setCustomSpacing(10, after: search)
        for (i, name) in pageOrder.enumerated() {
            let button = SidebarButton(title: name, target: self, action: #selector(go(_:)))
            button.image = NSImage(systemSymbolName: symbols[i], accessibilityDescription: nil)
            button.imagePosition = .imageLeading; button.alignment = .left; button.bezelStyle = .accessoryBarAction
            button.setButtonType(.toggle); button.isBordered = false; button.setAccessibilityLabel(name); button.identifier = .init(name); button.controlSize = .large
            button.heightAnchor.constraint(equalToConstant: 29).isActive = true
            nav[name] = button; side.addArrangedSubview(button)
        }
        noResults.isHidden = true; side.addArrangedSubview(noResults)
        let main = NSStackView(); main.orientation = .vertical; main.alignment = .leading; main.spacing = 8
        heading.font = .systemFont(ofSize: 26, weight: .bold)
        master.target = self; master.action = #selector(toggleMaster)
        attention.target = self; attention.action = #selector(reviewPermissions)
        let header = NSStackView(views: [heading, NSView(), master])
        statusLabel.font = .systemFont(ofSize: 12); statusLabel.maximumNumberOfLines = 2
        tabs.tabViewType = .noTabsNoBorder; tabs.drawsBackground = false
        let rule = NSBox(); rule.boxType = .separator
        for item in [header, statusLabel, attention, rule, tabs] as [NSView] {
            main.addArrangedSubview(item); item.widthAnchor.constraint(equalTo: main.widthAnchor).isActive = true
        }
        tabs.setContentHuggingPriority(.defaultLow, for: .vertical)
        for element in [material, main] as [NSView] { root.addSubview(element); element.translatesAutoresizingMaskIntoConstraints = false }
        material.addSubview(side); side.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            material.leadingAnchor.constraint(equalTo: root.leadingAnchor), material.topAnchor.constraint(equalTo: root.topAnchor),
            material.bottomAnchor.constraint(equalTo: root.bottomAnchor), material.widthAnchor.constraint(equalToConstant: 228),
            side.leadingAnchor.constraint(equalTo: material.leadingAnchor, constant: 16), side.trailingAnchor.constraint(equalTo: material.trailingAnchor, constant: -16),
            side.topAnchor.constraint(equalTo: material.topAnchor, constant: 20),
            main.leadingAnchor.constraint(equalTo: material.trailingAnchor, constant: 22), main.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),
            main.topAnchor.constraint(equalTo: root.topAnchor, constant: 23), main.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14)
        ])
        for view in Array(nav.values) as [NSView] { view.widthAnchor.constraint(equalTo: side.widthAnchor).isActive = true }
        search.widthAnchor.constraint(equalTo: side.widthAnchor).isActive = true
    }
    private func jump(_ label: String, _ page: String) -> NSButton {
        let button = NSButton(title: label, target: self, action: #selector(go(_:))); button.identifier = .init(page)
        return button
    }
    private func command(_ id: String) -> NSButton {
        let button = NSButton(title: QuickAction.all.first { $0.id == id }!.title, target: self, action: #selector(execute(_:)))
        button.identifier = .init(id); return button
    }
    @objc private func execute(_ button: NSButton) { if let id = button.identifier { controller.runAction(id.rawValue) } }
    @objc private func go(_ button: NSButton) {
        search.stringValue = ""; filter()
        if let name = button.identifier?.rawValue { navigate(name) }
    }
    func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        if let title = tabViewItem?.label { markSelected(title) }
    }
    private func markSelected(_ title: String) {
        attention.isHidden = controller.blockedFeatures.isEmpty || title == "Setup"
        heading.stringValue = title
        for (page, button) in nav { button.state = page == title ? .on : .off }
    }
    func controlTextDidChange(_ obj: Notification) { filter() }
    private func buildSearchIndex() {
        for name in pageOrder {
            let words = groups[name]?.arrangedSubviews.compactMap { ($0 as? NSButton)?.title ?? ($0 as? NSTextField)?.stringValue }.joined(separator: " ") ?? ""
            searchIndex[name] = name + " " + words
        }
    }
    private func filter() {
        var matches = [String]()
        let query = search.stringValue.trimmingCharacters(in: .whitespaces)
        for name in pageOrder {
            let found = query.isEmpty || (searchIndex[name]?.localizedCaseInsensitiveContains(query) == true)
            nav[name]?.isHidden = !found
            if found { matches.append(name) }
        }
        noResults.isHidden = !matches.isEmpty
        if !query.isEmpty, let first = matches.first { navigate(first) }
    }
    private func buildTools() {
        let general = groups["General"]!
        divider.target = self; divider.action = #selector(changeDivider)
        general.addArrangedSubview(divider)
        addDescription("Command-drag the chevron to the right of icons to tuck away. Keep Thimlet on its right. Click the chevron to expand or collapse. Reopen Settings and turn this off to restore the bar.", to: general)
        general.addArrangedSubview(NSButton(title: "Toggle Extra Icons", target: controller, action: #selector(AppController.toggleDivider)))
        section("Local diagnostics", in: general)
        addDescription("Export app and OS versions, Accessibility and update status, and counts. No file names, clipboard contents, account names or logs.", to: general)
        general.addArrangedSubview(NSButton(title: "Export Diagnostics…", target: controller, action: #selector(AppController.saveDiagnostics)))
        let clipboard = groups["Clipboard"]!
        section("History • memory only", in: clipboard)
        history.target = self; history.action = #selector(saveClips)
        clipboard.addArrangedSubview(history)
        addDescription("Independent of background clearing. Turning history off, changing these rules, locking, sleeping or quitting clears it. Sensitive markers are skipped, but unmarked secrets can be saved.", to: clipboard)
        limit.addItems(withTitles: ["10","25","50","100"]); minutes.addItems(withTitles: ["5","15","60","240"])
        for picker in [limit, minutes] { picker.target = self; picker.action = #selector(saveClips) }
        clipboard.addArrangedSubview(NSStackView(views: [label("Items"), limit, label("Expire after"), minutes, label("minutes")]))
        addDescription("Excluded app bundle IDs, separated by commas. Thimlet checks the active app and any supplied source. Source detection is best effort.", to: clipboard)
        excluded.placeholderString = "com.example.app"; excluded.setAccessibilityLabel("Excluded bundle identifiers")
        excluded.widthAnchor.constraint(equalToConstant: 320).isActive = true
        clipboard.addArrangedSubview(NSStackView(views: [excluded, NSButton(title: "Apply", target: self, action: #selector(saveClips))]))
        clipboard.addArrangedSubview(NSStackView(views: [command("history"), NSButton(title: "Clear History", target: self, action: #selector(clearClips))]))
        let tools = groups["File Tools"]!
        for (id, text) in [("rename","Number a selection in name order. Check the new names before applying."),
                           ("undo","Reverse the last successful move, flatten or rename in this session. Replaced items and occupied names are skipped."),
                           ("duplicates","Compare visible regular files by size, SHA-256 and bytes. Packages and symbolic links are skipped. Nothing is deleted."),
                           ("convert","Save resized PNG, JPEG or HEIC copies with a quality setting."),
                           ("shelf","Drag files between apps. Only references are kept, until you clear them or quit.")] {
            tools.addArrangedSubview(command(id)); addDescription(text, to: tools)
        }
        let favorites = groups["Favorites"]!
        section("Pinned to the menu bar", in: favorites)
        favorites.addArrangedSubview(pins); pins.widthAnchor.constraint(equalTo: favorites.widthAnchor).isActive = true
        addDescription("Pin any action from Quick Actions. Turn on Show menu bar icon in General to keep the menu visible.", to: favorites)
        favorites.addArrangedSubview(NSStackView(views: [command("palette"), jump("Edit Favorites", "Shortcuts")]))
        let shortcuts = groups["Shortcuts"]!
        section("Choose an action", in: shortcuts)
        commands.addItems(withTitles: QuickAction.all.map { $0.category + "  ·  " + $0.title })
        commands.target = self; commands.action = #selector(refreshCommand)
        favorite.target = self; favorite.action = #selector(pinCommand)
        shortcuts.addArrangedSubview(commands); shortcuts.addArrangedSubview(favorite)
        section("Global shortcut", in: shortcuts)
        addDescription("Shortcuts work while Thimlet is running. Choose an unused combination. Letters refer to physical US keyboard positions. Option-only keys may replace special characters.", to: shortcuts)
        modifiers.addItems(withTitles: HotKeys.modifiers); key.addItems(withTitles: HotKeys.keys); key.selectItem(withTitle: "Space")
        shortcuts.addArrangedSubview(NSStackView(views: [modifiers, key, NSButton(title: "Assign", target: self, action: #selector(assign)),
                                                       NSButton(title: "Remove", target: self, action: #selector(unassign))]))
        shortcuts.addArrangedSubview(binding)
    }
    @objc private func finishGuide() { controller.defaults.set(true, forKey: "setupComplete"); refresh() }
    @objc private func changeDivider() {
        controller.defaults.set(divider.state == .on, forKey: "dividerEnabled"); controller.configureDivider()
    }
    @objc private func saveClips() {
        let d = controller.defaults
        d.set(history.state == .on, forKey: "historyEnabled")
        d.set(Int(limit.titleOfSelectedItem ?? "") ?? 25, forKey: "historyLimit")
        d.set(Int(minutes.titleOfSelectedItem ?? "") ?? 60, forKey: "historyMinutes")
        d.set(excluded.stringValue, forKey: "excludedApps")
        controller.clips.start(); controller.report("History preferences saved. Previous entries cleared.")
    }
    @objc private func clearClips() { controller.clips.clear(); controller.report("Clipboard history cleared.") }
    @objc private func searchServices() { controller.palette.open("Services") }
    private var selectedID: String { QuickAction.all[commands.indexOfSelectedItem].id }
    @objc private func refreshCommand() {
        guard commands.indexOfSelectedItem >= 0 else { return }
        pins.stringValue = controller.favorites.compactMap { id in QuickAction.all.first { $0.id == id }?.title }.joined(separator: "\n\n")
        if pins.stringValue.isEmpty { pins.stringValue = "No favorites yet." }
        binding.stringValue = "Assigned: " + (controller.hotKeys.bindings[selectedID] ?? "None")
        favorite.title = controller.favorites.contains(selectedID) ? "Remove Favorite" : "Add Favorite"
    }
    @objc private func pinCommand() { controller.toggleFavorite(selectedID); refreshCommand() }
    @objc private func assign() { applyShortcut((modifiers.titleOfSelectedItem ?? "") + (key.titleOfSelectedItem ?? "")) }
    @objc private func unassign() { applyShortcut(nil) }
    private func applyShortcut(_ value: String?) {
        do { try controller.hotKeys.assign(selectedID, value); controller.rebuildMenus(); refreshCommand() }
        catch { binding.stringValue = error.localizedDescription }
    }
    @objc private func resetPage(_ sender: NSButton) {
        guard let page = sender.identifier?.rawValue else { return }
        let d = controller.defaults
        if page == "Overview" { d.removeObject(forKey: "setupComplete"); refresh(); return }
        let alert = NSAlert(); alert.messageText = "Reset \(page)?"
        alert.informativeText = "This restores the original Thimlet settings for this section."
        alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Reset")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        switch page {
        case "Favorites": d.removeObject(forKey: "favoriteActions"); controller.rebuildMenus()
        case "Shortcuts":
            for id in controller.hotKeys.bindings.keys { try? controller.hotKeys.assign(id, nil) }
            controller.rebuildMenus()
        case "Keep Awake": controller.stopKeepAwake(); keepAwakeDuration.selectItem(at: 0)
        case "General":
            controller.setMenuVisible(false)
            if controller.loginEnabled { controller.setLoginEnabled(false) }
        case "Clipboard":
            for k in ["historyEnabled","excludedApps","historyMinutes","historyLimit"] { d.removeObject(forKey: k) }
            controller.clips.stop()
        case "Finder": controller.restoreSystemChanges()
        case "Screenshots": d.removeObject(forKey: "screenshotFolder")
        default: break
        }
        for (feature, button) in featureButtons where button.superview === groups[page] {
            d.removeObject(forKey: feature.rawValue)
        }
        if controller.isRunning && ["Finder","Windows","Screenshots","Clipboard"].contains(page) { controller.setRunning(true) }
        refresh()
    }
}
