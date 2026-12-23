import Foundation
import XCTest
@testable import XFinder

final class Wave2SurpassTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-wave2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testDiskUsageScannerComputesBytesAndSkipsSymlinks() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let bigDir = root.appendingPathComponent("big", isDirectory: true)
        let subDir = bigDir.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)

        try Data(repeating: 0x41, count: 4096).write(to: bigDir.appendingPathComponent("a.bin"))
        try Data(repeating: 0x42, count: 2048).write(to: subDir.appendingPathComponent("b.bin"))
        try Data(repeating: 0x43, count: 512).write(to: root.appendingPathComponent("small.txt"))

        // Symlink pointing back to bigDir should NOT double-count bigDir bytes
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link-to-big"),
            withDestinationURL: bigDir
        )

        let report = try DiskUsageScanner.scan(root: root)
        XCTAssertEqual(report.totalBytes, 4096 + 2048 + 512)
        XCTAssertEqual(report.items.count, 3)
        XCTAssertEqual(report.items[0].name, "big")
        XCTAssertTrue(report.items[0].isDirectory)
        XCTAssertEqual(report.items[0].bytes, 6144)
        XCTAssertEqual(report.items[1].name, "small.txt")
        XCTAssertFalse(report.items[1].isDirectory)
        XCTAssertEqual(report.items[1].bytes, 512)
        XCTAssertEqual(report.items[2].name, "link-to-big")
        XCTAssertEqual(report.items[2].bytes, 0)
    }

    func testArchiveBrowserServicePathSafetyAndTarParsing() {
        XCTAssertTrue(ArchiveBrowserService.isSafeArchiveEntryPath("docs/readme.md"))
        XCTAssertTrue(ArchiveBrowserService.isSafeArchiveEntryPath("nested/file with spaces.txt"))
        XCTAssertFalse(ArchiveBrowserService.isSafeArchiveEntryPath(""))
        XCTAssertFalse(ArchiveBrowserService.isSafeArchiveEntryPath("/etc/passwd"))
        XCTAssertFalse(ArchiveBrowserService.isSafeArchiveEntryPath("../escape.txt"))
        XCTAssertFalse(ArchiveBrowserService.isSafeArchiveEntryPath("a/../../escape.txt"))

        let sample = """
        drwxr-xr-x  0 java staff   0 Dec 22 23:40 project/
        -rw-r--r--  0 java staff 128 Dec 22 23:40 project/hello world.txt
        lrwxr-xr-x  0 java staff   9 Dec 22 23:40 project/alias -> hello.txt
        """
        let entries = ArchiveBrowserService.parseTarVerboseOutput(sample)
        XCTAssertEqual(entries.count, 3)
        XCTAssertTrue(entries[0].isDirectory)
        XCTAssertEqual(entries[0].path, "project/")
        XCTAssertEqual(entries[0].name, "project")
        XCTAssertFalse(entries[1].isDirectory)
        XCTAssertEqual(entries[1].path, "project/hello world.txt")
        XCTAssertEqual(entries[1].size, 128)
        XCTAssertEqual(entries[2].path, "project/alias")
    }

    func testArchiveBrowserServiceListsAndExtractsSingleFileFromZip() async throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let src = root.appendingPathComponent("src", isDirectory: true)
        let sub = src.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try "alpha-content".write(to: src.appendingPathComponent("alpha.txt"), atomically: true, encoding: .utf8)
        try "beta-content".write(to: sub.appendingPathComponent("beta.txt"), atomically: true, encoding: .utf8)

        let zipURL = root.appendingPathComponent("sample.zip")
        _ = try await ArchiveBrowserService.runCapture(
            executable: "/usr/bin/ditto",
            arguments: ["-c", "-k", src.path, zipURL.path]
        )

        let entries = try await ArchiveBrowserService.listEntries(in: zipURL)
        let paths = Set(entries.map(\.path))
        XCTAssertTrue(paths.contains("alpha.txt"))
        XCTAssertTrue(paths.contains("sub/beta.txt"))

        let extractDir = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

        let extracted = try await ArchiveBrowserService.extractEntries(["sub/beta.txt"], from: zipURL, to: extractDir)
        XCTAssertEqual(extracted.count, 1)
        let betaOut = extractDir.appendingPathComponent("sub/beta.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: betaOut.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: extractDir.appendingPathComponent("alpha.txt").path))
        XCTAssertEqual(try String(contentsOf: betaOut, encoding: .utf8), "beta-content")
    }

    @MainActor
    func testWorkspacePresetStoreRoundTripAndSplitOrientation() throws {
        let suiteName = "app.xfinder.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = WorkspacePresetStore(defaults: defaults, key: "presets")
        let workspace = SavedWorkspace(
            panes: [
                SavedPane(path: "/tmp", showHidden: false, view: "column"),
                SavedPane(path: "/Applications", showHidden: true, view: "gallery"),
            ],
            paneCount: 2,
            active: 1,
            iconSize: 48,
            showSidebar: true,
            showPathBar: true,
            showStatus: true,
            showToolbar: true,
            showInspector: false,
            showDropStack: false,
            splitOrientation: .horizontal
        )

        let saved = store.save(name: "双栏研发", workspace: workspace)
        XCTAssertNotNil(saved)
        XCTAssertEqual(store.presets.count, 1)

        // Reload from persisted defaults
        let reloaded = WorkspacePresetStore(defaults: defaults, key: "presets")
        XCTAssertEqual(reloaded.presets.count, 1)
        XCTAssertEqual(reloaded.presets[0].name, "双栏研发")
        XCTAssertEqual(reloaded.presets[0].workspace.splitOrientation, .horizontal)
        XCTAssertEqual(reloaded.presets[0].workspace.panes[0].view, "column")
        XCTAssertEqual(reloaded.presets[0].workspace.panes[1].view, "gallery")

        // Delete
        reloaded.delete(id: reloaded.presets[0].id)
        XCTAssertTrue(reloaded.presets.isEmpty)
    }

    func testGitServicePorcelainParsing() {
        let dirtyOutput = """
        ## main...origin/main [ahead 2, behind 1]
        M  Sources/A.swift
         M Sources/B.swift
        MM Sources/C.swift
        ?? Untracked.txt
        """
        let status = GitService.parsePorcelainV1(dirtyOutput, rootPath: "/repo")
        XCTAssertEqual(status?.branch, "main")
        XCTAssertEqual(status?.ahead, 2)
        XCTAssertEqual(status?.behind, 1)
        XCTAssertEqual(status?.stagedCount, 2)
        XCTAssertEqual(status?.unstagedCount, 2)
        XCTAssertEqual(status?.untrackedCount, 1)
        XCTAssertEqual(status?.changedCount, 5)
        XCTAssertEqual(status?.summaryText, "main ↑2 ↓1 · 5")

        let unborn = GitService.parsePorcelainV1("## No commits yet on feature/x\n", rootPath: "/repo")
        XCTAssertEqual(unborn?.branch, "feature/x")
        XCTAssertEqual(unborn?.changedCount, 0)

        let detached = GitService.parsePorcelainV1("## HEAD (no branch)\n", rootPath: "/repo")
        XCTAssertEqual(detached?.branch, "HEAD")
    }

    func testQuickOpenMatcherMatchesWorkspacePreset() {
        let candidates = [
            QuickOpenCandidate(id: "ws-1", kind: .workspace, title: "前端开发", subtitle: "2 栏 · 上下分栏", symbol: "square.stack.3d.up"),
            QuickOpenCandidate(id: "fav-1", kind: .favorite, title: "桌面", subtitle: "/Users/test/Desktop", symbol: "star.fill"),
        ]
        let matched = QuickOpenMatcher.filter(candidates, query: "前端")
        XCTAssertEqual(matched.map(\.id), ["ws-1"])
        XCTAssertEqual(matched.first?.kind, .workspace)
    }

    @MainActor
    func testOpenInNewTabCreatesAndSelectsTabInTargetPane() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let child = root.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)

        let model = WorkspaceModel()
        model.current.navigate(root)
        XCTAssertEqual(model.current.tabs.count, 1)

        model.openInNewTab(child, in: model.current)
        XCTAssertEqual(model.current.tabs.count, 2)
        XCTAssertEqual(model.current.url.standardizedFileURL, child.standardizedFileURL)
        XCTAssertEqual(model.current.tabs.last?.url.standardizedFileURL, child.standardizedFileURL)
    }

    func testArchiveExtractionAvoidsOverwriteAndHandlesBrackets() async throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let src = root.appendingPathComponent("src", isDirectory: true)
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try "from-zip".write(to: src.appendingPathComponent("report [final].txt"), atomically: true, encoding: .utf8)

        let zipURL = root.appendingPathComponent("brackets.zip")
        _ = try await ArchiveBrowserService.runCapture(
            executable: "/usr/bin/ditto",
            arguments: ["-c", "-k", src.path, zipURL.path]
        )

        let dest = root.appendingPathComponent("dest", isDirectory: true)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let existing = dest.appendingPathComponent("report [final].txt")
        try "existing-precious-data".write(to: existing, atomically: true, encoding: .utf8)

        let extracted = try await ArchiveBrowserService.extractEntries(["report [final].txt"], from: zipURL, to: dest)
        XCTAssertEqual(extracted.count, 1)
        // Original file must remain untouched
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "existing-precious-data")
        // Extracted copy should be renamed safely
        XCTAssertNotEqual(extracted[0].lastPathComponent, "report [final].txt")
        XCTAssertEqual(try String(contentsOf: extracted[0], encoding: .utf8), "from-zip")
    }

    @MainActor
    func testDuplicateURLsWorksOutsideRootSelectionAndDropStackPrunesMovedItem() async throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let nested = root.appendingPathComponent("nested", isDirectory: true)
        let movedDest = root.appendingPathComponent("moved", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: movedDest, withIntermediateDirectories: true)
        let file = nested.appendingPathComponent("temp-note.txt")
        try "hello".write(to: file, atomically: true, encoding: .utf8)

        let model = WorkspaceModel()
        model.current.navigate(root)
        model.current.selection = []

        // Duplicate a nested file without selecting it in root column
        model.duplicateURLs([file], selectInPane: false)
        try await Task.sleep(nanoseconds: 200_000_000)
        let nestedContents = try FileManager.default.contentsOfDirectory(atPath: nested.path)
        XCTAssertEqual(nestedContents.count, 2)
        XCTAssertTrue(model.current.selection.isEmpty)

        // Move via WorkspaceModel.transfer and verify DropStack prunes old path
        model.dropStack.add([file])
        XCTAssertTrue(model.dropStack.items.contains(file.standardizedFileURL))
        model.transfer(op: .move, sources: [file], dest: movedDest)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: movedDest.appendingPathComponent("temp-note.txt").path))
        XCTAssertFalse(model.dropStack.items.contains(file.standardizedFileURL))
    }

    func testLocalizationResolvesSystemAndExplicitLanguages() {
        let original = L10n.language
        defer { L10n.language = original }

        XCTAssertTrue(L10n.resolveIsEnglish(for: .english, preferredLanguages: ["zh-Hans-CN"]))
        XCTAssertFalse(L10n.resolveIsEnglish(for: .chinese, preferredLanguages: ["en-US"]))
        XCTAssertTrue(L10n.resolveIsEnglish(for: .system, preferredLanguages: ["en-US"]))
        XCTAssertFalse(L10n.resolveIsEnglish(for: .system, preferredLanguages: ["zh-Hans-CN"]))

        L10n.language = .english
        XCTAssertEqual(L("新建文件夹"), "New Folder")
        XCTAssertEqual(L("在新标签页中打开"), "Open in New Tab")
        XCTAssertEqual(ListColumn.modified.title, "Date Modified")
        XCTAssertEqual(PaneSplitOrientation.horizontal.title, "Horizontal Split")

        L10n.language = .chinese
        XCTAssertEqual(L("新建文件夹"), "新建文件夹")
        XCTAssertEqual(L("在新标签页中打开"), "在新标签页中打开")
        XCTAssertEqual(ListColumn.modified.title, "修改日期")
    }

    @MainActor
    func testSeasonalThemeAutoDetectionAndPowerSavingGates() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        func date(_ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
        }

        XCTAssertEqual(AppThemeStore.seasonalTheme(for: date(12, 23), calendar: calendar), .winterChristmas)
        XCTAssertEqual(AppThemeStore.seasonalTheme(for: date(12, 5), calendar: calendar), .winterSnow)
        XCTAssertEqual(AppThemeStore.seasonalTheme(for: date(1, 15), calendar: calendar), .winterSnow)
        XCTAssertEqual(AppThemeStore.seasonalTheme(for: date(4, 10), calendar: calendar), .springSakura)
        XCTAssertEqual(AppThemeStore.seasonalTheme(for: date(7, 20), calendar: calendar), .summerBreeze)
        XCTAssertEqual(AppThemeStore.seasonalTheme(for: date(10, 15), calendar: calendar), .autumnMaple)

        // Power-saving and accessibility gates
        XCTAssertTrue(AppThemeStore.shouldAnimateEffects(particle: .christmasSnow, effectsEnabled: true, reduceMotion: false, lowPowerMode: false, isWindowActive: true))
        XCTAssertFalse(AppThemeStore.shouldAnimateEffects(particle: .none, effectsEnabled: true, reduceMotion: false, lowPowerMode: false, isWindowActive: true))
        XCTAssertFalse(AppThemeStore.shouldAnimateEffects(particle: .snow, effectsEnabled: false, reduceMotion: false, lowPowerMode: false, isWindowActive: true))
        XCTAssertFalse(AppThemeStore.shouldAnimateEffects(particle: .snow, effectsEnabled: true, reduceMotion: true, lowPowerMode: false, isWindowActive: true))
        XCTAssertFalse(AppThemeStore.shouldAnimateEffects(particle: .snow, effectsEnabled: true, reduceMotion: false, lowPowerMode: true, isWindowActive: true))
        XCTAssertFalse(AppThemeStore.shouldAnimateEffects(particle: .snow, effectsEnabled: true, reduceMotion: false, lowPowerMode: false, isWindowActive: false))

        // Persistence round-trip with isolated UserDefaults
        let suiteName = "app.xfinder.theme.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppThemeStore(defaults: defaults, syncNSAppAppearance: false)
        XCTAssertEqual(store.selection, .auto)
        XCTAssertEqual(store.appearance, .system)
        XCTAssertTrue(store.effectsEnabled)
        store.selection = .midnightGraphite
        store.appearance = .light
        store.effectsEnabled = false

        let reloaded = AppThemeStore(defaults: defaults, syncNSAppAppearance: false)
        XCTAssertEqual(reloaded.selection, .midnightGraphite)
        XCTAssertEqual(reloaded.appearance, .light)
        XCTAssertEqual(reloaded.appearance.colorScheme, .light)
        XCTAssertFalse(reloaded.effectsEnabled)
    }
}
