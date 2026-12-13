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
        let birthSec: Int
        let birthNsec: Int
        init(_ url: URL) throws {
            var info = stat()
            guard url.isFileURL, !url.path.contains("\0"), !url.absoluteString.contains("%00"),
                  lstat(url.path, &info) == 0 else { throw ToolError("Item unavailable: \(url.path)") }
            device = info.st_dev; inode = info.st_ino
            birthSec = info.st_birthtimespec.tv_sec
            birthNsec = info.st_birthtimespec.tv_nsec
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
        var prefixBuf = [UInt8](repeating: 0, count: 4096)
        for size in sizes.keys.sorted(by: >) {
            let urls = sizes[size]!
            guard urls.count > 1 else { continue }
            let candidates: [[URL]]
            if size > 8192 {
                // Fast 4 KiB head-prefix filter avoids full-file hashing of
                // same-size non-duplicates. Uses exact-read loop + fstat validation.
                var byPrefix: [Data: [URL]] = [:]
                for url in urls {
                    try cancel()
                    let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
                    guard fd >= 0 else {
                        failures.append(.init(url: url, message: "Open file: \(String(cString: strerror(errno)))"))
                        continue
                    }
                    var info = stat()
                    guard fstat(fd, &info) == 0,
                          info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
                          info.st_size == off_t(size) else {
                        close(fd)
                        failures.append(.init(url: url, message: "File changed or is not a regular file."))
                        continue
                    }
                    var received = 0
                    var readErr: Int32 = 0
                    prefixBuf.withUnsafeMutableBytes { buf in
                        let base = buf.baseAddress!
                        while received < buf.count {
                            let n = Darwin.read(fd, base.advanced(by: received), buf.count - received)
                            if n > 0 { received += n }
                            else if n == 0 { break }
                            else if errno == EINTR { continue }
                            else { readErr = errno; break }
                        }
                    }
                    close(fd)
                    guard readErr == 0, received == prefixBuf.count else {
                        let msg = readErr != 0 ? "Read file: \(String(cString: strerror(readErr)))" : "File changed while reading."
                        failures.append(.init(url: url, message: msg))
                        continue
                    }
                    let key = Data(prefixBuf)
                    byPrefix[key, default: []].append(url)
                }
                candidates = byPrefix.values.filter { $0.count > 1 }
            } else {
                candidates = [urls]
            }
            for bucket in candidates {
                let result = try FileOperations.identicalGroups(in: bucket, checkCancellation: cancel)
                groups += result.groups.filter { $0.count > 1 }
                failures += result.failures
            }
        }
        return ComparisonOutcome(groups: groups, failures: failures)
    }
}

public enum ImageExport {
    private static let formats: [String: UTType] = ["png": .png, "jpg": .jpeg, "heic": .heic]
    private static let maxInputBytes = 256 * 1024 * 1024

