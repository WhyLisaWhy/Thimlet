import Foundation
import ImageIO

func runWorkspaceChecks() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }
    func check(_ value: Bool, _ message: String) throws { if !value { throw ToolError(message) } }
    let a = root.appendingPathComponent("one.txt"), b = root.appendingPathComponent("two.txt")
    let data = Data("sample".utf8)
    try data.write(to: a); try data.write(to: b)
    let plan = try PlannedMove.rename([a,b], prefix: "Note", start: 7)
    try check(plan.map { $0.to.lastPathComponent } == ["Note-007.txt","Note-008.txt"], "Bad numbered names")
    try check(fm.fileExists(atPath: a.path), "Preview wrote files")
    try Data("other".utf8).write(to: plan[1].to)
    let moved = PlannedMove.execute(plan)
    try check(moved.remaining.count == 1 && moved.reverse.count == 1, "Rename collision")
    try check(try Data(contentsOf: plan[1].to) == Data("other".utf8), "Rename overwrote another file")
    try Data("new".utf8).write(to: a)
    try check(PlannedMove.execute(moved.reverse).remaining.count == 1, "Undo overwrote a file")
    try fm.removeItem(at: a)
    try check(PlannedMove.execute(moved.reverse).remaining.isEmpty, "Failed to undo rename")
    let other = root.appendingPathComponent("replaced")
    let replacement = try PlannedMove(a, other)
    try data.write(to: a, options: .atomic)
    try check(PlannedMove.execute([replacement]).remaining.count == 1, "Moved a replaced file")
    let nested = root.appendingPathComponent("sub", isDirectory: true)
    try fm.createDirectory(at: nested, withIntermediateDirectories: false)
    let leaf = nested.appendingPathComponent("nested.txt")
    try data.write(to: leaf)
    let flatten = try FileOperations.planMoves([root], to: nil)
    try check(flatten.count == 1 && flatten[0].from.path == leaf.path, "Incorrect flatten preview")
    let flattened = PlannedMove.execute(flatten)
    try check(flattened.reverse.count == 1 && PlannedMove.execute(flattened.reverse).errors.isEmpty, "Flatten undo")
    try fm.createSymbolicLink(at: root.appendingPathComponent("loop"), withDestinationURL: root)
    let found = try FolderScan.duplicates([root])
    try check(found.groups.count == 1 && found.groups.first?.count == 3 && found.failures.isEmpty, "Incorrect duplicate scan")
    do {
        _ = try FolderScan.duplicates([root]) { throw CancellationError() }
        throw ToolError("Scan ignored cancellation")
    } catch is CancellationError {}
    let png = URL(fileURLWithPath: "assets/branding/Thimlet-icon.png")
    for ext in ["png","jpg"] {
        let target = root.appendingPathComponent("small." + ext)
        try ImageExport.convert(png, to: target, pixels: 64, quality: 0.8)
        let image = CGImageSourceCreateWithURL(target as CFURL, nil)!
        try check(CGImageSourceCreateImageAtIndex(image, 0, nil)?.width == 64, "Bad image size")
        var rejected = false
        do { try ImageExport.convert(png, to: target, pixels: 12, quality: 0.8) } catch { rejected = true }
        try check(rejected, "Image export overwrote an existing file")
    }
    // Security: ImageExport must refuse symlink inputs and symlink outputs.
    let symlinkImg = root.appendingPathComponent("link-source.png")
    try fm.createSymbolicLink(at: symlinkImg, withDestinationURL: png.standardizedFileURL)
    var rejectedSymlinkIn = false
    do { try ImageExport.convert(symlinkImg, to: root.appendingPathComponent("from-link.png"), pixels: 32, quality: 0.8) } catch { rejectedSymlinkIn = true }
    try check(rejectedSymlinkIn, "Image export followed symlink input")
    let symlinkOut = root.appendingPathComponent("link-dest.png")
    try fm.createSymbolicLink(at: symlinkOut, withDestinationURL: root.appendingPathComponent("nonexistent.png"))
    var rejectedSymlinkOut = false
    do { try ImageExport.convert(png, to: symlinkOut, pixels: 32, quality: 0.8) } catch { rejectedSymlinkOut = true }
    try check(rejectedSymlinkOut, "Image export followed symlink output")
    // Performance + correctness: same-size >8KB files with differing prefixes and matching pairs.
    let bigDir = root.appendingPathComponent("big", isDirectory: true)
    try fm.createDirectory(at: bigDir, withIntermediateDirectories: false)
    let bigA = bigDir.appendingPathComponent("a.bin")
    let bigB = bigDir.appendingPathComponent("b.bin")
    let bigC = bigDir.appendingPathComponent("c.bin")
    try Data(repeating: 0x11, count: 16384).write(to: bigA)
    try Data(repeating: 0x11, count: 16384).write(to: bigB)
    try Data(repeating: 0x22, count: 16384).write(to: bigC)
    let bigDupes = try FolderScan.duplicates([bigDir])
    try check(bigDupes.groups.count == 1 && bigDupes.groups[0].count == 2 && bigDupes.failures.isEmpty, "Prefix-filtered duplicate scan failed")
    let crcA = try FileOperations.checksum(of: bigA, using: .crc32)
    let crcB = try FileOperations.checksum(of: bigB, using: .crc32)
    let crcC = try FileOperations.checksum(of: bigC, using: .crc32)
    try check(crcA == crcB, "CRC32 mismatch on identical files")
    try check(crcA != crcC, "CRC32 collision on distinct files")
    // Security/correctness (H1): overlapping selections with intervening siblings
    // whose characters sort before '/' (e.g. '-', ' ', '.') must still be rejected.
    let ovRoot = root.appendingPathComponent("overlap", isDirectory: true)
    let ovDst = root.appendingPathComponent("overlap-dst", isDirectory: true)
    let dirA = ovRoot.appendingPathComponent("A", isDirectory: true)
    let dirAChild = dirA.appendingPathComponent("child.txt")
    let sibHyphen = ovRoot.appendingPathComponent("A-archive")
    let sibSpace = ovRoot.appendingPathComponent("A copy")
    let sibDot = ovRoot.appendingPathComponent("A.bak")
    try fm.createDirectory(at: dirA, withIntermediateDirectories: true)
    try fm.createDirectory(at: ovDst, withIntermediateDirectories: true)
    try Data("x".utf8).write(to: dirAChild)
    try Data("y".utf8).write(to: sibHyphen)
    try Data("z".utf8).write(to: sibSpace)
    try Data("w".utf8).write(to: sibDot)
    for combo in [
        [dirA, sibHyphen, dirAChild],
        [dirAChild, sibHyphen, dirA],
        [dirA, sibSpace, sibDot, dirAChild],
    ] {
        var overlapRejected = false
        do { _ = try FileOperations.planMoves(combo, to: ovDst) } catch { overlapRejected = true }
        try check(overlapRejected, "Failed to reject overlapping selection with intervening sibling")
    }
    let nonOverlap = try FileOperations.planMoves([dirA, sibHyphen, sibSpace, sibDot], to: ovDst)
    try check(nonOverlap.count == 4, "Incorrectly rejected non-overlapping siblings")
    let screen = CGRect(x: -1701, y: -83, width: 1701, height: 987)
    let thirds = [Snap.firstThird, .middleThird, .lastThird].map { $0.frame(in: screen) }
    try check(thirds[0].maxX == thirds[1].minX && thirds[1].maxX == thirds[2].minX && thirds[2].maxX == 0, "Incorrect thirds")
    for item in Snap.allCases { try check(screen.contains(item.frame(in: screen)), "Window escaped the display") }
    try check(Snap.topLeft.frame(in: screen).maxY == Snap.bottomLeft.frame(in: screen).minY, "Quarter gap")
    print("PASS: preview, rename, occupied destinations, guarded undo, duplicate scan, cancellation, image conversion and window layouts")
}
