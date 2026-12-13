import Foundation
import ImageIO
import UniformTypeIdentifiers
import Darwin

public struct ToolError: LocalizedError {
    public let errorDescription: String?
    public init(_ text: String) { errorDescription = text }
}

/// An undo record is valid only for the original item and its original parent.
public struct PlannedMove: Sendable {
    public let from: URL
    public let to: URL
    private let id: Identity
    private let parent: Identity
    private struct Identity: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t
        let birth: Int
        init(_ url: URL) throws {
            var info = stat()
            guard url.isFileURL, !url.path.contains("\0"), !url.absoluteString.contains("%00"),
                  lstat(url.path, &info) == 0 else { throw ToolError("Item unavailable: \(url.path)") }
            device = info.st_dev; inode = info.st_ino
            birth = info.st_birthtimespec.tv_nsec
        }
    }
    public init(_ from: URL, _ to: URL) throws {
        self.from = from; self.to = to
        id = try Identity(from)
        parent = try Identity(to.deletingLastPathComponent())
    }
    public func perform() throws -> PlannedMove {
        let reverseParent = try Identity(from.deletingLastPathComponent())
        guard try Identity(from) == id, try Identity(to.deletingLastPathComponent()) == parent else {
            throw ToolError("Item changed since preview: \(from.path)")
        }
        guard renamex_np(from.path, to.path, UInt32(RENAME_EXCL)) == 0 else {
            throw ToolError("\(to.path): \(String(cString: strerror(errno)))")
        }
        return PlannedMove(from: to, to: from, id: id, parent: reverseParent)
    }
    private init(from: URL, to: URL, id: Identity, parent: Identity) {
        self.from = from; self.to = to; self.id = id; self.parent = parent
    }
    public static func rename(_ files: [URL], prefix: String, start: Int) throws -> [PlannedMove] {
        guard !prefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !prefix.contains("/"), !prefix.contains(":"), !prefix.contains("\0"),
              start >= 0, start <= Int.max - files.count else { throw ToolError("Enter a valid base name and starting number.") }
        return try files.enumerated().map { offset, file in
            let suffix = file.pathExtension.isEmpty ? "" : "." + file.pathExtension
            let leaf = "\(prefix)-\(String(format: "%03ld", start + offset))\(suffix)"
            let target = file.deletingLastPathComponent().appendingPathComponent(leaf)
            var info = stat()
            guard leaf.utf8.count <= 255, lstat(target.path, &info) != 0, errno == ENOENT else {
                throw ToolError("Name unavailable: \(leaf)")
            }
            return try PlannedMove(file, target)
        }
    }
}

public enum FolderScan {
    public static func duplicates(_ roots: [URL], cancel: () throws -> Void = {}) throws -> ComparisonOutcome {
        var sizes: [Int: [URL]] = [:], failures = [FileFailure]()
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .isPackageKey]
        var seen = Set<String>()
        for root in roots {
            let values = try root.resourceValues(forKeys: keys)
            guard values.isPackage != true, values.isSymbolicLink != true,
                  let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                    options: [.skipsPackageDescendants, .skipsHiddenFiles], errorHandler: { url, error in
                        failures.append(.init(url: url, message: error.localizedDescription)); return true
                    }) else { throw ToolError("Choose an ordinary readable folder.") }
            for case let url as URL in walker {
                try cancel()
                do {
                    let values = try url.resourceValues(forKeys: keys)
                    if values.isRegularFile == true, values.isSymbolicLink != true,
                       let size = values.fileSize, seen.insert(url.standardizedFileURL.path).inserted {
                        sizes[size, default: []].append(url)
                    }
                } catch { failures.append(.init(url: url, message: error.localizedDescription)) }
            }
        }
        var groups = [[URL]]()
        for size in sizes.keys.sorted(by: >) {
            let urls = sizes[size]!
            guard urls.count > 1 else { continue }
            let result = try FileOperations.identicalGroups(in: urls, checkCancellation: cancel)
            groups += result.groups.filter { $0.count > 1 }
            failures += result.failures
        }
        return ComparisonOutcome(groups: groups, failures: failures)
    }
}

public enum ImageExport {
    public static func convert(_ source: URL, to output: URL, pixels: Int, quality: Double) throws {
        let formats: [String: UTType] = ["png": .png, "jpg": .jpeg, "heic": .heic]
        guard let type = formats[output.pathExtension.lowercased()],
              (1...8192).contains(pixels), (0...1).contains(quality),
              let input = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(input, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary),
              let buffer = CFDataCreateMutable(nil, 0),
              let encoder = CGImageDestinationCreateWithData(buffer, type.identifier as CFString, 1, nil)
        else { throw ToolError("Unsupported image or export settings.") }
        CGImageDestinationAddImage(encoder, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(encoder) else { throw ToolError("Could not encode this format.") }
        try (buffer as Data).write(to: output, options: .withoutOverwriting)
    }
}

public enum Snap: String, CaseIterable, Sendable {
    case left, right, firstThird, middleThird, lastThird, topLeft, topRight, bottomLeft, bottomRight, restore
    public var title: String {
        switch self {
        case .left: return "Left half"
        case .right: return "Right half"
        case .firstThird: return "Left third"
        case .middleThird: return "Middle third"
        case .lastThird: return "Right third"
        case .topLeft: return "Upper left"
        case .topRight: return "Upper right"
        case .bottomLeft: return "Lower left"
        case .bottomRight: return "Lower right"
        case .restore: return "Restore window"
        }
    }
    public func frame(in area: CGRect) -> CGRect {
        if self == .restore { return area }
        let thirds = [.firstThird, .middleThird, .lastThird] as [Snap]
        let column = thirds.firstIndex(of: self) ?? ([.right, .topRight, .bottomRight].contains(self) ? 1 : 0)
        let width = area.width / (thirds.contains(self) ? 3 : 2)
        let height = [.topLeft, .topRight, .bottomLeft, .bottomRight].contains(self) ? area.height / 2 : area.height
        let x = area.minX + (CGFloat(column) * width).rounded()
        let right = area.minX + (CGFloat(column + 1) * width).rounded()
        let y = [.bottomLeft, .bottomRight].contains(self) ? area.midY.rounded() : area.minY
        return CGRect(x: x, y: y, width: right - x, height: y == area.minY ? height.rounded() : area.maxY - y)
    }
}

extension PlannedMove {
    public static func execute(_ moves: [PlannedMove]) -> (reverse: [PlannedMove], remaining: [PlannedMove], errors: [String]) {
        var reverse = [PlannedMove](), remaining = [PlannedMove](), errors = [String]()
        for move in moves {
            do { reverse.append(try move.perform()) }
            catch { errors.append(error.localizedDescription); remaining.append(move) }
        }
        return (Array(reverse.reversed()), remaining, errors)
    }
}
