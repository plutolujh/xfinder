import XCTest
@testable import XFinder

@MainActor
final class Tier1WorkflowTests: XCTestCase {
    func testSyncedTargetURLCoversDrillDownGoUpAndSiblingNavigation() {
        let partner = URL(fileURLWithPath: "/tmp/mirror-b/project")
        let old = URL(fileURLWithPath: "/tmp/mirror-a/project")

        // Single-level drill-down
        let drillDown = WorkspaceModel.syncedTargetURL(
            partnerCurrent: partner,
            from: old,
            to: URL(fileURLWithPath: "/tmp/mirror-a/project/Sources")
        )
        XCTAssertEqual(drillDown?.path, "/tmp/mirror-b/project/Sources")

        // Multi-level drill-down
        let deepDrillDown = WorkspaceModel.syncedTargetURL(
            partnerCurrent: partner,
            from: old,
            to: URL(fileURLWithPath: "/tmp/mirror-a/project/Sources/XFinder")
        )
        XCTAssertEqual(deepDrillDown?.path, "/tmp/mirror-b/project/Sources/XFinder")

        // Go up one level
        let goUp = WorkspaceModel.syncedTargetURL(
            partnerCurrent: URL(fileURLWithPath: "/tmp/mirror-b/project/Sources"),
            from: URL(fileURLWithPath: "/tmp/mirror-a/project/Sources"),
            to: old
        )
        XCTAssertEqual(goUp?.path, "/tmp/mirror-b/project")

        // Go up two levels
        let goUpTwo = WorkspaceModel.syncedTargetURL(
            partnerCurrent: URL(fileURLWithPath: "/tmp/mirror-b/project/Sources/XFinder"),
            from: URL(fileURLWithPath: "/tmp/mirror-a/project/Sources/XFinder"),
            to: old
        )
        XCTAssertEqual(goUpTwo?.path, "/tmp/mirror-b/project")

        // Sibling navigation
        let sibling = WorkspaceModel.syncedTargetURL(
            partnerCurrent: URL(fileURLWithPath: "/tmp/mirror-b/project/Sources"),
            from: URL(fileURLWithPath: "/tmp/mirror-a/project/Sources"),
            to: URL(fileURLWithPath: "/tmp/mirror-a/project/Tests")
        )
        XCTAssertEqual(sibling?.path, "/tmp/mirror-b/project/Tests")

        // Unrelated absolute jump returns nil
        let unrelated = WorkspaceModel.syncedTargetURL(
            partnerCurrent: partner,
            from: old,
            to: URL(fileURLWithPath: "/Applications")
        )
        XCTAssertNil(unrelated)
    }

    func testSyncBrowsingFollowsMirroredSubdirectoryAndIgnoresMissing() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-syncbrowse-\(UUID().uuidString)", isDirectory: true)
        let left = root.appendingPathComponent("left", isDirectory: true)
        let right = root.appendingPathComponent("right", isDirectory: true)
        let leftSub = left.appendingPathComponent("sub", isDirectory: true)
        let rightSub = right.appendingPathComponent("sub", isDirectory: true)
        let leftOnly = left.appendingPathComponent("only-left", isDirectory: true)
        try fm.createDirectory(at: leftSub, withIntermediateDirectories: true)
        try fm.createDirectory(at: rightSub, withIntermediateDirectories: true)
        try fm.createDirectory(at: leftOnly, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let model = WorkspaceModel()
        model.panes[0].navigate(left)
        model.addPane(at: right)
        model.focus(0)
        model.toggleSyncBrowsing()
        XCTAssertTrue(model.syncBrowsing)

        // Mirrored drill-down succeeds
        model.panes[0].navigate(leftSub)
        XCTAssertEqual(model.panes[1].url.standardizedFileURL.path, rightSub.standardizedFileURL.path)

        // Mirrored go-up succeeds
        model.panes[0].navigate(left)
        XCTAssertEqual(model.panes[1].url.standardizedFileURL.path, right.standardizedFileURL.path)

        // Missing counterpart leaves partner pane unchanged
        model.panes[0].navigate(leftOnly)
        XCTAssertEqual(model.panes[1].url.standardizedFileURL.path, right.standardizedFileURL.path)

        // Closing down to single pane turns off sync browsing
        model.closePane()
        XCTAssertFalse(model.syncBrowsing)
    }

