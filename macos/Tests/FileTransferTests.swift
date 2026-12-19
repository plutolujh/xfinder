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
}
