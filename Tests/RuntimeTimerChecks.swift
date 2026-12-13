import AppKit

@main struct RuntimeTimerChecks {
    @MainActor static func main() {
        _ = NSApplication.shared
        let board = NSPasteboard(name: .init("Thimlet-RuntimeTimerChecks-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        var now: TimeInterval = 0
        let runtime = BackgroundRuntime(features: { [.clearClipboard, .fillWindows] }, report: { _ in },
            createFinderFile: {}, pausedForConflict: {}, trusted: { false }, clipboard: board, uptime: { now })
        defer { runtime.stop() }
        do {
            for mode in [RunLoop.Mode.modalPanel, .eventTracking] {
                runtime.stop()
                now = 0
                board.clearContents()
                guard board.setString("disposable clipboard fixture", forType: .string) else { throw AppFailure(message: "Could not seed isolated pasteboard") }
                try runtime.start(screenshotFolder: FileManager.default.temporaryDirectory)
                guard runtime.blocked[.fillWindows] == .accessibility, runtime.cachedFeatures == [.clearClipboard] else {
                    throw AppFailure(message: "Blocked window control affected the clipboard")
                }
                now = 55
                runtime.refreshPermissions()
                now = 61
                let deadline = Date().addingTimeInterval(0.9)
                // Exercise the actual timer in the modes used by native modal
                // panels and menus, without opening UI or touching the user clipboard.
                while Date() < deadline && board.string(forType: .string) != nil {
                    _ = RunLoop.main.run(mode: mode, before: Date().addingTimeInterval(0.02))
                }
                guard board.string(forType: .string) == nil else { throw AppFailure(message: "Clipboard did not expire in \(mode.rawValue)") }
            }
            print("PASS: real runtime timer clears an isolated clipboard in modal-panel and event-tracking run-loop modes")
        } catch {
            fputs("FAIL: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
