import AppKit
import ThimletCore

@MainActor enum Preview {
    static func text(_ title: String, _ lines: [String], accept: String? = nil) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert(); alert.messageText = title
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 510, height: 235))
        scroll.hasVerticalScroller = true
        let view = NSTextView(frame: scroll.bounds)
        view.isEditable = false; view.isVerticallyResizable = true; view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true; view.font = .systemFont(ofSize: 12)
        view.string = lines.joined(separator: "\n\n")
        scroll.documentView = view; alert.accessoryView = scroll
        if let accept {
            alert.informativeText = "Review the items below. Existing files will never be overwritten."
            alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: accept)
        } else { alert.addButton(withTitle: "Done") }
        return alert.runModal() == .alertSecondButtonReturn
    }
    static func confirm(_ title: String, _ lines: [String]) throws {
        guard !lines.isEmpty else { throw ToolError("No matching items.") }
        guard text("\(title) • \(lines.count) items", lines, accept: title) else { throw ServiceCancelled() }
    }
}

@MainActor final class FileTools: NSObject, NSTextFieldDelegate {
    private var undo = [PlannedMove]()
    private var names = [URL]()
    private let prefix = NSTextField(string: "Photo")
    private let start = NSTextField(string: "1")
    private let sample = NSTextField(wrappingLabelWithString: "")
    private let report: (String) -> Void
    private(set) var busy = false
    private var scan: Task<ComparisonOutcome, Error>?
    init(report: @escaping (String) -> Void) { self.report = report }
    func remember(_ moves: [PlannedMove]) { if !moves.isEmpty { undo = moves } }
    func run(_ id: String) {
        guard !busy else { report("A file tool is already running."); return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                switch id {
                case "undo":
                    guard !undo.isEmpty else { throw ToolError("No move or rename to undo in this session.") }
                    try await apply(undo, restoring: true)
                case "rename": try await rename()
                case "convert": try await convert()
                case "duplicates": try await duplicates()
                default: break
                }
            } catch is ServiceCancelled { report("Canceled. No files changed.") }
              catch is CancellationError { report("Scan canceled.") }
              catch { NSAlert(error: error).runModal() }
        }
    }
    private func choose(_ title: String, folders: Bool = false, multiple: Bool = true) throws -> [URL] {
        let panel = NSOpenPanel(); panel.title = title; panel.canChooseFiles = !folders
        panel.canChooseDirectories = folders; panel.allowsMultipleSelection = multiple
        guard panel.runModal() == .OK else { throw ServiceCancelled() }
        return panel.urls
    }
    private func options(_ title: String, _ views: [NSView]) throws {
        let alert = NSAlert(); alert.messageText = title
        let stack = NSStackView(views: views); stack.orientation = .vertical; stack.alignment = .leading
        for view in views { view.widthAnchor.constraint(equalToConstant: 360).isActive = true }
        stack.frame.size = stack.fittingSize; alert.accessoryView = stack
        alert.addButton(withTitle: "Preview…"); alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { throw ServiceCancelled() }
    }
    func controlTextDidChange(_ obj: Notification) { updateSample() }
    private func updateSample() {
        let n = Int(start.stringValue) ?? -1
        sample.stringValue = n < 0 || n > Int.max - names.count ? "Enter a nonnegative starting number." :
            names.prefix(3).enumerated().map { i, url in
                url.lastPathComponent + " → " + prefix.stringValue + "-" + String(format: "%03ld", n + i)
                    + (url.pathExtension.isEmpty ? "" : "." + url.pathExtension)
            }.joined(separator: "\n")
    }
    private func rename() async throws {
        names = try choose("Select files to rename").sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        defer { names.removeAll() }
        prefix.delegate = self; start.delegate = self; updateSample()
        try options("Batch Rename", [NSTextField(labelWithString: "Base name"), prefix,
            NSTextField(labelWithString: "Start numbering at"), start, sample])
        let inputs = names, base = prefix.stringValue, first = Int(start.stringValue) ?? -1
        let plan = try await Task.detached { try PlannedMove.rename(inputs, prefix: base, start: first) }.value
        try await apply(plan, restoring: false)
    }
    private func apply(_ plan: [PlannedMove], restoring: Bool) async throws {
        try Preview.confirm(restoring ? "Undo" : "Rename", plan.map { $0.from.path + "\n→ " + $0.to.path })
        let result = await Task.detached { PlannedMove.execute(plan) }.value
        if restoring { undo = result.remaining } else { remember(result.reverse) }
        _ = Preview.text("\(result.reverse.count) succeeded • \(result.remaining.count) skipped",
                         result.errors.isEmpty ? ["Done."] : result.errors)
    }
    private func duplicates() async throws {
        let roots = try choose("Scan folders for identical files", folders: true)
        let panel = NSPanel(contentRect: .init(x: 0, y: 0, width: 360, height: 90), styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "Checking file contents…"; panel.isReleasedWhenClosed = false
        let button = NSButton(title: "Cancel Scan", target: self, action: #selector(cancelScan))
        button.frame.origin = .init(x: 120, y: 28); panel.contentView?.addSubview(button)
        panel.center(); panel.makeKeyAndOrderFront(nil)
        let job = Task.detached(priority: .userInitiated) { try FolderScan.duplicates(roots) { try Task.checkCancellation() } }
        scan = job
        defer { panel.close(); scan = nil }
        let result = try await job.value
        panel.orderOut(nil)
        let lines = result.groups.enumerated().map { i, group in
            "Group \(i + 1)\n" + group.map(\.path).joined(separator: "\n")
        } + result.failures.map(\.description)
        _ = Preview.text("\(result.groups.count) duplicate groups • \(result.failures.count) errors",
                         lines.isEmpty ? ["No duplicate files found."] : lines)
    }
    @objc private func cancelScan() { scan?.cancel() }
    private func convert() async throws {
        let files = try choose("Select images to convert")
        let formats = NSPopUpButton(); formats.addItems(withTitles: ["png", "jpg", "heic"])
        let edge = NSTextField(string: "2048")
        let quality = NSSlider(value: 0.85, minValue: 0.1, maxValue: 1, target: nil, action: nil)
        try options("Convert Images", [formats, NSTextField(labelWithString: "Longest edge in pixels (1–8192)"), edge,
            NSTextField(labelWithString: "JPEG / HEIC quality • smaller to higher"), quality,
            NSTextField(wrappingLabelWithString: "Exports the first frame. Metadata and animation are not preserved.")])
        let pixels = Int(edge.stringValue) ?? 0, q = quality.doubleValue
        guard (1...8192).contains(pixels) else { throw ToolError("Use 1–8192 pixels.") }
        let dir = try choose("Choose export folder", folders: true, multiple: false)[0]
        let outputs = files.map { dir.appendingPathComponent($0.deletingPathExtension().lastPathComponent + "-converted." + formats.titleOfSelectedItem!) }
        try Preview.confirm("Convert", zip(files, outputs).map { $0.path + "\n→ " + $1.path })
        let errors = await Task.detached {
            var failures = [String]()
            for (url, dest) in zip(files, outputs) {
                do { try autoreleasepool { try ImageExport.convert(url, to: dest, pixels: pixels, quality: q) } }
                catch { failures.append(url.lastPathComponent + " • " + error.localizedDescription) }
            }
            return failures
        }.value
        _ = Preview.text("Exported \(files.count - errors.count) of \(files.count)", [dir.path] + errors)
    }
}
