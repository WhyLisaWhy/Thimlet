import AppKit
import Carbon.HIToolbox
import ThimletCore

struct QuickAction {
    let id: String
    let title: String
    let category: String
    let searchText: String

    init(id: String, title: String, category: String) {
        self.id = id
        self.title = title
        self.category = category
        self.searchText = "\(title) \(category)"
    }

    static let all: [QuickAction] = {
        var items = [
            QuickAction(id: "palette", title: "Search Actions…", category: "General"),
            QuickAction(id: "history", title: "Clipboard History", category: "Clipboard"),
            QuickAction(id: "shelf", title: "File Shelf", category: "File Tools"),
            QuickAction(id: "rename", title: "Batch Rename…", category: "File Tools"),
            QuickAction(id: "undo", title: "Undo Last Move or Rename…", category: "File Tools"),
            QuickAction(id: "duplicates", title: "Find Duplicate Files…", category: "File Tools"),
            QuickAction(id: "convert", title: "Convert Images…", category: "File Tools"),
            QuickAction(id: "awake", title: "Keep Awake for 1 Hour", category: "Keep Awake"),
            QuickAction(id: "stop", title: "Stop Keep Awake", category: "Keep Awake"),
            QuickAction(id: "screenshots", title: "Open Screenshots Folder", category: "Screenshots"),
            QuickAction(id: "pause", title: "Toggle Background Features", category: "General")
        ]
        items += Snap.allCases.map { QuickAction(id: "snap." + $0.rawValue, title: $0.title, category: "Windows") }
        items += ServiceAction.allCases.map { QuickAction(id: $0.rawValue, title: $0.title, category: "Services") }
        return items
    }()
    static func filtered(_ search: String, favorites: [String]) -> [QuickAction] {
        let words = search.split(whereSeparator: \.isWhitespace).map(String.init)
        var ranks = [String: Int](minimumCapacity: favorites.count)
        for (idx, id) in favorites.enumerated() where ranks[id] == nil { ranks[id] = idx }
        let matched = words.isEmpty ? all : all.filter { item in
            words.allSatisfy { item.searchText.localizedCaseInsensitiveContains($0) }
        }
        return matched.sorted { a, b in
            let x = ranks[a.id] ?? Int.max
            let y = ranks[b.id] ?? Int.max
            return x == y ? a.title.localizedStandardCompare(b.title) == .orderedAscending : x < y
        }
    }
}

// Carbon hot keys reserve only the chosen chords. No keystroke logging or event tap.
@MainActor final class HotKeys {
    private var registrations = [String: EventHotKeyRef]()
    private var handler: EventHandlerRef?
    private let defaults: UserDefaults
    private let perform: (String) -> Void
    static let keys = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890").map(String.init) + ["Space"]
    private static let codes: [UInt32] = [0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6,18,19,20,21,23,22,26,28,25,29,49]
    static let modifiers = ["⌥", "⌘⇧", "⌃⌥", "⌘⌥", "⌃⌘", "⌃⌥⌘"]
    private static let masks = [optionKey, cmdKey | shiftKey, controlKey | optionKey, cmdKey | optionKey, controlKey | cmdKey, controlKey | optionKey | cmdKey]
    var bindings: [String: String] { defaults.dictionary(forKey: "hotKeys") as? [String: String] ?? [:] }

    init(defaults: UserDefaults, perform: @escaping (String) -> Void) {
        self.defaults = defaults; self.perform = perform
    }
    func start() -> [String] {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, pointer in
            guard let pointer, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == 0x54484D54 else { return OSStatus(eventNotHandledErr) }
            let index = Int(key.id)
            MainActor.assumeIsolated {
                let owner = Unmanaged<HotKeys>.fromOpaque(pointer).takeUnretainedValue()
                if QuickAction.all.indices.contains(index) { owner.perform(QuickAction.all[index].id) }
            }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if result != noErr { return ["Global shortcuts unavailable"] }
        return bindings.compactMap { id, chord in
            do { try assign(id, chord, save: false); return nil } catch { return chord }
        }
    }
    func assign(_ id: String, _ chord: String?, save: Bool = true) throws {
        var next = bindings
        guard let index = QuickAction.all.firstIndex(where: { $0.id == id }) else { throw ToolError("Unknown action.") }
        var new: EventHotKeyRef?
        if let chord {
            if registrations[id] != nil && bindings[id] == chord { return }
            guard handler != nil,
                  !next.contains(where: { $0.key != id && $0.value == chord }),
                  let m = Self.modifiers.firstIndex(where: { chord.hasPrefix($0) && Self.keys.contains(String(chord.dropFirst($0.count))) }),
                  let k = Self.keys.firstIndex(of: String(chord.dropFirst(Self.modifiers[m].count))),
                  RegisterEventHotKey(Self.codes[k], UInt32(Self.masks[m]), EventHotKeyID(signature: 0x54484D54, id: UInt32(index)),
                                      GetApplicationEventTarget(), 0, &new) == noErr else {
                throw ToolError("Can’t register \(chord). Choose another shortcut.")
            }
        }
        if let old = registrations[id] { UnregisterEventHotKey(old) }
        registrations[id] = new
        next[id] = chord
        if save { defaults.set(next, forKey: "hotKeys") }
    }
    func stop() {
        for key in registrations.values { UnregisterEventHotKey(key) }
        registrations.removeAll()
        if let handler { RemoveEventHandler(handler); self.handler = nil }
    }
}

