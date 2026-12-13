import AppKit
import Darwin
import ImageIO
import ThimletCore
import Vision

/// The Services entry point and the application's explicit menu commands share
/// one dispatcher. Constructing a provider never reads Finder or changes files.
@MainActor
final class ServicesProvider: NSObject {
    var moved: (([PlannedMove]) -> Void)?
    private let finder: FinderBridge
    private let preferences: SystemPreferences
    private let report: (String) -> Void
    private let clipboard: NSPasteboard
    private let errorPresenter: ((String, String) -> Void)?
    private let acceptsNewActions: () -> Bool
    private let shortcutCommand: @Sendable ([String]) throws -> String
    private var activeActions = 0
    var hasActiveWork: Bool { pendingJobCount > 0 || activeActions > 0 }
    private let ioQueue = DispatchQueue(label: "local.allen.PersonalBoost.services.io", qos: .userInitiated)
    private(set) var pendingJobCount = 0
    private var comparisonWindows: [ComparisonWindowController] = []
    nonisolated private static let textLimit = 32 * 1024 * 1024

    init(finder: FinderBridge, preferences: SystemPreferences, report: @escaping (String) -> Void, clipboard: NSPasteboard = .general, errorPresenter: ((String, String) -> Void)? = nil, acceptsNewActions: @escaping () -> Bool = { true }, shortcutCommand: @escaping @Sendable ([String]) throws -> String = { try ServicesProvider.command("/usr/bin/shortcuts", arguments: $0) }) {
        self.finder = finder
        self.preferences = preferences
        self.report = report
        self.clipboard = clipboard
        self.errorPresenter = errorPresenter
        self.acceptsNewActions = acceptsNewActions
        self.shortcutCommand = shortcutCommand
    }

    @objc(perform:userData:error:)
    func perform(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        error.pointee = nil
        guard let action = ServiceAction(rawValue: userData) else {
            error.pointee = "Thimlet does not recognize this Service. Refresh macOS Services registration." as NSString
            return
        }
        do {
            try run(action: action, urls: Self.fileURLs(from: pasteboard), text: pasteboard.string(forType: .string))
        } catch is ServiceCancelled {
            report("\(action.title) cancelled.")
        } catch let failure {
            report("\(action.title): \(failure.localizedDescription)")
            error.pointee = failure.localizedDescription as NSString
        }
    }

