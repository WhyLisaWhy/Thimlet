import Foundation
import CryptoKit
import Darwin
import zlib

public struct FileFailure: CustomStringConvertible, Sendable {
    public let url: URL
    public let message: String
    public init(url: URL, message: String) { self.url = url; self.message = message }
    public var description: String { "\(url.path): \(message)" }
}

public struct BatchOutcome: Sendable {
    public var completed: [URL] = []
    public var failures: [FileFailure] = []
    public init(completed: [URL] = [], failures: [FileFailure] = []) { self.completed = completed; self.failures = failures }
}

public struct ComparisonOutcome: Sendable {
    /// Includes singletons, so a distinct file is never silently omitted.
    public var groups: [[URL]]
    public var failures: [FileFailure]
    public init(groups: [[URL]], failures: [FileFailure]) { self.groups = groups; self.failures = failures }
}

public enum HashAlgorithm: String, CaseIterable, Sendable { case md5, sha1, sha256, sha384, sha512, crc32 }

private struct FileOperationError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Selected-item operations. No operation silently replaces an existing destination.
public enum FileOperations {
    private static let manager = FileManager.default
    private static let chunkSize = 256 * 1024

    public static func createFile(named name: String, in directory: URL) throws -> URL {
        try validateLeaf(name)
        try requireDirectory(directory)
        let destination = directory.appendingPathComponent(name)
        let descriptor = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o666))
        guard descriptor >= 0 else { throw posixError("Create file") }
        guard close(descriptor) == 0 else { throw posixError("Close new file") }
        return destination
    }

    public static func createFolder(named name: String, in directory: URL) throws -> URL {
        try validateLeaf(name)
        try requireDirectory(directory)
        let destination = directory.appendingPathComponent(name, isDirectory: true)
        guard mkdir(destination.path, mode_t(0o777)) == 0 else { throw posixError("Create folder") }
        return destination
    }

    public static func copy(_ sources: [URL], to directory: URL) -> BatchOutcome {
        transfer(sources, to: directory, moving: false)
    }

    public static func move(_ sources: [URL], to directory: URL) -> BatchOutcome {
        transfer(sources, to: directory, moving: true)
    }

    public static func makeSymlinks(_ sources: [URL], in directory: URL) -> BatchOutcome {
        batch(sources) { source in
            try requireDirectory(directory)
            _ = try metadata(source)
            let destination = directory.appendingPathComponent(source.lastPathComponent)
            guard symlink(source.standardizedFileURL.path, destination.path) == 0 else { throw posixError("Create symlink") }
            return destination
        }
    }

    public static func checksum(of url: URL, using algorithm: HashAlgorithm) throws -> String {
        switch algorithm {
        case .md5: return try digest(Insecure.MD5.self, url)
        case .sha1: return try digest(Insecure.SHA1.self, url)
        case .sha256: return try digest(SHA256.self, url)
        case .sha384: return try digest(SHA384.self, url)
        case .sha512: return try digest(SHA512.self, url)
        case .crc32:
            var crc: uLong = zlib.crc32(0, nil, 0)
            try readChunks(url) { buffer in
                guard let base = buffer.baseAddress?.assumingMemoryBound(to: Bytef.self) else { return }
                crc = zlib.crc32(crc, base, uInt(buffer.count))
            }
            return String(format: "%08x", UInt32(truncatingIfNeeded: crc))
        }
    }

    public static func areIdentical(_ urls: [URL]) throws -> Bool {
        guard urls.count >= 2 else { throw FileOperationError(message: "Select at least two regular files to compare.") }
        // Validate every input even when an earlier comparison already differs.
        for url in urls { let descriptor = try openRegular(url); close(descriptor) }
        for url in urls.dropFirst() { if try !equalFiles(urls[0], url) { return false } }
        return true
    }

    public static func identicalGroups(in urls: [URL]) -> ComparisonOutcome {
        do { return try identicalGroups(in: urls, checkCancellation: {}) }
        catch { return ComparisonOutcome(groups: [], failures: urls.map { failure($0, error) }) }
    }

    /// The cancellation callback should throw CancellationError to stop without a partial report.
    public static func identicalGroups(in urls: [URL], checkCancellation: () throws -> Void) throws -> ComparisonOutcome {
        try checkCancellation()
        var result = ComparisonOutcome(groups: [], failures: [])
        if urls.count >= 2 {
            var sizeBuckets: [off_t: [URL]] = [:]
            var sizeOrder: [off_t] = []
            for url in urls {
                do {
                    let fd = try openRegular(url)
                    var info = stat()
                    let ok = fstat(fd, &info) == 0
                    close(fd)
                    guard ok else { throw posixError("Read file attributes") }
                    if sizeBuckets[info.st_size] == nil { sizeOrder.append(info.st_size) }
                    sizeBuckets[info.st_size, default: []].append(url)
                } catch is CancellationError { throw CancellationError() }
                catch { result.failures.append(failure(url, error)) }
            }
            for size in sizeOrder {
                guard let bucket = sizeBuckets[size] else { continue }
                if bucket.count == 1 {
                    result.groups.append(bucket)
                    continue
                }
                var digests: [String: [Int]] = [:]
                for url in bucket {
                    try checkCancellation()
                    do {
                        let hash = try digest(SHA256.self, url, checkCancellation: checkCancellation)
                        var matchingGroup: Int?
                        for index in digests[hash, default: []] {
                            if try equalFiles(result.groups[index][0], url, checkCancellation: checkCancellation) { matchingGroup = index; break }
                        }
                        if let index = matchingGroup { result.groups[index].append(url) }
                        else {
                            digests[hash, default: []].append(result.groups.count)
                            result.groups.append([url])
                        }
                    } catch is CancellationError { throw CancellationError() }
                    catch { result.failures.append(failure(url, error)) }
                }
            }
            try checkCancellation()
            return result
        }
        var digests: [String: [Int]] = [:]
        for url in urls {
            try checkCancellation()
            do {
                let hash = try digest(SHA256.self, url, checkCancellation: checkCancellation)
                var matchingGroup: Int?
                for index in digests[hash, default: []] {
                    if try equalFiles(result.groups[index][0], url, checkCancellation: checkCancellation) { matchingGroup = index; break }
                }
                if let index = matchingGroup { result.groups[index].append(url) }
                else {
                    digests[hash, default: []].append(result.groups.count)
                    result.groups.append([url])
                }
            } catch is CancellationError { throw CancellationError() }
            catch { result.failures.append(failure(url, error)) }
        }
        try checkCancellation()
        return result
    }

    public static func folderTree(at root: URL) throws -> String {
        try requireDirectory(root, allowSymlink: false)
        var lines = [root.lastPathComponent + "/"]
        var visited = Set<String>()
        func walk(_ directory: URL, _ depth: Int) throws {
            let info = try metadata(directory)
            let identity = "\(info.st_dev):\(info.st_ino)"
            guard visited.insert(identity).inserted else { return }
            for child in try children(directory) {
                let info = try metadata(child)
                let prefix = String(repeating: "    ", count: depth)
                if isSymlink(info) {
                    lines.append(prefix + child.lastPathComponent + " -> " + (try manager.destinationOfSymbolicLink(atPath: child.path)))
                } else if isDirectory(info) {
                    lines.append(prefix + child.lastPathComponent + "/")
                    try walk(child, depth + 1)
                } else { lines.append(prefix + child.lastPathComponent) }
            }
        }
        try walk(root, 1)
        return lines.joined(separator: "\n")
    }

    private static func flattenInputs(_ root: URL) throws -> [URL] {
        try requireDirectory(root, allowSymlink: false)
        guard try !isPackage(root) else { throw FileOperationError(message: "Select an ordinary folder, not an app or document package.") }
        var nestedFiles: [URL] = []
        func collect(_ directory: URL, nested: Bool) throws {
            for child in try children(directory) {
                let info = try metadata(child)
                let package = try isDirectory(info) && !isSymlink(info) && isPackage(child)
                if isDirectory(info) && !isSymlink(info) && !package { try collect(child, nested: true) }
                else if nested {
                    guard isRegular(info) || isSymlink(info) || package else { throw FileOperationError(message: "Special files cannot be flattened: \(child.path)") }
                    nestedFiles.append(child)
                }
            }
        }
        try collect(root, nested: false)
        return nestedFiles
    }

    /// Validate before showing the plan. Execute only items that were previewed.
    public static func planMoves(_ files: [URL], to directory: URL?) throws -> [PlannedMove] {
        guard overlappingSelections(files).isEmpty else { throw FileOperationError(message: "Choose non-overlapping items.") }
        if let directory {
            try requireDirectory(directory)
            return try files.map { source in
                if isDirectory(try metadata(source)) && contains(canonical(source), canonical(directory)) {
                    throw FileOperationError(message: "A folder cannot move inside itself.")
                }
                return try PlannedMove(source, directory.appendingPathComponent(source.lastPathComponent))
            }
        }
        return try files.flatMap { root in
            try flattenInputs(root).map { try PlannedMove($0, root.appendingPathComponent($0.lastPathComponent)) }
        }
    }

    /// Moves nested files, symbolic links and intact packages to the selected root. Empty
    /// folders are deliberately retained. Conflicting items remain at their source.
    public static func flatten(_ roots: [URL]) -> BatchOutcome {
        var result = BatchOutcome()
        let overlaps = overlappingSelections(roots)
        for (index, root) in roots.enumerated() {
            do {
                guard !overlaps.contains(index) else { throw FileOperationError(message: "Overlapping selected folders are not flattened together.") }
                let nestedFiles = try flattenInputs(root)
                for source in nestedFiles {
                    do {
                        let destination = root.appendingPathComponent(source.lastPathComponent)
                        try moveExclusive(source, destination)
                        result.completed.append(destination)
                    } catch { result.failures.append(failure(source, error)) }
                }
            } catch { result.failures.append(failure(root, error)) }
        }
        return result
    }

    /// Copies direct contents into an existing destination, keeping all sources.
    /// Existing subfolders are conflicts, never implicitly merged or overwritten.
    public static func combine(_ roots: [URL], into directory: URL, preview: Bool = false) -> BatchOutcome {
        var result = BatchOutcome()
        let overlaps = overlappingSelections(roots)
        var inputs: [[URL]] = []
        for (index, root) in roots.enumerated() {
            do {
                guard !overlaps.contains(index) else { throw FileOperationError(message: "Overlapping selected folders cannot be combined together.") }
                try requireDirectory(root, allowSymlink: false)
                try requireDirectory(directory)
                let sourcePath = canonical(root)
                let targetPath = canonical(directory)
                guard !contains(sourcePath, targetPath), !contains(targetPath, sourcePath) else {
                    throw FileOperationError(message: "The destination must be separate from every source folder.")
                }
                inputs.append(try children(root))
            } catch { result.failures.append(failure(root, error)) }
        }
        guard result.failures.isEmpty else { return result }
        if preview { return BatchOutcome(completed: inputs.flatMap { $0 }) }
        for items in inputs {
            let outcome = copy(items, to: directory)
            result.completed += outcome.completed
            result.failures += outcome.failures
        }
        return result
    }

    public static func updateModifiedDate(_ urls: [URL], to date: Date = Date()) -> BatchOutcome {
        batch(urls) { url in
            let descriptor = try openItem(url)
            defer { close(descriptor) }
            var info = stat()
            guard fstat(descriptor, &info) == 0 else { throw posixError("Read attributes") }
            let timestamp = date.timeIntervalSince1970
            guard timestamp.isFinite, timestamp >= Double(Int.min), timestamp < Double(Int.max) else {
                throw FileOperationError(message: "The modification date is outside the supported range.")
            }
            let seconds = floor(timestamp)
            var times = [info.st_atimespec, timespec(tv_sec: Int(seconds), tv_nsec: Int((timestamp - seconds) * 1_000_000_000))]
            guard futimens(descriptor, &times) == 0 else { throw posixError("Update modified date") }
            return url
        }
    }

    /// Adds owner execute permission while preserving all unrelated mode bits.
    public static func makeExecutable(_ urls: [URL]) -> BatchOutcome {
        batch(urls) { url in
            let descriptor = try openRegular(url)
            defer { close(descriptor) }
            var info = stat()
            guard fstat(descriptor, &info) == 0 else { throw posixError("Read permissions") }
            guard fchmod(descriptor, info.st_mode | mode_t(S_IXUSR)) == 0 else { throw posixError("Make executable") }
            return url
        }
    }

    public static func setLocked(_ urls: [URL], locked: Bool) -> BatchOutcome {
        batch(urls) { url in
            let descriptor = try openItem(url)
            defer { close(descriptor) }
            var info = stat()
            guard fstat(descriptor, &info) == 0 else { throw posixError("Read lock flags") }
            let flags = locked ? info.st_flags | UInt32(UF_IMMUTABLE) : info.st_flags & ~UInt32(UF_IMMUTABLE)
            guard fchflags(descriptor, flags) == 0 else { throw posixError(locked ? "Lock" : "Unlock") }
            return url
        }
    }

    /// Removes only this attribute from each selected item; no recursive traversal.
    public static func unquarantine(_ urls: [URL]) -> BatchOutcome {
        batch(urls) { url in
            _ = try metadata(url)
            guard removexattr(url.path, "com.apple.quarantine", XATTR_NOFOLLOW) == 0 || errno == ENOATTR else { throw posixError("Remove quarantine") }
            return url
        }
    }

    private static let linkDetector: NSDataDetector? = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    public static func extractURLs(from text: String) -> [URL] {
        guard let detector = linkDetector else { return [] }
        var seen = Set<String>()
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let url = match.url, url.scheme != nil, seen.insert(url.absoluteString).inserted else { return nil }
            return url
        }
    }

    public static func symlinkOriginal(of url: URL) throws -> URL {
        guard isSymlink(try metadata(url)) else { throw FileOperationError(message: "The selected item is not a symbolic link.") }
        var current = url.standardizedFileURL
        var seen = Set<String>()
        for _ in 0..<128 {
            guard seen.insert(current.path).inserted else { throw FileOperationError(message: "The symbolic link contains a cycle.") }
            let info = try metadata(current)
            guard isSymlink(info) else { return current }
            let destination = try manager.destinationOfSymbolicLink(atPath: current.path)
            current = (destination.hasPrefix("/") ? URL(fileURLWithPath: destination) : current.deletingLastPathComponent().appendingPathComponent(destination)).standardizedFileURL
        }
        throw FileOperationError(message: "The symbolic link chain is too deep.")
    }

    private static func transfer(_ sources: [URL], to directory: URL, moving: Bool) -> BatchOutcome {
        let overlaps = overlappingSelections(sources)
        var result = BatchOutcome()
        for (index, source) in sources.enumerated() {
            do {
                guard !overlaps.contains(index) else { throw FileOperationError(message: "Overlapping source selections cannot be processed together.") }
                try requireDirectory(directory)
                let info = try metadata(source)
                let destination = directory.appendingPathComponent(source.lastPathComponent)
                guard canonicalEntry(source) != canonicalEntry(destination) else { throw FileOperationError(message: "Source and destination are the same item.") }
                if isDirectory(info) && contains(canonical(source), canonical(directory)) {
                    throw FileOperationError(message: "A folder cannot be copied or moved inside itself.")
                }
                if moving { try moveExclusive(source, destination) }
                else { try copyExclusive(source, destination) }
                result.completed.append(destination)
            } catch { result.failures.append(failure(source, error)) }
        }
        return result
    }

    private static func copyExclusive(_ source: URL, _ destination: URL) throws {
        var existing = stat()
        if lstat(destination.path, &existing) == 0 { throw FileOperationError(message: "The destination already exists; it was not changed.") }
        guard errno == ENOENT else { throw posixError("Check destination") }
        // COPYFILE_EXCL alone still permits merging an existing directory. Build
        // in a newly reserved private container, then atomically publish the whole
        // item with RENAME_EXCL, which also closes the concurrent-creation race.
        let container = destination.deletingLastPathComponent().appendingPathComponent(".Thimlet-copy-\(UUID().uuidString)", isDirectory: true)
        guard mkdir(container.path, mode_t(0o700)) == 0 else { throw posixError("Reserve copy staging folder") }
        defer { try? manager.removeItem(at: container) }
        let staged = container.appendingPathComponent("item")
        let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_EXCL | COPYFILE_NOFOLLOW)
        guard copyfile(source.path, staged.path, nil, flags) == 0 else {
            throw posixError("Copy (source preserved; any incomplete staging copy is at \(container.path))")
        }
        guard renamex_np(staged.path, destination.path, UInt32(RENAME_EXCL)) == 0 else { throw posixError("Publish copy without replacing existing items") }
    }

    private static func moveExclusive(_ source: URL, _ destination: URL) throws {
        guard renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EXDEV { throw FileOperationError(message: "Moving across volumes is not supported safely. Copy the item, verify it, then remove the original manually.") }
            throw posixError("Move")
        }
    }

    private static func pathComponents(_ path: String) -> [Substring] {
        path.split(separator: "/", omittingEmptySubsequences: true)
    }

    private static func isComponentAncestor(_ ancestor: [Substring], of candidate: [Substring]) -> Bool {
        guard ancestor.count <= candidate.count else { return false }
        for i in ancestor.indices where ancestor[i] != candidate[i] { return false }
        return true
    }

    private static func overlappingSelections(_ urls: [URL]) -> Set<Int> {
        guard urls.count >= 2 else { return [] }
        // Sort by path-component arrays so every directory immediately precedes
        // all of its descendants without intervening siblings like "/A-archive".
        let entries: [(index: Int, components: [Substring], isDir: Bool)] = urls.enumerated().map { index, url in
            let components = pathComponents(canonicalEntry(url))
            let isDir = (try? metadata(url)).map(isDirectory) == true
            return (index, components, isDir)
        }.sorted { lhs, rhs in
            lhs.components.lexicographicallyPrecedes(rhs.components)
        }

        var rejected = Set<Int>()
        // Each active directory ancestor tracks whether any descendant matched it,
        // propagating upward on pop in O(1) amortized time (strict O(N log N) overall).
        var ancestors: [(index: Int, components: [Substring], hasOverlap: Bool)] = []
        func popAncestor() {
            let top = ancestors.removeLast()
            if top.hasOverlap {
                rejected.insert(top.index)
                if !ancestors.isEmpty { ancestors[ancestors.count - 1].hasOverlap = true }
            }
        }
        for i in entries.indices {
            let current = entries[i]
            if i > 0 && entries[i - 1].components == current.components {
                rejected.insert(entries[i - 1].index)
                rejected.insert(current.index)
            }
            while let last = ancestors.last, !isComponentAncestor(last.components, of: current.components) {
                popAncestor()
            }
            if !ancestors.isEmpty {
                rejected.insert(current.index)
                ancestors[ancestors.count - 1].hasOverlap = true
            }
            if current.isDir {
                ancestors.append((current.index, current.components, false))
            }
        }
        while !ancestors.isEmpty { popAncestor() }
        return rejected
    }

    private static func validateLeaf(_ name: String) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name != ".", name != "..", !name.contains("/"), !name.contains(":"), !name.contains("\0") else {
            throw FileOperationError(message: "Enter one file or folder name without path separators, a colon, or traversal components.")
        }
    }

    private static func metadata(_ url: URL) throws -> stat {
        guard url.isFileURL else { throw FileOperationError(message: "Only local file URLs are supported.") }
        // POSIX paths are NUL-terminated. Older Foundation versions can preserve
        // an embedded NUL, so reject it before any C-string filesystem call.
        guard !url.path.contains("\0"), !url.absoluteString.contains("%00") else {
            throw FileOperationError(message: "File paths cannot contain a NUL character.")
        }
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw posixError("Read item") }
        return info
    }
    private static func requireDirectory(_ url: URL, allowSymlink: Bool = true) throws {
        let info = try metadata(url)
        if allowSymlink, isSymlink(info) {
            var target = stat()
            guard stat(url.path, &target) == 0, isDirectory(target) else { throw FileOperationError(message: "The destination is not an accessible folder.") }
        } else {
            guard isDirectory(info) else { throw FileOperationError(message: "Select a real folder.") }
        }
    }
    private static func isDirectory(_ info: stat) -> Bool { info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) }
    private static let knownPackages: Set<String> = [
        "app", "bundle", "framework", "plugin", "kext", "rtfd", "pages", "numbers",
        "key", "photoslibrary", "photolibrary", "xcodeproj", "xcworkspace", "playground"
    ]
    private static func isPackage(_ url: URL) throws -> Bool {
        // Recognize common package formats even without Launch Services registration
        // (for example, on a fresh Mac without the creating application).
        return try knownPackages.contains(url.pathExtension.lowercased()) || url.resourceValues(forKeys: [.isPackageKey]).isPackage == true
    }
    private static func isSymlink(_ info: stat) -> Bool { info.st_mode & mode_t(S_IFMT) == mode_t(S_IFLNK) }
    private static func isRegular(_ info: stat) -> Bool { info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) }
    private static func canonical(_ url: URL) -> String { url.standardizedFileURL.resolvingSymlinksInPath().path }
    private static func canonicalEntry(_ url: URL) -> String {
        url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().appendingPathComponent(url.lastPathComponent).path
    }
    private static func contains(_ ancestor: String, _ candidate: String) -> Bool {
        ancestor == candidate || candidate.hasPrefix(ancestor == "/" ? "/" : ancestor + "/")
    }
    private static func children(_ directory: URL) throws -> [URL] {
        // Preserve the selected parent's URL spelling in success/failure reports.
        // Foundation's URL enumerator can substitute /private/var for /var.
        try manager.contentsOfDirectory(atPath: directory.path).sorted().map { directory.appendingPathComponent($0) }
    }
    private static func batch(_ urls: [URL], operation: (URL) throws -> URL) -> BatchOutcome {
        var outcome = BatchOutcome()
        for url in urls {
            do { outcome.completed.append(try operation(url)) }
            catch { outcome.failures.append(failure(url, error)) }
        }
        return outcome
    }
    private static func failure(_ url: URL, _ error: Error) -> FileFailure { FileFailure(url: url, message: error.localizedDescription) }
    private static func posixError(_ operation: String) -> Error {
        let code = errno
        return FileOperationError(message: "\(operation): \(String(cString: strerror(code))) (\(code)).")
    }
    private static func openItem(_ url: URL) throws -> Int32 {
        _ = try metadata(url)
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw posixError("Open selected item") }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { close(descriptor); throw posixError("Read opened item") }
        guard isRegular(info) || isDirectory(info) else { close(descriptor); throw FileOperationError(message: "Only regular files and real folders are supported for this operation.") }
        return descriptor
    }
    private static func openRegular(_ url: URL) throws -> Int32 {
        let descriptor = try openItem(url)
        var info = stat()
        guard fstat(descriptor, &info) == 0, isRegular(info) else {
            close(descriptor)
            throw FileOperationError(message: "Select a regular file; folders and symbolic links are not read.")
        }
        return descriptor
    }
    private static func unchanged(_ before: stat, _ descriptor: Int32) throws {
        var after = stat()
        guard fstat(descriptor, &after) == 0 else { throw posixError("Recheck file") }
        guard before.st_size == after.st_size,
              before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec, before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec,
              before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec, before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec else {
            throw FileOperationError(message: "The file changed while it was being read. Try again when it is no longer being edited.")
        }
    }
    private static func readChunks(_ url: URL, checkCancellation: () throws -> Void = {}, consume: (UnsafeRawBufferPointer) throws -> Void) throws {
        let descriptor = try openRegular(url)
        defer { close(descriptor) }
        var before = stat()
        guard fstat(descriptor, &before) == 0 else { throw posixError("Read file attributes") }
        _ = fcntl(descriptor, F_RDAHEAD, 1)
        if before.st_size > 4 * 1024 * 1024 { _ = fcntl(descriptor, F_NOCACHE, 1) }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: chunkSize, alignment: 64)
        defer { buffer.deallocate() }
        while true {
            try checkCancellation()
            var received = 0
            while received < chunkSize {
                let n = Darwin.read(descriptor, buffer.advanced(by: received), chunkSize - received)
                if n > 0 { received += n }
                else if n == 0 { break }
                else if errno == EINTR { continue }
                else { throw posixError("Read file") }
            }
            if received == 0 { break }
            try consume(UnsafeRawBufferPointer(start: buffer, count: received))
        }
        try unchanged(before, descriptor)
    }
    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)
    private static func digest<H: HashFunction>(_ type: H.Type, _ url: URL, checkCancellation: () throws -> Void = {}) throws -> String {
        var hasher = H()
        try readChunks(url, checkCancellation: checkCancellation) { hasher.update(bufferPointer: $0) }
        let finalized = hasher.finalize()
        var out = [UInt8]()
        out.reserveCapacity(H.Digest.byteCount * 2)
        for byte in finalized {
            out.append(hexDigits[Int(byte >> 4)])
            out.append(hexDigits[Int(byte & 0x0f)])
        }
        return String(decoding: out, as: UTF8.self)
    }
    private static func readExact(_ descriptor: Int32, into buffer: UnsafeMutableRawPointer, maxCount: Int) throws -> Int {
        var total = 0
        while total < maxCount {
            let n = Darwin.read(descriptor, buffer.advanced(by: total), maxCount - total)
            if n > 0 { total += n }
            else if n == 0 { break }
            else if errno == EINTR { continue }
            else { throw posixError("Read comparison file") }
        }
        return total
    }
    private static func equalFiles(_ a: URL, _ b: URL, checkCancellation: () throws -> Void = {}) throws -> Bool {
        let aDescriptor = try openRegular(a)
        defer { close(aDescriptor) }
        let bDescriptor = try openRegular(b)
        defer { close(bDescriptor) }
        var aInfo = stat(), bInfo = stat()
        guard fstat(aDescriptor, &aInfo) == 0, fstat(bDescriptor, &bInfo) == 0 else { throw posixError("Read comparison attributes") }
        var same = aInfo.st_size == bInfo.st_size
        if same && aInfo.st_size > 0 {
            _ = fcntl(aDescriptor, F_RDAHEAD, 1)
            _ = fcntl(bDescriptor, F_RDAHEAD, 1)
            if aInfo.st_size > 4 * 1024 * 1024 {
                _ = fcntl(aDescriptor, F_NOCACHE, 1)
                _ = fcntl(bDescriptor, F_NOCACHE, 1)
            }
            let leftBuf = UnsafeMutableRawPointer.allocate(byteCount: chunkSize, alignment: 64)
            let rightBuf = UnsafeMutableRawPointer.allocate(byteCount: chunkSize, alignment: 64)
            defer { leftBuf.deallocate(); rightBuf.deallocate() }
            while true {
                try checkCancellation()
                let leftCount = try readExact(aDescriptor, into: leftBuf, maxCount: chunkSize)
                let rightCount = try readExact(bDescriptor, into: rightBuf, maxCount: chunkSize)
                if leftCount != rightCount || (leftCount > 0 && memcmp(leftBuf, rightBuf, leftCount) != 0) {
                    same = false; break
                }
                if leftCount == 0 { break }
            }
        }
        try unchanged(aInfo, aDescriptor)
        try unchanged(bInfo, bDescriptor)
        return same
    }
}
