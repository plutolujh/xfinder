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
}