    func testDropStackStoreDeduplicatesPersistsAndPrunesMissing() throws {
        let suiteName = "xfinder.tests.dropstack.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-dropstack-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let fileA = root.appendingPathComponent("a.txt").standardizedFileURL
        let fileB = root.appendingPathComponent("b.txt").standardizedFileURL
        try Data("a".utf8).write(to: fileA)
        try Data("b".utf8).write(to: fileB)

        let store = DropStackStore(defaults: defaults)
        store.add([fileA, fileA, fileB])
        XCTAssertEqual(store.items, [fileA, fileB])

        // Restore in a fresh instance
        let restored = DropStackStore(defaults: defaults)
        XCTAssertEqual(restored.items, [fileA, fileB])

        // Prune deleted file
        try fm.removeItem(at: fileA)
        restored.pruneMissing()
        XCTAssertEqual(restored.items, [fileB])

        restored.remove(fileB)
        XCTAssertTrue(restored.items.isEmpty)

        restored.add([fileB])
        XCTAssertEqual(restored.items, [fileB])
        restored.clear()
        XCTAssertTrue(restored.items.isEmpty)
    }

    func testQuickOpenMatcherRanksPrefixSubstringAndFuzzyMatches() {
        let candidates = [
            QuickOpenCandidate(id: "1", kind: .command, title: "比较目录", subtitle: "Compare", symbol: "rectangle.split.2x1", commandID: "compare"),
            QuickOpenCandidate(id: "2", kind: .favorite, title: "Downloads", subtitle: "/Users/me/Downloads", symbol: "star.fill", targetURL: URL(fileURLWithPath: "/Users/me/Downloads")),
            QuickOpenCandidate(id: "3", kind: .recent, title: "MyDownloadsBackup", subtitle: "/Users/me/Backups", symbol: "clock", targetURL: URL(fileURLWithPath: "/Users/me/Backups")),
            QuickOpenCandidate(id: "4", kind: .command, title: "Sync Browsing", subtitle: "⇧⌘S", symbol: "arrow.triangle.2.circlepath", commandID: "sync"),
            QuickOpenCandidate(id: "5", kind: .command, title: "Desktop", subtitle: "/Users/me/Desktop", symbol: "star.fill", targetURL: URL(fileURLWithPath: "/Users/me/Desktop")),
        ]

        XCTAssertEqual(QuickOpenMatcher.filter(candidates, query: "").count, 5)
        XCTAssertEqual(QuickOpenMatcher.filter(candidates, query: "down").map(\.id), ["2", "3"])
        XCTAssertEqual(QuickOpenMatcher.filter(candidates, query: "synb").map(\.id), ["4"])
        XCTAssertTrue(QuickOpenMatcher.filter(candidates, query: "zzzz").isEmpty)
    }

    func testActivityLogStorePrependsUpdatesCapsAndFormats() {
        let store = ActivityLogStore()
        let firstID = store.log(category: .transfer, title: "复制 2 项", detail: "进行中", status: .running)
        store.log(category: .sync, title: "同步目录", detail: "完成", status: .success)

        // Newest entry is first
        XCTAssertEqual(store.entries.first?.title, "同步目录")

        // Update earlier entry in place
        store.update(id: firstID, status: .failed, detail: "权限不足")
        XCTAssertEqual(store.filteredEntries(for: .failed).map(\.id), [firstID])
        XCTAssertTrue(store.formattedText(filter: .failed).contains("权限不足"))
        XCTAssertEqual(store.filteredEntries(for: .transfers).count, 1)
        XCTAssertEqual(store.filteredEntries(for: .sync).count, 1)

        // Enforce max capacity of 300 entries
        for i in 0..<320 {
            store.log(category: .general, title: "entry-\(i)")
        }
        XCTAssertEqual(store.entries.count, 300)
        XCTAssertEqual(store.entries.first?.title, "entry-319")

        store.clear()
        XCTAssertTrue(store.entries.isEmpty)
    }
}
