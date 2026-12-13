import AppKit
import CoreServices
import Darwin
import ImageIO

final class ScreenshotWatcher {
    private struct Signature: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let seconds: Int
        let nanoseconds: Int
        init(_ info: stat) {
            device = info.st_dev; inode = info.st_ino; size = info.st_size
            seconds = info.st_mtimespec.tv_sec; nanoseconds = info.st_mtimespec.tv_nsec
        }
    }
    private struct Candidate {
        let discovered: Date
        let sequence: UInt64
        var attempts = 0
        var nextAttempt = Date.distantPast
        var signature: Signature?
        var stableSince: Date?
        var confirmedScreenshot = false
        var lastFailure: String?
    }
    private var source: DispatchSourceFileSystemObject?
    private var seen = Set<URL>()
    // Discovery and completion are separate: an initially empty or unindexed
    // capture remains eligible even without another directory notification.
    private var pending: [URL: Candidate] = [:]
    private var generation = UUID()
    private var scheduled: DispatchWorkItem?
    private var retry: DispatchWorkItem?
    private var nextSequence: UInt64 = 0
    private var lastCopiedSequence: UInt64 = 0
    private let retryInterval: TimeInterval = 0.4
    private let retryLifetime: TimeInterval = 12
    private let maximumCandidates = 128
    private let report: (String) -> Void
    private let clipboard: NSPasteboard
    private let invalidated: () -> Void
    init(clipboard: NSPasteboard = .general, invalidated: @escaping () -> Void = {}, report: @escaping (String) -> Void) {
        self.clipboard = clipboard; self.report = report; self.invalidated = invalidated
    }

    static var defaultFolder: URL {
        let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        return custom.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }
    func start(folder: URL) throws {
        stop()
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        seen = Set(urls)
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { throw AppFailure(message: "Cannot watch the screenshots folder. Choose it in Settings and allow folder access.") }
        let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .attrib, .rename, .delete], queue: .main)
        let token = generation
        watcher.setEventHandler { [weak self] in
            guard let self, self.generation == token else { return }
            if self.source?.data.contains(.delete) == true || self.source?.data.contains(.rename) == true {
                self.invalidated(); self.report("The screenshots folder moved. Choose its new location in Settings."); self.stop(); return
            }
            self.scheduled?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.scan(folder: folder, token: token) }
            self.scheduled = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
        }
        watcher.setCancelHandler { close(fd) }
        source = watcher; watcher.resume()
    }
    func stop() {
        generation = UUID(); scheduled?.cancel(); scheduled = nil
        retry?.cancel(); retry = nil
        source?.cancel(); source = nil; seen.removeAll(); pending.removeAll()
        nextSequence = 0; lastCopiedSequence = 0
    }
    private func scan(folder: URL, token: UUID) {
        guard token == generation else { return }
        do {
            let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            let fresh = Set(urls).subtracting(seen); seen = Set(urls)
            // Creation order gives deterministic output when a directory event
            // discovers several captures together. Every decode/copy runs serially.
            let candidates = fresh.filter { ["png", "jpg", "jpeg", "tif", "tiff", "heic"].contains($0.pathExtension.lowercased()) }
                .sorted {
                    let a = (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                    let b = (try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                    return a == b ? $0.lastPathComponent < $1.lastPathComponent : a < b
                }
            for url in candidates.suffix(maximumCandidates) {
                if pending.count >= maximumCandidates {
                    // Retain the newest candidates instead of allowing an
                    // unbounded queue of arbitrary newly downloaded images.
                    if let oldest = pending.min(by: { $0.value.sequence < $1.value.sequence }) { pending.removeValue(forKey: oldest.key) }
                    report("The screenshot check queue filled; an older pending image was skipped.")
                }
                nextSequence &+= 1
                pending[url] = Candidate(discovered: Date(), sequence: nextSequence)
            }
            processPending(token: token)
        } catch { report("Could not read the screenshots folder: \(error.localizedDescription)") }
    }
    private func processPending(token: UUID) {
        guard generation == token else { return }
        let now = Date()
        for url in pending.keys.sorted(by: { pending[$0]!.sequence < pending[$1]!.sequence }) {
            guard var candidate = pending[url] else { continue }
            if candidate.sequence < lastCopiedSequence { pending.removeValue(forKey: url); continue }
            if now.timeIntervalSince(candidate.discovered) >= retryLifetime || candidate.attempts >= 30 {
                pending.removeValue(forKey: url)
                if candidate.confirmedScreenshot { report(candidate.lastFailure ?? "The new screenshot was not ready before the retry deadline. Its saved file was retained.") }
                continue
            }
            guard now >= candidate.nextAttempt else { continue }
            candidate.attempts += 1; candidate.nextAttempt = now.addingTimeInterval(retryInterval)
            var info = stat()
            guard lstat(url.path, &info) == 0 else {
                candidate.lastFailure = "Could not read the new screenshot: \(String(cString: strerror(errno))). Its saved file was retained."
                pending[url] = candidate; continue
            }
            guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else { pending.removeValue(forKey: url); continue }
            candidate.confirmedScreenshot = candidate.confirmedScreenshot || Self.isScreenshot(url)
            let modified = TimeInterval(info.st_mtimespec.tv_sec) + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000
            guard abs(now.timeIntervalSince1970 - modified) < 30 else { pending.removeValue(forKey: url); continue }
            guard info.st_size < 128 * 1024 * 1024 else {
                pending.removeValue(forKey: url)
                if candidate.confirmedScreenshot { report("The new screenshot exceeds the 128 MB clipboard limit. Its saved file was retained.") }
                continue
            }
            guard info.st_size > 0 else { pending[url] = candidate; continue }
            let signature = Signature(info)
            if candidate.signature != signature {
                candidate.signature = signature; candidate.stableSince = now
                pending[url] = candidate; continue
            }
            guard candidate.confirmedScreenshot, let stableSince = candidate.stableSince,
                  now.timeIntervalSince(stableSince) >= 0.3 else { pending[url] = candidate; continue }
            // Force a complete decode now rather than leaving an NSImage lazily
            // backed by a file that may still be being written.
            guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil),
                  CGImageSourceGetStatus(imageSource) == .statusComplete,
                  let decoded = CGImageSourceCreateImageAtIndex(imageSource, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else {
                candidate.lastFailure = "The new screenshot could not be fully decoded before the retry deadline. Its saved file was retained."
                pending[url] = candidate; continue
            }
            var after = stat()
            guard lstat(url.path, &after) == 0, after.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), Signature(after) == signature else {
                candidate.signature = nil; candidate.stableSince = nil
                pending[url] = candidate; continue
            }
            pending.removeValue(forKey: url)
            let image = NSImage(cgImage: decoded, size: .zero)
            clipboard.clearContents()
            if clipboard.writeObjects([image]) {
                lastCopiedSequence = candidate.sequence
                report("Screenshot copied to the clipboard.")
            } else { report("The screenshot could not be copied to the clipboard.") }
        }
        guard !pending.isEmpty, retry == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == token else { return }
            self.retry = nil; self.processPending(token: token)
        }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + retryInterval, execute: work)
    }

    private static func isScreenshot(_ url: URL) -> Bool {
        if MDItemCreate(nil, url.path as CFString).flatMap({ MDItemCopyAttribute($0, "kMDItemIsScreenCapture" as CFString) }) as? Bool == true { return true }
        // Spotlight may index a completed capture later than its file event.
        // Accept only the exact OS screenshot marker, never its filename.
        let name = "com.apple.metadata:kMDItemIsScreenCapture"
        let count = getxattr(url.path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard count > 0, count <= 4096 else { return false }
        var data = Data(count: count)
        let read = data.withUnsafeMutableBytes { getxattr(url.path, name, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
        guard read == count, let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID() else { return false }
        return (value as? Bool) == true
    }
}
