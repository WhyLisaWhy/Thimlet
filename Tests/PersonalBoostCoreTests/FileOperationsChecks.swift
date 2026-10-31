import Foundation
import Darwin

private struct FileCheckError: Error, CustomStringConvertible { let description: String }
private func requireFile(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw FileCheckError(description: message) }
}
private func checkEqual<T: Equatable>(_ actual: @autoclosure () throws -> T, _ expected: @autoclosure () throws -> T, _ message: String = "") throws {
    let a = try actual(), b = try expected()
    try requireFile(a == b, "Expected \(b), got \(a). \(message)")
}
private func checkEqual(_ actual: Double, _ expected: Double, accuracy: Double) throws {
    try requireFile(abs(actual - expected) <= accuracy, "Expected \(expected), got \(actual)")
}
private func checkTrue(_ actual: @autoclosure () throws -> Bool, _ message: String = "") throws {
    try requireFile(try actual(), "Expected true. \(message)")
}
private func checkFalse(_ actual: @autoclosure () throws -> Bool, _ message: String = "") throws {
    try requireFile(try !actual(), "Expected false. \(message)")
}
private func checkLessThan<T: Comparable>(_ actual: T, _ expected: T) throws { try requireFile(actual < expected, "Expected \(actual) < \(expected)") }
private func checkGreaterThan<T: Comparable>(_ actual: T, _ expected: T) throws { try requireFile(actual > expected, "Expected \(actual) > \(expected)") }
private func checkThrows<T>(_ actual: @autoclosure () throws -> T, _ message: String = "") throws {
    var threw = false
    do { _ = try actual() } catch { threw = true }
    try requireFile(threw, "Expected error. \(message)")
}

