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
    let screen = CGRect(x: -1701, y: -83, width: 1701, height: 987)
    let thirds = [Snap.firstThird, .middleThird, .lastThird].map { $0.frame(in: screen) }
    try check(thirds[0].maxX == thirds[1].minX && thirds[1].maxX == thirds[2].minX && thirds[2].maxX == 0, "Incorrect thirds")
    for item in Snap.allCases { try check(screen.contains(item.frame(in: screen)), "Window escaped the display") }
    try check(Snap.topLeft.frame(in: screen).maxY == Snap.bottomLeft.frame(in: screen).minY, "Quarter gap")
    print("PASS: preview, rename, occupied destinations, guarded undo, duplicate scan, cancellation, image conversion and window layouts")
}
