import AppKit
import PersonalBoostCore

private final class FlippedDocumentView: NSView { override var isFlipped: Bool { true } }

@MainActor
final class SettingsWindow: NSWindowController {
    private unowned let controller: AppController
    private var featureButtons: [RuntimeFeature: NSButton] = [:]
    private var systemButtons: [SystemTweak: NSButton] = [:]
    private var systemDescriptions: [SystemTweak: NSTextField] = [:]
    private let master = NSButton(checkboxWithTitle: "Enable PersonalBoost", target: nil, action: nil)
    private let icon = NSButton(checkboxWithTitle: "Show menu bar icon", target: nil, action: nil)
    private let login = NSButton(checkboxWithTitle: "Launch PersonalBoost at login", target: nil, action: nil)
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let permissionLabel = NSTextField(wrappingLabelWithString: "")
    private let folderLabel = NSTextField(wrappingLabelWithString: "")
    private let actionPicker = NSPopUpButton(frame: .zero, pullsDown: false)

    init(controller: AppController) {
        self.controller = controller
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 700), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "PersonalBoost"; window.minSize = NSSize(width: 660, height: 560); window.center()
        super.init(window: window)
        window.isReleasedWhenClosed = false
        let root = NSStackView(); root.orientation = .vertical; root.alignment = .leading; root.spacing = 12; root.edgeInsets = NSEdgeInsets(top: 20, left: 22, bottom: 20, right: 22)
        window.contentView = root
        let heading = NSTextField(labelWithString: "PersonalBoost"); heading.font = .systemFont(ofSize: 25, weight: .bold); root.addArrangedSubview(heading)
        root.addArrangedSubview(label("Your everyday Mac tweaks, under your control."))
        master.target = self; master.action = #selector(toggleMaster); master.font = .systemFont(ofSize: 14, weight: .semibold); root.addArrangedSubview(master)
        statusLabel.font = .systemFont(ofSize: 12); root.addArrangedSubview(statusLabel)
        statusLabel.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -44).isActive = true
        let tabs = NSTabView(); tabs.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(tabs); tabs.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -44).isActive = true
        tabs.heightAnchor.constraint(greaterThanOrEqualToConstant: 360).isActive = true
        tabs.setContentHuggingPriority(.defaultLow, for: .vertical)

        let tweaks = page(); addTab(tabs, title: "Tweaks", view: tweaks.scroll)
        section("Background features", in: tweaks.stack)
        for feature in RuntimeFeature.allCases {
            let button = NSButton(checkboxWithTitle: feature.title, target: self, action: #selector(toggleFeature(_:)))
            button.identifier = NSUserInterfaceItemIdentifier(feature.rawValue); featureButtons[feature] = button
            tweaks.stack.addArrangedSubview(button); addDescription(feature.detail, to: tweaks.stack)
        }
        section("System preferences", in: tweaks.stack)
        for tweak in [SystemTweak.hiddenFiles, .dockDelay, .hideMessages] {
            let button = NSButton(checkboxWithTitle: tweak.title, target: self, action: #selector(toggleSystem(_:)))
            button.identifier = NSUserInterfaceItemIdentifier(tweak.rawValue); systemButtons[tweak] = button
            tweaks.stack.addArrangedSubview(button)
            let text: String
            switch tweak {
            case .hiddenFiles: text = "Keep hidden files visible in Finder."
            case .dockDelay: text = "Reveal the auto-hidden Dock without an extra delay. Auto-hide itself stays unchanged."
            default: text = "Hide Messages in the system Share menu. Mail and AirDrop stay as configured."
            }
            systemDescriptions[tweak] = addDescription(text, to: tweaks.stack)
        }
        let restore = NSButton(title: "Restore system changes made by PersonalBoost", target: self, action: #selector(restoreSystem)); tweaks.stack.addArrangedSubview(restore)

        let servicePage = page(); addTab(tabs, title: "Services", view: servicePage.scroll)
        section("36 file and text actions", in: servicePage.stack)
        addDescription("Find these under PersonalBoost in macOS Services. You can also choose an action below and select disposable or personal files yourself. No action runs automatically.", to: servicePage.stack)
        for action in ServiceAction.allCases { actionPicker.addItem(withTitle: action.title) }
        servicePage.stack.addArrangedSubview(actionPicker)
        servicePage.stack.addArrangedSubview(NSButton(title: "Run selected action…", target: self, action: #selector(runService)))
        addDescription("Copy and move actions refuse existing destinations. Cross-volume moves report a safe failure; copy and verify instead. Combine copies into the chosen folder and preserves the originals.", to: servicePage.stack)
        section("Available actions", in: servicePage.stack)
        for action in ServiceAction.allCases { servicePage.stack.addArrangedSubview(label("•  " + action.title)) }

        let setup = page(); addTab(tabs, title: "Setup", view: setup.scroll)
        section("Permissions", in: setup.stack); setup.stack.addArrangedSubview(permissionLabel)
        permissionLabel.widthAnchor.constraint(equalTo: setup.stack.widthAnchor).isActive = true
        setup.stack.addArrangedSubview(NSButton(title: "Open Accessibility Settings", target: self, action: #selector(openAccessibility)))
        setup.stack.addArrangedSubview(NSButton(title: "Check Finder Automation", target: self, action: #selector(checkFinder)))
        setup.stack.addArrangedSubview(NSButton(title: "Refresh permission status", target: self, action: #selector(refreshClicked)))
        addDescription("macOS asks for Finder Automation when you first use a Finder action. If keyboard or mouse handling is denied, allow PersonalBoost in Input Monitoring too. These permissions must be granted in the normal macOS dialogs.", to: setup.stack)
        section("Screenshots folder", in: setup.stack); setup.stack.addArrangedSubview(folderLabel)
        folderLabel.widthAnchor.constraint(equalTo: setup.stack.widthAnchor).isActive = true
        setup.stack.addArrangedSubview(NSButton(title: "Choose screenshots folder…", target: self, action: #selector(chooseFolder)))
        section("App", in: setup.stack)
        icon.target = self; icon.action = #selector(toggleIcon); setup.stack.addArrangedSubview(icon)
        login.target = self; login.action = #selector(toggleLogin); setup.stack.addArrangedSubview(login)
        addDescription("With the icon hidden, reopen PersonalBoost from Finder to return to Settings. Launch at login is optional.", to: setup.stack)
        addDescription("PersonalBoost \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development") • Local Mac utility • No subscriptions or network service", to: setup.stack)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    private func label(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text); label.font = .systemFont(ofSize: 13); return label
    }
    @discardableResult
    private func addDescription(_ text: String, to stack: NSStackView) -> NSTextField {
        let description = label(text); description.font = .systemFont(ofSize: 11); description.textColor = .secondaryLabelColor
        stack.addArrangedSubview(description); description.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return description
    }
    private func section(_ text: String, in stack: NSStackView) {
        let heading = label(text); heading.font = .systemFont(ofSize: 14, weight: .semibold)
        stack.addArrangedSubview(heading); stack.setCustomSpacing(8, after: heading)
    }
    private func page() -> (scroll: NSScrollView, stack: NSStackView) {
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        let doc = FlippedDocumentView(); doc.translatesAutoresizingMaskIntoConstraints = false; scroll.documentView = doc
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 7; stack.translatesAutoresizingMaskIntoConstraints = false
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
        master.state = controller.isRunning ? .on : .off
        statusLabel.stringValue = controller.status + (controller.pendingServiceJobs > 0 ? "  File jobs pending: \(controller.pendingServiceJobs)." : "")
        statusLabel.textColor = controller.isRunning ? .systemGreen : .secondaryLabelColor
        for (feature, button) in featureButtons { button.state = controller.defaults.bool(forKey: feature.rawValue) ? .on : .off }
        for (tweak, button) in systemButtons {
            let state = controller.preferences.currentState(for: tweak); button.state = state.isEnabled == true ? .on : .off; button.isEnabled = state.isAvailable
            if !state.isAvailable { systemDescriptions[tweak]?.stringValue = state.unavailableReason ?? "This setting is unavailable on this Mac." }
        }
        icon.state = controller.defaults.bool(forKey: "showMenuIcon") ? .on : .off
        login.state = controller.loginEnabled ? .on : .off
        permissionLabel.stringValue = controller.hasAccessibility ? "Accessibility: allowed" : "Accessibility: needed for window, Dock, Finder shortcut, and markup features."
        folderLabel.stringValue = controller.screenshotFolder.path
    }
    @objc private func toggleMaster() { controller.setRunning(master.state == .on) }
    @objc private func toggleFeature(_ sender: NSButton) { if let raw = sender.identifier?.rawValue, let feature = RuntimeFeature(rawValue: raw) { controller.changeFeature(feature, enabled: sender.state == .on) } }
    @objc private func toggleSystem(_ sender: NSButton) { if let raw = sender.identifier?.rawValue, let tweak = SystemTweak(rawValue: raw) { controller.changeSystem(tweak, enabled: sender.state == .on) } }
    @objc private func toggleIcon() { controller.setMenuVisible(icon.state == .on) }
    @objc private func toggleLogin() { controller.setLoginEnabled(login.state == .on) }
    @objc private func restoreSystem() { controller.restoreSystemChanges() }
    @objc private func openAccessibility() { controller.openAccessibility() }
    @objc private func checkFinder() { controller.testFinder() }
    @objc private func refreshClicked() { refresh() }
    @objc private func chooseFolder() { controller.chooseScreenshotFolder() }
    @objc private func runService() {
        let index = actionPicker.indexOfSelectedItem
        if ServiceAction.allCases.indices.contains(index) { controller.runService(ServiceAction.allCases[index]) }
    }
}
