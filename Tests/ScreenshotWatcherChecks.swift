import AppKit
import Darwin

// The isolated test executable links only ScreenshotWatcher.swift and this file.
struct AppFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
private struct ScreenshotCheckFailure: Error, CustomStringConvertible { let description: String }

@MainActor
private func requireScreenshot(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw ScreenshotCheckFailure(description: message) }
}

@MainActor
private func pause(_ seconds: Double) async throws { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

private func pngFixture(red: UInt8, blue: UInt8) throws -> Data {
    guard let representation = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 8, bitsPerPixel: 32),
          let bytes = representation.bitmapData else { throw ScreenshotCheckFailure(description: "Could not allocate fixture pixels") }
    for pixel in 0..<4 {
        bytes[pixel * 4] = red; bytes[pixel * 4 + 1] = 0; bytes[pixel * 4 + 2] = blue; bytes[pixel * 4 + 3] = 255
    }
    guard let png = representation.representation(using: .png, properties: [:]) else { throw ScreenshotCheckFailure(description: "Could not encode PNG fixture") }
    return png
}

private func markScreenshot(_ url: URL) throws {
    let data = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
    let status = data.withUnsafeBytes { setxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
    guard status == 0 else { throw ScreenshotCheckFailure(description: "Could not mark fixture as a screenshot: \(String(cString: strerror(errno)))") }
}

@MainActor
private func withScreenshotFixture(_ body: (URL, NSPasteboard) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PersonalBoost-ScreenshotChecks-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let board = NSPasteboard(name: NSPasteboard.Name("PersonalBoost-ScreenshotChecks-\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    board.clearContents()
    try requireScreenshot(board.setString("fixture sentinel", forType: .string), "Named test pasteboard unavailable; general clipboard was not used")
    try await body(folder, board)
}

@MainActor
private func waitForCopy(_ reports: @escaping () -> [String], timeout: Double = 7) async throws {
    let end = Date().addingTimeInterval(timeout)
    while !reports().contains("Screenshot copied to the clipboard.") {
        guard Date() < end else { throw ScreenshotCheckFailure(description: "A fresh zero-byte screenshot completed with late metadata but was never copied. Reports: \(reports())") }
        try await pause(0.05)
    }
}

@MainActor
func runScreenshotWatcherChecks() async throws {
    try await withScreenshotFixture { folder, board in
        var reports: [String] = []
        let watcher = ScreenshotWatcher(clipboard: board) { reports.append($0) }
        defer { watcher.stop() }
        try watcher.start(folder: folder)
        let screenshot = folder.appendingPathComponent("fresh-zero-then-image.png")
        try Data().write(to: screenshot)
        // The original watcher has already scanned and permanently dropped this
        // zero-byte file before content and screenshot metadata arrive.
        try await pause(1.1)
        try pngFixture(red: 255, blue: 0).write(to: screenshot)
        try await pause(0.7)
        try markScreenshot(screenshot)
        try await waitForCopy({ reports })
        try requireScreenshot(board.canReadObject(forClasses: [NSImage.self], options: nil), "Screenshot copy did not contain a readable image")
        try requireScreenshot(reports.filter { $0 == "Screenshot copied to the clipboard." }.count == 1, "One capture was copied more than once")
    }
    print("PASS: fresh zero-byte screenshot retries until image and late screenshot metadata arrive")

    try await withScreenshotFixture { folder, board in
        var reports: [String] = []
        let watcher = ScreenshotWatcher(clipboard: board) { reports.append($0) }
        defer { watcher.stop() }
        try watcher.start(folder: folder)
        let screenshot = folder.appendingPathComponent("initially-incomplete.png")
        let complete = try pngFixture(red: 255, blue: 0)
        try complete.prefix(16).write(to: screenshot)
        try markScreenshot(screenshot)
        try await pause(1.2)
        try requireScreenshot(board.string(forType: .string) == "fixture sentinel", "An incomplete image was copied before it could be decoded")
        try complete.write(to: screenshot)
        try await waitForCopy({ reports })
        try requireScreenshot(board.canReadObject(forClasses: [NSImage.self], options: nil), "Completed partial PNG did not reach the isolated pasteboard")
    }
    print("PASS: incomplete PNG retries after failed decoding and copies only its completed image")

    try await withScreenshotFixture { folder, board in
        var reports: [String] = []
        let watcher = ScreenshotWatcher(clipboard: board) { reports.append($0) }
        defer { watcher.stop() }
        try watcher.start(folder: folder)
        let earlier = folder.appendingPathComponent("earlier-still-empty.png")
        try Data().write(to: earlier)
        try await pause(0.6)
        let later = folder.appendingPathComponent("later-ready.png")
        try pngFixture(red: 0, blue: 255).write(to: later)
        try markScreenshot(later)
        try await waitForCopy({ reports })
        guard let image = board.readObjects(forClasses: [NSImage.self], options: nil)?.first as? NSImage,
              let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let color = rep.colorAt(x: 0, y: 0)?.usingColorSpace(.deviceRGB) else {
            throw ScreenshotCheckFailure(description: "Could not inspect pixels from the named test pasteboard")
        }
        try requireScreenshot(color.blueComponent > 0.9 && color.redComponent < 0.1, "The newest capture was not the copied image")
        let latestChange = board.changeCount
        try pngFixture(red: 255, blue: 0).write(to: earlier)
        try markScreenshot(earlier)
        try await pause(1.5)
        try requireScreenshot(board.changeCount == latestChange, "An older capture completed late and overwrote the newest screenshot")
    }
    print("PASS: older pending captures cannot overwrite a newer completed capture")

    try await withScreenshotFixture { folder, board in
        let old = folder.appendingPathComponent("already-existing.png")
        try pngFixture(red: 255, blue: 0).write(to: old)
        try markScreenshot(old)
        var reports: [String] = []
        let watcher = ScreenshotWatcher(clipboard: board) { reports.append($0) }
        defer { watcher.stop() }
        let before = board.changeCount
        try watcher.start(folder: folder)
        let unrelated = folder.appendingPathComponent("unrelated.png")
        try pngFixture(red: 0, blue: 255).write(to: unrelated)
        try await pause(2)
        try requireScreenshot(board.changeCount == before && board.string(forType: .string) == "fixture sentinel", "Existing screenshot or unrelated PNG was copied")
        try requireScreenshot(!reports.contains("Screenshot copied to the clipboard."), "Ignored image produced a success report")
    }
    print("PASS: existing screenshots and fresh unrelated PNGs leave the isolated pasteboard unchanged")

    try await withScreenshotFixture { folder, board in
        var reports: [String] = []
        let watcher = ScreenshotWatcher(clipboard: board) { reports.append($0) }
        try watcher.start(folder: folder)
        let screenshot = folder.appendingPathComponent("stopped-pending.png")
        try Data().write(to: screenshot)
        try await pause(1.1)
        watcher.stop()
        let before = board.changeCount
        try pngFixture(red: 255, blue: 0).write(to: screenshot)
        try markScreenshot(screenshot)
        try await pause(1.5)
        try requireScreenshot(board.changeCount == before, "stop() allowed a pending screenshot to alter the clipboard")
        try requireScreenshot(!reports.contains("Screenshot copied to the clipboard."), "Stopped watcher reported a later copy")
    }
    print("PASS: stopping cancels pending screenshot retries")
}

@main struct ScreenshotCheckMain {
    @MainActor static func main() async {
        do { try await runScreenshotWatcherChecks(); print("ALL SCREENSHOT WATCHER CHECKS PASSED") }
        catch { fputs("FAIL: \(error)\n", stderr); exit(1) }
    }
}