    public static func convert(_ source: URL, to output: URL, pixels: Int, quality: Double) throws {
        guard source.isFileURL, output.isFileURL,
              !source.path.contains("\0"), !source.absoluteString.contains("%00"),
              !output.path.contains("\0"), !output.absoluteString.contains("%00") else {
            throw ToolError("Invalid file path.")
        }
        guard let type = formats[output.pathExtension.lowercased()],
              (1...8192).contains(pixels), (0...1).contains(quality) else {
            throw ToolError("Unsupported image or export settings.")
        }
        // Fail fast if destination already exists before doing decode/encode work.
        var existing = stat()
        if lstat(output.path, &existing) == 0 {
            throw ToolError("Destination already exists: \(output.lastPathComponent)")
        }
        guard errno == ENOENT else {
            throw ToolError("Destination unavailable: \(String(cString: strerror(errno)))")
        }

        // Read bounded bytes directly from the validated O_NOFOLLOW descriptor
        // so ImageIO never reopens the pathname (eliminates TOCTOU symlink race).
        let inFD = open(source.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard inFD >= 0 else { throw ToolError("Could not open source image: \(String(cString: strerror(errno)))") }
        let inputData: Data
        do {
            defer { close(inFD) }
            var inInfo = stat()
            guard fstat(inFD, &inInfo) == 0,
                  inInfo.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
                  inInfo.st_size > 0, inInfo.st_size <= off_t(maxInputBytes) else {
                throw ToolError("Unsupported image or export settings.")
            }
            var data = Data()
            data.reserveCapacity(Int(inInfo.st_size))
            let chunk = UnsafeMutableRawPointer.allocate(byteCount: 64 * 1024, alignment: 16)
            defer { chunk.deallocate() }
            while true {
                let n = Darwin.read(inFD, chunk, 64 * 1024)
                if n > 0 {
                    guard data.count + n <= maxInputBytes else {
                        throw ToolError("Source image exceeds the 256 MB limit.")
                    }
                    data.append(chunk.assumingMemoryBound(to: UInt8.self), count: n)
                } else if n == 0 {
                    break
                } else if errno == EINTR {
                    continue
                } else {
                    throw ToolError("Could not read source image: \(String(cString: strerror(errno)))")
                }
            }
            inputData = data
        }

        guard let input = CGImageSourceCreateWithData(inputData as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(input, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary),
              let buffer = CFDataCreateMutable(nil, 0),
              let encoder = CGImageDestinationCreateWithData(buffer, type.identifier as CFString, 1, nil)
        else { throw ToolError("Unsupported image or export settings.") }
        CGImageDestinationAddImage(encoder, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(encoder) else { throw ToolError("Could not encode this format.") }
        let data = buffer as Data

        // Write to a uniquely named private temp file on the destination volume,
        // close exactly once, then atomically publish via RENAME_EXCL so cleanup
        // can never unlink a concurrent replacement at output.path.
        let tempURL = output.deletingLastPathComponent().appendingPathComponent(".Thimlet-export-\(UUID().uuidString)")
        let outFD = open(tempURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        guard outFD >= 0 else { throw ToolError("Destination unavailable: \(String(cString: strerror(errno)))") }
        var fdClosed = false
        var published = false
        defer {
            if !fdClosed { _ = close(outFD) }
            if !published { _ = unlink(tempURL.path) }
        }
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var written = 0
            while written < raw.count {
                let n = Darwin.write(outFD, base.advanced(by: written), raw.count - written)
                if n > 0 { written += n }
                else if n < 0 && errno == EINTR { continue }
                else { throw ToolError("Write failed: \(String(cString: strerror(errno)))") }
            }
        }
        _ = fchmod(outFD, mode_t(0o644))
        fdClosed = true
        guard close(outFD) == 0 else { throw ToolError("Close failed: \(String(cString: strerror(errno)))") }
        guard renamex_np(tempURL.path, output.path, UInt32(RENAME_EXCL)) == 0 else {
            throw ToolError("Destination unavailable: \(String(cString: strerror(errno)))")
        }
        published = true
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
        let column: CGFloat
        let columns: CGFloat
        let isHalfHeight: Bool
        let isBottom: Bool
        switch self {
        case .restore: return area
        case .left: column = 0; columns = 2; isHalfHeight = false; isBottom = false
        case .right: column = 1; columns = 2; isHalfHeight = false; isBottom = false
        case .firstThird: column = 0; columns = 3; isHalfHeight = false; isBottom = false
        case .middleThird: column = 1; columns = 3; isHalfHeight = false; isBottom = false
        case .lastThird: column = 2; columns = 3; isHalfHeight = false; isBottom = false
        case .topLeft: column = 0; columns = 2; isHalfHeight = true; isBottom = false
        case .topRight: column = 1; columns = 2; isHalfHeight = true; isBottom = false
        case .bottomLeft: column = 0; columns = 2; isHalfHeight = true; isBottom = true
        case .bottomRight: column = 1; columns = 2; isHalfHeight = true; isBottom = true
        }
        let width = area.width / columns
        let height = isHalfHeight ? area.height / 2 : area.height
        let x = area.minX + (column * width).rounded()
        let right = area.minX + ((column + 1) * width).rounded()
        let y = isBottom ? area.midY.rounded() : area.minY
        return CGRect(x: x, y: y, width: right - x, height: isBottom ? area.maxY - y : height.rounded())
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
