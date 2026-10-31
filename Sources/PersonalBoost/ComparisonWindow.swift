import AppKit
import PersonalBoostCore

/// A retained, native comparison workspace. File contents are streamed by the
/// core on a background task; the text view receives only the finished report.
@MainActor
final class ComparisonWindowController: NSWindowController, NSWindowDelegate {
    private var urls: [URL] = []
    private let output = ComparisonTextView(frame: NSRect(x: 0, y: 0, width: 760, height: 400))
    private let status = NSTextField(labelWithString: "Add or drop files to compare their contents.")
    private let onClose: (ComparisonWindowController) -> Void
    private var comparison: Task<Void, Never>?
    private var revision = 0
    private let compare: @Sendable ([URL]) throws -> ComparisonOutcome

    init(urls: [URL], compare: @escaping @Sendable ([URL]) throws -> ComparisonOutcome = {
        try FileOperations.identicalGroups(in: $0, checkCancellation: { try Task.checkCancellation() })
    }, onClose: @escaping (ComparisonWindowController) -> Void) {
        self.onClose = onClose
        self.compare = compare
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 540), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Are Files Identical?"
        window.minSize = NSSize(width: 580, height: 380)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildContent(in: window)
        window.center()
        add(urls)
    }

    required init?(coder: NSCoder) { nil }

    private func buildContent(in window: NSWindow) {
        let root = FileDropView()
        root.onFilesDropped = { [weak self] urls in self?.add(urls) }
        output.onFilesDropped = { [weak self] urls in self?.add(urls) }
        window.contentView = root

        let addButton = NSButton(title: "Add Files…", target: self, action: #selector(addFiles))
        let clearButton = NSButton(title: "Remove All", target: self, action: #selector(clearFiles))
        let againButton = NSButton(title: "Compare Again", target: self, action: #selector(compareAgain))
        let controls = NSStackView(views: [addButton, clearButton, againButton])
        controls.orientation = .horizontal
        controls.spacing = 10
        controls.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(controls)

        let instructions = NSTextField(wrappingLabelWithString: "Drop files anywhere in this window or use Add Files. Equal contents appear together; distinct files and read failures remain visible. Files are only read.")
        instructions.translatesAutoresizingMaskIntoConstraints = false
        instructions.textColor = .secondaryLabelColor
        root.addSubview(instructions)
        status.translatesAutoresizingMaskIntoConstraints = false
        status.lineBreakMode = .byTruncatingTail
        root.addSubview(status)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.borderType = .bezelBorder
        output.isEditable = false
        output.isSelectable = true
        output.isRichText = false
        output.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        output.textContainerInset = NSSize(width: 10, height: 10)
        output.isVerticallyResizable = true
        output.isHorizontallyResizable = false
        output.minSize = NSSize(width: 0, height: 0)
        output.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        output.autoresizingMask = [.width]
        output.textContainer?.widthTracksTextView = true
        scroll.documentView = output
        root.addSubview(scroll)
        NSLayoutConstraint.activate([
            controls.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            controls.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            instructions.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            instructions.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            instructions.topAnchor.constraint(equalTo: controls.bottomAnchor, constant: 12),
            status.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            status.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            status.topAnchor.constraint(equalTo: instructions.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            scroll.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 10),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18)
        ])
    }

    @objc private func addFiles() {
        let panel = NSOpenPanel()
        panel.title = "Add Files to Compare"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add Files"
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }

    private func add(_ additions: [URL]) {
        var seen = Set(urls.map { $0.standardizedFileURL.path })
        urls.append(contentsOf: additions.filter { $0.isFileURL && seen.insert($0.standardizedFileURL.path).inserted }.map(\.standardizedFileURL))
        compareAgain()
    }

    @objc private func clearFiles() {
        revision += 1
        comparison?.cancel()
        urls.removeAll()
        output.string = ""
        status.stringValue = "Add or drop files to compare their contents."
    }

    @objc private func compareAgain() {
        revision += 1
        comparison?.cancel()
        guard !urls.isEmpty else {
            status.stringValue = "Add or drop files to compare their contents."
            output.string = ""
            return
        }
        let snapshot = urls
        let compare = self.compare
        let currentRevision = revision
        status.stringValue = "Comparing \(snapshot.count) file(s)…"
        output.string = "Selected files:\n" + snapshot.map(\.path).joined(separator: "\n")
        comparison = Task { @MainActor [weak self] in
            let result: String
            do { result = try await ComparisonWorker.run { Self.comparisonText(for: snapshot, outcome: try compare(snapshot)) } }
            catch is CancellationError { return }
            catch { result = "Could not compare: \(error.localizedDescription)" }
            guard let self, !Task.isCancelled, self.revision == currentRevision else { return }
            self.output.string = result
            self.status.stringValue = "Comparison complete — \(snapshot.count) selected file(s)."
        }
    }

    nonisolated private static func comparisonText(for urls: [URL], outcome: ComparisonOutcome) -> String {
        let matches = outcome.groups.filter { $0.count > 1 }
        let unique = outcome.groups.filter { $0.count == 1 }.compactMap(\.first)
        var lines = ["\(urls.count) selected file(s)", "\(matches.count) identical group(s) · \(unique.count) distinct file(s) · \(outcome.failures.count) read failure(s)", ""]
        for (index, group) in matches.enumerated() {
            lines.append("IDENTICAL GROUP \(index + 1) (\(group.count) files)")
            lines += group.map(\.path)
            lines.append("")
        }
        if !unique.isEmpty {
            lines.append("DISTINCT FILES (no equal file in this selection)")
            lines += unique.map(\.path)
            lines.append("")
        }
        if !outcome.failures.isEmpty {
            lines.append("COULD NOT COMPARE")
            lines += outcome.failures.map(\.description)
        }
        return lines.joined(separator: "\n")
    }

    func windowWillClose(_ notification: Notification) {
        revision += 1
        comparison?.cancel()
        onClose(self)
    }
}

@MainActor
private final class ComparisonTextView: NSTextView {
    var onFilesDropped: (([URL]) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        registerForDraggedTypes([.fileURL, NSPasteboard.PasteboardType("NSFilenamesPboardType")])
    }

    required init?(coder: NSCoder) { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        ServicesProvider.fileURLs(from: sender.draggingPasteboard).isEmpty ? [] : .copy
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !ServicesProvider.fileURLs(from: sender.draggingPasteboard).isEmpty
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = ServicesProvider.fileURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        onFilesDropped?(urls)
        return true
    }
}

@MainActor
private final class FileDropView: NSView {
    var onFilesDropped: (([URL]) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL, NSPasteboard.PasteboardType("NSFilenamesPboardType")])
    }

    required init?(coder: NSCoder) { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        ServicesProvider.fileURLs(from: sender.draggingPasteboard).isEmpty ? [] : .copy
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !ServicesProvider.fileURLs(from: sender.draggingPasteboard).isEmpty
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = ServicesProvider.fileURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        onFilesDropped?(urls)
        return true
    }
}
