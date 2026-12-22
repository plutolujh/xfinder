import XCTest
@testable import XFinder

final class P0FeaturesTests: XCTestCase {
    func testDuplicateAndSymlinkCreateUniqueItems() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xfinder-p0-dup-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let file = dir.appendingPathComponent("notes.txt")
        try Data("hello world".utf8).write(to: file)

        let copies = try FileService.duplicate([file])
        XCTAssertEqual(copies.count, 1)
        XCTAssertEqual(copies[0].lastPathComponent, "notes 2.txt")
        XCTAssertEqual(try String(contentsOf: copies[0]), "hello world")

        let link = try FileService.makeSymlink(for: file)
        XCTAssertTrue(link.lastPathComponent.contains("替身"))
        let target = try fm.destinationOfSymbolicLink(atPath: link.path)
        XCTAssertEqual(URL(fileURLWithPath: target).standardizedFileURL.path, file.standardizedFileURL.path)
    }

    func testCompressAndExtractRoundTrip() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xfinder-p0-zip-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let a = dir.appendingPathComponent("alpha.txt")
        let b = dir.appendingPathComponent("beta.txt")
        try Data("alpha-data".utf8).write(to: a)
        try Data("beta-data".utf8).write(to: b)

        let zip = try await FileService.compress([a, b], in: dir)
        XCTAssertEqual(zip.pathExtension.lowercased(), "zip")
        XCTAssertTrue(FileService.isExtractableArchive(zip))
        XCTAssertTrue(fm.fileExists(atPath: zip.path))

        let extracted = try await FileService.extract(zip)
        XCTAssertEqual(try String(contentsOf: extracted.appendingPathComponent("alpha.txt")), "alpha-data")
        XCTAssertEqual(try String(contentsOf: extracted.appendingPathComponent("beta.txt")), "beta-data")
    }

    func testToggleTagPersistsAndAppearsInFileList() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xfinder-p0-tag-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let file = dir.appendingPathComponent("tagged.txt")
        try Data("tag".utf8).write(to: file)

        let red = FinderTag(name: TagColor.red.displayName, color: .red)
        try await FileService.toggleTag(red, on: [file])

        let entriesAfterAdd = try FileService.list(dir)
        let entry = try XCTUnwrap(entriesAfterAdd.first)
        XCTAssertEqual(entry.tags.map(\.color), [.red])

        try await FileService.toggleTag(red, on: [file])
        let entriesAfterRemove = try FileService.list(dir)
        XCTAssertTrue(entriesAfterRemove.first?.tags.isEmpty == true)

        // Also verify folder tagging round-trips cleanly
        let folder = dir.appendingPathComponent("TaggedFolder", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let blue = FinderTag(name: TagColor.blue.displayName, color: .blue)
        try await FileService.toggleTag(blue, on: [folder])
        let folderEntries = try FileService.list(dir)
        let folderEntry = try XCTUnwrap(folderEntries.first { $0.name == "TaggedFolder" })
        XCTAssertEqual(folderEntry.tags.map(\.color), [.blue])

        try await FileService.toggleTag(blue, on: [folder])
        let folderAfterRemove = try FileService.list(dir).first { $0.name == "TaggedFolder" }
        XCTAssertTrue(folderAfterRemove?.tags.isEmpty == true)
    }
}
