import XCTest
@testable import XFinder

@MainActor
final class P1FeaturesTests: XCTestCase {
    func testUndoAndRedoForRenameMoveAndCreate() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-p1-undo-\(UUID().uuidString)", isDirectory: true)
        let dirA = root.appendingPathComponent("A", isDirectory: true)
        let dirB = root.appendingPathComponent("B", isDirectory: true)
        try fm.createDirectory(at: dirA, withIntermediateDirectories: true)
        try fm.createDirectory(at: dirB, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let stack = WorkspaceUndoStack()

        // 1. Rename undo/redo
        let orig = dirA.appendingPathComponent("first.txt").standardizedFileURL
        try Data("hello".utf8).write(to: orig)
        let renamed = try FileService.rename(orig, to: "second.txt").standardizedFileURL
        stack.record(.rename([(from: orig, to: renamed)]), label: "重命名")
        XCTAssertTrue(stack.canUndo)

        _ = try await stack.undo()
        XCTAssertTrue(fm.fileExists(atPath: orig.path))
        XCTAssertFalse(fm.fileExists(atPath: renamed.path))
        XCTAssertTrue(stack.canRedo)

        _ = try await stack.redo()
        XCTAssertFalse(fm.fileExists(atPath: orig.path))
        XCTAssertTrue(fm.fileExists(atPath: renamed.path))

        // 2. Move undo/redo
        let moved = dirB.appendingPathComponent("second.txt").standardizedFileURL
        try fm.moveItem(at: renamed, to: moved)
        stack.record(.move([(from: renamed, to: moved)]), label: "移动")

        _ = try await stack.undo()
        XCTAssertTrue(fm.fileExists(atPath: renamed.path))
        XCTAssertFalse(fm.fileExists(atPath: moved.path))

        _ = try await stack.redo()
        XCTAssertTrue(fm.fileExists(atPath: moved.path))
        XCTAssertFalse(fm.fileExists(atPath: renamed.path))
    }

    func testBatchRenamePlannerAndTwoPhaseCyclicApply() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xfinder-p1-batch-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let fileA = dir.appendingPathComponent("photo_1.jpg").standardizedFileURL
        let fileB = dir.appendingPathComponent("photo_2.jpg").standardizedFileURL
        try Data("A".utf8).write(to: fileA)
        try Data("B".utf8).write(to: fileB)

        let entries = try FileService.list(dir).sorted { $0.name < $1.name }

        // Replace mode
        let replacePlan = BatchRenamePlanner.plan(
            entries: entries,
            mode: .replace(find: "photo_", replace: "img-", useRegex: false)
        )
        XCTAssertNil(replacePlan.error)
        XCTAssertEqual(replacePlan.rows.map(\.newName), ["img-1.jpg", "img-2.jpg"])

        // Add after basename preserves extension
        let addPlan = BatchRenamePlanner.plan(
            entries: entries,
            mode: .add(text: "_final", position: .afterBasename)
        )
        XCTAssertNil(addPlan.error)
        XCTAssertEqual(addPlan.rows.map(\.newName), ["photo_1_final.jpg", "photo_2_final.jpg"])

        // Format mode with zero padding
        let formatPlan = BatchRenamePlanner.plan(
            entries: entries,
            mode: .format(baseName: "trip", startIndex: 1, padding: 3, separator: "-", order: .nameThenIndex)
        )
        XCTAssertNil(formatPlan.error)
        XCTAssertEqual(formatPlan.rows.map(\.newName), ["trip-001.jpg", "trip-002.jpg"])

        // Cyclic swap via applyBatchRename (photo_1 <-> photo_2)
        let swapped = try FileService.applyBatchRename([
            (from: fileA, to: fileB),
            (from: fileB, to: fileA),
        ])
        XCTAssertEqual(swapped.count, 2)
        XCTAssertEqual(try String(contentsOf: fileA), "B")
        XCTAssertEqual(try String(contentsOf: fileB), "A")
    }

    func testTypeAheadPrefixAndCycling() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xfinder-p1-type-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        for name in ["apple.txt", "apricot.txt", "banana.txt", "cherry.txt"] {
            try Data(name.utf8).write(to: dir.appendingPathComponent(name))
        }

        let pane = PaneModel(url: dir)
        pane.reload()
        let deadline = Date().addingTimeInterval(3)
        while pane.visible.count != 4 && Date() < deadline {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(pane.visible.count, 4)

        let first = pane.typeAhead("a", at: 10.0)
        XCTAssertEqual(first?.lastPathComponent, "apple.txt")
        XCTAssertEqual(pane.scrollTarget, first)

        // Repeated 'a' cycles to next 'a' item
        let second = pane.typeAhead("a", at: 10.2)
        XCTAssertEqual(second?.lastPathComponent, "apricot.txt")

        // After timeout, multi-char prefix works
        let third = pane.typeAhead("b", at: 12.0)
        XCTAssertEqual(third?.lastPathComponent, "banana.txt")
        let fourth = pane.typeAhead("a", at: 12.1)
        XCTAssertEqual(fourth?.lastPathComponent, "banana.txt")
    }

    func testSpotlightSearchPredicateAndFallback() async throws {
        XCTAssertEqual(
            SpotlightTagQuery.mdfindSearchQuery(for: "report", includeContent: false),
            #"kMDItemFSName == "*report*"cdw"#
        )
        XCTAssertEqual(
            SpotlightTagQuery.mdfindSearchQuery(for: "a*b", includeContent: true),
            #"(kMDItemFSName == "*a\*b*"cdw || kMDItemTextContent == "*a\*b*"cdw)"#
        )

        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xfinder-p1-search-\(UUID().uuidString)", isDirectory: true)
        let sub = dir.appendingPathComponent("nested", isDirectory: true)
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        try Data("ok".utf8).write(to: sub.appendingPathComponent("needle_file.txt"))
        let hits = await FileService.spotlightSearch(root: dir, query: "needle", includeContent: false)
        XCTAssertTrue(hits.contains { $0.name == "needle_file.txt" })
    }
}
