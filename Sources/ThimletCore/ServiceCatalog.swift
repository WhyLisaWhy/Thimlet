import Foundation

/// Stable identifiers shared by the Services manifest and the application dispatcher.
public enum ServiceAction: String, CaseIterable, Sendable {
    case copyPath, copyFileURL, copyFilename, copyMarkdownLink, copyFileContents
    case copyMD5Checksum, copySHA1Checksum, copySHA256Checksum, copySHA384Checksum, copySHA512Checksum, copyCRC32Checksum
    case airDrop, runShortcut, scanQRCode, email, openURLs, copyURLs
    case makeFileExecutable, updateModifiedDate, makeSymlink, unquarantine, lock, unlock
    case openInTerminal, invertSelectionInFinder, toggleHiddenFilesInFinder, newTextFileInFinder, newFolderInside
    case flattenFolder, copyFolderTree, combineContentsOfFolders, showSymlinkOriginal, copyTo, moveTo
    case areFilesIdentical, areFilesIdenticalInteractive

    public var title: String {
        switch self {
        case .copyPath: return "Copy Path"
        case .copyFileURL: return "Copy File URL"
        case .copyFilename: return "Copy Filename"
        case .copyMarkdownLink: return "Copy Markdown Link"
        case .copyFileContents: return "Copy File Contents"
        case .copyMD5Checksum: return "Copy MD5 Checksum"
        case .copySHA1Checksum: return "Copy SHA-1 Checksum"
        case .copySHA256Checksum: return "Copy SHA-256 Checksum"
        case .copySHA384Checksum: return "Copy SHA-384 Checksum"
        case .copySHA512Checksum: return "Copy SHA-512 Checksum"
        case .copyCRC32Checksum: return "Copy CRC32 Checksum"
        case .airDrop: return "AirDrop"
        case .runShortcut: return "Run Shortcut"
        case .scanQRCode: return "Scan QR Code"
        case .email: return "Email"
        case .openURLs: return "Open URLs"
        case .copyURLs: return "Copy URLs"
        case .makeFileExecutable: return "Make File Executable"
        case .updateModifiedDate: return "Update Modified Date"
        case .makeSymlink: return "Make Symlink"
        case .unquarantine: return "Unquarantine"
        case .lock: return "Lock"
        case .unlock: return "Unlock"
        case .openInTerminal: return "Open in Terminal"
        case .invertSelectionInFinder: return "Invert Selection in Finder"
        case .toggleHiddenFilesInFinder: return "Toggle Hidden Files in Finder"
        case .newTextFileInFinder: return "New Text File in Finder"
        case .newFolderInside: return "New Folder Inside"
        case .flattenFolder: return "Flatten Folder"
        case .copyFolderTree: return "Copy Folder Tree"
        case .combineContentsOfFolders: return "Combine Contents of Folders"
        case .showSymlinkOriginal: return "Show Symlink Original"
        case .copyTo: return "Copy To…"
        case .moveTo: return "Move To…"
        case .areFilesIdentical: return "Are Files Identical?"
        case .areFilesIdenticalInteractive: return "Are Files Identical? (Interactive)"
        }
    }
}
