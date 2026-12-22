import XCTest
@testable import XFinder

@MainActor
final class P2FeaturesTests: XCTestCase {
    func testPaneTabsAddSwitchCloseAndRestore() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-p2-tabs-\(UUID().uuidString)", isDirectory: true)
        let dirA = root.appendingPathComponent("A", isDirectory: true)
        let dirB = root.appendingPathComponent("B", isDirectory: true)
        let dirC = root.appendingPathComponent("C", isDirectory: true)
        try fm.createDirectory(at: dirA, withIntermediateDirectories: true)
        try fm.createDirectory(at: dirB, withIntermediateDirectories: true)
        try fm.createDirectory(at: dirC, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let pane = PaneModel(url: dirA)
        XCTAssertEqual(pane.tabs.count, 1)
        let tabA = pane.activeTabID

        pane.addTab(at: dirB)
        XCTAssertEqual(pane.tabs.count, 2)
        XCTAssertEqual(pane.url.standardizedFileURL, dirB.standardizedFileURL)
        let tabB = pane.activeTabID

        pane.addTab(at: dirC)
        XCTAssertEqual(pane.tabs.count, 3)
        XCTAssertEqual(pane.url.standardizedFileURL, dirC.standardizedFileURL)

        pane.selectTab(tabA)
        XCTAssertEqual(pane.url.standardizedFileURL, dirA.standardizedFileURL)

        pane.nextTab()
        XCTAssertEqual(pane.activeTabID, tabB)
        XCTAssertEqual(pane.url.standardizedFileURL, dirB.standardizedFileURL)

        pane.closeTab(tabB)
        XCTAssertEqual(pane.tabs.count, 2)
        XCTAssertEqual(pane.url.standardizedFileURL, dirC.standardizedFileURL)

        let restored = PaneModel(url: dirA)
        restored.restoreTabs(paths: [dirA.path, dirC.path], activeIndex: 1)
        XCTAssertEqual(restored.tabs.count, 2)
        XCTAssertEqual(restored.url.standardizedFileURL, dirC.standardizedFileURL)
    }

    func testDirectoryComparisonContentHashAndBidirectionalSync() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-p2-sync-\(UUID().uuidString)", isDirectory: true)
        let left = root.appendingPathComponent("left", isDirectory: true)
        let right = root.appendingPathComponent("right", isDirectory: true)
        try fm.createDirectory(at: left, withIntermediateDirectories: true)
        try fm.createDirectory(at: right, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let leftOnly = left.appendingPathComponent("only-left.txt")
        let rightOnly = right.appendingPathComponent("only-right.txt")
        let leftSameLen = left.appendingPathComponent("same-len.txt")
        let rightSameLen = right.appendingPathComponent("same-len.txt")
        try Data("L".utf8).write(to: leftOnly)
        try Data("R".utf8).write(to: rightOnly)
        try Data("aaaa".utf8).write(to: leftSameLen)
        try Data("bbbb".utf8).write(to: rightSameLen)

        // Force identical mtime so only content hash distinguishes same-len.txt
        let sharedDate = Date(timeIntervalSince1970: 1_700_000_000)
        try fm.setAttributes([.modificationDate: sharedDate], ofItemAtPath: leftSameLen.path)
        try fm.setAttributes([.modificationDate: sharedDate], ofItemAtPath: rightSameLen.path)

        let req = ComparisonRequest(left: left, right: right, includeHidden: false)
        let fastRows = try FileService.compareDirectories(req, compareContentHash: false)
        let fastMap = Dictionary(uniqueKeysWithValues: fastRows.map { ($0.id, $0.difference) })
        XCTAssertEqual(fastMap["same-len.txt"], .same)

        let hashRows = try FileService.compareDirectories(req, compareContentHash: true)
        let hashMap = Dictionary(uniqueKeysWithValues: hashRows.map { ($0.id, $0.difference) })
        XCTAssertEqual(hashMap["same-len.txt"], .modified)
        XCTAssertEqual(hashMap["only-left.txt"], .leftOnly)
        XCTAssertEqual(hashMap["only-right.txt"], .rightOnly)

        // Make rightSameLen newer and run bidirectional merge
        try fm.setAttributes([.modificationDate: sharedDate.addingTimeInterval(60)], ofItemAtPath: rightSameLen.path)
        let refreshedRows = try FileService.compareDirectories(req, compareContentHash: true)
        let synced = try FileService.syncDirectories(req, rows: refreshedRows, direction: .bidirectional)
        XCTAssertEqual(synced, 3)

        XCTAssertEqual(try String(contentsOf: right.appendingPathComponent("only-left.txt")), "L")
        XCTAssertEqual(try String(contentsOf: left.appendingPathComponent("only-right.txt")), "R")
        XCTAssertEqual(try String(contentsOf: leftSameLen), "bbbb")
    }

    func testInspectorFolderMetricsChecksumPermissionsAndLock() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-p2-inspect-\(UUID().uuidString)", isDirectory: true)
        let nested = root.appendingPathComponent("sub", isDirectory: true)
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let file = nested.appendingPathComponent("hello.txt")
        try Data("hello".utf8).write(to: file)

        let metrics = try FileService.folderMetrics(at: root)
        XCTAssertEqual(metrics.totalBytes, 5)
        XCTAssertEqual(metrics.itemCount, 2) // "sub" + "hello.txt"

        let digest = try FileService.sha256(of: file)
        XCTAssertEqual(digest, "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")

        try FileService.setPosixPermissions(0o755, of: file)
        XCTAssertEqual(FileService.posixPermissions(of: file), 0o755)
        try FileService.setPosixPermissions(0o644, of: file)
        XCTAssertEqual(FileService.posixPermissions(of: file), 0o644)

        try FileService.setLocked(true, of: file)
        XCTAssertTrue(FileService.isLocked(file))
        try FileService.setLocked(false, of: file)
        XCTAssertFalse(FileService.isLocked(file))
    }

    func testAppPackageCalculatesNonZeroBundleSizeAsynchronously() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-p2-pkg-\(UUID().uuidString)", isDirectory: true)
        let appBundle = root.appendingPathComponent("Sample.app/Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: appBundle, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let payload = Data(repeating: 0x41, count: 4096)
        try payload.write(to: appBundle.appendingPathComponent("Sample"))

        let pane = PaneModel(url: root)
        pane.reload()

        let deadline = Date().addingTimeInterval(3)
        while (pane.visible.first?.size ?? -1) <= 0 && Date() < deadline {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        let appEntry = try XCTUnwrap(pane.visible.first { $0.name == "Sample.app" })
        XCTAssertTrue(appEntry.isPackage)
        XCTAssertFalse(appEntry.isDirectory)
        XCTAssertGreaterThanOrEqual(appEntry.size, 4096)
    }
}
