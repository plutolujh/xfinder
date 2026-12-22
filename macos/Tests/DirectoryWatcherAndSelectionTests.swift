import XCTest
@testable import XFinder

@MainActor
final class DirectoryWatcherAndSelectionTests: XCTestCase {
    func testDirectoryWatcherAutomaticallyReloadsOnExternalFileCreation() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
            .appendingPathComponent("xfinder-watch-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let initial = dir.appendingPathComponent("initial.txt")
        try Data("hello".utf8).write(to: initial)

        let pane = PaneModel(url: dir)
        pane.reload()

        let loadDeadline = Date().addingTimeInterval(3)
        while pane.visible.count != 1 && Date() < loadDeadline {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertNil(pane.error, "Reload failed: \(pane.error ?? "")")
        XCTAssertEqual(pane.visible.map(\.name), ["initial.txt"])

        // Create a file externally without calling pane.reload()
        let external = dir.appendingPathComponent("external.txt")
        try Data("new".utf8).write(to: external)

        let watchDeadline = Date().addingTimeInterval(4)
        while pane.visible.count != 2 && Date() < watchDeadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(Set(pane.visible.map(\.name)), ["initial.txt", "external.txt"])
    }

    func testRangeSelectionAndKeyboardArrowNavigation() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
            .appendingPathComponent("xfinder-select-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        for name in ["a.txt", "b.txt", "c.txt", "d.txt"] {
            try Data(name.utf8).write(to: dir.appendingPathComponent(name))
        }

        let pane = PaneModel(url: dir)
        pane.reload()
        let deadline = Date().addingTimeInterval(3)
        while pane.visible.count != 4 && Date() < deadline {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertNil(pane.error, "Reload failed: \(pane.error ?? "")")
        guard pane.visible.count == 4 else {
            XCTFail("Expected 4 visible entries, got \(pane.visible.count) (entries=\(pane.entries.count), loading=\(pane.loading))")
            return
        }

        let urls = pane.visible.map(\.url)

        // Single click selects first item
        pane.select(url: urls[0], extendRange: false, toggle: false)
        XCTAssertEqual(pane.selection, [urls[0]])

        // Shift-click extends range from 0 to 2
        pane.select(url: urls[2], extendRange: true, toggle: false)
        XCTAssertEqual(pane.selection, Set(urls[0...2]))

        // Command-click toggles item 1 off
        pane.select(url: urls[1], extendRange: false, toggle: true)
        XCTAssertEqual(pane.selection, [urls[0], urls[2]])

        // Arrow down from cursor (urls[1]) moves to urls[2]
        pane.moveSelection(by: 1, extend: false)
        XCTAssertEqual(pane.selection, [urls[2]])

        // Shift+Arrow down extends selection to include urls[3]
        pane.moveSelection(by: 1, extend: true)
        XCTAssertEqual(pane.selection, [urls[2], urls[3]])

        // Arrow up without shift collapses to urls[2]
        pane.moveSelection(by: -1, extend: false)
        XCTAssertEqual(pane.selection, [urls[2]])
    }

    func testSidebarFavoriteExistenceUpdatesAsynchronously() async throws {
        let defaults = UserDefaults.standard
        let key = "xfinder.sidebar.preferences"
        let previousValue = defaults.object(forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        let fm = FileManager.default
        let existing = fm.temporaryDirectory
            .appendingPathComponent("xfinder-fav-exists-\(UUID().uuidString)", isDirectory: true)
        let missing = fm.temporaryDirectory
            .appendingPathComponent("xfinder-fav-missing-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: existing, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: existing) }

        defaults.set(try JSONEncoder().encode(SidebarPreferences(favorites: [], groups: ["个人收藏"])), forKey: key)
        let model = WorkspaceModel()
        model.addSidebarFavorite(existing)
        model.addSidebarFavorite(missing)

        let existingFav = try XCTUnwrap(model.sidebarFavorites.first { $0.url == existing.standardizedFileURL })
        let missingFav = try XCTUnwrap(model.sidebarFavorites.first { $0.url == missing.standardizedFileURL })

        let deadline = Date().addingTimeInterval(3)
        while model.sidebarFavoriteExistence[missingFav.id] == nil && Date() < deadline {
            try await Task.sleep(nanoseconds: 25_000_000)
        }

        XCTAssertTrue(model.sidebarFavoriteExists(existingFav))
        XCTAssertFalse(model.sidebarFavoriteExists(missingFav))
    }

    func testDirectoryComparisonDetectsAllDifferenceTypes() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("xfinder-diff-\(UUID().uuidString)", isDirectory: true)
        let left = root.appendingPathComponent("left", isDirectory: true)
        let right = root.appendingPathComponent("right", isDirectory: true)
        try fm.createDirectory(at: left, withIntermediateDirectories: true)
        try fm.createDirectory(at: right, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try Data("same".utf8).write(to: left.appendingPathComponent("same.txt"))
        try fm.copyItem(at: left.appendingPathComponent("same.txt"), to: right.appendingPathComponent("same.txt"))
        try Data("left".utf8).write(to: left.appendingPathComponent("left-only.txt"))
        try Data("right".utf8).write(to: right.appendingPathComponent("right-only.txt"))
        try Data("short".utf8).write(to: left.appendingPathComponent("changed.txt"))
        try Data("much-longer-content".utf8).write(to: right.appendingPathComponent("changed.txt"))

        let rows = try FileService.compareDirectories(ComparisonRequest(left: left, right: right, includeHidden: false))
        let byPath = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.difference) })

        XCTAssertEqual(byPath["same.txt"], .same)
        XCTAssertEqual(byPath["left-only.txt"], .leftOnly)
        XCTAssertEqual(byPath["right-only.txt"], .rightOnly)
        XCTAssertEqual(byPath["changed.txt"], .modified)
    }
}
