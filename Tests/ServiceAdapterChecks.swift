import AppKit
import CoreImage
import PersonalBoostCore

private struct AdapterCheckFailure: Error, CustomStringConvertible {
    let description: String
}

@MainActor
func runServiceAdapterChecks() async throws {
    func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw AdapterCheckFailure(description: message) }
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("PersonalBoost-ServiceChecks-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("A [test] ü.txt")
    try Data("hello".utf8).write(to: file)

    // A real AppKit workspace must retain and lay out the comparison report.
    // A view created without a text container silently discards its string.
    _ = NSApplication.shared
    let comparison = ComparisonWindowController(urls: [file]) { _ in }
    func textViews(in view: NSView) -> [NSTextView] {
        (view as? NSTextView).map { [$0] } ?? view.subviews.flatMap { textViews(in: $0) }
    }
    guard let content = comparison.window?.contentView, let output = textViews(in: content).first else {
        throw AdapterCheckFailure(description: "Comparison workspace has no report view")
    }
    try expect(output.textStorage != nil && output.layoutManager != nil && output.textContainer != nil,
               "Comparison report has no text system, leaving the results blank")
    try expect(output.string.contains(file.path), "Comparison workspace discarded its initial selected-file report")
    let comparisonDeadline = Date().addingTimeInterval(5)
    while !output.string.contains("DISTINCT FILES") && Date() < comparisonDeadline {
        try await Task.sleep(nanoseconds: 5_000_000)
    }
    try expect(output.string.contains("DISTINCT FILES") && output.string.contains(file.path),
               "Comparison workspace did not display its completed report")
    comparison.close()
    print("PASS: native comparison workspace retains and renders its selected-file and completed reports")

    // This pasteboard is separate from the person's general clipboard.
    let board = NSPasteboard(name: NSPasteboard.Name("PersonalBoost-ServiceChecks-\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    var reportedErrors: [(String, String)] = []
    var reports: [String] = []
    var provider: ServicesProvider!
    var reportedCounts: [Int] = []
    var errorCounts: [Int] = []
    var errorBusyStates: [Bool] = []
    var lifecycleFailures: [String] = []
    var acceptsActions = true
    provider = ServicesProvider(finder: FinderBridge(), preferences: SystemPreferences(), report: { reports.append($0); reportedCounts.append(provider.pendingJobCount) }, clipboard: board, errorPresenter: { reportedErrors.append(($0, $1)); errorCounts.append(provider.pendingJobCount); errorBusyStates.append(provider.hasActiveWork) }, acceptsNewActions: { acceptsActions })
    board.clearContents(); board.setString("preserve during update", forType: .string)
    acceptsActions = false
    do {
        try provider.run(action: .copyFilename, urls: [file])
        throw AdapterCheckFailure(description: "A new Service started during update installation")
    } catch is AppFailure { }
    try expect(board.string(forType: .string) == "preserve during update" && !provider.hasActiveWork, "Blocked Service changed the clipboard or queued work")
    acceptsActions = true
    func waitForJobs() async throws {
        let deadline = Date().addingTimeInterval(15)
        while provider.pendingJobCount > 0 {
            guard Date() < deadline else { throw AdapterCheckFailure(description: "Queued Service did not complete before the deadline") }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }
    let outputChecks: [(ServiceAction, String)] = [
        (.copyPath, file.path),
        (.copyFileURL, file.absoluteString),
        (.copyFilename, "A [test] ü.txt"),
        (.copyMarkdownLink, "[A \\[test\\] ü.txt](\(file.absoluteString))"),
        (.copyFileContents, "hello"),
        (.copyMD5Checksum, "5d41402abc4b2a76b9719d911017c592"),
        (.copySHA1Checksum, "aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d"),
        (.copySHA256Checksum, "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"),
        (.copySHA384Checksum, "59e1748777448c69de6b800d7a33bbfb9ff1b463e44354c3553bcdb9c666fa90125a3c79f90397bdf5f6a13de828684f"),
        (.copySHA512Checksum, "9b71d224bd62f3785d96d46ad3ea3d73319bfbc2890caadae2dff72519673ca72323c3d99ba5c11d7c7acc6e14b8c5da0c4663475c2e5c3adef46f73bcdec043"),
        (.copyCRC32Checksum, "3610a686")
    ]
    for (action, expected) in outputChecks {
        try provider.run(action: action, urls: [file])
        try await waitForJobs()
        try expect(reportedCounts.last == 0, "Final report observed stale pending count: \(reportedCounts)")
        try expect(board.string(forType: .string) == expected, "Incorrect clipboard result for \(action.rawValue)")
    }
    try provider.run(action: .copyURLs, urls: [], text: "https://example.com/a and https://example.com/a javascript:alert(1) file:///tmp/secret")
    try await waitForJobs()
    try expect(board.string(forType: .string) == "https://example.com/a", "URL extraction did not deduplicate/filter schemes")
    try expect(ServicesProvider.safeLinks(in: "ftp://example.com file:///tmp/a javascript:alert(1)").isEmpty, "Unsafe URL scheme passed the filter")
    let linksFile = directory.appendingPathComponent("links.txt")
    try Data("https://example.com/inside-file".utf8).write(to: linksFile)
    try provider.run(action: .copyURLs, urls: [linksFile], text: linksFile.absoluteString)
    try await waitForJobs()
    try expect(board.string(forType: .string) == "https://example.com/inside-file", "File pasteboard text displaced the selected file's URL contents")

    board.clearContents()
    try expect(board.writeObjects([file as NSURL]), "Could not prepare the test file pasteboard")
    try expect(ServicesProvider.fileURLs(from: board) == [file.standardizedFileURL], "Modern file URL pasteboard was not decoded")
    var dispatchError: NSString?
    provider.perform(board, userData: ServiceAction.copyFilename.rawValue, error: &dispatchError)
    try expect(dispatchError == nil && board.string(forType: .string) == file.lastPathComponent, "Registered Services entry point did not dispatch copyFilename")
    board.clearContents()
    board.setPropertyList([file.path, file.path], forType: NSPasteboard.PasteboardType("NSFilenamesPboardType"))
    try expect(ServicesProvider.fileURLs(from: board) == [file.standardizedFileURL], "Legacy filename list was not decoded/deduplicated")
    board.clearContents()
    board.setString(file.path, forType: .string)
    try expect(ServicesProvider.fileURLs(from: board).isEmpty, "Plain clipboard text became an unrelated file selection")

    var receivedError: NSString?
    provider.perform(board, userData: "not-a-service", error: &receivedError)
    try expect(receivedError != nil, "Unknown service identifier did not report an error")
    do {
        try provider.run(action: .copyPath, urls: [])
        throw AdapterCheckFailure(description: "Empty file selection was accepted")
    } catch is AppFailure {}
    board.clearContents()
    board.setString("untouched", forType: .string)
    try provider.run(action: .copyFileContents, urls: [directory])
    try await waitForJobs()
    try expect(errorCounts.last == 0, "Error callback observed stale pending count")
    if errorBusyStates.last != true { lifecycleFailures.append("Queued completion became idle before its error presenter returned") }
    try expect(reportedErrors.count == 1 && reportedErrors[0].1.contains("regular files"), "Directory text-read failure was not presented asynchronously")
    try expect(board.string(forType: .string) == "untouched", "Failed content read changed the clipboard")
    let oversized = directory.appendingPathComponent("too-large.txt")
    FileManager.default.createFile(atPath: oversized.path, contents: Data())
    let handle = try FileHandle(forWritingTo: oversized)
    try handle.truncate(atOffset: 32 * 1024 * 1024 + 1)
    try handle.close()
    try provider.run(action: .copyFileContents, urls: [oversized])
    try await waitForJobs()
    try expect(reportedErrors.count == 2 && reportedErrors[1].1.contains("32 MB"), "Oversized text-read failure was not presented asynchronously")
    try expect(board.string(forType: .string) == "untouched", "Oversized content changed the clipboard")
    try provider.run(action: .copySHA256Checksum, urls: [directory])
    try await waitForJobs()
    try expect(reportedErrors.count == 3, "Invalid hash input failure was not presented asynchronously")
    try expect(board.string(forType: .string) == "untouched", "Failed hash changed the clipboard")

    // A real streaming 64 MB hash leaves MainActor available for another
    // command and an independently scheduled heartbeat before it completes.
    let largeFile = directory.appendingPathComponent("large-hash-fixture.bin")
    FileManager.default.createFile(atPath: largeFile.path, contents: Data())
    let writer = try FileHandle(forWritingTo: largeFile)
    let chunk = Data(repeating: 0xA5, count: 1024 * 1024)
    for _ in 0..<64 { try writer.write(contentsOf: chunk) }
    try writer.close()
    try provider.run(action: .copySHA256Checksum, urls: [largeFile])
    try expect(provider.pendingJobCount == 1, "Large checksum blocked instead of returning a queued job")
    try provider.run(action: .copyFilename, urls: [file])
    try expect(board.string(forType: .string) == file.lastPathComponent, "MainActor could not execute another command during a checksum")
    let heartbeat = Task { @MainActor in provider.pendingJobCount > 0 }
    let responsiveDuringJob = await heartbeat.value
    try expect(responsiveDuringJob, "MainActor heartbeat did not execute while the checksum was pending")
    try await waitForJobs()
    try expect(board.string(forType: .string) == "1c5386005b9cc63833a7cac9ee928040d05d4128b81715d893f2e2fb2a3391b7", "Asynchronous streaming checksum did not finish with the correct result")
    try expect(reports.contains(where: { $0.contains("Working…") }), "Queued jobs did not report that work was in progress")

    let context = CIContext()
    var qrFiles: [URL] = []
    let payloads = ["PersonalBoost fixture one", "https://example.com/fixture-two"]
    for (index, payload) in payloads.enumerated() {
        guard let filter = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(payload.utf8)]),
              let image = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let cgImage = context.createCGImage(image, from: image.extent),
              let png = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]) else {
            throw AdapterCheckFailure(description: "Could not create QR test fixture")
        }
        let qrFile = directory.appendingPathComponent("qr-\(index).png")
        try png.write(to: qrFile)
        qrFiles.append(qrFile)
    }
    let detected = ServicesProvider.detectCodes(in: qrFiles + [file])
    try expect(Set(detected.codes) == Set(payloads), "Vision did not return all QR payloads")
    try expect(detected.failures.count == 1, "QR scan did not report unsupported input")
    board.clearContents()
    try provider.run(action: .scanQRCode, urls: qrFiles)
    if !provider.hasActiveWork { lifecycleFailures.append("QR scan vanished from the update restart gate while still running") }
    for _ in 0..<500 {
        if board.string(forType: .string) == payloads.joined(separator: "\n") { break }
        try await Task.sleep(nanoseconds: 20_000_000)
    }
    try expect(board.string(forType: .string) == payloads.joined(separator: "\n"), "Scan QR Code service did not copy all detected payloads")
    try expect(!provider.hasActiveWork && reportedCounts.last == 0, "QR completion left stale active work")

    // Isolate the external Shortcuts command: the controlled listing blocks on
    // real thread synchronization, then exercises its real error/completion path.
    let entered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
    var shortcutFinished = false
    var shortcutBusyAtCompletion = false
    var shortcutProvider: ServicesProvider!
    shortcutProvider = ServicesProvider(finder: FinderBridge(), preferences: SystemPreferences(), report: { _ in }, clipboard: board, errorPresenter: { _, _ in
        shortcutBusyAtCompletion = shortcutProvider.hasActiveWork; shortcutFinished = true
    }, shortcutCommand: { arguments in
        guard arguments == ["list"] else { throw AdapterCheckFailure(description: "Unexpected shortcut execution") }
        entered.signal()
        guard release.wait(timeout: .now() + 5) == .success else { throw AdapterCheckFailure(description: "Shortcut barrier timed out") }
        return ""
    })
    try shortcutProvider.run(action: .runShortcut, urls: [file])
    if !shortcutProvider.hasActiveWork { lifecycleFailures.append("Shortcut loading vanished from the restart gate") }
    let started = await withCheckedContinuation { continuation in
        DispatchQueue.global().async { continuation.resume(returning: entered.wait(timeout: .now() + 5) == .success) }
    }
    try expect(started, "Shortcut command did not reach the controlled external boundary")
    if !shortcutProvider.hasActiveWork { lifecycleFailures.append("Detached Shortcut command was reported idle") }
    release.signal()
    for _ in 0..<500 {
        if shortcutFinished { break }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    try expect(shortcutFinished && !shortcutProvider.hasActiveWork, "Shortcut completion failed to release active work")
    if !shortcutBusyAtCompletion { lifecycleFailures.append("Shortcut completion presenter was reported idle") }
    try expect(lifecycleFailures.isEmpty, lifecycleFailures.joined(separator: "; "))
    print("PASS: 11 clipboard/hash routes, safe URL extraction, modern/legacy pasteboards, invalid action/input, asynchronous directory/hash/32 MB failures, responsive MainActor during a 64 MB hash, and multiple QR payloads with read errors")
}

#if SERVICE_ADAPTER_CHECKS
@main struct ServiceAdapterCheckMain {
    @MainActor static func main() async {
        do {
            try await runServiceAdapterChecks()
            print("ALL SERVICE ADAPTER CHECKS PASSED")
        } catch {
            fputs("FAIL: \(error)\n", stderr)
            exit(1)
        }
    }
}
#endif
