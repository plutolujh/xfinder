import XCTest
@testable import XFinder

final class FileTransferTests: XCTestCase {
    func testMovingItemsToTheirCurrentDirectoryIsANoOp() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-transfer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let file = directory.appendingPathComponent("notes.txt")
        try Data("fixture".utf8).write(to: file)
        let folder = directory.appendingPathComponent("Assets", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)

        let didTransfer = try FileService.transfer(
            op: .move,
            sources: [file, folder],
            dest: directory,
            policy: .ask
        )

        XCTAssertFalse(didTransfer)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))

        // Dropping a folder onto itself is also a silent no-op like Finder
        let droppedOnSelf = try FileService.transfer(
            op: .move,
            sources: [folder],
            dest: folder,
            policy: .ask
        )
        XCTAssertFalse(droppedOnSelf)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
    }

    func testCopyingItemToSameDirectoryAutoDuplicatesLikeFinder() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-same-copy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let file = directory.appendingPathComponent("notes.txt")
        try Data("fixture".utf8).write(to: file)

        let didTransfer = try FileService.transfer(
            op: .copy,
            sources: [file],
            dest: directory,
            policy: .ask
        )

        XCTAssertTrue(didTransfer)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("notes 2.txt").path))
    }

    func testMovingItemToAnotherDirectoryReportsSuccess() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-transfer-\(UUID().uuidString)", isDirectory: true)
        let sourceDirectory = root.appendingPathComponent("Source", isDirectory: true)
        let destinationDirectory = root.appendingPathComponent("Destination", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destinationDirectory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = sourceDirectory.appendingPathComponent("notes.txt")
        try Data("fixture".utf8).write(to: source)

        let didTransfer = try FileService.transfer(
            op: .move,
            sources: [source],
            dest: destinationDirectory,
            policy: .ask
        )

        XCTAssertTrue(didTransfer)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: destinationDirectory.appendingPathComponent(source.lastPathComponent).path))
    }

    func testRenameAllowsCaseOnlyChangeAndRejectsRealConflicts() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-rename-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let report = directory.appendingPathComponent("report.txt")
        let other = directory.appendingPathComponent("other.txt")
        try Data("report".utf8).write(to: report)
        try Data("other".utf8).write(to: other)

        let renamed = try FileService.rename(report, to: "Report.txt")
        XCTAssertEqual(renamed.lastPathComponent, "Report.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamed.path))

        let unchanged = try FileService.rename(renamed, to: "Report.txt")
        XCTAssertEqual(unchanged.path, renamed.path)

        XCTAssertThrowsError(try FileService.rename(renamed, to: "other.txt"))
    }

    func testTrashCollectsAllFailuresWithoutAborting() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-trash-missing-\(UUID().uuidString)", isDirectory: true)
        let missingA = root.appendingPathComponent("a.txt")
        let missingB = root.appendingPathComponent("b.txt")

        let result = FileService.trash([missingA, missingB])

        XCTAssertTrue(result.trashed.isEmpty)
        XCTAssertEqual(result.failed.map(\.url), [missingA, missingB])
    }

    func testTransferConflictPoliciesAndNestedDirectoryMerge() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("xfinder-conflicts-\(UUID().uuidString)", isDirectory: true)
        let srcDir = root.appendingPathComponent("src", isDirectory: true)
        let dstDir = root.appendingPathComponent("dst", isDirectory: true)
        try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let srcFile = srcDir.appendingPathComponent("doc.txt")
        let dstFile = dstDir.appendingPathComponent("doc.txt")
        try Data("new-content".utf8).write(to: srcFile)
        try Data("old-content".utf8).write(to: dstFile)

        // .ask throws conflict
        XCTAssertThrowsError(try FileService.transfer(op: .copy, sources: [srcFile], dest: dstDir, policy: .ask)) { error in
            guard case FileError.conflict(let conflicts) = error else {
                XCTFail("Expected FileError.conflict, got \(error)")
                return
            }
            XCTAssertEqual(conflicts.count, 1)
        }

        // .skip leaves destination unchanged
        XCTAssertFalse(try FileService.transfer(op: .copy, sources: [srcFile], dest: dstDir, policy: .skip))
        XCTAssertEqual(try String(contentsOf: dstFile), "old-content")

        // .keep creates numbered duplicate
        XCTAssertTrue(try FileService.transfer(op: .copy, sources: [srcFile], dest: dstDir, policy: .keep))
        XCTAssertTrue(fm.fileExists(atPath: dstDir.appendingPathComponent("doc 2.txt").path))

        // .replace atomically overwrites destination
        XCTAssertTrue(try FileService.transfer(op: .copy, sources: [srcFile], dest: dstDir, policy: .replace))
        XCTAssertEqual(try String(contentsOf: dstFile), "new-content")

        // .merge recursively merges nested directories without duplicating subfolder names
        let srcFolder = srcDir.appendingPathComponent("Bundle", isDirectory: true)
        let srcNested = srcFolder.appendingPathComponent("Sub", isDirectory: true)
        let dstFolder = dstDir.appendingPathComponent("Bundle", isDirectory: true)
        let dstNested = dstFolder.appendingPathComponent("Sub", isDirectory: true)
        try fm.createDirectory(at: srcNested, withIntermediateDirectories: true)
        try fm.createDirectory(at: dstNested, withIntermediateDirectories: true)
        try Data("from-src".utf8).write(to: srcNested.appendingPathComponent("a.txt"))
        try Data("from-dst".utf8).write(to: dstNested.appendingPathComponent("b.txt"))

        XCTAssertTrue(try FileService.transfer(op: .move, sources: [srcFolder], dest: dstDir, policy: .merge))
        XCTAssertFalse(fm.fileExists(atPath: srcFolder.path), "Empty moved source folder should be removed after merge")
        XCTAssertTrue(fm.fileExists(atPath: dstNested.appendingPathComponent("a.txt").path))
        XCTAssertTrue(fm.fileExists(atPath: dstNested.appendingPathComponent("b.txt").path))
        XCTAssertFalse(fm.fileExists(atPath: dstFolder.appendingPathComponent("Sub 2").path))
    }

    func testTransferCancellationAndProgressReporting() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("xfinder-cancel-\(UUID().uuidString)", isDirectory: true)
        let srcDir = root.appendingPathComponent("src", isDirectory: true)
        let dstDir = root.appendingPathComponent("dst", isDirectory: true)
        try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let fileA = srcDir.appendingPathComponent("a.txt")
        let fileB = srcDir.appendingPathComponent("b.txt")
        try Data("a".utf8).write(to: fileA)
        try Data("b".utf8).write(to: fileB)

        final class ProgressRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [TransferProgress] = []
            func append(_ progress: TransferProgress) {
                lock.lock()
                items.append(progress)
                lock.unlock()
            }
            var first: TransferProgress? {
                lock.lock()
                defer { lock.unlock() }
                return items.first
            }
        }

        let token = TransferCancelToken()
        let recorder = ProgressRecorder()

        XCTAssertThrowsError(
            try FileService.transfer(
                op: .copy,
                sources: [fileA, fileB],
                dest: dstDir,
                policy: .ask,
                cancelToken: token,
                onProgress: { progress in
                    recorder.append(progress)
                    token.cancel()
                }
            )
        ) { error in
            guard case FileError.cancelled = error else {
                XCTFail("Expected FileError.cancelled, got \(error)")
                return
            }
        }

        XCTAssertEqual(recorder.first?.total, 2)
        XCTAssertEqual(recorder.first?.currentName, "a.txt")
        XCTAssertTrue(fm.fileExists(atPath: dstDir.appendingPathComponent("a.txt").path))
        XCTAssertFalse(fm.fileExists(atPath: dstDir.appendingPathComponent("b.txt").path))
    }
}
