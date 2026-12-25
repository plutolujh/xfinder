import AppKit
import XCTest
@testable import XFinder

@MainActor
final class FinderParityTests: XCTestCase {
    func testPasteMoveMovesClipboardFilesLikeFinderOptionCommandV() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-parity-\(UUID().uuidString)", isDirectory: true)
        let srcDir = root.appendingPathComponent("Source", isDirectory: true)
        let dstDir = root.appendingPathComponent("Dest", isDirectory: true)
        try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let file = srcDir.appendingPathComponent("report.txt")
        try Data("hello finder parity".utf8).write(to: file)

        let model = WorkspaceModel()
        model.current.navigate(dstDir)

        model.pasteMove(sources: [file])

        let movedFile = dstDir.appendingPathComponent("report.txt")
        for _ in 0..<40 {
            if fm.fileExists(atPath: movedFile.path) && !fm.fileExists(atPath: file.path) {
                break
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }

        XCTAssertTrue(fm.fileExists(atPath: movedFile.path))
        XCTAssertFalse(fm.fileExists(atPath: file.path))
        XCTAssertTrue(model.undoStack.canUndo)
    }

    func testHasClipboardFilesIsFalseForPlainText() {
        let model = WorkspaceModel()
        model.cancelCut()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("just text", forType: .string)
        XCTAssertFalse(model.hasClipboardFiles)
    }

    func testOutlineExpandAndCollapseRequestsTrackActionAndCounter() {
        let pane = PaneModel(url: FileManager.default.temporaryDirectory)
        XCTAssertEqual(pane.outlineExpandRequestID, 0)
        XCTAssertNil(pane.outlineExpandAction)

        pane.requestOutlineExpand(.expand)
        XCTAssertEqual(pane.outlineExpandRequestID, 1)
        XCTAssertEqual(pane.outlineExpandAction, .expand)

        pane.requestOutlineExpand(.collapse)
        XCTAssertEqual(pane.outlineExpandRequestID, 2)
        XCTAssertEqual(pane.outlineExpandAction, .collapse)
    }

    func testSmartTabClosingKeepsRemainingTab() {
        let root = FileManager.default.temporaryDirectory
        let pane = PaneModel(url: root)
        XCTAssertEqual(pane.tabs.count, 1)

        pane.addTab(at: root)
        XCTAssertEqual(pane.tabs.count, 2)

        pane.closeTab(pane.activeTabID)
        XCTAssertEqual(pane.tabs.count, 1)
    }

    func testChecksumAlgorithmsProduceExpectedHexDigests() throws {
        let fm = FileManager.default
        let file = fm.temporaryDirectory.appendingPathComponent("xfinder-hash-\(UUID().uuidString).txt")
        try Data("hello".utf8).write(to: file)
        defer { try? fm.removeItem(at: file) }

        XCTAssertEqual(try FileService.checksum(of: file, algorithm: .md5), "5d41402abc4b2a76b9719d911017c592")
        XCTAssertEqual(try FileService.checksum(of: file, algorithm: .sha1), "aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d")
        XCTAssertEqual(try FileService.checksum(of: file, algorithm: .sha256), "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
        XCTAssertEqual(try FileService.checksum(of: file, algorithm: .sha512).count, 128)
    }

    func testPreferredTerminalAppBundleIdentifiers() {
        XCTAssertEqual(PreferredTerminalApp.terminal.bundleIdentifier, "com.apple.Terminal")
        XCTAssertEqual(PreferredTerminalApp.iterm2.bundleIdentifier, "com.googlecode.iterm2")
        XCTAssertEqual(PreferredTerminalApp.warp.bundleIdentifier, "dev.warp.Warp-Stable")
        XCTAssertEqual(PreferredTerminalApp.ghostty.bundleIdentifier, "com.mitchellh.ghostty")
    }

    func testInspectorLoadTextReadsExtensionlessAndRejectsBinary() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-viewtext-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let config = root.appendingPathComponent("custom_config")
        try Data("PORT=8080\nHOST=127.0.0.1\n".utf8).write(to: config)
        if case .text(let content, let lines, let truncated) = InspectorPreviewClassifier.loadText(from: config) {
            XCTAssertTrue(content.contains("PORT=8080"))
            XCTAssertEqual(lines, 3)
            XCTAssertFalse(truncated)
        } else {
            XCTFail("Expected text content for extensionless UTF-8 file")
        }

        let bin = root.appendingPathComponent("blob.bin")
        try Data([0x89, 0x50, 0x00, 0x47]).write(to: bin)
        if case .thumbnail = InspectorPreviewClassifier.loadText(from: bin) {
            // expected
        } else {
            XCTFail("Expected binary file with null byte to fall back to thumbnail")
        }
    }