    /// Reads modern file URLs and Finder's legacy filename list. Text containing
    /// a path is deliberately not reinterpreted as an unrelated selected file.
    static func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        var urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL] ?? []).map { $0 as URL }
        if let filenames = pasteboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
            urls.append(contentsOf: filenames.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0) })
        }
        var seen = Set<String>()
        return urls.filter { $0.isFileURL && seen.insert($0.standardizedFileURL.path).inserted }.map(\.standardizedFileURL)
    }

    /// File I/O is queued after any synchronous input validation and native
    /// confirmation. Completion, clipboard writes and errors return to MainActor.
    func run(action: ServiceAction, urls: [URL], text: String? = nil) throws {
        guard acceptsNewActions() else { throw AppFailure(message: "Thimlet is preparing to install an update. Try this action after it restarts.") }
        activeActions += 1
        defer { activeActions -= 1 }
        let files = urls.filter(\.isFileURL)
        if [.makeFileExecutable, .updateModifiedDate, .lock, .unlock, .unquarantine].contains(action), !files.isEmpty {
            try Preview.confirm(action.title, files.map(\.path))
        }
        switch action {
        case .copyPath:
            try require(files); try copyText(files.map(\.path).joined(separator: "\n"), action: action)
        case .copyFileURL:
            try require(files); try copyText(files.map(\.absoluteString).joined(separator: "\n"), action: action)
        case .copyFilename:
            try require(files); try copyText(files.map(\.lastPathComponent).joined(separator: "\n"), action: action)
        case .copyMarkdownLink:
            try require(files)
            try copyText(files.map {
                let destination = $0.absoluteString.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
                return "[\(Self.markdownName($0.lastPathComponent))](\(destination))"
            }.joined(separator: "\n"), action: action)
        case .copyFileContents:
            try require(files)
            enqueue(action, operation: { try Self.readText(files) }) { try self.copyText($0, action: action) }
        case .copyMD5Checksum, .copySHA1Checksum, .copySHA256Checksum, .copySHA384Checksum, .copySHA512Checksum, .copyCRC32Checksum:
            try require(files)
            let algorithm: HashAlgorithm
            switch action {
            case .copyMD5Checksum: algorithm = .md5
            case .copySHA1Checksum: algorithm = .sha1
            case .copySHA384Checksum: algorithm = .sha384
            case .copySHA512Checksum: algorithm = .sha512
            case .copyCRC32Checksum: algorithm = .crc32
            default: algorithm = .sha256
            }
            enqueue(action, operation: {
                try files.map { file in
                    let hash = try FileOperations.checksum(of: file, using: algorithm)
                    return files.count == 1 ? hash : "\(hash)  \(file.path)"
                }.joined(separator: "\n")
            }) { try self.copyText($0, action: action) }
        case .airDrop, .email:
            try require(files)
            let name: NSSharingService.Name = action == .airDrop ? .sendViaAirDrop : .composeEmail
            guard let service = NSSharingService(named: name), service.canPerform(withItems: files) else {
                throw AppFailure(message: "\(action.title) is unavailable for these items on this Mac.")
            }
            service.perform(withItems: files)
            report("Opened \(action.title) for \(files.count) item(s).")
        case .runShortcut:
            try require(files); runShortcut(with: files)
        case .scanQRCode:
            try require(files); scanQRCodes(in: files)
        case .openURLs, .copyURLs:
            guard !files.isEmpty || text?.isEmpty == false else { throw AppFailure(message: "Select text or one or more text files.") }
            enqueue(action, operation: {
                let input = try files.isEmpty ? (text ?? "") : Self.readText(files)
                guard input.utf8.count <= Self.textLimit else { throw AppFailure(message: "Selected text exceeds the 32 MB limit.") }
                let links = Self.safeLinks(in: input)
                guard !links.isEmpty else { throw AppFailure(message: "No HTTP, HTTPS, or email URLs were found in the selected text or text files.") }
                return links
            }) { links in
                if action == .copyURLs { try self.copyText(links.map(\.absoluteString).joined(separator: "\n"), action: action) }
                else { try self.openLinks(links) }
            }
        case .makeFileExecutable:
            try require(files)
            enqueueBatch(action) { FileOperations.makeExecutable(files) }
        case .updateModifiedDate:
            try require(files)
            enqueueBatch(action) { FileOperations.updateModifiedDate(files) }
        case .makeSymlink:
            try require(files)
            let destination = try chooseDirectory(title: "Create symbolic links in…", initial: files.first?.deletingLastPathComponent())
            try Preview.confirm(action.title, files.map { $0.path + " → " + destination.path })
            enqueueBatch(action) { FileOperations.makeSymlinks(files, in: destination) }
        case .unquarantine:
            try require(files)
            try confirm("Remove quarantine from \(files.count) selected item(s)?", detail: "Only the selected items' com.apple.quarantine attribute will be removed. Proceed only for files whose source you trust.", button: "Remove Quarantine")
            enqueueBatch(action) { FileOperations.unquarantine(files) }
        case .lock, .unlock:
            try require(files)
            enqueueBatch(action) { FileOperations.setLocked(files, locked: action == .lock) }
        case .openInTerminal:
            try require(files)
            guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
                throw AppFailure(message: "Terminal is not installed on this Mac.")
            }
            let actionTitle = action.title
            enqueue(action, operation: {
                var seen = Set<String>()
                return try files.map { file -> URL in
                    let values = try file.resourceValues(forKeys: [.isDirectoryKey])
                    return values.isDirectory == true ? file : file.deletingLastPathComponent()
                }.filter { seen.insert($0.path).inserted }
            }) { [self] unique in
                let configuration = NSWorkspace.OpenConfiguration()
                NSWorkspace.shared.open(unique, withApplicationAt: terminal, configuration: configuration) { [weak self] _, failure in
                    Task { @MainActor in
                        if let failure { self?.showFailure(failure, title: actionTitle) }
                        else { self?.report("Opened \(unique.count) folder(s) in Terminal.") }
                    }
                }
            }
        case .invertSelectionInFinder:
            try finder.invertSelection(); report("Inverted the selection in Finder.")
        case .toggleHiddenFilesInFinder:
            let state = preferences.currentState(for: .hiddenFiles)
            guard let enabled = state.isEnabled else { throw AppFailure(message: state.unavailableReason ?? "The Finder hidden-file setting could not be read.") }
            try preferences.apply(key: .hiddenFiles, enabled: !enabled)
            report("Hidden files \(!enabled ? "enabled" : "disabled"). Reopen Finder windows if needed.")
        case .newTextFileInFinder:
            let directory = try finder.currentFolder()
            let name = try askName(title: "New Text File", defaultName: "Untitled", directory: directory)
            enqueue(action, operation: { try FileOperations.createFile(named: name, in: directory) }) { created in
                self.finder.reveal([created]); self.report("Created \(created.path)")
            }
        case .newFolderInside:
            try require(files, exactly: 1)
            let name = try askName(title: "New Folder Inside", defaultName: "New Folder", directory: files[0])
            enqueue(action, operation: { try FileOperations.createFolder(named: name, in: files[0]) }) { created in
                self.finder.reveal([created]); self.report("Created \(created.path)")
            }
        case .flattenFolder:
            try require(files)
            planMoves(action, files, nil)
        case .copyFolderTree:
            try require(files)
            enqueue(action, operation: { try files.map { try FileOperations.folderTree(at: $0) }.joined(separator: "\n\n") }) {
                try self.copyText($0, action: action)
            }
        case .combineContentsOfFolders:
            try require(files)
            let destination = try chooseDirectory(title: "Copy combined folder contents to…", initial: files.first?.deletingLastPathComponent())
            enqueue(action, operation: { FileOperations.combine(files, into: destination, preview: true) }) { result in
                guard result.failures.isEmpty else { self.finish(result, action: action); return }
                try self.previewCopy(action, result.completed, destination)
            }
        case .showSymlinkOriginal:
            try require(files)
            enqueue(action, operation: {
                var originals: [URL] = []
                var failures: [FileFailure] = []
                for file in files {
                    do { originals.append(try FileOperations.symlinkOriginal(of: file)) }
                    catch { failures.append(FileFailure(url: file, message: error.localizedDescription)) }
                }
                return BatchOutcome(completed: originals, failures: failures)
            }) { result in
                if !result.completed.isEmpty { self.finder.reveal(result.completed) }
                self.finish(result, action: action)
            }
        case .copyTo, .moveTo:
            try require(files)
            let destination = try chooseDirectory(title: action == .copyTo ? "Copy selected items to…" : "Move selected items to…", initial: files.first?.deletingLastPathComponent())
            if action == .moveTo { planMoves(action, files, destination) }
            else { try previewCopy(action, files, destination) }
        case .areFilesIdentical:
            try require(files, minimum: 2)
            enqueue(action, operation: { try FileOperations.areIdentical(files) }) { identical in
                let message = identical ? "All \(files.count) selected files are identical." : "The selected files are not all identical."
                self.report(message); self.showInfo(message, detail: "Compared file contents byte for byte.")
            }
        case .areFilesIdenticalInteractive:
            let controller = ComparisonWindowController(urls: files) { [weak self] closed in
                self?.comparisonWindows.removeAll { $0 === closed }
            }
            comparisonWindows.append(controller)
            controller.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
            report("Opened interactive file comparison.")
        }
    }

    private func previewCopy(_ action: ServiceAction, _ files: [URL], _ directory: URL) throws {
        try Preview.confirm(action.title, files.map { $0.path + "\n→ " + directory.appendingPathComponent($0.lastPathComponent).path })
        enqueueBatch(action) { FileOperations.copy(files, to: directory) }
    }

    private func planMoves(_ action: ServiceAction, _ files: [URL], _ directory: URL?) {
        enqueue(action, operation: { try FileOperations.planMoves(files, to: directory) }) { plan in
            try Preview.confirm(action.title, plan.map { $0.from.path + "\n→ " + $0.to.path })
            self.enqueue(action, operation: { PlannedMove.execute(plan) }) { result in
                self.moved?(result.reverse)
                self.report("Moved \(result.reverse.count) items. \(result.errors.count) skipped.")
                if !result.errors.isEmpty { _ = Preview.text("Skipped items", result.errors) }
            }
        }
    }

    private func enqueue<Value: Sendable>(_ action: ServiceAction, operation: @escaping @Sendable () throws -> Value, completion: @escaping @MainActor (Value) throws -> Void) {
        let ahead = pendingJobCount
        pendingJobCount += 1
        report(ahead == 0 ? "\(action.title): Working…" : "\(action.title): queued behind \(ahead) job(s).")
        // Only immutable input values and closures enter the queue. In
        // particular, a Services caller's autoreleasing error pointer never does.
        ioQueue.async { [weak self] in
            let result = Result { try operation() }
            Task { @MainActor in
                guard let self else { return }
                self.pendingJobCount -= 1
                self.activeActions += 1
                defer { self.activeActions -= 1 }
                do { try completion(result.get()) }
                catch is ServiceCancelled { self.report("\(action.title) cancelled.") }
                catch { self.showFailure(error, title: action.title) }
            }
        }
    }

    private func enqueueBatch(_ action: ServiceAction, operation: @escaping @Sendable () -> BatchOutcome) {
        enqueue(action, operation: operation) { self.finish($0, action: action) }
    }

    private func openLinks(_ links: [URL]) throws {
        if links.count > 10 { try confirm("Open \(links.count) URLs?", detail: "Each URL will open in its default application.", button: "Open URLs") }
        let failed = links.filter { !NSWorkspace.shared.open($0) }
        report("Opened \(links.count - failed.count) URL(s); \(failed.count) could not be opened.")
        if !failed.isEmpty { throw AppFailure(message: "Could not open:\n" + failed.map(\.absoluteString).joined(separator: "\n")) }
    }

    private func require(_ files: [URL], minimum: Int = 1, exactly: Int? = nil) throws {
        if let exactly, files.count != exactly { throw AppFailure(message: "Select exactly \(exactly) file or folder for this action.") }
        guard files.count >= minimum else { throw AppFailure(message: "Select at least \(minimum) file\(minimum == 1 ? " or folder" : "s") for this action.") }
    }

    private func copyText(_ text: String, action: ServiceAction) throws {
        guard text.utf8.count <= Self.textLimit else { throw AppFailure(message: "Clipboard output exceeds the 32 MB limit.") }
        clipboard.clearContents()
        guard clipboard.setString(text, forType: .string) else { throw AppFailure(message: "macOS could not write the clipboard.") }
        report("\(action.title): copied to the clipboard.")
    }

    private static func markdownName(_ name: String) -> String {
        name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
    }

    nonisolated private static func readText(_ urls: [URL]) throws -> String {
        guard !urls.isEmpty else { throw AppFailure(message: "Select text or one or more text files.") }
        var total = 0
        var contents: [String] = []
        contents.reserveCapacity(urls.count)
        for url in urls {
            guard url.isFileURL, !url.path.contains("\0"), !url.absoluteString.contains("%00") else {
                throw AppFailure(message: "Invalid file path: \(url.path)")
            }
            let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else {
                if errno == ELOOP { throw AppFailure(message: "Text contents require regular files: \(url.path)") }
                throw AppFailure(message: "Could not open file: \(url.path)")
            }
            defer { close(fd) }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
                throw AppFailure(message: "Text contents require regular files: \(url.path)")
            }
            let remaining = textLimit - total
            guard info.st_size >= 0, info.st_size <= off_t(remaining) else {
                throw AppFailure(message: "Selected text contents exceed the 32 MB limit: \(url.path)")
            }
            var data = Data()
            let expected = Int(info.st_size)
            data.reserveCapacity(expected)
            let chunk = UnsafeMutableRawPointer.allocate(byteCount: 64 * 1024, alignment: 16)
            defer { chunk.deallocate() }
            while true {
                let n = Darwin.read(fd, chunk, 64 * 1024)
                if n > 0 {
                    guard data.count + n <= remaining else {
                        throw AppFailure(message: "Selected text contents exceed the 32 MB limit.")
                    }
                    data.append(chunk.assumingMemoryBound(to: UInt8.self), count: n)
                } else if n == 0 {
                    break
                } else if errno == EINTR {
                    continue
                } else {
                    throw AppFailure(message: "Could not read file: \(url.path)")
                }
            }
            total += data.count
            let utf16 = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
            guard let text = String(data: data, encoding: .utf8) ?? (utf16 ? String(data: data, encoding: .utf16) : nil), !text.contains("\0") else {
                throw AppFailure(message: "This is not a supported UTF-8 or UTF-16 text file: \(url.path)")
            }
            contents.append(text)
        }
        return contents.joined(separator: "\n")
    }

    nonisolated static func safeLinks(in text: String) -> [URL] {
        FileOperations.extractURLs(from: text).filter { ["http", "https", "mailto"].contains($0.scheme?.lowercased() ?? "") }
    }

    private func chooseDirectory(title: String, initial: URL?) throws -> URL {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = initial
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { throw ServiceCancelled() }
        return url
    }

    private func askName(title: String, defaultName: String, directory: URL) throws -> String {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "Create in: \(directory.path)\nExisting items will not be replaced."
        let field = NSTextField(string: defaultName)
        field.frame = NSRect(x: 0, y: 0, width: 400, height: 25)
        alert.accessoryView = field
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { throw ServiceCancelled() }
        return field.stringValue
    }

    private func confirm(_ title: String, detail: String, button: String) throws {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { throw ServiceCancelled() }
    }

    private func finish(_ outcome: BatchOutcome, action: ServiceAction) {
        let summary = "\(action.title): \(outcome.completed.count) succeeded; \(outcome.failures.count) failed."
        report(summary)
        if !outcome.failures.isEmpty {
            let details = outcome.failures.prefix(30).map(\.description).joined(separator: "\n")
                + (outcome.failures.count > 30 ? "\n…and \(outcome.failures.count - 30) more failures." : "")
            showInfo(summary, detail: details, warning: true)
        }
    }

    private func showInfo(_ title: String, detail: String, warning: Bool = false) {
        if warning, let errorPresenter { errorPresenter(title, detail); return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = warning ? .warning : .informational
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func showFailure(_ failure: Error, title: String) {
        report("\(title): \(failure.localizedDescription)")
        showInfo(title, detail: failure.localizedDescription, warning: true)
    }

    private func runShortcut(with urls: [URL]) {
        activeActions += 1
        report("Loading available shortcuts…")
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.activeActions -= 1 }
            let command = self.shortcutCommand
            do {
                let listing = try await Task.detached(priority: .userInitiated) {
                    try command(["list"])
                }.value
                let names = listing.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
                guard !names.isEmpty else { throw AppFailure(message: "No shortcuts are available. Create a shortcut in Apple's Shortcuts app first.") }
                NSApp.activate(ignoringOtherApps: true)
                let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 420, height: 28), pullsDown: false)
                picker.addItems(withTitles: names)
                let alert = NSAlert()
                alert.messageText = "Run Shortcut"
                alert.informativeText = "Choose a shortcut to receive \(urls.count) selected item(s). The shortcut controls what happens next."
                alert.accessoryView = picker
                alert.addButton(withTitle: "Run")
                alert.addButton(withTitle: "Cancel")
                guard alert.runModal() == .alertFirstButtonReturn, let name = picker.titleOfSelectedItem else { throw ServiceCancelled() }
                let arguments = ["run", name] + urls.flatMap { ["--input-path", $0.path] }
                self.report("Running shortcut: \(name)…")
                _ = try await Task.detached(priority: .userInitiated) {
                    try command(arguments)
                }.value
                self.report("Shortcut completed: \(name)")
            } catch is ServiceCancelled {
                self.report("Run Shortcut cancelled.")
            } catch { self.showFailure(error, title: "Run Shortcut") }
        }
    }

    /// Process arguments are passed directly. Selected paths and shortcut names
    /// never become shell source, AppleScript source, or executable arguments.
    nonisolated static func command(_ executable: String, arguments: [String]) throws -> String {
        guard !executable.contains("\0"), !arguments.contains(where: { $0.contains("\0") }) else {
            throw AppFailure(message: "Invalid command arguments.")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        var output = Data()
        while true {
            let part = pipe.fileHandleForReading.availableData
            if part.isEmpty { break }
            if output.count + part.count > 4 * 1024 * 1024 {
                process.terminate()
                process.waitUntilExit()
                throw AppFailure(message: "The shortcut command exceeded the 4 MB output limit.")
            }
            output.append(part)
        }
        process.waitUntilExit()
        let text = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw AppFailure(message: text.isEmpty ? "The shortcuts command failed (status \(process.terminationStatus))." : text)
        }
        return text
    }

    private func scanQRCodes(in urls: [URL]) {
        enqueue(.scanQRCode, operation: { Self.detectCodes(in: urls) }) { result in
            guard !result.codes.isEmpty else { throw AppFailure(message: (["No QR codes containing text were detected."] + result.failures).joined(separator: "\n")) }
            try self.copyText(result.codes.joined(separator: "\n"), action: .scanQRCode)
            self.report("Copied \(result.codes.count) QR payload(s); \(result.failures.count) image(s) could not be scanned.")
            if !result.failures.isEmpty { self.showInfo("Some images could not be scanned", detail: result.failures.joined(separator: "\n"), warning: true) }
        }
    }

    nonisolated static func detectCodes(in urls: [URL]) -> (codes: [String], failures: [String]) {
        var codes: [String] = []
        var failures: [String] = []
        var seen = Set<String>()
        let maxImageBytes = 128 * 1024 * 1024
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        for url in urls {
            do {
                guard url.isFileURL, !url.path.contains("\0"), !url.absoluteString.contains("%00") else {
                    throw AppFailure(message: "Invalid file path.")
                }
                let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
                guard fd >= 0 else { throw AppFailure(message: "Not a supported image.") }
                let imageData: Data
                do {
                    defer { close(fd) }
                    var info = stat()
                    guard fstat(fd, &info) == 0,
                          info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
                          info.st_size > 0, info.st_size <= off_t(maxImageBytes) else {
                        throw AppFailure(message: "Not a supported image.")
                    }
                    var data = Data()
                    data.reserveCapacity(Int(info.st_size))
                    let chunk = UnsafeMutableRawPointer.allocate(byteCount: 64 * 1024, alignment: 16)
                    defer { chunk.deallocate() }
                    while true {
                        let n = Darwin.read(fd, chunk, 64 * 1024)
                        if n > 0 {
                            guard data.count + n <= maxImageBytes else {
                                throw AppFailure(message: "Image exceeds the 128 MB limit.")
                            }
                            data.append(chunk.assumingMemoryBound(to: UInt8.self), count: n)
                        } else if n == 0 {
                            break
                        } else if errno == EINTR {
                            continue
                        } else {
                            throw AppFailure(message: "Could not read image.")
                        }
                    }
                    imageData = data
                }
                guard let source = CGImageSourceCreateWithData(imageData as CFData, nil), CGImageSourceGetCount(source) > 0 else {
                    throw AppFailure(message: "Not a supported image.")
                }
                for index in 0..<CGImageSourceGetCount(source) {
                    guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { throw AppFailure(message: "Could not decode image frame \(index + 1).") }
                    try VNImageRequestHandler(cgImage: image).perform([request])
                    for observation in request.results ?? [] {
                        if let payload = observation.payloadStringValue, seen.insert(payload).inserted { codes.append(payload) }
                    }
                }
            } catch { failures.append("\(url.path): \(error.localizedDescription)") }
        }
        return (codes, failures)
    }
}

/// Cancellation is a normal result. The parent menu dispatcher can recognize it
/// and avoid displaying an error alert after a person dismisses a native panel.
struct ServiceCancelled: Error {}
