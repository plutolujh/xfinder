import AppKit
import XCTest
@testable import XFinder

final class CoreFileManagerTests: XCTestCase {
    private func makeSandbox() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-core-suite-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.standardizedFileURL
    }

    // MARK: - 1. Core CRUD, Rename & Undo/Redo

    @MainActor
    func testCoreCRUDRenameAndUndoRedoEndToEnd() async throws {
        let root = try makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default

        let model = WorkspaceModel()
        model.current.navigate(root)
        try await Task.sleep(nanoseconds: 120_000_000)

        // Create folder & file
        let folder = try FileService.createFolder(in: root)
        let file = try FileService.createFile(in: root)
        XCTAssertTrue(fm.fileExists(atPath: folder.path))
        XCTAssertTrue(fm.fileExists(atPath: file.path))

        // Rename file + case-only rename
        let renamed1 = try FileService.rename(file, to: "report.txt")
        XCTAssertEqual(renamed1.lastPathComponent, "report.txt")
        XCTAssertTrue(fm.fileExists(atPath: renamed1.path))

        let renamed2 = try FileService.rename(renamed1, to: "Report.txt")
        XCTAssertEqual(renamed2.lastPathComponent, "Report.txt")

        // Rename conflict must throw
        let other = root.appendingPathComponent("other.txt")
        try Data("x".utf8).write(to: other)
        XCTAssertThrowsError(try FileService.rename(other, to: "Report.txt"))

        // Move file into folder via WorkspaceModel + Undo + Redo
        model.transfer(op: .move, sources: [other], dest: folder)
        try await Task.sleep(nanoseconds: 250_000_000)
        let movedURL = folder.appendingPathComponent("other.txt")
        XCTAssertTrue(fm.fileExists(atPath: movedURL.path))
        XCTAssertFalse(fm.fileExists(atPath: other.path))

        XCTAssertTrue(model.undoStack.canUndo)
        model.undoLastAction()
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertTrue(fm.fileExists(atPath: other.path))
        XCTAssertFalse(fm.fileExists(atPath: movedURL.path))

        XCTAssertTrue(model.undoStack.canRedo)
        model.redoLastAction()
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertTrue(fm.fileExists(atPath: movedURL.path))
    }

    // MARK: - 2. Cross-Window & Cross-View Live Sync (Icon, List, Column, Gallery)

    @MainActor
    func testCrossWindowSyncAcrossAllFourViewModes() async throws {
        let root = try makeSandbox()
        let sub = root.appendingPathComponent("Sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let initialFile = root.appendingPathComponent("init.txt")
        try Data("v1".utf8).write(to: initialFile)
        defer { try? FileManager.default.removeItem(at: root) }

        let viewModes = ["icon", "list", "column", "gallery"]
        var windows: [WorkspaceModel] = []
        for mode in viewModes {
            let win = WorkspaceModel()
            win.current.view = mode
            win.current.navigate(root)
            windows.append(win)
        }
        try await Task.sleep(nanoseconds: 200_000_000)

        for win in windows {
            XCTAssertEqual(Set(win.current.visible.map(\.name)), Set(["Sub", "init.txt"]))
        }

        // 1) Rename file -> all 4 view-mode windows sync
        let renamed = try FileService.rename(initialFile, to: "renamed.txt")
        for win in windows {
            win.reloadAffected([renamed.deletingLastPathComponent()])
        }
        try await Task.sleep(nanoseconds: 200_000_000)
        for win in windows {
            XCTAssertEqual(Set(win.current.visible.map(\.name)), Set(["Sub", "renamed.txt"]), "Rename failed to sync in \(win.current.view) view")
        }

        // 2) Add new file -> all 4 view-mode windows sync
        let added = try FileService.createFile(in: root, template: .markdown)
        for win in windows {
            win.reloadAffected([added.deletingLastPathComponent()])
        }
        try await Task.sleep(nanoseconds: 200_000_000)
        for win in windows {
            XCTAssertTrue(win.current.visible.contains(where: { $0.url.standardizedFileURL == added.standardizedFileURL }),
                          "Add failed to sync in \(win.current.view) view")
        }

        // 3) Delete file -> all 4 view-mode windows sync
        try FileManager.default.removeItem(at: added)
        for win in windows {
            win.reloadAffected([root])
        }
        try await Task.sleep(nanoseconds: 200_000_000)
        for win in windows {
            XCTAssertFalse(win.current.visible.contains(where: { $0.url.standardizedFileURL == added.standardizedFileURL }),
                           "Delete failed to sync in \(win.current.view) view")
        }
    }

    // MARK: - 3. Subfolder Drop & Paste Destination Across Views

    @MainActor
    func testDropIntoSubfolderPlacesFileInsideSubfolderNotParent() async throws {
        let root = try makeSandbox()
        let sub = root.appendingPathComponent("TargetSub", isDirectory: true)
        let file = root.appendingPathComponent("dragged.txt")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data("payload".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: root) }

        let model = WorkspaceModel()
        model.current.view = "column"
        model.current.navigate(root)
        try await Task.sleep(nanoseconds: 120_000_000)

        let provider = model.dragProvider(for: [file])
        model.acceptDrop([provider], pane: model.current, into: sub)
        try await Task.sleep(nanoseconds: 300_000_000)

        let expectedDest = sub.appendingPathComponent("dragged.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedDest.path), "Dropped file must land inside TargetSub")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "Moved file should no longer sit in parent root")
    }

    // MARK: - 4. Navigation, History, Tabs & Hidden Files

    @MainActor
    func testNavigationHistoryTabsAndHiddenFilesToggle() async throws {
        let root = try makeSandbox()
        let childA = root.appendingPathComponent("Alpha", isDirectory: true)
        let childB = root.appendingPathComponent("Beta", isDirectory: true)
        let hiddenFile = root.appendingPathComponent(".secret")
        let normalFile = root.appendingPathComponent("visible.txt")
        try FileManager.default.createDirectory(at: childA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: childB, withIntermediateDirectories: true)
        try Data("h".utf8).write(to: hiddenFile)
        try Data("v".utf8).write(to: normalFile)
        defer { try? FileManager.default.removeItem(at: root) }

        let pane = PaneModel(url: root)
        pane.showHidden = false
        pane.reload(showSpinner: false)
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertFalse(pane.visible.contains(where: { $0.name == ".secret" }))
        XCTAssertTrue(pane.visible.contains(where: { $0.name == "visible.txt" }))

        pane.showHidden = true
        XCTAssertTrue(pane.visible.contains(where: { $0.name == ".secret" }))

        // Navigate + Back + Forward + Go Up
        pane.navigate(childA)
        XCTAssertEqual(pane.url.standardizedFileURL, childA)
        XCTAssertTrue(pane.canBack)
        pane.back()
        XCTAssertEqual(pane.url.standardizedFileURL, root)
        XCTAssertTrue(pane.canForward)
        pane.forward()
        XCTAssertEqual(pane.url.standardizedFileURL, childA)
        pane.goUp()
        XCTAssertEqual(pane.url.standardizedFileURL, root)

        // Tabs: add, close, reopen
        pane.addTab(at: childB, select: true)
        XCTAssertEqual(pane.tabs.count, 2)
        XCTAssertEqual(pane.url.standardizedFileURL, childB)
        pane.closeTab(pane.activeTabID)
        XCTAssertEqual(pane.tabs.count, 1)
        pane.reopenLastClosedTab()
        XCTAssertEqual(pane.tabs.count, 2)
        XCTAssertEqual(pane.url.standardizedFileURL, childB)
    }

    // MARK: - 5. Sorting, Wildcard Search & Quick Filters

    @MainActor
    func testSortingWildcardSearchAndQuickFilters() async throws {
        let root = try makeSandbox()
        try Data(repeating: 0x01, count: 100).write(to: root.appendingPathComponent("zeta.txt"))
        try Data(repeating: 0x02, count: 5000).write(to: root.appendingPathComponent("alpha.mp3"))
        try Data(repeating: 0x03, count: 500).write(to: root.appendingPathComponent("photo_01.png"))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Docs", isDirectory: true), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let pane = PaneModel(url: root)
        pane.reload(showSpinner: false)
        try await Task.sleep(nanoseconds: 150_000_000)

        // Folders stay on top; files sort by name ascending / descending
        pane.sortKey = "name"
        pane.sortAscending = true
        XCTAssertEqual(pane.visible.first?.name, "Docs")
        XCTAssertEqual(pane.visible.filter { !$0.isDirectory }.map(\.name), ["alpha.mp3", "photo_01.png", "zeta.txt"])
        pane.sortAscending = false
        XCTAssertEqual(pane.visible.filter { !$0.isDirectory }.map(\.name), ["zeta.txt", "photo_01.png", "alpha.mp3"])

        // Sort by size descending (among files)
        pane.sortKey = "size"
        pane.sortAscending = false
        XCTAssertEqual(pane.visible.filter { !$0.isDirectory }.first?.name, "alpha.mp3")

        // Quick Filter: Images only
        pane.activeFilters = [.images]
        XCTAssertEqual(pane.visible.map(\.name), ["photo_01.png"])

        // Quick Filter: Folders + Media (OR)
        pane.activeFilters = [.folders, .media]
        XCTAssertEqual(Set(pane.visible.map(\.name)), Set(["Docs", "alpha.mp3"]))
        pane.activeFilters = []

        // Wildcard search
        let mp3Hits = FileService.search(root: root, query: "*.mp3")
        XCTAssertEqual(mp3Hits.map(\.name), ["alpha.mp3"])
        let singleCharHits = FileService.search(root: root, query: "photo_0?.png")
        XCTAssertEqual(singleCharHits.map(\.name), ["photo_01.png"])
    }

    // MARK: - 6. ZIP Compression Excludes .DS_Store & Safe Extraction

    func testZipCompressionExcludesDSStoreAndExtractsCleanly() async throws {
        let root = try makeSandbox()
        let folder = root.appendingPathComponent("Bundle", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: folder.appendingPathComponent("hello.txt"))
        try Data("junk".utf8).write(to: folder.appendingPathComponent(".DS_Store"))
        defer { try? FileManager.default.removeItem(at: root) }

        let origPref = UserDefaults.standard.object(forKey: "xfinder.zipIgnoreMacMetadata")
        UserDefaults.standard.set(true, forKey: "xfinder.zipIgnoreMacMetadata")
        defer {
            if let origPref {
                UserDefaults.standard.set(origPref, forKey: "xfinder.zipIgnoreMacMetadata")
            } else {
                UserDefaults.standard.removeObject(forKey: "xfinder.zipIgnoreMacMetadata")
            }
        }

        let zipURL = try await FileService.compress([folder], in: root)
        XCTAssertTrue(FileManager.default.fileExists(atPath: zipURL.path))

        let entries = try await ArchiveBrowserService.listEntries(in: zipURL)
        XCTAssertTrue(entries.contains(where: { $0.path.hasSuffix("hello.txt") }))
        XCTAssertFalse(entries.contains(where: { $0.path.contains(".DS_Store") }), ".DS_Store should be excluded when zipIgnoreMacMetadata is true")
    }

    // MARK: - 7. Built-in Terminal Link Resolution, Font Zoom & Snippets Backup

    @MainActor
    func testTerminalLinkResolutionAndPreferencesRoundTrip() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-term-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sub = root.appendingPathComponent("src", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let swiftFile = sub.appendingPathComponent("Main.swift")
        try Data("print(1)\n".utf8).write(to: swiftFile)

        // Web URL
        XCTAssertEqual(
            TerminalSession.resolveLinkTarget("https://github.com/plutolujh/xfinder", baseDirectory: root),
            .webURL(URL(string: "https://github.com/plutolujh/xfinder")!)
        )
        // Relative path with :line:col suffix
        XCTAssertEqual(
            TerminalSession.resolveLinkTarget("src/Main.swift:42:8", baseDirectory: root),
            .localPath(swiftFile.standardizedFileURL)
        )
        // Absolute path
        XCTAssertEqual(
            TerminalSession.resolveLinkTarget(swiftFile.path, baseDirectory: nil),
            .localPath(swiftFile.standardizedFileURL)
        )
        // Non-existent path returns nil
        XCTAssertNil(TerminalSession.resolveLinkTarget("does-not-exist.txt", baseDirectory: root))

        // Font zoom clamping & snippet JSON backup round-trip
        let suiteName = "xfinder.test.terminal.\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let prefs = AppPreferences(defaults: testDefaults)
        XCTAssertEqual(prefs.terminalFontSize, 12.5)
        prefs.zoomInTerminalFont()
        XCTAssertEqual(prefs.terminalFontSize, 13.5)
        prefs.zoomOutTerminalFont()
        XCTAssertEqual(prefs.terminalFontSize, 12.5)
        prefs.terminalFontSize = 99
        XCTAssertEqual(prefs.terminalFontSize, 26.0)
        prefs.resetTerminalFontSize()
        XCTAssertEqual(prefs.terminalFontSize, 12.5)

        let customSnippet = TerminalSnippet(title: "Test Cmd", command: "echo hi", autoExecute: false)
        prefs.terminalSnippets = [customSnippet]
        prefs.pinnedTerminalActions = [.split, .clear, .revealInPane]
        let exported = try prefs.exportJSON()

        let prefs2 = AppPreferences(defaults: testDefaults)
        prefs2.terminalSnippets = []
        prefs2.terminalFontSize = 18.0
        prefs2.pinnedTerminalActions = Set(TerminalToolbarAction.defaultPinned)
        try prefs2.importJSON(exported)
        XCTAssertEqual(prefs2.terminalFontSize, 12.5)
        XCTAssertEqual(prefs2.terminalSnippets, [customSnippet])
        XCTAssertEqual(prefs2.pinnedTerminalActions, [.split, .clear, .revealInPane])

        // Terminal Hot Exit state persistence round-trip
        let savedState = SavedTerminalDrawerState(
            sessions: [
                SavedTerminalSession(directoryPath: root.path, customTitle: "Main"),
                SavedTerminalSession(directoryPath: sub.path, customTitle: nil)
            ],
            activeIndex: 1,
            splitIndex: 0,
            autoFollowActivePane: true
        )
        let stateData = try JSONEncoder().encode(savedState)
        testDefaults.set(stateData, forKey: TerminalDrawerStore.savedStateKey)

        let decodedState = try JSONDecoder().decode(
            SavedTerminalDrawerState.self,
            from: XCTUnwrap(testDefaults.data(forKey: TerminalDrawerStore.savedStateKey))
        )
        XCTAssertEqual(decodedState, savedState)
    }

    // MARK: - 8. Clipboard History Store (Supaste-inspired Right Panel)

    @MainActor
    func testClipboardHistoryClassificationPrivacyPinAndSaveToFolder() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-clip-test-\(UUID().uuidString)", isDirectory: true)
        let storage = root.appendingPathComponent("store", isDirectory: true)
        let dest = root.appendingPathComponent("dest", isDirectory: true)
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // Classification
        XCTAssertEqual(ClipboardHistoryStore.classifyText("https://www.supaste.com/"), .link)
        XCTAssertEqual(ClipboardHistoryStore.classifyText("#FF8800"), .color)
        XCTAssertEqual(ClipboardHistoryStore.classifyText("hello world"), .text)

        // Concealed password detection
        XCTAssertTrue(ClipboardHistoryStore.isConcealed(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        XCTAssertFalse(ClipboardHistoryStore.isConcealed(types: ["public.utf8-plain-text"]))

        let store = ClipboardHistoryStore(storageDirectory: storage, maxItems: 10, startMonitoring: false)
        store.recordTextForTesting("https://www.supaste.com/", sourceApp: "Safari")
        store.recordTextForTesting("#2B6CB0", sourceApp: "Figma")
        store.recordTextForTesting("{\"hello\": 1}", sourceApp: "VS Code")
        XCTAssertEqual(store.items.count, 3)

        // Pin survives clearUnpinned
        let linkItem = try XCTUnwrap(store.items.first(where: { $0.kind == .link }))
        store.togglePin(linkItem.id)
        store.clearUnpinned()
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.id, linkItem.id)

        // Save link as .webloc to folder
        let savedFiles = try store.saveItem(linkItem, into: dest)
        XCTAssertEqual(savedFiles.count, 1)
        XCTAssertEqual(savedFiles[0].pathExtension, "webloc")
        XCTAssertTrue(FileManager.default.fileExists(atPath: savedFiles[0].path))

        // Smart actions: JSON pretty print, color RGB & SwiftUI, ignored apps, OCR text & staged drag file
        store.recordTextForTesting("{\"b\":2,\"a\":1}", sourceApp: "VS Code")
        let jsonItem = try XCTUnwrap(store.items.first(where: { $0.isValidJSON }))
        let pretty = try XCTUnwrap(jsonItem.prettyPrintedJSON())
        XCTAssertTrue(pretty.contains("\"a\" : 1"))

        store.recordTextForTesting("#2B6CB0", sourceApp: "Figma")
        let colorItem = try XCTUnwrap(store.items.first(where: { $0.kind == .color }))
        XCTAssertEqual(colorItem.formattedRGB, "rgb(43, 108, 176)")
        XCTAssertNotNil(colorItem.formattedSwiftUIColor)

        XCTAssertTrue(ClipboardHistoryStore.isSourceAppIgnored("1Password 7", ignoredApps: ["1Password", "Keychain Access"]))
        XCTAssertFalse(ClipboardHistoryStore.isSourceAppIgnored("Safari", ignoredApps: ["1Password", "Keychain Access"]))

        let stagedJSON = try XCTUnwrap(store.stagedDropURL(for: jsonItem))
        XCTAssertEqual(stagedJSON.pathExtension, "json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedJSON.path))
    }
}
