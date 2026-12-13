import AppKit
import ThimletCore

struct AppFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class FinderBridge {
    private func execute(_ source: String) throws -> NSAppleEventDescriptor {
        guard let script = NSAppleScript(source: source) else { throw AppFailure(message: "Could not prepare the Finder action.") }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error { throw AppFailure(message: error[NSAppleScript.errorMessage] as? String ?? "Finder did not allow the action. Check Automation access for Thimlet.") }
        return result
    }
    func currentFolder() throws -> URL {
        let result = try execute("""
        tell application "Finder"
            if (count of Finder windows) > 0 then
                return POSIX path of (target of front Finder window as alias)
            else
                return POSIX path of (path to desktop folder)
            end if
        end tell
        """)
        guard let path = result.stringValue, path.hasPrefix("/") else { throw AppFailure(message: "Finder did not return a folder.") }
        return URL(fileURLWithPath: path, isDirectory: true)
    }
    func selectedURLs() throws -> [URL] {
        let result = try execute("""
        tell application "Finder"
            set paths to {}
            repeat with entry in (selection as alias list)
                set end of paths to POSIX path of entry
            end repeat
            return paths
        end tell
        """)
        guard result.numberOfItems > 0 else { return [] }
        return (1...result.numberOfItems).compactMap { result.atIndex($0)?.stringValue }.map { URL(fileURLWithPath: $0) }
    }
    func select(_ urls: [URL]) throws {
        for url in urls where !url.isFileURL || url.path.contains("\0") {
            throw AppFailure(message: "Invalid file path for Finder selection.")
        }
        let paths = urls.map { "(POSIX file \(AppleScriptLiteral.quote($0.path)) as alias)" }.joined(separator: ", ")
        _ = try execute("tell application \"Finder\" to set selection to {\(paths)}")
    }
    func invertSelection() throws {
        _ = try execute("""
        tell application "Finder"
            if (count of Finder windows) > 0 then
                set currentFolder to target of front Finder window
            else
                set currentFolder to desktop
            end if
            set oldSelection to selection as alias list
            set newSelection to {}
            repeat with entry in every item of currentFolder
                if (entry as alias) is not in oldSelection then set end of newSelection to entry
            end repeat
            set selection to newSelection
        end tell
        """)
    }
    func reveal(_ urls: [URL]) { NSWorkspace.shared.activateFileViewerSelecting(urls) }
}