    func testRenameModeSafetyLockPreventsTrashing() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-renamelock-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let file = root.appendingPathComponent("keep.txt")
        try Data("safe".utf8).write(to: file)

        let model = WorkspaceModel()
        model.current.navigate(root)
        model.current.selection = [file]
        model.current.renaming = file
        model.current.renameText = "keep.txt"

        model.trashSelection()
        XCTAssertTrue(fm.fileExists(atPath: file.path), "Trash must be blocked while inline rename is active")
    }

    func testCompressPlacesArchiveBesideItemInSubfolderAndPreservesDottedFolderName() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-compress-lvl-\(UUID().uuidString)", isDirectory: true)
        let sub = root.appendingPathComponent("Sub", isDirectory: true)
        let dottedFolder = sub.appendingPathComponent("release.0.7", isDirectory: true)
        try fm.createDirectory(at: dottedFolder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let nestedFile = sub.appendingPathComponent("notes.txt")
        try Data("zip me".utf8).write(to: nestedFile)
        try Data("inside".utf8).write(to: dottedFolder.appendingPathComponent("a.txt"))

        let model = WorkspaceModel()
        model.current.navigate(root)
        let nestedEntry = FileEntry(
            url: nestedFile.standardizedFileURL,
            name: "notes.txt",
            isDirectory: false,
            isSymlink: false,
            targetPath: nil,
            size: 6,
            modified: Date(),
            kind: "文本文稿",
            hidden: false
        )
        model.current.registerNestedEntries([nestedEntry])
        model.current.selection = [nestedEntry.url]

        model.compressSelection()

        let expectedInSub = sub.appendingPathComponent("notes.zip")
        for _ in 0..<60 {
            if fm.fileExists(atPath: expectedInSub.path) { break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertTrue(fm.fileExists(atPath: expectedInSub.path), "Archive should be created inside Sub, beside notes.txt")
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("notes.zip").path), "Archive should NOT be created at pane root")

        let folderZip = try await FileService.compress([dottedFolder], in: sub)
        XCTAssertEqual(folderZip.lastPathComponent, "release.0.7.zip")
        XCTAssertTrue(fm.fileExists(atPath: folderZip.path))

        let appBundle = sub.appendingPathComponent("xfinder1.app", isDirectory: true)
        try fm.createDirectory(at: appBundle, withIntermediateDirectories: true)
        try Data("bin".utf8).write(to: appBundle.appendingPathComponent("Info.plist"))
        let appZip = try await FileService.compress([appBundle], in: sub)
        XCTAssertEqual(appZip.lastPathComponent, "xfinder1.zip")
        XCTAssertTrue(fm.fileExists(atPath: appZip.path))
    }

    func testClipboardTextAutoDetectsJSONMarkdownAndPlainText() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xfinder-clip-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let jsonURL = try FileService.createFileFromClipboardText("{\"ok\": true}", in: dir)
        XCTAssertEqual(jsonURL.pathExtension, "json")

        let mdURL = try FileService.createFileFromClipboardText("# Heading\nBody", in: dir)
        XCTAssertEqual(mdURL.pathExtension, "md")

        let txtURL = try FileService.createFileFromClipboardText("plain note", in: dir)
        XCTAssertEqual(txtURL.pathExtension, "txt")
    }

    func testCreateFileFromTemplateCreatesExecutableShellScript() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xfinder-tpl-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let shURL = try FileService.createFile(in: dir, template: .shellScript)
        XCTAssertEqual(shURL.pathExtension, "sh")
        XCTAssertTrue(try String(contentsOf: shURL).hasPrefix("#!/bin/zsh"))
        let mode = FileService.posixPermissions(of: shURL)
        XCTAssertEqual(mode, 0o755)
    }

    func testReopenLastClosedTabRestoresClosedTabURL() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-reopen-tab-\(UUID().uuidString)", isDirectory: true)
        let tabB = root.appendingPathComponent("TabB", isDirectory: true)
        try fm.createDirectory(at: tabB, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let pane = PaneModel(url: root)
        pane.addTab(at: tabB, select: true)
        XCTAssertEqual(pane.tabs.count, 2)
        XCTAssertFalse(pane.canReopenClosedTab)

        pane.closeTab(pane.activeTabID)
        XCTAssertEqual(pane.tabs.count, 1)
        XCTAssertTrue(pane.canReopenClosedTab)

        pane.reopenLastClosedTab()
        XCTAssertEqual(pane.tabs.count, 2)
        XCTAssertEqual(pane.url.standardizedFileURL.path, tabB.standardizedFileURL.path)
        XCTAssertFalse(pane.canReopenClosedTab)
    }

    func testCompressWithPasswordCreatesValidEncryptedZip() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xfinder-ezip-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let file = dir.appendingPathComponent("secret.txt")
        try Data("top secret".utf8).write(to: file)

        let archive = try await FileService.compressWithPassword([file], in: dir, password: "my-password")
        XCTAssertEqual(archive.lastPathComponent, "secret.zip")
        XCTAssertTrue(fm.fileExists(atPath: archive.path))

        // Verify unzip succeeds with correct password
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        proc.arguments = ["-t", "-P", "my-password", archive.path]
        try proc.run()
        proc.waitUntilExit()
        XCTAssertEqual(proc.terminationStatus, 0)
    }

    func testWildcardSearchFindsChineseMP3InSpotlightQueryAndLocalSearch() throws {
        // Spotlight query preserves wildcards instead of escaping '*'
        let mdfindQuery = SpotlightTagQuery.mdfindSearchQuery(for: "*.mp3", includeContent: false)
        XCTAssertEqual(mdfindQuery, #"kMDItemFSName == "*.mp3"cd"#)

        // Plain query without wildcards still wraps in *...*
        let plainQuery = SpotlightTagQuery.mdfindSearchQuery(for: "老梁", includeContent: false)
        XCTAssertEqual(plainQuery, #"kMDItemFSName == "*老梁*"cdw"#)

        // Local pattern matcher & FileService.search find Chinese mp3 with *.mp3
        let filename = "老梁：mz不是中国人的期权.mp3"
        XCTAssertTrue(FileService.matchesSearchPattern(filename, query: "*.mp3"))
        XCTAssertTrue(FileService.matchesSearchPattern(filename, query: "老梁*.MP3"))
        XCTAssertFalse(FileService.matchesSearchPattern("notes.txt", query: "*.mp3"))

        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xfinder-mp3-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let mp3 = dir.appendingPathComponent(filename)
        try Data("audio".utf8).write(to: mp3)
        try Data("text".utf8).write(to: dir.appendingPathComponent("readme.txt"))

        let hits = FileService.search(root: dir, query: "*.mp3")
        XCTAssertEqual(hits.map(\.name), [filename])
    }

    func testEnglishLocalizationTranslatesSidebarLocationsAndToasts() {
        let original = L10n.language
        defer { L10n.language = original }

        L10n.language = .english
        XCTAssertEqual(SidebarLocation.home.title, "Home")
        XCTAssertEqual(SidebarLocation.network.title, "Network")
        XCTAssertEqual(SidebarLocation.iCloudDrive.title, "iCloud Drive")
        XCTAssertEqual(SidebarLocation.airDrop.title, "AirDrop")
        XCTAssertEqual(SidebarLocation.trash.title, "Trash")
        XCTAssertEqual(L("剪贴板里没有文件"), "No files on clipboard")
        XCTAssertEqual(L("已制作替身"), "Alias created")

        L10n.language = .chinese
        XCTAssertEqual(SidebarLocation.home.title, "家目录")
        XCTAssertEqual(SidebarLocation.network.title, "网络")
    }

    @MainActor
    func testTagSwatchBitmapAndTagParsingAndLookup() async throws {
        // 1. Concrete 2x Retina bitmap swatch has non-transparent colored center pixel
        let redSwatch = TagColorSwatch.image(for: .red, diameter: 12)
        XCTAssertFalse(redSwatch.isTemplate)
        let rep = try XCTUnwrap(redSwatch.representations.first as? NSBitmapImageRep)
        XCTAssertEqual(rep.pixelsWide, 24)
        let centerColor = try XCTUnwrap(rep.colorAt(x: 12, y: 12))
        XCTAssertGreaterThan(centerColor.alphaComponent, 0.9)
        XCTAssertGreaterThan(centerColor.redComponent, 0.7)

        // 2. FinderTag parses macOS xattr strings & infers color for suffix-less standard names
        XCTAssertEqual(FinderTag(resourceName: "绿色\n2\n0"), FinderTag(name: "绿色", color: .green))
        XCTAssertEqual(FinderTag(resourceName: "橙色\n7\n0"), FinderTag(name: "橙色", color: .orange))
        XCTAssertEqual(FinderTag(resourceName: "Red"), FinderTag(name: "Red", color: .red))
        XCTAssertEqual(FinderTag(resourceName: "红色"), FinderTag(name: "红色", color: .red))
        XCTAssertTrue(FinderTag(resourceName: "Red\n6").matchesStandardColor(.red))
        XCTAssertTrue(FinderTag(resourceName: "红色\n6").matchesStandardColor(.red))

        // 3. tagGroups deduplicates identical tag names across trailing-zero variants
        let groups = FileService.tagGroups(from: ["绿色\n2\n0", "绿色\n2", "橙色\n7\n0"])
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(Set(groups.map(\.name)), ["绿色", "橙色"])

        // 4. taggedItems finds freshly tagged file in extraRoots
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xfinder-tag-lookup-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let file = dir.appendingPathComponent("tagged-sample.txt")
        try Data("hello".utf8).write(to: file)
        let uniqueTagName = "xfinderTestTag-\(UUID().uuidString.prefix(8))"
        let tag = FinderTag(name: uniqueTagName, color: .orange)
        try FileService.setTagResourceNames([tag.resourceName], on: file)

        let group = TagGroup(name: uniqueTagName, color: .orange, resourceName: tag.resourceName)
        let result = await FileService.taggedItems(group, extraRoots: [dir])
        XCTAssertEqual(result.entries.map(\.name), ["tagged-sample.txt"])
        XCTAssertEqual(result.entries.first?.tags.first?.color, .orange)
    }

    @MainActor
    func testOutlineColumnSwitchToTagSearchDoesNotDuplicateNameColumn() {
        let model = WorkspaceModel()
        let pane = model.current
        let outline = FileOutlineView()
        let coordinator = OutlineFileListView.Coordinator(pane: pane, index: 0, model: model)
        coordinator.outlineView = outline

        coordinator.configureColumns(outline: outline, isSearchMode: false)
        XCTAssertEqual(outline.tableColumns.filter { $0.identifier.rawValue == "name" }.count, 1)

        coordinator.configureColumns(outline: outline, isSearchMode: true)
        XCTAssertEqual(outline.tableColumns.map(\.identifier.rawValue), ["name", "path"])

        coordinator.configureColumns(outline: outline, isSearchMode: false)
        XCTAssertEqual(outline.tableColumns.filter { $0.identifier.rawValue == "name" }.count, 1)
    }

    func testMergeFinderTagGroupsPreservesFinderOrderAndIncludesCustomTagsInAll() {
        let merged = FileService.mergeFinderTagGroups(
            favoriteNames: ["红色", "橙色", "绿色"],
            syncedTags: [FinderTag(name: "Work", color: .blue)],
            resourceNames: ["绿色\n2\n0", "Invoice\n5"]
        )
        XCTAssertEqual(merged.sidebar.map(\.name), ["红色", "橙色", "绿色"])
        XCTAssertEqual(merged.sidebar.map(\.color), [.red, .orange, .green])
        XCTAssertEqual(merged.all.map(\.name), ["红色", "橙色", "绿色", "Invoice", "Work"])
        XCTAssertEqual(merged.all.first(where: { $0.name == "Work" })?.color, .blue)
        XCTAssertEqual(merged.all.first(where: { $0.name == "Invoice" })?.color, .yellow)
    }

    @MainActor
    func testPathBarCrumbsOnlyCollapseWhenExceedingAvailableWidth() {
        let crumbs = [
            Place(name: "/", url: URL(fileURLWithPath: "/")),
            Place(name: "Users", url: URL(fileURLWithPath: "/Users")),
            Place(name: "java", url: URL(fileURLWithPath: "/Users/java")),
            Place(name: "xfinder", url: URL(fileURLWithPath: "/Users/java/xfinder")),
            Place(name: "macos", url: URL(fileURLWithPath: "/Users/java/xfinder/macos")),
            Place(name: "Sources", url: URL(fileURLWithPath: "/Users/java/xfinder/macos/Sources")),
        ]

        // Wide bar fits all 6 crumbs with no leading ellipsis
        let wide = PathBar.visibleCrumbSplit(for: crumbs, availableWidth: 700)
        XCTAssertTrue(wide.hidden.isEmpty)
        XCTAssertEqual(wide.shown.count, 6)

        // Narrow bar collapses only the leftmost segments that don't fit
        let narrow = PathBar.visibleCrumbSplit(for: crumbs, availableWidth: 180)
        XCTAssertFalse(narrow.hidden.isEmpty)
        XCTAssertEqual(narrow.hidden.count + narrow.shown.count, 6)
        XCTAssertEqual(narrow.shown.last?.name, "Sources")
    }

    @MainActor
    func testAppPreferencesExportImportAndResetRoundTrip() throws {
        let suiteName = "xfinder.prefs.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = AppPreferences(defaults: defaults)
        prefs.appearanceMode = .dark
        prefs.theme = .nord
        prefs.alternatingRows = false
        prefs.startupLocation = .desktop
        prefs.playTrashSound = false
        prefs.autoCheckUpdates = false
        prefs.defaultView = "column"
        prefs.defaultCompactRows = true
        prefs.defaultShowHidden = true
        prefs.defaultCalculateFolderSizes = true
        prefs.preferredEditor = .zed
        prefs.inspectorWordWrap = false
        prefs.zipIgnoreMacMetadata = false

        let json = try prefs.exportJSON()
        prefs.resetAll()
        XCTAssertEqual(prefs.theme, .system)
        XCTAssertEqual(prefs.appearanceMode, .system)
        XCTAssertTrue(prefs.alternatingRows)
        XCTAssertTrue(prefs.playTrashSound)

        try prefs.importJSON(json)
        XCTAssertEqual(prefs.appearanceMode, .dark)
        XCTAssertEqual(prefs.theme, .nord)
        XCTAssertFalse(prefs.alternatingRows)
        XCTAssertEqual(prefs.startupLocation, .desktop)
        XCTAssertFalse(prefs.playTrashSound)
        XCTAssertFalse(prefs.autoCheckUpdates)
        XCTAssertEqual(prefs.defaultView, "column")
        XCTAssertTrue(prefs.defaultCompactRows)
        XCTAssertTrue(prefs.defaultShowHidden)
        XCTAssertTrue(prefs.defaultCalculateFolderSizes)
        XCTAssertEqual(prefs.preferredEditor, .zed)
        XCTAssertFalse(prefs.inspectorWordWrap)
        XCTAssertFalse(prefs.zipIgnoreMacMetadata)
    }

    func testGitHubReleaseDecodesAssetsAndSelectsMacZip() throws {
        let payload = """
        {
          "tag_name": "v0.9.0",
          "html_url": "https://github.com/plutolujh/xfinder/releases/tag/v0.9.0",
          "body": "Settings window & auto-update",
          "assets": [
            {
              "name": "checksums.txt",
              "browser_download_url": "https://github.com/plutolujh/xfinder/releases/download/v0.9.0/checksums.txt",
              "size": 128
            },
            {
              "name": "xfinder-v0.9.0-macos-arm64.zip",
              "browser_download_url": "https://github.com/plutolujh/xfinder/releases/download/v0.9.0/xfinder-v0.9.0-macos-arm64.zip",
              "size": 2048000
            }
          ]
        }
        """
        let release = try JSONDecoder().decode(GitHubRelease.self, from: Data(payload.utf8))
        XCTAssertEqual(release.tagName, "v0.9.0")
        XCTAssertEqual(release.body, "Settings window & auto-update")
        XCTAssertEqual(release.preferredZipAsset?.name, "xfinder-v0.9.0-macos-arm64.zip")
        XCTAssertEqual(release.preferredZipAsset?.size, 2048000)
    }

    @MainActor
    func testListViewPasteTargetsSelectedSubfolderAndGuardsSelfCopy() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xfinder-paste-dest-\(UUID().uuidString)", isDirectory: true)
        let sub = root.appendingPathComponent("Subfolder", isDirectory: true)
        let nestedFile = sub.appendingPathComponent("inside.txt")
        let topFile = root.appendingPathComponent("copyme.txt")
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data("nested".utf8).write(to: nestedFile)
        try Data("top".utf8).write(to: topFile)
        defer { try? fm.removeItem(at: root) }

        let model = WorkspaceModel()
        let pane = model.current
        pane.view = "list"
        pane.url = root.standardizedFileURL
        pane.registerNestedEntries(try FileService.list(root))

        // 1. Selected subfolder in List View -> paste goes into subfolder
        pane.selection = [sub.standardizedFileURL]
        XCTAssertEqual(
            model.pasteDestination(in: pane, sources: [topFile]).path,
            sub.standardizedFileURL.path
        )

        // 2. Copying the subfolder itself while it stays selected -> falls back to parent (no self-nesting)
        XCTAssertEqual(
            model.pasteDestination(in: pane, sources: [sub]).path,
            root.standardizedFileURL.path
        )

        // 3. Selecting a file inside an expanded subfolder -> paste goes into that subfolder
        let nestedEntries = try FileService.list(sub)
        pane.registerNestedEntries(nestedEntries)
        pane.selection = [nestedFile.standardizedFileURL]
        XCTAssertEqual(
            model.pasteDestination(in: pane, sources: [topFile]).path,
            sub.standardizedFileURL.path
        )

        // 4. Non-list view -> stays at pane root
        pane.view = "icon"
        pane.selection = [sub.standardizedFileURL]
        XCTAssertEqual(
            model.pasteDestination(in: pane, sources: [topFile]).path,
            root.standardizedFileURL.path
        )
    }

    func testTerminalShellQuotingEscapesSpacesAndSingleQuotes() {
        XCTAssertEqual(
            TerminalSession.shellSingleQuoted("/Users/java/My Projects/it's here"),
            "'/Users/java/My Projects/it'\\''s here'"
        )
        XCTAssertEqual(
            TerminalSession.shellEscapedForPaste("/Users/java/xfinder/macos"),
            "/Users/java/xfinder/macos"
        )
        XCTAssertEqual(
            TerminalSession.shellEscapedForPaste("/Users/java/My Folder/a (1).txt"),
            "'/Users/java/My Folder/a (1).txt'"
        )
        XCTAssertEqual(BottomDrawerModule.allCases.map(\.rawValue), ["terminal", "dropStack", "activityLog"])
    }

    @MainActor
    func testReloadAffectedMatchesSymlinkedAndNormalizedPathsAcrossWindows() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xfinder-sync-win-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let fileA = dir.appendingPathComponent("alpha.txt")
        try Data("hello".utf8).write(to: fileA)

        // Two independent WorkspaceModels (simulating two windows viewing the same folder)
        let win1 = WorkspaceModel()
        let win2 = WorkspaceModel()
        win1.current.navigate(dir)
        win2.current.navigate(dir)
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(win2.current.visible.map(\.name), ["alpha.txt"])

        // Rename in window 1 via FileService + reloadAffected on window 2
        let renamed = try FileService.rename(fileA, to: "beta.txt")
        win2.reloadAffected([renamed.deletingLastPathComponent()])
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(win2.current.visible.map(\.name), ["beta.txt"])

        // Add file + reloadAffected
        _ = try FileService.createFile(in: dir)
        win2.reloadAffected([dir])
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(win2.current.visible.count, 2)
    }
}
