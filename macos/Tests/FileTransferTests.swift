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
}