public func runFileOperationChecks() throws {
    let checks = FileOperationsChecks()
    try checks.setUpWithError()
    do { try checks.testCreationRejectsInvalidLeafNamesAndExistingItems(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testCreationRejectsInvalidLeafNamesAndExistingItems: \(error)") }
    try checks.setUpWithError()
    do { try checks.testCreationRefusesDanglingSymlinkCollision(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testCreationRefusesDanglingSymlinkCollision: \(error)") }
    try checks.setUpWithError()
    do { try checks.testCopyAndMovePreserveConflictingSourcesAndReportPartialFailure(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testCopyAndMovePreserveConflictingSourcesAndReportPartialFailure: \(error)") }
    try checks.setUpWithError()
    do { try checks.testBatchRefusesSelfTargetsAndOverlappingDirectorySelections(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testBatchRefusesSelfTargetsAndOverlappingDirectorySelections: \(error)") }
    try checks.setUpWithError()
    do { try checks.testResolvedDestinationCannotBypassOverlapGuard(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testResolvedDestinationCannotBypassOverlapGuard: \(error)") }
    try checks.setUpWithError()
    do { try checks.testDuplicateNamesNeverOverwriteEarlierCopy(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testDuplicateNamesNeverOverwriteEarlierCopy: \(error)") }
    try checks.setUpWithError()
    do { try checks.testCopyPreservesSymlinkRatherThanFollowingLoop(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testCopyPreservesSymlinkRatherThanFollowingLoop: \(error)") }
    try checks.setUpWithError()
    do { try checks.testSymlinkCreationRefusesCollisionAndResolvesOriginal(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testSymlinkCreationRefusesCollisionAndResolvesOriginal: \(error)") }
    try checks.setUpWithError()
    do { try checks.testHashAlgorithmsMatchIndependentKnownVectors(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testHashAlgorithmsMatchIndependentKnownVectors: \(error)") }
    try checks.setUpWithError()
    do { try checks.testStreamingEqualityFindsDifferenceBeyondFirstChunkAndGroupsWithoutDroppingFailures(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testStreamingEqualityFindsDifferenceBeyondFirstChunkAndGroupsWithoutDroppingFailures: \(error)") }
    try checks.setUpWithError()
    do { try checks.testFolderTreeDoesNotTraverseSymlinksOrCycles(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testFolderTreeDoesNotTraverseSymlinksOrCycles: \(error)") }
    try checks.setUpWithError()
    do { try checks.testFlattenMovesOnlyNestedItemsAndPreservesCollisions(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testFlattenMovesOnlyNestedItemsAndPreservesCollisions: \(error)") }
    try checks.setUpWithError()
    do { try checks.testFlattenDoesNotTraverseDirectorySymlink(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testFlattenDoesNotTraverseDirectorySymlink: \(error)") }
    try checks.setUpWithError()
    do { try checks.testCombineCopiesDirectContentsAndKeepsAllSources(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testCombineCopiesDirectContentsAndKeepsAllSources: \(error)") }
    try checks.setUpWithError()
    do { try checks.testAttributeChangesPreserveUnrelatedModeBitsAndReportMissingPaths(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testAttributeChangesPreserveUnrelatedModeBitsAndReportMissingPaths: \(error)") }
    try checks.setUpWithError()
    do { try checks.testLockUnlockAndExactUnquarantine(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testLockUnlockAndExactUnquarantine: \(error)") }
    try checks.setUpWithError()
    do { try checks.testAttributeChangesDoNotFollowSymlinks(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testAttributeChangesDoNotFollowSymlinks: \(error)") }
    try checks.setUpWithError()
    do { try checks.testExtractURLsRetainsOrderAndDeduplicates(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testExtractURLsRetainsOrderAndDeduplicates: \(error)") }
    try checks.setUpWithError()
    do { try checks.testFolderCopyRefusesExistingDirectoryWithoutMerging(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testFolderCopyRefusesExistingDirectoryWithoutMerging: \(error)") }
    try checks.setUpWithError()
    do { try checks.testConcurrentCreationHasExactlyOneWinner(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testConcurrentCreationHasExactlyOneWinner: \(error)") }
    try checks.setUpWithError()
    do { try checks.testEmptyFilesAndSymlinkCycles(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testEmptyFilesAndSymlinkCycles: \(error)") }
    try checks.setUpWithError()
    do { try checks.testUnrepresentableDatesReturnFailureWithoutTrapping(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testUnrepresentableDatesReturnFailureWithoutTrapping: \(error)") }
    try checks.setUpWithError()
    do { try checks.testSymlinkResolutionHonorsDirectoryLinksBeforeParentComponents(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testSymlinkResolutionHonorsDirectoryLinksBeforeParentComponents: \(error)") }
    try checks.setUpWithError()
    do { try checks.testEmbeddedNulPathCannotMutatePrefixFile(); try checks.tearDownWithError() }
    catch { try? checks.tearDownWithError(); throw FileCheckError(description: "testEmbeddedNulPathCannotMutatePrefixFile: \(error)") }
    var releaseFailures: [String] = []
    for (name, check) in [
        ("nested packages", checks.testFlattenPreservesNestedPackages),
        ("package root", checks.testFlattenRejectsPackageRoot),
        ("package collisions", checks.testFlattenPreservesConflictingPackage),
        ("combine preflight", checks.testCombinePreflightsAllRoots)
    ] {
        try checks.setUpWithError()
        do { try check() } catch { releaseFailures.append("\(name): \(error)") }
        try checks.tearDownWithError()
    }
    try requireFile(releaseFailures.isEmpty, releaseFailures.joined(separator: "\n"))
    print("FileOperations: 28 fixture checks passed")
}


private final class FileOperationsChecks {
    private var fixture: URL!
    func setUpWithError() throws {
        fixture = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("PersonalBoost-file-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: false)
    }
    func tearDownWithError() throws {
        try FileManager.default.removeItem(at: fixture)
    }
    private func directory(_ name: String) throws -> URL {
        let url = fixture.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private func file(_ name: String, _ contents: String = "sample") throws -> URL {
        let url = fixture.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }
    private func contents(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    // A path separator or traversal component must never create outside the chosen folder.
    func testCreationRejectsInvalidLeafNamesAndExistingItems() throws {
        for name in ["", ".", "..", "../escape", "a/b", "bad:name", "nul\0name", "  "] {
            try checkThrows(try FileOperations.createFile(named: name, in: fixture), name)
            try checkThrows(try FileOperations.createFolder(named: name, in: fixture), name)
        }
        let created = try FileOperations.createFile(named: "notes", in: fixture)
        try checkEqual(try Data(contentsOf: created), Data())
        try checkThrows(try FileOperations.createFile(named: "notes", in: fixture))
        let folder = try FileOperations.createFolder(named: "new folder", in: fixture)
        var isDirectory: ObjCBool = false
        try checkTrue(FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory))
        try checkTrue(isDirectory.boolValue)
    }
    func testCreationRefusesDanglingSymlinkCollision() throws {
        let link = fixture.appendingPathComponent("reserved")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "missing")
        try checkThrows(try FileOperations.createFile(named: "reserved", in: fixture))
        try checkEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), "missing")
    }
    func testCopyAndMovePreserveConflictingSourcesAndReportPartialFailure() throws {
        let target = try directory("target")
        let first = try file("input/first.txt", "first")
        let second = try file("input/second.txt", "second")
        _ = try file("target/second.txt", "existing")
        let copied = FileOperations.copy([first, second], to: target)
        try checkEqual(copied.completed.map(\.lastPathComponent), ["first.txt"])
        try checkEqual(copied.failures.map(\.url), [second])
        try checkEqual(try contents(target.appendingPathComponent("second.txt")), "existing")
        try checkEqual(try contents(second), "second")
        let moveTarget = try directory("moved")
        _ = try file("moved/second.txt", "untouched")
        let moved = FileOperations.move([first, second], to: moveTarget)
        try checkEqual(moved.completed.map(\.lastPathComponent), ["first.txt"])
        try checkEqual(moved.failures.map(\.url), [second])
        try checkFalse(FileManager.default.fileExists(atPath: first.path))
        try checkEqual(try contents(second), "second")
        try checkEqual(try contents(moveTarget.appendingPathComponent("first.txt")), "first")
    }
    func testBatchRefusesSelfTargetsAndOverlappingDirectorySelections() throws {
        let source = try directory("source")
        let nested = try directory("source/nested")
        _ = try file("source/nested/data", "preserved")
        try checkEqual(FileOperations.copy([source], to: nested).failures.count, 1)
        try checkEqual(FileOperations.move([source], to: fixture).failures.count, 1)
        let target = try directory("target")
        let overlap = FileOperations.move([source, nested], to: target)
        try checkEqual(overlap.failures.count, 2)
        try checkTrue(overlap.completed.isEmpty)
        try checkEqual(try contents(nested.appendingPathComponent("data")), "preserved")
    }
    func testResolvedDestinationCannotBypassOverlapGuard() throws {
        let source = try directory("source")
        let inside = try directory("source/inside")
        let alias = fixture.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: inside)
        try checkEqual(FileOperations.copy([source], to: alias).failures.count, 1)
        try checkFalse(FileManager.default.fileExists(atPath: inside.appendingPathComponent("source").path))
    }
    func testDuplicateNamesNeverOverwriteEarlierCopy() throws {
        let first = try file("one/same", "one")
        let second = try file("two/same", "two")
        let target = try directory("target")
        let outcome = FileOperations.copy([first, second], to: target)
        try checkEqual(outcome.completed.count, 1)
        try checkEqual(outcome.failures.count, 1)
        try checkEqual(try contents(target.appendingPathComponent("same")), "one")
        try checkEqual(try contents(second), "two")
    }
    func testCopyPreservesSymlinkRatherThanFollowingLoop() throws {
        let source = try directory("source")
        _ = try file("source/data")
        try FileManager.default.createSymbolicLink(atPath: source.appendingPathComponent("loop").path, withDestinationPath: ".")
        let target = try directory("target")
        let result = FileOperations.copy([source], to: target)
        try checkTrue(result.failures.isEmpty, "\(result.failures)")
        try checkEqual(try FileManager.default.destinationOfSymbolicLink(atPath: target.appendingPathComponent("source/loop").path), ".")
    }
    func testSymlinkCreationRefusesCollisionAndResolvesOriginal() throws {
        let source = try file("source/item", "original")
        let target = try directory("target")
        let result = FileOperations.makeSymlinks([source], in: target)
        try checkEqual(result.completed.count, 1)
        let link = target.appendingPathComponent("item")
        try checkEqual(try FileOperations.symlinkOriginal(of: link), source)
        try checkEqual(FileOperations.makeSymlinks([source], in: target).failures.count, 1)
        try checkEqual(try contents(source), "original")
        try checkThrows(try FileOperations.symlinkOriginal(of: source))
    }
    func testHashAlgorithmsMatchIndependentKnownVectors() throws {
        let input = try file("abc", "abc")
        let expected: [HashAlgorithm: String] = [
            .md5: "900150983cd24fb0d6963f7d28e17f72",
            .sha1: "a9993e364706816aba3e25717850c26c9cd0d89d",
            .sha256: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            .sha384: "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7",
            .sha512: "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f",
            .crc32: "352441c2"
        ]
        for (algorithm, digest) in expected { try checkEqual(try FileOperations.checksum(of: input, using: algorithm), digest) }
        try checkThrows(try FileOperations.checksum(of: fixture, using: .sha256))
    }
    func testStreamingEqualityFindsDifferenceBeyondFirstChunkAndGroupsWithoutDroppingFailures() throws {
        let data = String(repeating: "A", count: 400_000)
        let a = try file("a", data)
        let b = try file("b", data)
        let c = try file("c", String(data.dropLast()) + "B")
        let missing = fixture.appendingPathComponent("missing")
        try checkTrue(try FileOperations.areIdentical([a, b]))
        try checkFalse(try FileOperations.areIdentical([a, c]))
        try checkThrows(try FileOperations.areIdentical([a, missing]))
        let result = FileOperations.identicalGroups(in: [a, b, c, missing])
        try checkEqual(result.groups, [[a, b], [c]])
        try checkEqual(result.failures.map(\.url), [missing])
    }
    func testFolderTreeDoesNotTraverseSymlinksOrCycles() throws {
        let root = try directory("root")
        _ = try file("root/nested/file")
        let outside = try directory("outside")
        _ = try file("outside/secret")
        try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("loop").path, withDestinationPath: ".")
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("external"), withDestinationURL: outside)
        let tree = try FileOperations.folderTree(at: root)
        try checkTrue(tree.contains("file"))
        try checkTrue(tree.contains("loop -> ."))
        try checkTrue(tree.contains("external -> "))
        try checkFalse(tree.contains("secret"))
        try checkLessThan(tree.count, 500)
    }
    func testFlattenMovesOnlyNestedItemsAndPreservesCollisions() throws {
        let root = try directory("root")
        _ = try file("root/same", "root")
        let conflict = try file("root/nested/same", "nested")
        let movable = try file("root/nested/unique", "move")
        let result = FileOperations.flatten([root])
        try checkEqual(result.completed, [root.appendingPathComponent("unique")])
        try checkEqual(result.failures.map(\.url), [conflict])
        try checkFalse(FileManager.default.fileExists(atPath: movable.path))
        try checkEqual(try contents(conflict), "nested")
        try checkEqual(try contents(root.appendingPathComponent("same")), "root")
        try checkTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("nested").path))
    }
    func testFlattenDoesNotTraverseDirectorySymlink() throws {
        let root = try directory("root")
        let outside = try directory("outside")
        let secret = try file("outside/secret")
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("external"), withDestinationURL: outside)
        try checkTrue(FileOperations.flatten([root]).completed.isEmpty)
        try checkTrue(FileManager.default.fileExists(atPath: secret.path))
        try checkFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("secret").path))
    }
    func testCombineCopiesDirectContentsAndKeepsAllSources() throws {
        let one = try directory("one")
        let two = try directory("two")
        let target = try directory("target")
        let a = try file("one/same", "one")
        let b = try file("two/same", "two")
        let c = try file("two/nested/unique", "child")
        let result = FileOperations.combine([one, two], into: target)
        try checkEqual(result.completed.count, 2)
        try checkEqual(result.failures.map(\.url), [b])
        try checkEqual(try contents(target.appendingPathComponent("same")), "one")
        try checkEqual(try contents(target.appendingPathComponent("nested/unique")), "child")
        try checkEqual(try contents(a), "one")
        try checkEqual(try contents(b), "two")
        try checkEqual(try contents(c), "child")
        try checkEqual(FileOperations.combine([one], into: one).failures.count, 1)
    }
    func testAttributeChangesPreserveUnrelatedModeBitsAndReportMissingPaths() throws {
        let input = try file("item")
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: input.path)
        let missing = fixture.appendingPathComponent("missing")
        let executable = FileOperations.makeExecutable([input, missing])
        try checkEqual(executable.completed, [input])
        try checkEqual(executable.failures.map(\.url), [missing])
        let attributes = try FileManager.default.attributesOfItem(atPath: input.path)
        try checkEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o740)
        let date = Date(timeIntervalSince1970: 1_234_567_890)
        try checkTrue(FileOperations.updateModifiedDate([input], to: date).failures.isEmpty)
        let actual = try FileManager.default.attributesOfItem(atPath: input.path)[.modificationDate] as! Date
        try checkEqual(actual.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.001)
    }
    func testLockUnlockAndExactUnquarantine() throws {
        let root = try directory("folder")
        let input = try file("folder/item")
        defer { _ = FileOperations.setLocked([input], locked: false) }
        try checkTrue(FileOperations.setLocked([input], locked: true).failures.isEmpty)
        try checkEqual(try FileManager.default.attributesOfItem(atPath: input.path)[.immutable] as? Bool, true)
        try checkTrue(FileOperations.setLocked([input], locked: false).failures.isEmpty)
        let value = Array("0081;test;PersonalBoost;test".utf8)
        for url in [root, input] {
            let status = value.withUnsafeBytes { pointer in setxattr(url.path, "com.apple.quarantine", pointer.baseAddress, pointer.count, 0, XATTR_NOFOLLOW) }
            try checkEqual(status, 0)
        }
        try checkTrue(FileOperations.unquarantine([root]).failures.isEmpty)
        try checkEqual(getxattr(root.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW), -1)
        try checkGreaterThan(getxattr(input.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW), 0)
        try checkTrue(FileOperations.unquarantine([root]).failures.isEmpty)
    }
    func testAttributeChangesDoNotFollowSymlinks() throws {
        let target = try file("target")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        let link = fixture.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        try checkEqual(FileOperations.makeExecutable([link]).failures.count, 1)
        try checkEqual(FileOperations.updateModifiedDate([link]).failures.count, 1)
        try checkEqual(FileOperations.setLocked([link], locked: true).failures.count, 1)
        try checkEqual((try FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }
    func testExtractURLsRetainsOrderAndDeduplicates() throws {
        let urls = FileOperations.extractURLs(from: "Read https://example.com/a then https://swift.org. Again https://example.com/a")
        try checkEqual(urls.map(\.absoluteString), ["https://example.com/a", "https://swift.org"])
    }
    func testFolderCopyRefusesExistingDirectoryWithoutMerging() throws {
        let source = try directory("source")
        _ = try file("source/new", "new")
        let target = try directory("target")
        let existing = try file("target/source/old", "old")
        let outcome = FileOperations.copy([source], to: target)
        try checkEqual(outcome.failures.count, 1)
        try checkTrue(outcome.completed.isEmpty)
        try checkFalse(FileManager.default.fileExists(atPath: target.appendingPathComponent("source/new").path))
        try checkEqual(try contents(existing), "old")
    }
    func testConcurrentCreationHasExactlyOneWinner() throws {
        let lock = NSLock()
        var successes = 0
        let parent = fixture!
        DispatchQueue.concurrentPerform(iterations: 20) { _ in
            if (try? FileOperations.createFile(named: "one winner", in: parent)) != nil {
                lock.lock(); successes += 1; lock.unlock()
            }
        }
        try checkEqual(successes, 1)
        try checkEqual(try Data(contentsOf: parent.appendingPathComponent("one winner")), Data())
    }
    func testEmptyFilesAndSymlinkCycles() throws {
        let a = try file("a", "")
        let b = try file("b", "")
        try checkEqual(try FileOperations.checksum(of: a, using: .crc32), "00000000")
        try checkEqual(try FileOperations.checksum(of: a, using: .md5), "d41d8cd98f00b204e9800998ecf8427e")
        try checkTrue(try FileOperations.areIdentical([a, b]))
        let first = fixture.appendingPathComponent("first")
        let second = fixture.appendingPathComponent("second")
        try FileManager.default.createSymbolicLink(at: first, withDestinationURL: second)
        try FileManager.default.createSymbolicLink(at: second, withDestinationURL: first)
        try checkThrows(try FileOperations.symlinkOriginal(of: first))
        try checkThrows(try FileOperations.checksum(of: first, using: .sha256))
    }
    func testUnrepresentableDatesReturnFailureWithoutTrapping() throws {
        let item = try file("item")
        let outcome = FileOperations.updateModifiedDate([item], to: Date(timeIntervalSince1970: Double.greatestFiniteMagnitude))
        try checkEqual(outcome.failures.count, 1)
        try checkTrue(outcome.completed.isEmpty)
    }
    func testSymlinkResolutionHonorsDirectoryLinksBeforeParentComponents() throws {
        _ = try directory("actual/child")
        let expected = try file("actual/file", "correct")
        _ = try directory("links")
        _ = try file("links/file", "wrong")
        let directoryLink = fixture.appendingPathComponent("links/dir")
        try FileManager.default.createSymbolicLink(atPath: directoryLink.path, withDestinationPath: "../actual/child")
        let link = fixture.appendingPathComponent("links/original")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "dir/../file")
        let resolved = try FileOperations.symlinkOriginal(of: link)
        try checkEqual(try contents(resolved), "correct")
        try checkEqual(resolved.resolvingSymlinksInPath(), expected.resolvingSymlinksInPath())
    }
    func testEmbeddedNulPathCannotMutatePrefixFile() throws {
        let input = try file("item")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: input.path)
        let invalidPaths = [URL(fileURLWithPath: input.path + "\0ignored"), URL(string: input.absoluteString + "%00ignored")!]
        for invalid in invalidPaths {
            let result = FileOperations.makeExecutable([invalid])
            try checkEqual(result.failures.count, 1)
            try checkTrue(result.completed.isEmpty)
            try checkEqual((try FileManager.default.attributesOfItem(atPath: input.path)[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        }
    }
    func testFlattenPreservesNestedPackages() throws {
        let root = try directory("root")
        _ = try file("root/deep/Example.app/Contents/MacOS/example", "executable")
        _ = try file("root/deep/Notes.rtfd/TXT.rtf", "document")
        _ = try file("root/Top.app/Contents/Info.plist", "top")
        let result = FileOperations.flatten([root])
        try checkTrue(result.failures.isEmpty, "\(result.failures)")
        try checkEqual(Set(result.completed.map(\.lastPathComponent)), Set(["Example.app", "Notes.rtfd"]))
        try checkEqual(try contents(root.appendingPathComponent("Example.app/Contents/MacOS/example")), "executable")
        try checkEqual(try contents(root.appendingPathComponent("Notes.rtfd/TXT.rtf")), "document")
        try checkEqual(try contents(root.appendingPathComponent("Top.app/Contents/Info.plist")), "top")
        try checkFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("example").path))
    }
    func testFlattenRejectsPackageRoot() throws {
        let original = try file("Example.app/Contents/MacOS/example", "preserved")
        let result = FileOperations.flatten([fixture.appendingPathComponent("Example.app")])
        try checkTrue(result.completed.isEmpty)
        try checkEqual(result.failures.count, 1)
        try checkEqual(try contents(original), "preserved")
    }
    func testFlattenPreservesConflictingPackage() throws {
        let existing = try file("root/Example.app/Contents/data", "original")
        let nested = try file("root/deep/Example.app/Contents/data", "nested")
        let result = FileOperations.flatten([fixture.appendingPathComponent("root")])
        try checkTrue(result.completed.isEmpty)
        try checkEqual(result.failures.count, 1)
        try checkEqual(try contents(existing), "original")
        try checkEqual(try contents(nested), "nested")
    }
    func testCombinePreflightsAllRoots() throws {
        let a = try directory("A"), b = try directory("B")
        let target = try directory("B/output")
        let original = try file("A/a.txt", "from A")
        let alias = fixture.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: target)
        for roots in [[a,b], [b,a]] {
            for destination in [target, alias] {
                let result = FileOperations.combine(roots, into: destination)
                try checkTrue(result.completed.isEmpty, "Invalid batch performed copies")
                try checkFalse(result.failures.isEmpty)
                try checkEqual(try FileManager.default.contentsOfDirectory(atPath: target.path), [])
                try checkEqual(try contents(original), "from A")
            }
        }
    }

}