final class PanelStack: NSStackView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
        super.draw(dirtyRect)
    }
}

@MainActor final class ActionPalette: NSWindowController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private unowned let app: AppController
    let search = NSSearchField()
    let table = NSTableView()
    private var actions = [QuickAction]()
    private let hint = NSTextField(labelWithString: "")
    init(app: AppController) {
        self.app = app
        let panel = NSPanel(contentRect: .init(x: 0, y: 0, width: 570, height: 420), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "Quick Actions"; panel.level = .floating; panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false; panel.center()
        super.init(window: panel)
        search.placeholderString = "Find a tool or service"; search.delegate = self
        search.controlSize = .large; search.font = .systemFont(ofSize: 18)
        let scroll = NSScrollView(); scroll.documentView = table; scroll.hasVerticalScroller = true
        table.headerView = nil; table.rowHeight = 34; table.style = .fullWidth; table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        let column = NSTableColumn(identifier: .init("action")); column.width = 475; table.addTableColumn(column)
        table.delegate = self; table.dataSource = self; table.target = self; table.doubleAction = #selector(runChoice)
        let pin = NSButton(title: "Toggle Favorite", target: self, action: #selector(togglePin))
        let run = NSButton(title: "Run", target: self, action: #selector(runChoice)); run.keyEquivalent = "\r"
        let row = NSStackView(views: [hint, NSView(), pin, run])
        let stack = PanelStack(views: [search, scroll, row]); stack.orientation = .vertical
        stack.edgeInsets = .init(top: 16, left: 16, bottom: 16, right: 16)
        stack.alignment = .leading
        for view in [search, scroll, row] { view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true }
        panel.contentView = stack
    }
    required init?(coder: NSCoder) { nil }
    func open(_ query: String = "") {
        search.stringValue = query; reload()
        NSApp.activate(ignoringOtherApps: true); showWindow(nil); window?.makeFirstResponder(search)
    }
    func controlTextDidChange(_ obj: Notification) { reload() }
    private func reload() {
        actions = QuickAction.filtered(search.stringValue, favorites: app.favorites)
        hint.stringValue = actions.isEmpty ? "No matches" : "\(actions.count) actions"
        table.reloadData(); select(0)
    }
    private func select(_ row: Int) {
        guard !actions.isEmpty else { return }
        let n = min(max(row, 0), actions.count - 1)
        table.selectRowIndexes([n], byExtendingSelection: false); table.scrollRowToVisible(n)
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): select(table.selectedRow + 1)
        case #selector(NSResponder.moveUp(_:)): select(table.selectedRow - 1)
        case #selector(NSResponder.insertNewline(_:)): runChoice()
        case #selector(NSResponder.cancelOperation(_:)): close()
        default: return false
        }
        return true
    }
    func numberOfRows(in tableView: NSTableView) -> Int { actions.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = actions[row]
        let titleText = (app.favorites.contains(item.id) ? "★  " : "") + item.title
        let detailText = app.hotKeys.bindings[item.id] ?? item.category
        let cellID = NSUserInterfaceItemIdentifier("quickActionRow")
        if let rowView = tableView.makeView(withIdentifier: cellID, owner: self) as? NSStackView,
           let title = rowView.arrangedSubviews.first as? NSTextField,
           let detail = rowView.arrangedSubviews.last as? NSTextField {
            title.stringValue = titleText
            detail.stringValue = detailText
            return rowView
        }
        let title = NSTextField(labelWithString: titleText)
        let detail = NSTextField(labelWithString: detailText)
        detail.textColor = .secondaryLabelColor
        let rowView = NSStackView(views: [title, NSView(), detail])
        rowView.edgeInsets = .init(top: 0, left: 10, bottom: 0, right: 16)
        rowView.identifier = cellID
        return rowView
    }
    @objc private func togglePin() {
        guard actions.indices.contains(table.selectedRow) else { return }
        let item = actions[table.selectedRow]
        app.toggleFavorite(item.id); reload(); select(actions.firstIndex(where: { $0.id == item.id }) ?? 0)
    }
    @objc private func runChoice() {
        guard actions.indices.contains(table.selectedRow) else { return }
        let id = actions[table.selectedRow].id
        close(); app.runAction(id)
    }
}
