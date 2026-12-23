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
}
